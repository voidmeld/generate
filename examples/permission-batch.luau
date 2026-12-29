--!strict

local sha256 = require "../tools/lib/sha256"
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local Batch, Grant, Journal = Roblox.permissionBatch, Roblox.permissionGrant, Roblox.permissionJournal

local object = require("../src/roblox/wire").object
local function encode(value: unknown): string return Generate.orderedJson.value(value) end

local UNIVERSE = 4242
local CONTRACT = "example.grants.v1"
local wanted = { "9003", "9001", "9002" }
local chunks = Grant.chunks(wanted, 2)
assert(#chunks == 2 and chunks[1][1] == "9001", "the IDs are sorted and split into ordered chunks")

local grantSet = sha256(table.concat({ "9001", "9002", "9003" }, "\n"))
local scope = { root = "grants", source = "example-revision", closure = sha256 "example closure" }

local store = Roblox.permissionStore.memory()
local function create(
	path: string,
	status: string,
	chunk: Roblox.PermissionBatchChunk,
	patch: unknown
): (boolean, string)
	local bytes = encode {
		contract = CONTRACT,
		status = status,
		grantSetSha256 = grantSet,
		grantAssetIds = wanted,
		chunk = chunk,
		patch = patch,
	}
	local created, problem = store.create(path, bytes)
	return created, if created then sha256(bytes) else problem
end

local patches = 0
local function fakeCloud(request: Roblox.CloudRequest): Roblox.CloudResponse
	patches += 1
	local ids: { number } = {}
	for assetId in string.gmatch(assert(request.body), '"assetId":%s*(%d+)') do
		table.insert(ids, assert(tonumber(assetId)))
	end
	return { ok = true, status = 200, body = encode { successAssetIds = ids, errors = {} } }
end

local function paths(index: number): (string, string)
	local stem = Journal.chunk(scope, grantSet, index) .. ".attempt-1."
	return stem .. "write-ahead.json", stem .. "terminal.json"
end

local host: Roblox.PermissionBatchHost<string> = {
	universeId = UNIVERSE,
	encode = encode,
	read = function(index, ids)
		local aheadPath, terminalPath = paths(index)
		local bytes = store.read(terminalPath)
		if bytes == nil then return nil, "chunk unattempted" end
		local row = object(json.deserialize(bytes))
		if row == nil or row.status ~= "CHUNK_GRANTED" then
			return nil, "chunk " .. tostring(index) .. " was attempted without a grant; retry refused"
		end
		if not Batch.complete(row.patch, ids) then
			return nil, "chunk " .. tostring(index) .. " does not confirm its assets; retry refused"
		end
		local patch: Roblox.PermissionPatch = {
			attempted = true,
			status = 200,
			successAssetIds = ids,
			complete = true,
			diagnostic = "",
			responseBody = "",
		}
		local outcome: Roblox.PermissionChunkOutcome = {
			index = index,
			attempt = 1,
			assetIds = ids,
			status = "GRANTED",
			patch = patch,
			writeAheadPath = aheadPath,
			writeAheadSha256 = "",
		}
		return outcome, ""
	end,
	prepare = function(ids) return Grant.prepare(encode, UNIVERSE, ids) end,
	check = function() return nil end,
	paths = paths,
	intent = function(chunk, _, path) return create(path, "WRITE_AHEAD", chunk, { attempted = false }) end,
	send = function(request) return Grant.attempt(fakeCloud, json.deserialize, request) end,
	terminal = function(chunk, outcome, path)
		local status = if outcome.status == "GRANTED" then "CHUNK_GRANTED" else "HOLD"
		local written, digest = create(path, status, chunk, outcome.patch)
		return if written then path else nil, digest
	end,
}

local outcomes: { Roblox.PermissionChunkOutcome } = {}
local ok, _, reason = Batch.run(chunks, outcomes, host)
assert(ok, reason)
assert(patches == 2 and #outcomes == 2, "each chunk is sent once")
for index = 1, #chunks do
	assert(store.read((select(2, paths(index)))) ~= nil, "each chunk leaves a terminal record")
end

local listed = store.list(scope.root)
local problem = Journal.problem(scope, { scope.root }, { contract = CONTRACT, completed = "COMPLETE", chunkSize = 2 }, {
	list = store.list,
	read = store.read,
	decode = function(bytes) return if bytes then object(json.deserialize(bytes)) else nil end,
	reconciled = function() return false end,
	sourceMatches = function() return true end,
	grantMatches = function() return true end,
})
assert(problem == nil, problem)

local resumed: { Roblox.PermissionChunkOutcome } = {}
local again = Batch.run(chunks, resumed, host)
assert(again and patches == 2, "a second run reads the retained grants and sends nothing")

print(
	`permission batch example: {#chunks} chunks granted once, {#listed} journal files, nothing sent on the second run`
)
