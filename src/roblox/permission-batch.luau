--!strict
local Grant = require "./permission-grant"
local Request = require "./permission-request"
local Wire = require "./wire"

export type Chunk = { index: number, count: number, attempt: number, assetIds: { string } }
export type Host<T> = {
	read: (number, { string }) -> (Grant.ChunkOutcome?, string),
	prepare: ({ string }) -> Request.Request,
	universeId: number,
	encode: Wire.Encode,
	check: () -> string?,
	paths: (number) -> (string, string),
	intent: (Chunk, Request.Request, string) -> (boolean, string),
	send: (Request.Request) -> Request.Result,
	terminal: (Chunk, Grant.ChunkOutcome, string, { Grant.ChunkOutcome }?) -> (T?, string),
	progress: ((string) -> ())?,
	attempt: number?,
}

local function complete(value: unknown, ids: { string }): boolean
	local patch = Wire.object(value)
	if patch == nil or type(patch.status) ~= "number" or patch.status < 200 or patch.status >= 300 then return false end
	return patch.attempted == true
		and patch.complete == true
		and patch.diagnostic == ""
		and type(patch.responseBody) == "string"
		and Wire.sameIds(patch.successAssetIds, ids)
end

local function send(prepared: Request.Request, grant: (Request.Request) -> Request.Result, ids: { string }): Grant.Patch
	local ok, result = pcall(grant, prepared)
	local patch: Grant.Patch =
		{ attempted = true, successAssetIds = {}, complete = false, diagnostic = "", responseBody = "" }
	if ok and type(result) == "table" then
		patch.status, patch.successAssetIds = result.status, result.successAssetIds or {}
		patch.diagnostic, patch.responseBody = result.diagnostic or "", result.responseBody or ""
		patch.complete = result.granted == true
		patch.complete = complete(patch, ids)
	else
		patch.diagnostic = "PATCH outcome ambiguous: " .. tostring(result)
	end
	return patch
end

local function run<T>(chunks: { { string } }, outcomes: { Grant.ChunkOutcome }, host: Host<T>): (boolean, T?, string)
	local granted: { [number]: Grant.ChunkOutcome } = {}
	for index, ids in chunks do
		local prior, reason = host.read(index, ids)
		if prior == nil then
			if reason ~= "chunk unattempted" then return false, nil, reason end
		else
			granted[index] = prior
		end
	end
	for index, ids in chunks do
		local prior = granted[index]
		if prior then
			table.insert(outcomes, prior)
			continue
		end
		if host.progress then host.progress(("grant chunk %d/%d assets=%d"):format(index, #chunks, #ids)) end
		local ok, prepared = pcall(host.prepare, ids)
		if
			not ok
			or type(prepared) ~= "table"
			or prepared.endpoint ~= Request.ENDPOINT
			or prepared.method ~= "PATCH"
			or type(prepared.body) ~= "string"
			or prepared.body == ""
			or not Wire.sameIds(prepared.headerNames, { "Accept", "Content-Type", "x-api-key" })
			or not Wire.sameIds(prepared.requestedAssetIds, ids)
			or prepared.body ~= Request.prepare(host.encode, host.universeId, ids).body
		then
			return false, nil, "outbound request preparation refused for chunk " .. tostring(index)
		end
		local refusal = host.check()
		if refusal then return false, nil, refusal end
		local aheadPath, terminalPath = host.paths(index)
		local attempt = host.attempt or 1
		local chunk = { index = index, count = #chunks, assetIds = ids, attempt = attempt }
		local written, digest = host.intent(chunk, prepared, aheadPath)
		if not written then return false, nil, digest end
		local patch = send(prepared, host.send, ids)
		local outcome: Grant.ChunkOutcome = {
			index = index,
			attempt = attempt,
			assetIds = ids,
			status = if patch.complete then "GRANTED" else "FAILED",
			patch = patch,
			writeAheadPath = aheadPath,
			writeAheadSha256 = digest,
		}
		table.insert(outcomes, outcome)
		local successful: { Grant.ChunkOutcome } = {}
		for _, recorded in outcomes do
			if recorded.status == "GRANTED" then table.insert(successful, recorded) end
		end
		local terminal, terminalDigest =
			host.terminal(chunk, outcome, terminalPath, if patch.complete then nil else successful)
		if terminal == nil then
			local lost = "PATCH was attempted; chunk terminal receipt unavailable; retry refused: "
			return false, nil, lost .. terminalDigest
		end
		local retained = table.clone(outcome)
		retained.terminalPath, retained.terminalSha256 = terminalPath, terminalDigest
		outcomes[#outcomes] = retained
		if not patch.complete then
			return false, terminal, "patch incomplete; attempted chunk is terminal; retry refused: " .. tostring(index)
		end
	end
	return true, nil, ""
end

local function plan(ids: { string }, size: number?): ({ { string } }, { string })
	local chunks = Request.chunks(ids, size or Request.MAX_ASSETS_PER_REQUEST)
	local ordered: { string } = {}
	for _, chunk in chunks do
		table.move(chunk, 1, #chunk, #ordered + 1, ordered)
	end
	return chunks, ordered
end

return table.freeze { plan = plan, run = run, complete = complete }
