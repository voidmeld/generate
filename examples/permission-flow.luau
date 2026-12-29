--!strict

local sha256 = require "../tools/lib/sha256"
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local function encode(value: unknown): string return Generate.orderedJson.value(value) end

local EXAMPLE_UNIVERSE = 4242
local STATES = Roblox.permissionHolds.STATES
local granted: { [string]: boolean } = {}
local patches = 0

local function fakeCloud(request: Roblox.CloudRequest): Roblox.CloudResponse
	if request.method == "PATCH" then
		patches += 1
		local ids: { number } = {}
		for assetId in string.gmatch(assert(request.body), '"assetId":%s*(%d+)') do
			table.insert(ids, assert(tonumber(assetId)))
			granted[assetId] = true
		end
		return { ok = true, status = 200, body = encode { successAssetIds = ids, errors = {} } }
	end
	local body: unknown
	if string.find(request.url, "/universes/", 1, true) then
		body = { path = "universes/4242", group = "groups/77", visibility = "PRIVATE" }
	elseif string.find(request.url, "/memberships", 1, true) then
		local member = { path = "groups/77/memberships/m1", user = "users/5", roles = { "groups/77/roles/9" } }
		body = { groupMemberships = { member } }
	else
		body = { groupRoles = { { path = "groups/77/roles/9", id = "9", displayName = "Owner", rank = 255 } } }
	end
	return { ok = true, status = 200, body = encode(body) }
end

local store = Roblox.permissionStore.memory()
local config: Roblox.PermissionFlowConfig = {
	universeId = EXAMPLE_UNIVERSE,
	groupId = "77",
	credential = {
		decision = Roblox.permissionGrant.CREDENTIAL_DECISION,
		authorizedUserId = 5,
		permissionOperations = { "write" },
	},
	send = fakeCloud,
	decode = json.deserialize,
	encode = encode,
	sha256 = sha256,
	store = store,
	scope = { root = "grants", source = "example-revision", closure = sha256 "example closure" },
	chunkSize = 2,
	holds = {
		source = "example-observer",
		read = function(_: string, assetIds: { string }): unknown
			local states: { [string]: string } = {}
			for _, assetId in assetIds do
				states[assetId] = if granted[assetId] then STATES.held else STATES.absent
			end
			return states
		end,
	},
}

local result = Roblox.permissionFlow.run(config, { "9003", "9001", "9002" })
assert(result.status == "complete", result.reason)
assert(patches == 2 and result.sent == 2, "three assets in chunks of two take two requests")
assert(
	assert(result.authority).decision == Roblox.permissionGrant.DECISIONS.bound,
	"the key holder's authority is recorded"
)
assert(assert(result.proof).closed, "the universe was observed to hold every asset")
local journal = store.list "grants"
assert(#journal == 5, "two write-ahead files, two chunk terminals and one batch terminal")

local again = Roblox.permissionFlow.run(config, { "9001", "9002", "9003" })
assert(
	again.status == "complete" and again.sent == 0 and patches == 2,
	"a second run reads the journal and sends nothing"
)

local refusedConfig = table.clone(config)
refusedConfig.credential = { decision = "UNCHECKED", authorizedUserId = 5, permissionOperations = { "write" } }
local refused = Roblox.permissionFlow.run(refusedConfig, { "9004" })
assert(refused.status == "refused" and patches == 2, "a key whose scopes nobody checked sends nothing")

local assets, requests = #result.assetIds, result.sent
print(`permission flow example: {assets} assets granted in {requests} requests, {#journal} journal files, proof closed`)
