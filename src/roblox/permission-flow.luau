--!strict

local Batch = require "./permission-batch"
local Grant = require "./permission-grant"
local Holds = require "./permission-holds"
local Journal = require "./permission-journal"
local Request = require "./permission-request"
local Store = require "./permission-store"
local Wire = require "./wire"

export type Status = "complete" | "unproven" | "hold" | "refused"

export type Config = {
	universeId: Holds.Universe,
	groupId: string,
	credential: Grant.Credential,
	send: Wire.SendAuthorized,
	decode: Wire.Decode,
	encode: Wire.Encode,
	sha256: (bytes: string) -> string,
	store: Store.Store,
	scope: Journal.Scope,
	retained: { string }?,
	contract: string?,
	chunkSize: number?,
	holds: Holds.Options?,
	check: (() -> string?)?,
	reconciled: ((path: string, bytes: string) -> boolean)?,
	progress: ((text: string) -> ())?,
	baseUrl: string?,
	allowedVisibilities: { string }?,
}

export type Result = {
	status: Status,
	reason: string,
	contract: string,
	universeId: string,
	assetIds: { string },
	grantSetSha256: string,
	chunks: { Grant.ChunkOutcome },
	sent: number,
	authority: Grant.AuthorityReceipt?,
	terminalPath: string?,
	terminalSha256: string?,
	proof: Holds.Report?,
}

local CONTRACT = "generate.roblox.permission-flow.v1"
local COMPLETED = "COMPLETE"
local UNATTEMPTED = "chunk unattempted"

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

local function strings(value: unknown): { string }?
	if type(value) ~= "table" then
		return nil
	end
	local out: { string } = {}
	for index, item in value do
		if type(index) ~= "number" or type(item) ~= "string" then
			return nil
		end
		out[index] = item
	end
	return out
end

local function grantSet(sha256: (bytes: string) -> string, assetIds: { string }): string
	return sha256(table.concat(assetIds, "\n"))
end

local function invalid(config: Config): string?
	if type(config) ~= "table" then
		return "the configuration must be a table"
	end
	if Holds.universe(config.universeId) == nil then
		return "the universe id must be a positive whole number"
	end
	if config.holds ~= nil then
		local unreadable = Holds.problem(config.holds)
		if unreadable then
			return unreadable
		end
	end
	if Wire.numericId(config.groupId) ~= config.groupId then
		return "the group id must be a positive numeric string"
	end
	for _, name in { "send", "decode", "encode", "sha256" } do
		if type(Wire.field(config, name)) ~= "function" then
			return name .. " is required"
		end
	end
	local store, scope = config.store, config.scope
	if
		type(store) ~= "table"
		or type(store.list) ~= "function"
		or type(store.read) ~= "function"
		or type(store.create) ~= "function"
	then
		return "a journal store with list, read and create is required"
	end
	if
		type(scope) ~= "table"
		or Wire.text(scope.root) == nil
		or Wire.text(scope.source) == nil
		or type(scope.closure) ~= "string"
		or #scope.closure < 16
		or string.match(scope.closure, "^[a-f0-9]+$") == nil
	then
		return "the journal scope needs a root, a source and a lowercase hex closure digest"
	end
	if string.match(scope.source, "^[%w%._%-]+$") == nil or string.find(scope.source, "..", 1, true) ~= nil then
		return "the journal source may hold only letters, digits, dots, underscores and hyphens, and no double dot"
	end
	return nil
end

