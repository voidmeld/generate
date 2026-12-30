--!strict

local Wire = require "./wire"

export type SendAuthorized = Wire.SendAuthorized
export type Decode = Wire.Decode
local field = Wire.field

export type Owner = { creatorType: "Group" | "User", creatorId: string }
export type Options = {
	send: SendAuthorized,
	decode: Decode,
	owner: Owner,
	sendPublic: SendAuthorized?,
	sleep: ((seconds: number) -> ())?,
	clock: (() -> number)?,
	paced: boolean?,
	baseUrl: string?,
	detailsBaseUrl: string?,
	maxRetries: number?,
	minIntervalSeconds: number?,
}
export type Record = {
	assetId: string,
	path: string,
	assetType: string,
	displayName: string,
	creatorType: string,
	creatorId: string,
	ownedByDeclaredCreator: boolean,
	foreignOwnershipPossible: boolean,
	moderationState: string,
	state: string,
	privacy: string,
	revisionId: string,
	status: number,
	diagnostic: string,
	source: string,
}
export type Census = {
	contract: string,
	rootAssetId: string,
	root: Record,
	dependencies: { Record },
	dependencyCount: number,
	ownedCount: number,
	foreignOwned: { string },
	moderationNotApproved: { string },
	moderationUnobserved: { string },
	inactive: { string },
	foreignOwnershipPossible: boolean,
	unresolved: { string },
	privacyObservable: boolean,
	closed: boolean,
	boundary: { string },
}

local CONTRACT = "generate.roblox.asset-readback.v1"
local DEFAULT_BASE_URL = "https://apis.roblox.com/assets/v1/assets"
local DEFAULT_DETAILS_BASE_URL = "https://economy.roblox.com/v2/assets"
local RECORD_SOURCE = "asset-record"
local DETAILS_SOURCE = "public-asset-details"
local PRIVACY_UNOBSERVABLE = "unobservable-through-the-read-only-asset-record"
local DETAILS_UNOBSERVABLE = "unobservable-through-the-public-asset-details"
local DEFAULT_RETRIES = 5
local DEFAULT_MIN_INTERVAL_SECONDS = 0.55
local RETRY_BASE_SECONDS = 1
local MAX_RESET_SECONDS = 60
local APPROVED_STATES: { [string]: boolean } = { Active = true, Approved = true }

local ASSET_TYPE_NAMES: { [number]: string } = {
	[1] = "Image",
	[3] = "Audio",
	[4] = "Mesh",
	[10] = "Model",
	[13] = "Decal",
	[40] = "MeshPart",
}

local BOUNDARY: { string } = {
	"every request this module makes is a GET against a read-only asset record",
	"the only other endpoint is the public asset details read used when the record refuses a raw mesh or image",
	"an unparsed field is reported as unknown and is never defaulted to a passing value",
	"privacy is not carried by either record so it is reported unobservable and never asserted",
	"the dependency census reads exactly the ids it was handed and never discovers more",
	"a readback proves ownership and state and authorizes no mutation of either",
}

local paceValues: { [Options]: number } = {}
local paceState = setmetatable(paceValues, { __mode = "k" })

local Readback = {
	SOURCES = { record = RECORD_SOURCE, details = DETAILS_SOURCE },
	UNOBSERVABLE = { privacy = PRIVACY_UNOBSERVABLE, moderation = DETAILS_UNOBSERVABLE, state = DETAILS_UNOBSERVABLE },
	APPROVED_STATES = APPROVED_STATES,
}
local function requireOptions(options: Options)
	if type(options) ~= "table" or type(options.send) ~= "function" or type(options.decode) ~= "function" then
		error("Generate asset readback requires an authorized transport and a JSON decoder", 3)
	end
	local creatorType, creatorId = field(options.owner, "creatorType"), field(options.owner, "creatorId")
	local typed = creatorType == "Group" or creatorType == "User"
	if not typed or type(creatorId) ~= "string" or string.match(creatorId, "^[1-9][0-9]*$") == nil then
		error("Generate asset readback requires a declared Group or User creator identity", 3)
	end
end

local function normalizedId(value: unknown): string return Wire.numericId(value) or "" end

