--!strict

local Closure = require "./asset-closure"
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

export type Resolution = {
	attempt: number,
	index: number,
	path: string,
	sha256: string,
	grantedAssetIds: { string },
}

export type Result = {
	status: Status,
	reason: string,
	contract: string,
	universeId: string,
	assetIds: { string },
	grantSetSha256: string,
	chunks: { Grant.ChunkOutcome },
	reconciled: { Resolution },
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
local MAX_ATTEMPTS = 20

local object = Wire.object
local strings = Wire.strings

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
	if string.match(scope.source, "^[%w_%-]+$") == nil then
		return "the journal source may hold only letters, digits, underscores and hyphens; "
			.. "a dot would let one source read the files of another"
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
		reconciled = {},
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
	local chunked, chunks, ordered = pcall(Batch.plan, assetIds, config.chunkSize)
	if not chunked then
		return refuse((string.gsub(tostring(chunks), "^[^\n]-:%d+: ", "")))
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

	local function whole(value: unknown): number?
		return if type(value) == "number" and value >= 1 and value % 1 == 0 then value else nil
	end

	local function ours(record: { [string]: unknown }): boolean
		return record.contract == contract
			and record.source == scope.source
			and record.closure == scope.closure
			and record.universeId == universe
			and record.grantSetSha256 == digest
			and Wire.sameIds(record.grantAssetIds, ordered)
	end

	type Round = { count: number, pending: { string } }
	type Seen = {
		state: "granted" | "unattempted" | "held" | "invalid",
		reason: string,
		outcome: Grant.ChunkOutcome?,
		path: string?,
		bytes: string?,
	}

	local function inspect(attempt: number, index: number, ids: { string }, round: Round?): Seen
		local function invalid(detail: string): Seen
			return {
				state = "invalid",
				reason = ("the journal of attempt %d chunk %d %s"):format(attempt, index, detail),
			}
		end
		local aheadPath, terminalPath = chunkPaths(attempt, index)
		local terminalRead, terminalBytes = pcall(store.read, terminalPath)
		local aheadRead, aheadBytes = pcall(store.read, aheadPath)
		if not terminalRead or not aheadRead then
			return invalid "could not be read"
		end
		if aheadBytes == nil then
			if terminalBytes ~= nil then
				return invalid "has a terminal record without a write-ahead"
			end
			return { state = "unattempted", reason = UNATTEMPTED }
		end
		local function fits(record: { [string]: unknown }?, status: { string }): boolean
			if record == nil or not ours(record) or table.find(status, tostring(record.status)) == nil then
				return false
			end
			local chunk = record.chunk
			if
				Wire.field(chunk, "attempt") ~= attempt
				or Wire.field(chunk, "index") ~= index
				or not Wire.sameIds(Wire.field(chunk, "assetIds"), ids)
			then
				return false
			end
			if round == nil then
				return true
			end
			if Wire.field(chunk, "count") ~= round.count then
				return false
			end
			if attempt == 1 then
				return record.pendingAssetIds == nil
			end
			return Wire.sameIds(record.pendingAssetIds, round.pending)
		end
		local ahead = decode(aheadBytes)
		if ahead == nil then
			return invalid(
				("has a write-ahead that cannot be read at %s; nothing shows whether it was sent; "):format(aheadPath)
					.. "restore that file or start a new source revision"
			)
		end
		local mismatch = "does not match the assets pending in this call; "
			.. "keep the asset set, chunk size and confirmed answers unchanged"
		if not fits(ahead, { "WRITE_AHEAD" }) then
			return invalid(mismatch)
		end
		if terminalBytes == nil then
			return {
				state = "held",
				reason = ("chunk %d of attempt %d has a write-ahead without a terminal outcome; "):format(
					index,
					attempt
				) .. "retry refused; another flow may still be sending it",
				path = aheadPath,
				bytes = aheadBytes,
			}
		end
		local record = decode(terminalBytes)
		if not fits(record, { "CHUNK_GRANTED", "HOLD" }) or record == nil then
			return invalid(mismatch)
		end
		if record.status == "HOLD" then
			return {
				state = "held",
				reason = ("chunk %d of attempt %d was attempted without a confirmed grant; retry refused"):format(
					index,
					attempt
				),
				path = terminalPath,
				bytes = terminalBytes,
			}
		end
		local patch = object(record.patch)
		local status = if patch then patch.status else nil
		if patch == nil or type(status) ~= "number" or not Batch.complete(patch, ids) then
			return invalid "records a grant that does not confirm its assets"
		end
		local aheadDigest = record.writeAheadSha256
		return {
			state = "granted",
			reason = "",
			outcome = {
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
				terminalPath = terminalPath,
				terminalSha256 = sha256(terminalBytes),
			},
		}
	end

	local function recognize(finished: string): Result
		result.chunks, result.reconciled = {}, {}
		local terminal = decode(finished)
		local receipts = if terminal then terminal.chunks else nil
		local resolved = if terminal then terminal.reconciled else nil
		if
			terminal == nil
			or not ours(terminal)
			or terminal.status ~= COMPLETED
			or terminal.chunk ~= nil
			or type(receipts) ~= "table"
			or type(resolved) ~= "table"
		then
			return refuse "the batch terminal exists but is not a completed record of this contract, source, universe and asset set"
		end
		local covered: { [string]: boolean } = {}
		local count = 0
		local function cover(ids: { string }): boolean
			for _, assetId in ids do
				if covered[assetId] then
					return false
				end
				covered[assetId] = true
				count += 1
			end
			return true
		end
		for _, receipt in receipts do
			local attempt, index = whole(Wire.field(receipt, "attempt")), whole(Wire.field(receipt, "index"))
			local ids = strings(Wire.field(receipt, "assetIds"))
			if attempt == nil or index == nil or ids == nil or #ids == 0 then
				return refuse "the batch terminal exists but names a malformed chunk receipt"
			end
			local seen = inspect(attempt, index, ids, nil)
			local outcome = seen.outcome
			if seen.state ~= "granted" or outcome == nil then
				return refuse(
					("the batch terminal exists but attempt %d chunk %d is not a recorded grant"):format(attempt, index)
				)
			end
			if outcome.terminalSha256 ~= Wire.field(receipt, "terminalSha256") or not cover(ids) then
				return refuse "the batch terminal exists but a chunk receipt does not match its file"
			end
			result.attempt = math.max(result.attempt, attempt)
			table.insert(result.chunks, outcome)
		end
		for _, entry in resolved do
			local attempt, index = whole(Wire.field(entry, "attempt")), whole(Wire.field(entry, "index"))
			local path, recorded = Wire.field(entry, "path"), Wire.field(entry, "sha256")
			local granted = strings(Wire.field(entry, "grantedAssetIds"))
			if attempt == nil or index == nil or type(path) ~= "string" or granted == nil then
				return refuse "the batch terminal exists but names a malformed reconciled entry"
			end
			local aheadPath, chunkTerminal = chunkPaths(attempt, index)
			local readable, bytes = pcall(store.read, path)
			local record = if readable and type(bytes) == "string" then decode(bytes) else nil
			local wanted = if path == chunkTerminal then "HOLD" elseif path == aheadPath then "WRITE_AHEAD" else ""
			if
				not readable
				or type(bytes) ~= "string"
				or sha256(bytes) ~= recorded
				or record == nil
				or not ours(record)
				or record.status ~= wanted
			then
				return refuse(("the batch terminal exists but its reconciled file %s does not match"):format(path))
			end
			local chunkIds = strings(Wire.field(record.chunk, "assetIds")) or {}
			for _, assetId in granted do
				if table.find(chunkIds, assetId) == nil then
					return refuse "the batch terminal exists but a reconciled entry names an asset outside its chunk"
				end
			end
			if not cover(granted) then
				return refuse "the batch terminal exists but counts an asset twice"
			end
			result.attempt = math.max(result.attempt, attempt + 1)
			table.insert(
				result.reconciled,
				{ attempt = attempt, index = index, path = path, sha256 = sha256(bytes), grantedAssetIds = granted }
			)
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

	local finishedReadable, finished = pcall(store.read, terminalPath)
	if not finishedReadable then
		return refuse("the journal could not be read: " .. tostring(finished))
	end
	if finished ~= nil then
		return recognize(finished)
	end

	local reconcile = config.reconciled
	local attempt = 1
	local pending = ordered
	local round: { { string } } = chunks
	local settled: { Grant.ChunkOutcome } = {}
	local current: { Grant.ChunkOutcome } = {}
	local unsent = false
	while true do
		local shape: Round = { count = #round, pending = pending }
		local beyond = inspect(attempt, #round + 1, {}, nil)
		if beyond.state ~= "unattempted" then
			return refuse(
				("the journal of attempt %d holds more chunks than the assets pending in this call; "):format(attempt)
					.. "keep the asset set, chunk size and confirmed answers unchanged"
			)
		end
		local granted: { Grant.ChunkOutcome } = {}
		local unsettled: { string } = {}
		local held = false
		for index = 1, #round do
			local ids = round[index]
			local seen = inspect(attempt, index, ids, shape)
			local outcome, heldPath, heldBytes = seen.outcome, seen.path, seen.bytes
			if seen.state == "granted" and outcome ~= nil then
				table.insert(granted, outcome)
			elseif seen.state == "unattempted" then
				for _, assetId in ids do
					table.insert(unsettled, assetId)
				end
			elseif seen.state ~= "held" or heldPath == nil or heldBytes == nil then
				return refuse(seen.reason)
			else
				held = true
				local accepted = false
				if reconcile ~= nil then
					local called, first = pcall(reconcile, heldPath, heldBytes)
					accepted = called and first == true
				end
				if not accepted then
					result.status = "hold"
					result.reason = seen.reason
					result.attempt = attempt
					return result
				end
				local alreadyGranted: { string } = {}
				if config.confirmed ~= nil then
					local called, answer = pcall(config.confirmed, heldPath, heldBytes)
					local named = if called then strings(answer) else nil
					if named == nil then
						return refuse(("confirmed must return a list of asset ids for %s"):format(heldPath))
					end
					for _, assetId in named do
						if table.find(ids, assetId) == nil then
							return refuse(
								("confirmed named asset %s outside chunk %s"):format(assetId, tostring(index))
							)
						end
						if table.find(alreadyGranted, assetId) ~= nil then
							return refuse(("confirmed named asset %s twice"):format(assetId))
						end
						table.insert(alreadyGranted, assetId)
					end
				end
				table.sort(alreadyGranted)
				for _, assetId in ids do
					if table.find(alreadyGranted, assetId) == nil then
						table.insert(unsettled, assetId)
					end
				end
				table.insert(result.reconciled, {
					attempt = attempt,
					index = index,
					path = heldPath,
					sha256 = sha256(heldBytes),
					grantedAssetIds = alreadyGranted,
				})
			end
		end
		if not held then
			current = granted
			unsent = #unsettled > 0
			break
		end
		for _, outcome in granted do
			table.insert(settled, outcome)
		end
		table.sort(unsettled)
		pending = unsettled
		if #pending > 0 and attempt >= MAX_ATTEMPTS then
			result.attempt = attempt
			return refuse(("the grant set reached %d attempts; start a new source revision"):format(MAX_ATTEMPTS))
		end
		attempt += 1
		round = if #pending == 0 then {} else Request.chunks(pending, chunkSize)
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
			local record = decode(bytes)
			local status = if record then record.status else nil
			if reconcile == nil or (status ~= "HOLD" and status ~= "WRITE_AHEAD") then
				return false
			end
			return reconcile(path, bytes) == true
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
	if not unsent then
		for _, outcome in current do
			table.insert(result.chunks, outcome)
		end
	else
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
				local seen = inspect(attempt, index, ids, { count = #round, pending = pending })
				return seen.outcome, seen.reason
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
				local written, detail = create(path, record)
				if written then
					return true, detail
				end
				local readable, held = pcall(store.read, path)
				if readable and held ~= nil then
					return false,
						("chunk %d of attempt %d was not sent, because its write-ahead already exists: %s; "):format(
							chunk.index,
							attempt,
							detail
						) .. "another flow started it first; run again after that flow ends"
				end
				return false, detail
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
	terminal.reconciled = result.reconciled
	terminal.authority = authority
	local written, recorded = create(terminalPath, terminal)
	if not written then
		local readable, other = pcall(store.read, terminalPath)
		if readable and other ~= nil then
			return recognize(other)
		end
		result.status = "hold"
		result.reason = "every chunk is granted but the batch terminal is unavailable: " .. recorded
		return result
	end
	result.terminalSha256 = recorded
	return prove()
end

export type Channel = { config: Config, places: { Closure.Selection } }
export type ChannelPlan = {
	name: string,
	universeId: string,
	assetIds: { string },
	chunks: { { string } },
	grantSetSha256: string,
	journal: string,
}

local function plan(channels: { [string]: Channel }): { ChannelPlan }
	local plans: { ChannelPlan } = {}
	local journals: { [string]: boolean } = {}
	local universes: { [string]: boolean } = {}
	for name, channel in channels do
		local config = channel.config
		local problem = invalid(config)
		if problem then
			error(name .. ": " .. problem, 2)
		end
		local universe = assert(Holds.universe(config.universeId))
		local journal = Journal.namespace(config.scope)
		assert(
			Wire.text(name) and not journals[journal] and not universes[universe],
			"channels require distinct names, universes and journal namespaces"
		)
		journals[journal], universes[universe] = true, true
		local seen: { [string]: boolean } = {}
		local ids: { string } = {}
		for _, place in channel.places do
			assert(#place.open == 0, name .. ": " .. table.concat(place.open, ", "))
			for _, id in place.assetIds do
				if not seen[id] then
					seen[id] = true
					table.insert(ids, id)
				end
			end
		end
		local chunks, ordered = Batch.plan(ids, config.chunkSize)
		local digest = grantSet(config.sha256, ordered)
		assert(#digest == 64 and digest:match "^[a-f0-9]+$", "invalid grant digest")
		table.insert(plans, {
			name = name,
			universeId = universe,
			assetIds = ordered,
			chunks = chunks,
			grantSetSha256 = digest,
			journal = journal,
		})
	end
	assert(#plans > 0, "expected at least one channel")
	table.sort(plans, function(a: ChannelPlan, b: ChannelPlan)
		return a.name < b.name
	end)
	return plans
end

local function runChannels(channels: { [string]: Channel }): { [string]: Result }
	local results: { [string]: Result } = {}
	for _, item in plan(channels) do
		local result = run(channels[item.name].config, item.assetIds)
		results[item.name] = result
		if result.status ~= "complete" then
			break
		end
	end
	return results
end

return table.freeze {
	plan = plan,
	runChannels = runChannels,
	CONTRACT = CONTRACT,
	COMPLETED = COMPLETED,
	grantSet = grantSet,
	run = run,
}
