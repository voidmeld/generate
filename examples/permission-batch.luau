--!strict

local crypto = require "@lute/crypto"
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local Batch, Grant, Journal = Roblox.permissionBatch, Roblox.permissionGrant, Roblox.permissionJournal

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

local function encode(value: unknown): string
	return Generate.orderedJson.value(value)
end

local function object(value: unknown): { [string]: unknown }?
	if type(value) ~= "table" then
		return nil
	end
	local out: { [string]: unknown } = {}
	for key, item in value do
		if type(key) == "string" then
			out[key] = item
		end
	end
	return out
end

local UNIVERSE = 4242
local CONTRACT = "example.grants.v1"
local wanted = { "9003", "9001", "9002" }
local chunks = Grant.chunks(wanted, 2)
assert(#chunks == 2 and chunks[1][1] == "9001", "the IDs are sorted and split into ordered chunks")

local grantSet = sha256(table.concat({ "9001", "9002", "9003" }, "\n"))
local scope: Roblox.PermissionJournalScope = {
	root = "grants",
	source = "example-revision",
	closure = sha256 "example closure",
}

local files: { [string]: string } = {}
local function create(path: string, row: { [string]: unknown }): (boolean, string)
	if files[path] ~= nil then
		return false, "an immutable receipt already exists at " .. path
	end
	local bytes = encode(row)
	files[path] = bytes
	return true, sha256(bytes)
end

local patches = 0
local function fakeCloud(request: Roblox.CloudRequest): Roblox.CloudResponse
	patches += 1
	local body = object(json.deserialize(assert(request.body)))
	local ids: { number } = {}
	local requests = if body then body.requests else nil
	if type(requests) == "table" then
		for _, entry in requests do
			local granted = object(entry)
			local assetId = if granted then granted.assetId else nil
			if type(assetId) == "number" then
				table.insert(ids, assetId)
			end
		end
	end
	return { ok = true, status = 200, body = encode { successAssetIds = ids, errors = {} } }
end

local function terminalPath(index: number): string
	return Journal.chunk(scope, grantSet, index) .. ".attempt-1.terminal.json"
end

local function host(): Roblox.PermissionBatchHost<string>
	return {
		universeId = UNIVERSE,
		encode = encode,
		read = function(index, ids)
			local bytes = files[terminalPath(index)]
			if bytes == nil then
				return nil, "chunk unattempted"
			end
			local row = object(json.deserialize(bytes))
			if row == nil or row.status ~= "CHUNK_GRANTED" then
				return nil, "chunk " .. tostring(index) .. " was attempted without a grant; retry refused"
			end
			if not Batch.complete(row.patch, ids) then
				return nil, "chunk " .. tostring(index) .. " does not confirm its assets; retry refused"
			end
			return {
				index = index,
				attempt = 1,
				assetIds = ids,
				status = "GRANTED",
				patch = {
					attempted = true,
					status = 200,
					successAssetIds = ids,
					complete = true,
					diagnostic = "",
					responseBody = "",
				},
				writeAheadPath = Journal.chunk(scope, grantSet, index) .. ".attempt-1.write-ahead.json",
				writeAheadSha256 = "",
			},
				""
		end,
		prepare = function(ids)
			return Grant.prepare(encode, UNIVERSE, ids)
		end,
		check = function()
			return nil
		end,
		paths = function(index)
			local stem = Journal.chunk(scope, grantSet, index) .. ".attempt-1."
			return stem .. "write-ahead.json", stem .. "terminal.json"
		end,
		intent = function(chunk, _, path)
			return create(path, {
				contract = CONTRACT,
				status = "WRITE_AHEAD",
				grantSetSha256 = grantSet,
				grantAssetIds = wanted,
				chunk = chunk,
				patch = { attempted = false },
			})
		end,
		send = function(request)
			return Grant.attempt(fakeCloud, json.deserialize, request)
		end,
		terminal = function(chunk, outcome, path)
			local written, digest = create(path, {
				contract = CONTRACT,
				status = if outcome.status == "GRANTED" then "CHUNK_GRANTED" else "HOLD",
				grantSetSha256 = grantSet,
				grantAssetIds = wanted,
				chunk = chunk,
				patch = outcome.patch,
			})
			if not written then
				return nil, digest
			end
			return path, digest
		end,
	}
end

local outcomes: { Roblox.PermissionChunkOutcome } = {}
local ok, _, reason = Batch.run(chunks, outcomes, host())
assert(ok, reason)
assert(patches == 2 and #outcomes == 2, "each chunk is sent once")
assert(files[terminalPath(1)] ~= nil and files[terminalPath(2)] ~= nil, "each chunk leaves a terminal record")

local listed: { string } = {}
for path in files do
	table.insert(listed, path)
end
table.sort(listed)
local problem = Journal.problem(scope, { scope.root }, { contract = CONTRACT, completed = "COMPLETE", chunkSize = 2 }, {
	list = function()
		return listed
	end,
	read = function(path)
		return files[path]
	end,
	decode = function(bytes)
		return if bytes then object(json.deserialize(bytes)) else nil
	end,
	reconciled = function()
		return false
	end,
	sourceMatches = function()
		return true
	end,
	grantMatches = function()
		return true
	end,
})
assert(problem == nil, problem)

local resumed: { Roblox.PermissionChunkOutcome } = {}
local again = Batch.run(chunks, resumed, host())
assert(again and patches == 2, "a second run reads the retained grants and sends nothing")

print(
	("permission batch example: %d chunks granted once, %d journal files, nothing sent on the second run"):format(
		#chunks,
		#listed
	)
)