local function creatorOf(document: unknown): (string, string)
	local creator = field(field(document, "creationContext"), "creator")
	if type(creator) ~= "table" then creator = field(document, "creator") end
	local groupId, userId = normalizedId(field(creator, "groupId")), normalizedId(field(creator, "userId"))
	if groupId ~= "" then return "Group", groupId end
	return if userId ~= "" then "User" else "unknown", userId
end

local function unknownRecord(assetId: string, status: number, diagnostic: string): Record
	return {
		assetId = assetId,
		path = "",
		assetType = "unknown",
		displayName = "",
		creatorType = "unknown",
		creatorId = "",
		ownedByDeclaredCreator = false,
		foreignOwnershipPossible = true,
		moderationState = "unknown",
		state = "unknown",
		privacy = PRIVACY_UNOBSERVABLE,
		revisionId = "",
		status = status,
		diagnostic = diagnostic,
		source = RECORD_SOURCE,
	}
end

local function observed(options: Options, assetId: string, creatorType: string, creatorId: string): Record
	local record = unknownRecord(assetId, 200, "")
	local owned = creatorType == options.owner.creatorType and creatorId == options.owner.creatorId
	record.creatorType, record.creatorId = creatorType, creatorId
	record.ownedByDeclaredCreator, record.foreignOwnershipPossible = owned, not owned
	return record
end

local function text(value: unknown, fallback: string): string return if type(value) == "string" then value else fallback end

local function parse(options: Options, assetId: string, status: number, body: string): Record
	if status ~= 200 then
		return unknownRecord(assetId, status, ("the asset record answered HTTP %d"):format(status))
	end
	local document = Wire.decodeJsonObject(options.decode, body)
	if document == nil then return unknownRecord(assetId, status, "the asset record is not deserializable JSON") end
	local creatorType, creatorId = creatorOf(document)
	local record = observed(options, assetId, creatorType, creatorId)
	local path = text(field(document, "path"), "")
	local returned = normalizedId(field(document, "assetId"))
	if returned == "" then returned = normalizedId(string.match(path, "^assets/(%d+)$")) end
	record.assetId = if returned == "" then assetId else returned
	record.path = path
	record.assetType = text(field(document, "assetType"), "unknown")
	record.displayName = text(field(document, "displayName"), "")
	record.moderationState = text(field(field(document, "moderationResult"), "moderationState"), "unknown")
	record.state = text(field(document, "state"), "unknown")
	record.revisionId = text(field(document, "revisionId"), "")
	if returned == "" then
		record.diagnostic = "the record does not name its asset"
	elseif returned ~= assetId then
		record.diagnostic = ("the record answered for %s rather than %s"):format(returned, assetId)
	end
	return record
end

local function parseDetails(options: Options, assetId: string, refused: Record, status: number, body: string): Record
	local document = if status == 200 then Wire.decodeJsonObject(options.decode, body) else nil
	if document == nil or normalizedId(document.AssetId) ~= assetId then return refused end
	local creator = field(document, "Creator")
	local creatorType, creatorId = field(creator, "CreatorType"), normalizedId(field(creator, "CreatorTargetId"))
	if (creatorType ~= "Group" and creatorType ~= "User") or creatorId == "" then return refused end
	local record = observed(options, assetId, creatorType, creatorId)
	local declaredType = field(document, "AssetTypeId")
	local typeId = if type(declaredType) == "number" then declaredType else -1
	record.assetType = ASSET_TYPE_NAMES[typeId] or ("AssetTypeId:" .. tostring(typeId))
	record.displayName = text(field(document, "Name"), "")
	record.moderationState, record.state = DETAILS_UNOBSERVABLE, DETAILS_UNOBSERVABLE
	record.source = DETAILS_SOURCE
	return record
end

local function resetSeconds(headers: unknown): number?
	if type(headers) ~= "table" then return nil end
	for name, value in headers do
		if type(name) == "string" and string.lower(name) == "x-ratelimit-reset" then
			local seconds = if type(value) == "string" or type(value) == "number" then tonumber(value) else nil
			if seconds ~= nil and seconds > 0 then return math.min(seconds, MAX_RESET_SECONDS) end
		end
	end
	return nil
