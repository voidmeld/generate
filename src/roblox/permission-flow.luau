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
	confirmed: ((path: string, bytes: string) -> { string })?,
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
	attempt: number,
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
		attempt = 1,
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

	local chunkSize = config.chunkSize or Request.MAX_ASSETS_PER_REQUEST
	local function chunkPaths(attempt: number, index: number): (string, string)
		local stem = Journal.chunk(scope, digest, index) .. (".attempt-%d."):format(attempt)
		return stem .. "write-ahead.json", stem .. "terminal.json"
	end

	local function row(status: string, patch: unknown, pending: { string }?): { [string]: unknown }
		return {
			contract = contract,
			status = status,
			source = scope.source,
			closure = scope.closure,
			universeId = universe,
			grantSetSha256 = digest,
			grantAssetIds = ordered,
			pendingAssetIds = pending,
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

	local function retained(
		attempt: number,
		index: number,
		ids: { string }
	): (Grant.ChunkOutcome?, string, string?, string?)
		local aheadPath, chunkTerminal = chunkPaths(attempt, index)
		local readable, bytes = pcall(store.read, chunkTerminal)
		local aheadReadable, ahead = pcall(store.read, aheadPath)
		if not readable or not aheadReadable then
			return nil, ("the journal of chunk %d could not be read"):format(index), nil, nil
		end
		if bytes == nil then
			if ahead ~= nil then
				local reason = "chunk %d has a write-ahead without a terminal outcome; retry refused"
				return nil, reason:format(index), aheadPath, ahead
			end
			return nil, UNATTEMPTED, nil, nil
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
			local reason = "chunk %d was attempted without a confirmed grant; retry refused"
			return nil, reason:format(index), chunkTerminal, bytes
		end
		local aheadDigest = record.writeAheadSha256
		return {
			index = index,
			attempt = attempt,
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
			"",
			nil,
			nil
	end

	local finishedReadable, finished = pcall(store.read, terminalPath)
	if not finishedReadable then
		return refuse("the journal could not be read: " .. tostring(finished))
	end
	if finished ~= nil then
		local terminal = decode(finished)
		local receipts = if terminal then terminal.chunks else nil
		local resolved = if terminal then terminal.reconciled else nil
		if terminal == nil or terminal.status ~= COMPLETED or type(receipts) ~= "table" then
			return refuse "the batch terminal exists but is not a completed record of this flow"
		end
		local covered: { [string]: boolean } = {}
		local count = 0
		local function cover(ids: { string })
			for _, assetId in ids do
				if not covered[assetId] then
					covered[assetId] = true
					count += 1
				end
			end
		end
		for _, receipt in receipts do
			local attempt, index = Wire.field(receipt, "attempt"), Wire.field(receipt, "index")
			local ids = strings(Wire.field(receipt, "assetIds"))
			if type(attempt) ~= "number" or type(index) ~= "number" or ids == nil then
				return refuse "the batch terminal exists but names a malformed chunk receipt"
			end
			local outcome, reason = retained(attempt, index, ids)
			if outcome == nil then
				return refuse("the batch terminal exists but " .. reason)
			end
			result.attempt = math.max(result.attempt, attempt)
			table.insert(result.chunks, outcome)
			cover(ids)
		end
		if type(resolved) == "table" then
			for _, entry in resolved do
				cover(strings(Wire.field(entry, "grantedAssetIds")) or {})
			end
		end
		for _, assetId in ordered do
			if not covered[assetId] then
				return refuse("the batch terminal exists but does not cover asset " .. assetId)
			end
		end
		if count ~= #ordered then
			return refuse "the batch terminal exists but covers assets outside the grant set"
		end
		result.terminalSha256 = sha256(finished)
		return prove()
	end

	local reconcile = config.reconciled
	local attempt = 1
	local pending = ordered
	local round = chunks
	local settled: { Grant.ChunkOutcome } = {}
	local resolutions: { { [string]: unknown } } = {}
	while true do
		local granted: { Grant.ChunkOutcome } = {}
		local unsettled: { string } = {}
		local held = false
		for index, ids in round do
			local outcome, reason, heldPath, heldBytes = retained(attempt, index, ids)
			if outcome ~= nil then
				table.insert(granted, outcome)
			elseif reason == UNATTEMPTED then
				for _, assetId in ids do
					table.insert(unsettled, assetId)
				end
			elseif heldPath == nil or heldBytes == nil then
				return refuse(reason)
			else
				held = true
				local accepted = false
				local confirmed: unknown = nil
				if reconcile ~= nil then
					local called, first = pcall(reconcile, heldPath, heldBytes)
					accepted = called and first == true
				end
				if accepted and config.confirmed ~= nil then
					local called, named = pcall(config.confirmed, heldPath, heldBytes)
					if not called then
						return refuse("confirmed failed for " .. heldPath .. ": " .. tostring(named))
					end
					confirmed = named
				end
				if not accepted then
					result.status = "hold"
					result.reason = reason
					result.attempt = attempt
					return result
				end
				local alreadyGranted: { string } = {}
				local inChunk: { [string]: boolean } = {}
				for _, assetId in ids do
					inChunk[assetId] = true
				end
				if confirmed ~= nil then
					local named = strings(confirmed)
					if named == nil then
						return refuse "confirmed must return a list of asset ids"
					end
					for _, assetId in named do
						if not inChunk[assetId] then
							return refuse(("confirmed named asset %s outside chunk %d"):format(assetId, index))
						end
						if table.find(alreadyGranted, assetId) == nil then
							table.insert(alreadyGranted, assetId)
						end
					end
				end
				table.sort(alreadyGranted)
				for _, assetId in ids do
					if table.find(alreadyGranted, assetId) == nil then
						table.insert(unsettled, assetId)
					end
				end
				local resolution: { [string]: unknown } = {
					attempt = attempt,
					index = index,
					path = heldPath,
					sha256 = sha256(heldBytes),
					grantedAssetIds = alreadyGranted,
				}
				table.insert(resolutions, resolution)
			end
		end
		if not held then
			break
		end
		for _, outcome in granted do
			table.insert(settled, outcome)
		end
		attempt += 1
		table.sort(unsettled)
		pending = unsettled
		if #pending == 0 then
			round = {}
			break
		end
		round = Request.chunks(pending, chunkSize)
	end
	result.attempt = attempt

	local roots: { string } = { scope.root }
	for _, root in config.retained or {} do
		if root ~= scope.root then
			table.insert(roots, root)
		end
	end
	local function readDecoded(bytes: string?): { read [string]: unknown }?
		return decode(bytes)
	end
	local journal: Journal.Host = {
		list = store.list,
		read = store.read,
		decode = readDecoded,
		reconciled = function(path: string, bytes: string): boolean
			return reconcile ~= nil and reconcile(path, bytes) == true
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
	local policy: Journal.Policy = { contract = contract, completed = COMPLETED, chunkSize = chunkSize }
	local listed, problem = pcall(Journal.problem, scope, roots, policy, journal)
	if not listed then
		return refuse("the journal could not be read: " .. tostring(problem))
	end
	if problem ~= nil then
		return refuse(problem)
	end

	for _, outcome in settled do
		table.insert(result.chunks, outcome)
	end
	local authority: Grant.AuthorityReceipt? = nil
	if #round > 0 then
		local receipt, authorityReason = Grant.subjectAuthority({
			send = config.send,
			decode = config.decode,
			baseUrl = config.baseUrl,
			allowedVisibilities = config.allowedVisibilities,
		}, config.credential, universe, config.groupId)
		authority = receipt
		result.authority = receipt
		if receipt == nil or receipt.decision ~= Grant.DECISIONS.bound then
			return refuse("subject authority is not bound: " .. authorityReason)
		end

		local check = config.check
		local retried = if attempt > 1 then pending else nil
		local host: Batch.Host<string> = {
			universeId = universeNumber,
			encode = config.encode,
			progress = config.progress,
			attempt = attempt,
			read = function(index: number, ids: { string }): (Grant.ChunkOutcome?, string)
				local outcome, reason = retained(attempt, index, ids)
				return outcome, reason
			end,
			prepare = function(ids: { string }): Request.Request
				return Request.prepare(config.encode, universeNumber, ids)
			end,
			check = function(): string?
				return if check then check() else nil
			end,
			paths = function(index: number): (string, string)
				return chunkPaths(attempt, index)
			end,
			intent = function(chunk: Batch.Chunk, prepared: Request.Request, path: string): (boolean, string)
				local record = row("WRITE_AHEAD", { attempted = false }, retried)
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
				local status = if outcome.status == "GRANTED" then "CHUNK_GRANTED" else "HOLD"
				local record = row(status, outcome.patch, retried)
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

		local before = #result.chunks
		local ok, _, reason = Batch.run(round, result.chunks, host)
		if not ok then
			local last = if #result.chunks > before then result.chunks[#result.chunks] else nil
			local unconfirmed = last ~= nil and (last.status ~= "GRANTED" or last.terminalPath == nil)
			if not unconfirmed then
				return refuse(reason)
			end
			result.status = "hold"
			result.reason = reason
			return result
		end
	end

	local receipts: { { [string]: unknown } } = {}
	for _, outcome in result.chunks do
		local receipt: { [string]: unknown } = {
			attempt = outcome.attempt,
			index = outcome.index,
			assetIds = outcome.assetIds,
			terminalPath = outcome.terminalPath,
			terminalSha256 = outcome.terminalSha256,
		}
		table.insert(receipts, receipt)
	end
	local terminal = row(COMPLETED, { attempted = true, complete = true })
	terminal.chunks = receipts
	terminal.reconciled = resolutions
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
