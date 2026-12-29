--!strict
local Wire = require "./wire"
local Request = require "./permission-request"
local field = Wire.field

export type Scope = { root: string, source: string, closure: string }
export type Host = {
	list: (string) -> { string },
	read: (string) -> string?,
	decode: (string?) -> { read [string]: unknown }?,
	reconciled: (string, string) -> boolean,
	sourceMatches: (unknown) -> boolean,
	grantMatches: ((unknown) -> boolean)?,
}
export type Policy = { contract: string, completed: string, chunkSize: number }
local Journal = {}

function Journal.namespace(scope: Scope): string return scope.root .. "/" .. scope.source end

function Journal.stem(scope: Scope, grantSet: string?): string
	local base = Journal.namespace(scope) .. "." .. scope.closure:sub(1, 16)
	return if grantSet then base .. "." .. grantSet:sub(1, 16) else base
end

function Journal.chunk(scope: Scope, grantSet: string, index: number): string
	return Journal.stem(scope, grantSet) .. (".chunk-%03d"):format(index)
end

function Journal.terminals(scope: Scope, paths: { string }): { string }
	local prefix = Journal.stem(scope) .. "."
	local result = {}
	for _, path in paths do
		if path:sub(1, #prefix) == prefix and path:sub(#prefix + 1):match "^[a-f0-9]+%.terminal%.json$" then
			table.insert(result, path)
		end
	end
	return result
end

function Journal.attempts(stem: string, paths: { string }): ({ string }, { string })
	local ahead, terminals = {}, {}
	local prefix = stem .. ".attempt-"
	for _, path in paths do
		if path:sub(1, #prefix) ~= prefix then continue end
		local suffix = path:sub(#prefix + 1)
		if suffix:match "^%d+%.write%-ahead%.json$" then
			table.insert(ahead, path)
		elseif suffix:match "^%d+%.terminal%.json$" then
			table.insert(terminals, path)
		end
	end
	table.sort(ahead)
	table.sort(terminals)
	return ahead, terminals
end

local malformed = "source commit has malformed mutation state; retry refused"

local function check(scope: Scope, policy: Policy, host: Host, path: string, ahead: boolean): string?
	local bytes = host.read(path)
	local row = host.decode(bytes)
	if not ahead and row and row.status == "HOLD" then
		if host.reconciled(path, bytes or "") then return nil end
		return "chunk was attempted; retry refused: "
			.. tostring(if row.chunk then field(row.chunk, "index") else "unknown")
	end
	if ahead then
		local terminal = path:gsub("write%-ahead%.json$", "terminal.json")
		local outcome = host.read(terminal)
		if outcome == nil then
			if host.reconciled(path, bytes or "") then return nil end
			return "chunk has a write-ahead without a terminal outcome; retry refused: " .. path
		end
		if host.reconciled(terminal, outcome) then return nil end
	end
	if not row or row.contract ~= policy.contract then
		return "source commit has legacy mutation state; retry refused"
	end
	if not host.sourceMatches(row) then
		return "source commit has changed or malformed mutation state; retry refused"
	end
	local full = host.grantMatches
	if full and not full(row) then return "source commit has changed asset permission state; retry refused" end
	local hash = row.grantSetSha256
	if type(hash) ~= "string" or not Wire.hexDigest(hash) or type(row.patch) ~= "table" then return malformed end
	local expected: string
	local chunk = row.chunk
	if not ahead and row.status == policy.completed and chunk == nil then
		expected = Journal.stem(scope, hash) .. ".terminal.json"
	else
		local index, attempt = Wire.positiveInt(field(chunk, "index")), Wire.positiveInt(field(chunk, "attempt"))
		local fits = if ahead
			then row.status == "WRITE_AHEAD"
			else row.status == "CHUNK_GRANTED" or row.status == "HOLD"
		if index == nil or attempt == nil or not fits then return malformed end
		local pendingIds, grantIds = row.pendingAssetIds, row.grantAssetIds
		if pendingIds ~= nil then
			if type(pendingIds) ~= "table" or type(grantIds) ~= "table" then return malformed end
			local granted: { [unknown]: boolean } = {}
			for _, id in grantIds do
				granted[id] = true
			end
			for _, id in pendingIds do
				if not granted[id] then return malformed end
			end
		end
		if full then
			local ids = pendingIds or grantIds
			if type(ids) ~= "table" then return malformed end
			local ok, chunks = pcall(Request.chunks, ids, policy.chunkSize)
			if
				not ok
				or not chunks[index]
				or field(chunk, "count") ~= #chunks
				or not Wire.sameIds(field(chunk, "assetIds"), chunks[index])
			then
				return malformed
			end
		end
		local suffix = if ahead then "write-ahead" else "terminal"
		expected = Journal.chunk(scope, hash, index) .. (".attempt-%d.%s.json"):format(attempt, suffix)
	end
	if expected ~= path or (chunk ~= nil and field(row.patch, "attempted") ~= not ahead) then
		return "source commit has misplaced or malformed mutation state; retry refused"
	end
	return nil
end

function Journal.problem(scope: Scope, roots: { string }, policy: Policy, host: Host): string?
	for _, root in roots do
		local rooted: Scope = { root = root, source = scope.source, closure = scope.closure }
		local prefix = root .. "/" .. scope.source .. "."
		for _, path in host.list(root) do
			if path:sub(1, #prefix) ~= prefix then continue end
			local ahead = path:match "%.write%-ahead%.json$" ~= nil
			if ahead or path:match "%.terminal%.json$" then
				local problem = check(rooted, policy, host, path, ahead)
				if problem then return problem end
			end
		end
	end
	return nil
end

return table.freeze(Journal)
