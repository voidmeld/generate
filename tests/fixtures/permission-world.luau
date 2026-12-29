--!strict

local json = require "@std/json"
local Generate = require "../../src/core"
local Roblox = require "../../src/roblox"
local Test = require "../harness"
local sha256 = require "./sha256"

local expect = Test.expect
local Flow, Store = Roblox.permissionFlow, Roblox.permissionStore

local FIXTURE_UNIVERSE = 4242
local SCOPE: Roblox.PermissionJournalScope = { root = "grants", source = "revision-1", closure = sha256 "closure" }

type State = { member: boolean, patchStatus: number, patchThrows: boolean, refuseCreate: string? }
export type World = {
	config: Roblox.PermissionFlowConfig,
	files: { [string]: string },
	requests: { string },
	patches: { { string } },
	state: State,
}

local function encode(value: unknown): string return Generate.orderedJson.value(value) end

local function at(value: unknown, ...: string | number): unknown
	local found = value
	for _, name in { ... } do
		local inner: unknown = nil
		for key, item in if type(found) == "table" then found else {} do
			if key == name then inner = item end
		end
		found = inner
	end
	return found
end

local function lookup(url: string, member: boolean): unknown
	if string.find(url, "/universes/", 1, true) then
		return { path = "universes/4242", group = "groups/77", visibility = "PRIVATE" }
	elseif string.find(url, "/memberships", 1, true) then
		local membership = { path = "groups/77/memberships/m1", user = "users/5", roles = { "groups/77/roles/9" } }
		return { groupMemberships = if member then { membership } else {} }
	end
	return { groupRoles = { { path = "groups/77/roles/9", id = "9", displayName = "Owner", rank = 255 } } }
end

local function world(): World
	local files: { [string]: string } = {}
	local requests: { string } = {}
	local patches: { { string } } = {}
	local state: State = { member = true, patchStatus = 200, patchThrows = false, refuseCreate = nil }
	local base = Store.memory()
	local function create(path: string, bytes: string): (boolean, string)
		local refused = state.refuseCreate
		if refused ~= nil and string.find(path, refused, 1, true) ~= nil then return false, "disk full" end
		local ok, reason = base.create(path, bytes)
		if ok then files[path] = bytes end
		return ok, reason
	end
	local function patch(body: string): Roblox.CloudResponse
		if state.patchThrows then error "connection reset" end
		local ids: { number } = {}
		local sent: { string } = {}
		local entries = at(json.deserialize(body), "requests")
		for _, entry in if type(entries) == "table" then entries else {} do
			local assetId = at(entry, "assetId")
			if type(assetId) ~= "number" then continue end
			table.insert(ids, assetId)
			table.insert(sent, string.format("%.0f", assetId))
		end
		table.insert(patches, sent)
		if state.patchStatus ~= 200 then return { ok = false, status = state.patchStatus, body = "forbidden" } end
		return { ok = true, status = 200, body = encode { successAssetIds = ids, errors = {} } }
	end
	local config: Roblox.PermissionFlowConfig = {
		universeId = FIXTURE_UNIVERSE,
		groupId = "77",
		credential = {
			decision = Roblox.permissionGrant.CREDENTIAL_DECISION,
			authorizedUserId = 5,
			permissionOperations = { "write" },
		},
		send = function(request)
			table.insert(requests, request.method .. " " .. request.url)
			if request.method == "PATCH" then return patch(assert(request.body)) end
			return { ok = true, status = 200, body = encode(lookup(request.url, state.member)) }
		end,
		decode = json.deserialize,
		encode = encode,
		sha256 = sha256,
		store = { list = base.list, read = base.read, create = create },
		scope = SCOPE,
		chunkSize = 2,
	}
	return { files = files, requests = requests, patches = patches, state = state, config = config }
end

local function run(
	w: World,
	ids: { string },
	status: Roblox.PermissionFlowStatus,
	want: { [string]: unknown },
	says: string?
): Roblox.PermissionFlowResult
	local before = #w.requests
	local result = Flow.run(w.config, ids)
	local observed: { [string]: unknown } = {
		reason = result.reason,
		contract = result.contract,
		universeId = result.universeId,
		assetIds = result.assetIds,
		grantSetSha256 = result.grantSetSha256,
		attempt = result.attempt,
		sent = result.sent,
		chunks = #result.chunks,
		reconciled = #result.reconciled,
		authorized = result.authority ~= nil,
		recorded = result.terminalPath ~= nil,
		patches = w.patches,
		grants = #w.patches,
		asked = #w.requests - before,
	}
	local seen: { [string]: unknown } = { status = result.status }
	local wanted: { [string]: unknown } = { status = status }
	for name, value in want do
		seen[name], wanted[name] = observed[name], value
	end
	expect(seen):toEqual(wanted)
	expect(result.reason):toContain(says or "")
	return result
end

return { SCOPE = SCOPE, world = world, run = run, at = at, encode = encode }