end

local function pace(options: Options, sleep: (seconds: number) -> ())
	local clock, last = options.clock, paceState[options]
	if clock == nil then return end
	local now = clock()
	local wait = if last then (options.minIntervalSeconds or DEFAULT_MIN_INTERVAL_SECONDS) - (now - last) else 0
	if wait > 0 then
		sleep(wait)
		now = clock()
	end
	paceState[options] = now
end

function Readback.readback(options: Options, assetId: string): Record
	requireOptions(options)
	local id = normalizedId(assetId)
	if id == "" then return unknownRecord(tostring(assetId), 0, "the asset id is not a positive integer") end
	local sleep = options.sleep or function(_seconds: number) end
	local retries = options.maxRetries or DEFAULT_RETRIES
	local attempt = 0
	while true do
		attempt += 1
		if options.paced == true then pace(options, sleep) end
		local ok, response = pcall(Wire.authorizedGet, options.send, (options.baseUrl or DEFAULT_BASE_URL) .. "/" .. id)
		if not ok then return unknownRecord(id, 0, "the read failed: " .. string.sub(tostring(response), 1, 500)) end
		if (response.status ~= 429 and response.status ~= 503) or attempt > retries then
			local record = parse(options, id, response.status, response.body)
			local sendPublic = options.sendPublic
			if response.status ~= 403 or sendPublic == nil then return record end
			local detailsUrl = (options.detailsBaseUrl or DEFAULT_DETAILS_BASE_URL) .. "/" .. id .. "/details"
			local detailsOk, details = pcall(Wire.authorizedGet, sendPublic, detailsUrl)
			if not detailsOk then return record end
			return parseDetails(options, id, record, details.status, details.body)
		end
		sleep(resetSeconds(field(response, "headers")) or RETRY_BASE_SECONDS * 2 ^ (attempt - 1))
	end
end

function Readback.census(options: Options, rootAssetId: string, dependencyAssetIds: { string }): Census
	requireOptions(options)
	local root = Readback.readback(options, rootAssetId)
	local result: Census = {
		contract = CONTRACT,
		rootAssetId = root.assetId,
		root = root,
		dependencies = {},
		dependencyCount = 0,
		ownedCount = 0,
		foreignOwned = {},
		moderationNotApproved = {},
		moderationUnobserved = {},
		inactive = {},
		foreignOwnershipPossible = false,
		unresolved = {},
		privacyObservable = false,
		closed = false,
		boundary = BOUNDARY,
	}
	local function account(record: Record)
		local id, moderation, state = record.assetId, record.moderationState, record.state
		if record.diagnostic ~= "" then table.insert(result.unresolved, id .. ": " .. record.diagnostic) end
		if record.ownedByDeclaredCreator then
			result.ownedCount += 1
		else
			table.insert(result.foreignOwned, id .. ": " .. record.creatorType .. " " .. record.creatorId)
		end
		if moderation == DETAILS_UNOBSERVABLE then
			table.insert(result.moderationUnobserved, id)
		elseif APPROVED_STATES[moderation] ~= true then
			table.insert(result.moderationNotApproved, id .. ": " .. moderation)
		end
		local unread = state == "unknown" and record.diagnostic ~= ""
		if state ~= "Active" and state ~= DETAILS_UNOBSERVABLE and not unread then
			table.insert(result.inactive, id .. ": " .. state)
		end
	end

	account(root)
	local seen: { [string]: boolean } = { [normalizedId(rootAssetId)] = true }
	for _, dependencyId in dependencyAssetIds do
		local id = normalizedId(dependencyId)
		if id == "" then
			table.insert(result.unresolved, tostring(dependencyId) .. ": the asset id is not a positive integer")
		elseif not seen[id] then
			seen[id] = true
			local record = Readback.readback(options, id)
			table.insert(result.dependencies, record)
			account(record)
		end
	end
	result.dependencyCount = #result.dependencies
	result.foreignOwnershipPossible = #result.foreignOwned > 0
	result.closed = #result.foreignOwned + #result.moderationNotApproved + #result.inactive + #result.unresolved == 0
	return result
end

return Readback
