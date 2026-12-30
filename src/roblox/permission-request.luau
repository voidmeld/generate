--!strict

local Wire = require "./wire"

export type Request = {
	endpoint: string,
	method: "PATCH",
	headerNames: { string },
	body: string,
	universeId: number,
	requestedAssetIds: { string },
}
export type Result = {
	granted: boolean,
	status: number,
	diagnostic: string,
	responseBody: string,
	successAssetIds: { string },
}

local ENDPOINT = "https://apis.roblox.com/asset-permissions-api/v1/assets/permissions"
local BODY_LIMIT = 2000
local MAX_ASSETS_PER_REQUEST = 50
local HEADER_NAMES: { string } = { "Accept", "Content-Type", "x-api-key" }
local PermissionRequest = { ENDPOINT = ENDPOINT, MAX_ASSETS_PER_REQUEST = MAX_ASSETS_PER_REQUEST }
local function boundedBody(value: string): string
	local sanitized = string.gsub(value, "[%c]", " ")
	return if #sanitized <= BODY_LIMIT then sanitized else string.sub(sanitized, 1, BODY_LIMIT) .. "[truncated]"
end

local function orderedAssetIds(assetIds: unknown, level: number): { string }
	if type(assetIds) ~= "table" then error("Generate universe-use grant requires an array of asset ids", level) end
	local ordered: { string }, seen: { [string]: boolean } = {}, {}
	for index, assetId in assetIds do
		if Wire.positiveInt(index) == nil then
			error("Generate universe-use grant requires a dense array of asset ids", level)
		end
		if type(assetId) ~= "string" or Wire.safeId(assetId) == nil then
			error("Generate universe-use grant requires positive numeric asset ids", level)
		end
		if seen[assetId] then error("Generate universe-use grant refuses a duplicate asset id " .. assetId, level) end
		seen[assetId] = true
		table.insert(ordered, assetId)
	end
	if #ordered == 0 or #ordered ~= #assetIds then
		error("Generate universe-use grant requires a nonempty dense array of asset ids", level)
	end
	table.sort(ordered)
	return ordered
end

function PermissionRequest.chunks(assetIds: unknown, size: number): { { string } }
	if type(size) ~= "number" or size < 1 or size ~= math.floor(size) or size > MAX_ASSETS_PER_REQUEST then
		error("Generate universe-use grant chunks require a size within one request's asset bound", 2)
	end
	local ordered = orderedAssetIds(assetIds, 3)
	local output: { { string } } = {}
	for start = 1, #ordered, size do
		local chunk: { string } = {}
		table.insert(output, table.move(ordered, start, math.min(start + size - 1, #ordered), 1, chunk))
	end
	return output
end

function PermissionRequest.prepare(encode: Wire.Encode, universeId: number, assetIds: { string }): Request
	if Wire.positiveInt(universeId) == nil then
		error("Generate universe-use grant requires a positive integral universe id", 2)
	end
	local ordered = orderedAssetIds(assetIds, 3)
	if #ordered > MAX_ASSETS_PER_REQUEST then
		error(("Generate universe-use grant admits at most %d asset ids per request"):format(MAX_ASSETS_PER_REQUEST), 2)
	end
	local requests: { { assetId: number, grantToDependencies: boolean } } = {}
	for _, assetId in ordered do
		table.insert(requests, { assetId = assert(tonumber(assetId)), grantToDependencies = false })
	end
	return {
		endpoint = ENDPOINT,
		method = "PATCH",
		headerNames = table.clone(HEADER_NAMES),
		body = encode {
			subjectType = "Universe",
			subjectId = tostring(universeId),
			action = "Use",
			requests = requests,
		},
		universeId = universeId,
		requestedAssetIds = ordered,
	}
end

local function confirmedAssetIds(value: unknown): { string }?
	if type(value) ~= "table" then return nil end
	local observed: { string }, seen: { [string]: boolean }, counted = {}, {}, 0
	for index, assetId in value do
		counted += 1
		local canonical = if type(assetId) == "number" then Wire.safeId(assetId) else nil
		if Wire.positiveInt(index) == nil or canonical == nil or seen[canonical] then return nil end
		seen[canonical] = true
		table.insert(observed, canonical)
	end
	if counted ~= #value then return nil end
	table.sort(observed)
	return observed
end

function PermissionRequest.attempt(send: Wire.SendAuthorized, decode: Wire.Decode, prepared: Request): Result
	local request: Wire.AuthorizedRequest = {
		method = "PATCH",
		url = prepared.endpoint,
		headers = { Accept = "application/json", ["Content-Type"] = "application/json" },
		body = prepared.body,
	}
	local sent, response = pcall(send, request)
	local function answer(diagnostic: string, observed: { string }?): Result
		return {
			granted = diagnostic == "",
			status = response.status,
			diagnostic = diagnostic,
			responseBody = boundedBody(response.body),
			successAssetIds = observed or {},
		}
	end
	local function unsent(diagnostic: string): Result
		return { granted = false, status = 0, diagnostic = diagnostic, responseBody = "", successAssetIds = {} }
	end
	if not sent then return unsent("the permission request did not resolve: " .. tostring(response)) end
	if type(response) ~= "table" or type(response.status) ~= "number" then
		return unsent "the transport returned no response this adapter can read"
	end
	if not response.ok or response.status < 200 or response.status >= 300 then
		return answer(("the platform refused the permission grant (%d)"):format(response.status))
	end
	local parsed, decoded = pcall(decode, response.body)
	if not parsed or type(decoded) ~= "table" then
		return answer "the platform answered with an unreadable permission response"
	end
	for key in decoded do
		if type(key) == "string" and key ~= "successAssetIds" and key ~= "errors" then
			return answer "the permission response carried fields this adapter cannot account for"
		end
	end
	local observed = confirmedAssetIds(Wire.field(decoded, "successAssetIds"))
	local errors = Wire.field(decoded, "errors")
	if type(errors) ~= "table" or next(errors) ~= nil then
		return answer("the permission response carried errors", observed)
	elseif observed == nil then
		return answer "the permission response did not name its confirmed assets readably"
	elseif not Wire.sameIds(observed, prepared.requestedAssetIds) then
		return answer("the permission response did not confirm exactly the requested assets", observed)
	end
	return answer("", observed)
end

return PermissionRequest