local function run(config: Config, assetIds: { string }): Result
	local contract = if type(config) == "table" and config.contract then config.contract else CONTRACT
	local result: Result = {
		status = "refused",
		reason = "",
		contract = contract,
		universeId = "",
		assetIds = {},
		grantSetSha256 = "",
		chunks = {},
		sent = 0,
	}
	local function refuse(reason: string): Result
		result.reason = reason
		return result
	end

	local malformed = invalid(config)
	if malformed then
		return refuse(malformed)
	end
	local universe = assert(Holds.universe(config.universeId))
	local universeNumber = assert(tonumber(universe))
	result.universeId = universe
	local chunked, chunks = pcall(Request.chunks, assetIds, config.chunkSize or Request.MAX_ASSETS_PER_REQUEST)
	if not chunked then
		return refuse((string.gsub(tostring(chunks), "^[^\n]-:%d+: ", "")))
	end
	local ordered: { string } = {}
	for _, chunk in chunks do
		for _, assetId in chunk do
			table.insert(ordered, assetId)
		end
	end
	local scope, store, sha256 = config.scope, config.store, config.sha256
	local hashed, digest = pcall(grantSet, sha256, ordered)
	if not hashed or type(digest) ~= "string" or #digest ~= 64 or string.match(digest, "^[a-f0-9]+$") == nil then
		return refuse "sha256 must return 64 lowercase hex digits"
	end
	result.assetIds = ordered
	result.grantSetSha256 = digest

	local function decode(bytes: string?): { [string]: unknown }?
		if bytes == nil then
			return nil
		end
		local ok, value = pcall(config.decode, bytes)
		return if ok then object(value) else nil
	end

	local function chunkPaths(index: number): (string, string)
		local stem = Journal.chunk(scope, digest, index) .. ".attempt-1."
		return stem .. "write-ahead.json", stem .. "terminal.json"
	end

	local function row(status: string, patch: unknown): { [string]: unknown }
		return {
			contract = contract,
			status = status,
			source = scope.source,
			closure = scope.closure,
			universeId = universe,
			grantSetSha256 = digest,
			grantAssetIds = ordered,
			patch = patch,
		}
	end

	local function create(path: string, record: { [string]: unknown }): (boolean, string)
		local encoded, bytes = pcall(config.encode, record)
		if not encoded or type(bytes) ~= "string" or bytes == "" then
			return false, "the journal record could not be encoded for " .. path
		end
		local created, written, reason = pcall(store.create, path, bytes)
		if not created then
			return false, "the journal record could not be written: " .. tostring(written)
		end
		if written ~= true then
			return false, if type(reason) == "string" and reason ~= "" then reason else "the journal refused " .. path
		end
		return true, sha256(bytes)
	end

	local terminalPath = Journal.stem(scope, digest) .. ".terminal.json"
	local function prove(): Result
		result.terminalPath = terminalPath
		local holds = config.holds
		if holds == nil then
			result.status = "complete"
			return result
		end
		local observed, proof = pcall(Holds.verify, holds, universe, ordered)
		if not observed then
			result.status = "unproven"
			result.reason = "the grant is recorded but the permission check failed: " .. tostring(proof)
			return result
		end
		result.proof = proof
		if proof.closed then
			result.status = "complete"
			return result
		end
		result.status = "unproven"
		result.reason = ("the grant is recorded but the universe was not observed to hold %d of %d assets"):format(
			#ordered - #proof.held,
			#ordered
		)
		return result
	end

	local function retained(index: number, ids: { string }): (Grant.ChunkOutcome?, string)
		local aheadPath, chunkTerminal = chunkPaths(index)
		local readable, bytes = pcall(store.read, chunkTerminal)
		local aheadReadable, ahead = pcall(store.read, aheadPath)
		if not readable or not aheadReadable then
			return nil, ("the journal of chunk %d could not be read"):format(index)
		end
		if bytes == nil then
			if ahead ~= nil then
				return nil, ("chunk %d has a write-ahead without a terminal outcome; retry refused"):format(index)
			end
			return nil, UNATTEMPTED
		end
		local record = decode(bytes)
		local patch = if record then object(record.patch) else nil
		local chunk = if record then record.chunk else nil
		local status = if patch then patch.status else nil
		if
			record == nil
			or patch == nil
			or record.status ~= "CHUNK_GRANTED"
			or type(status) ~= "number"
			or not Wire.sameIds(Wire.field(chunk, "assetIds"), ids)
			or not Batch.complete(patch, ids)
		then
			return nil, ("chunk %d was attempted without a confirmed grant; retry refused"):format(index)
		end
		local aheadDigest = record.writeAheadSha256
		return {
			index = index,
			attempt = 1,
			assetIds = ids,
			status = "GRANTED",
			patch = {
				attempted = true,
				status = status,
				successAssetIds = ids,
				complete = true,
				diagnostic = "",
				responseBody = if type(patch.responseBody) == "string" then patch.responseBody else "",
			},
			writeAheadPath = aheadPath,
			writeAheadSha256 = if type(aheadDigest) == "string" then aheadDigest else "",
			terminalPath = chunkTerminal,
			terminalSha256 = sha256(bytes),
		},
			""
	end

	local finishedReadable, finished = pcall(store.read, terminalPath)
	if not finishedReadable then
		return refuse("the journal could not be read: " .. tostring(finished))
	end
	if finished == nil then
		for index, ids in chunks do
			local outcome, reason = retained(index, ids)
			if outcome == nil and string.find(reason, "could not be read", 1, true) ~= nil then
				return refuse(reason)
			end
			if outcome == nil and reason ~= UNATTEMPTED then
				result.status = "hold"
				result.reason = reason
				return result
			end
		end
	end

	local roots: { string } = { scope.root }
	for _, root in config.retained or {} do
		if root ~= scope.root then
			table.insert(roots, root)
		end
	end
	local reconciled = config.reconciled
	local function readDecoded(bytes: string?): { read [string]: unknown }?
		return decode(bytes)
	end
	local journal: Journal.Host = {
		list = store.list,
		read = store.read,
		decode = readDecoded,
		reconciled = function(path: string, bytes: string): boolean
			return reconciled ~= nil and reconciled(path, bytes)
		end,
		sourceMatches = function(row: unknown): boolean
			return Wire.field(row, "source") == scope.source
				and Wire.field(row, "closure") == scope.closure
				and Wire.field(row, "universeId") == universe
		end,
		grantMatches = function(row: unknown): boolean
			local ids = strings(Wire.field(row, "grantAssetIds"))
			return ids ~= nil and #ids > 0 and Wire.field(row, "grantSetSha256") == grantSet(sha256, ids)
		end,
	}
	local policy: Journal.Policy = {
		contract = contract,
		completed = COMPLETED,
		chunkSize = config.chunkSize or Request.MAX_ASSETS_PER_REQUEST,
	}
	local listed, problem = pcall(Journal.problem, scope, roots, policy, journal)
	if not listed then
		return refuse("the journal could not be read: " .. tostring(problem))
	end
	if problem ~= nil then
		return refuse(problem)
	end

	if finished ~= nil then
		for index, ids in chunks do
			local outcome, reason = retained(index, ids)
			if outcome == nil then
				return refuse("the batch terminal exists but " .. reason)
			end
			table.insert(result.chunks, outcome)
		end
		result.terminalSha256 = sha256(finished)
		return prove()
	end

	local authority, authorityReason = Grant.subjectAuthority({
		send = config.send,
		decode = config.decode,
		baseUrl = config.baseUrl,
		allowedVisibilities = config.allowedVisibilities,
	}, config.credential, universe, config.groupId)
	result.authority = authority
	if authority == nil or authority.decision ~= Grant.DECISIONS.bound then
		return refuse("subject authority is not bound: " .. authorityReason)
	end

	local check = config.check
	local host: Batch.Host<string> = {
		universeId = universeNumber,
		encode = config.encode,
		progress = config.progress,
		read = retained,
		prepare = function(ids: { string }): Request.Request
			return Request.prepare(config.encode, universeNumber, ids)
		end,
		check = function(): string?
			return if check then check() else nil
		end,
		paths = chunkPaths,
		intent = function(chunk: Batch.Chunk, prepared: Request.Request, path: string): (boolean, string)
			local record = row("WRITE_AHEAD", { attempted = false })
			record.chunk = chunk
			record.request = {
				endpoint = prepared.endpoint,
				method = prepared.method,
				headerNames = prepared.headerNames,
				bodySha256 = sha256(prepared.body),
			}
			return create(path, record)
		end,
		send = function(prepared: Request.Request): Request.Result
			result.sent += 1
			return Request.attempt(config.send, config.decode, prepared)
		end,
		terminal = function(chunk: Batch.Chunk, outcome: Grant.ChunkOutcome, path: string): (string?, string)
			local record = row(if outcome.status == "GRANTED" then "CHUNK_GRANTED" else "HOLD", outcome.patch)
			record.chunk = chunk
			record.writeAheadPath = outcome.writeAheadPath
			record.writeAheadSha256 = outcome.writeAheadSha256
			local written, recorded = create(path, record)
			if not written then
				return nil, recorded
			end
			return path, recorded
		end,
	}

	local ok, _, reason = Batch.run(chunks, result.chunks, host)
	if not ok then
		local last = result.chunks[#result.chunks]
		local unconfirmed = last ~= nil and (last.status ~= "GRANTED" or last.terminalPath == nil)
		if not unconfirmed then
			return refuse(reason)
		end
		result.status = "hold"
		result.reason = reason
		return result
	end

	local receipts: { { [string]: unknown } } = {}
	for _, outcome in result.chunks do
		local receipt: { [string]: unknown } =
			{ index = outcome.index, terminalPath = outcome.terminalPath, terminalSha256 = outcome.terminalSha256 }
		table.insert(receipts, receipt)
	end
	local terminal = row(COMPLETED, { attempted = true, complete = true })
	terminal.chunks = receipts
	terminal.authority = authority
	local written, recorded = create(terminalPath, terminal)
	if not written then
		result.status = "hold"
		result.reason = "every chunk is granted but the batch terminal is unavailable: " .. recorded
		return result
	end
	result.terminalSha256 = recorded
	return prove()
end

return table.freeze {
	CONTRACT = CONTRACT,
	COMPLETED = COMPLETED,
	grantSet = grantSet,
	run = run,
}
