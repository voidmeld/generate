--!strict

local Delivery = require "./delivery"
local Generate = require "../core"
local RecordFiles = require "./record-files"
local Wire = require "./wire"

export type Journal = {
	read: (key: string) -> Delivery.Record?,
	create: (key: string, record: Delivery.Record) -> boolean,
	write: (key: string, record: Delivery.Record) -> (),
	list: () -> { string },
}
export type Host = { root: string, json: Delivery.Json, fs: RecordFiles.FileSystem }
export type State = "approved" | "rejected" | "failed" | "unsent" | "pending" | "unresolved"
export type ReconcileRow = {
	key: string,
	state: State,
	reason: string,
	detail: string?,
	assetId: string?,
	record: Delivery.Record?,
}
export type ReconcileOptions = {
	resolve: ((key: string, record: Delivery.Record) -> Delivery.Reference?)?,
	spacing: number?,
}
export type ReconcileResult = {
	status: "settled" | "hold" | "stop",
	reason: string,
	rows: { ReconcileRow },
	counts: { [string]: number },
}

local CONTRACT = "generate.roblox.delivery-record.v1"
local TEXT_FIELDS: { string } = {
	"source",
	"sha256",
	"assetType",
	"displayName",
	"description",
	"privacy",
	"kind",
	"operation",
	"assetId",
	"version",
	"moderation",
	"reason",
}

local function unwrap(item: unknown): unknown
	return if type(item) == "userdata" then nil else item
end

local function field(value: unknown, name: string): unknown
	return unwrap(Wire.field(value, name))
end

local function encodeKey(key: string): string
	if string.find(key, "^[%w_%-]*$") ~= nil then
		return key
	end
	local encoded = string.gsub(key, "[^%w_%-]", function(character: string): string
		return ("%%%02X"):format(string.byte(character))
	end)
	return encoded
end

local function decodeKey(name: string): string?
	if string.find(name, "%", 1, true) == nil then
		return if name ~= "" and string.find(name, "^[%w_%-]*$") ~= nil then name else nil
	end
	local key = string.gsub(name, "%%(%x%x)", function(digits: string): string
		return string.char(tonumber(digits, 16) or 0)
	end)
	return if key ~= "" and encodeKey(key) == name then key else nil
end

local function textMap(value: unknown): { [string]: string }?
	if type(value) ~= "table" then
		return nil
	end
	local out: { [string]: string } = {}
	for key, item in value do
		if type(key) == "string" then
			if type(item) ~= "string" then
				return nil
			end
			out[key] = item
		end
	end
	return out
end

local function restore(value: unknown): (Delivery.Record?, string)
	local obj = Wire.object(value)
	if obj == nil then
		return nil, "attempt"
	end
	local attempt = unwrap(obj.attempt)
	if type(attempt) ~= "string" or attempt == "" then
		return nil, "attempt"
	end
	local texts: { [string]: string } = {}
	for _, name in TEXT_FIELDS do
		local item = unwrap(obj[name])
		if type(item) == "string" then
			texts[name] = item
		elseif item ~= nil then
			return nil, name
		end
	end
	local startedAt, byteCount, retries = unwrap(obj.startedAt), unwrap(obj.byteCount), unwrap(obj.retries)
	if startedAt ~= nil and type(startedAt) ~= "number" then
		return nil, "startedAt"
	end
	if byteCount ~= nil and type(byteCount) ~= "number" then
		return nil, "byteCount"
	end
	if retries ~= nil and (type(retries) ~= "number" or retries < 1 or retries % 1 ~= 0) then
		return nil, "retries"
	end
	local record: Delivery.Record = {
		attempt = attempt,
		source = texts.source,
		sha256 = texts.sha256,
		assetType = texts.assetType,
		displayName = texts.displayName,
		description = texts.description,
		privacy = texts.privacy,
		kind = texts.kind,
		operation = texts.operation,
		assetId = texts.assetId,
		version = texts.version,
		moderation = texts.moderation,
		reason = texts.reason,
		startedAt = startedAt,
		byteCount = byteCount,
		retries = retries,
	}
	local verdict = unwrap(obj.verdict)
	if verdict == "approved" then
		record.verdict = "approved"
	elseif verdict == "hold" then
		record.verdict = "hold"
	elseif verdict == "stop" then
		record.verdict = "stop"
	elseif verdict ~= nil then
		return nil, "verdict"
	end
	local creator = unwrap(obj.creator)
	if creator ~= nil then
		local kind, id = field(creator, "kind"), field(creator, "id")
		if type(id) ~= "string" or (kind ~= "group" and kind ~= "user") then
			return nil, "creator"
		end
		record.creator = { kind = if kind == "group" then "group" else "user", id = id }
	end
	local review = unwrap(obj.review)
	if review ~= nil then
		local by, decided, shows = field(review, "by"), field(review, "verdict"), field(review, "shows")
		local digest = field(review, "sha256")
		if type(by) ~= "string" or type(decided) ~= "string" or type(shows) ~= "string" then
			return nil, "review"
		end
		if digest ~= nil and type(digest) ~= "string" then
			return nil, "review"
		end
		record.review = { by = by, verdict = decided, shows = shows, sha256 = digest }
	end
	local identity = unwrap(obj.identity)
	if identity ~= nil then
		record.identity = textMap(identity)
		if record.identity == nil then
			return nil, "identity"
		end
	end
	local provenance = unwrap(obj.provenance)
	if provenance ~= nil then
		local link, artifactId = textMap(provenance), field(provenance, "artifactId")
		if link == nil or type(artifactId) ~= "string" then
			return nil, "provenance"
		end
		record.provenance = {
			artifactId = artifactId,
			semanticId = link.semanticId,
			sha256 = link.sha256,
			receiptId = link.receiptId,
			receiptFingerprint = link.receiptFingerprint,
			manifestId = link.manifestId,
			manifestFingerprint = link.manifestFingerprint,
			reviewId = link.reviewId,
			reviewFingerprint = link.reviewFingerprint,
			derivationFingerprint = link.derivationFingerprint,
		}
	end
	local duplicates = unwrap(obj.duplicates)
	if duplicates ~= nil then
		if type(duplicates) ~= "table" then
			return nil, "duplicates"
		end
		local held: { Delivery.Duplicate } = {}
		for _, duplicate in duplicates do
			local operation, assetId = field(duplicate, "operation"), field(duplicate, "assetId")
			local settled = field(duplicate, "settled")
			if
				(operation ~= nil and type(operation) ~= "string")
				or (assetId ~= nil and type(assetId) ~= "string")
				or (operation == nil and assetId == nil)
			then
				return nil, "duplicates"
			end
			table.insert(held, {
				operation = operation,
				assetId = assetId,
				settled = if settled == true then true else nil,
			})
		end
		record.duplicates = held
	end
	local authority = unwrap(obj.authority)
	if authority ~= nil then
		if type(authority) ~= "table" then
			return nil, "authority"
		end
		local evidence: Delivery.Authority = {}
		for key, item in authority do
			if type(key) == "string" then
				evidence[key] = Delivery.plain(item)
			end
		end
		record.authority = evidence
	end
	return record, ""
end

local function files(host: Host): Journal
	local records = RecordFiles.open(host.fs, "delivery store")
	local root, json = host.root, host.json
	if type(root) ~= "string" or root == "" or string.sub(root, -1) == "/" then
		error("Generate delivery store requires a root path without a final slash", 2)
	end
	if type(field(json, "encode")) ~= "function" or type(field(json, "decode")) ~= "function" then
		error("Generate delivery store requires json with encode and decode", 2)
	end

	local function pathOf(key: string, revision: number): string
		local stem = root .. "/" .. encodeKey(key)
		return if revision == 1 then stem .. ".json" else ("%s.%d.json"):format(stem, revision)
	end
	local function parse(path: string, bytes: string, key: string, revision: number): Delivery.Record
		local decoded, value = pcall(json.decode, bytes)
		if not decoded or type(value) ~= "table" then
			error(path .. " is not a delivery record", 0)
		end
		local body: unknown = value
		if revision > 1 or field(value, "contract") ~= nil then
			if field(value, "contract") ~= CONTRACT or field(value, "revision") ~= revision then
				error(path .. " is not a record of this contract and revision", 0)
			end
			if field(value, "key") ~= key then
				error(("%s holds the key %s, not %s"):format(path, tostring(field(value, "key")), key), 0)
			end
			body = field(value, "record")
		end
		local record, wrong = restore(body)
		if record == nil then
			error(("%s has a malformed %s"):format(path, wrong), 0)
		end
		if body ~= value and field(value, "fingerprint") ~= Generate.fingerprint(record) then
			error(path .. " changed after it was written; its record does not match its fingerprint", 0)
		end
		record.revision = revision
		return record
	end
	local parsed: { [string]: { bytes: string, record: Delivery.Record } } = {}
	local function open(key: string, revision: number): Delivery.Record?
		local path = pathOf(key, revision)
		local bytes = records.read(path)
		if bytes == nil then
			return nil
		end
		local held = parsed[path]
		if held == nil or held.bytes ~= bytes then
			held = { bytes = bytes, record = parse(path, bytes, key, revision) }
			parsed[path] = held
		end
		return held.record
	end
	local known: { [string]: number } = {}
	local scanned = false
	local function learn(key: string, revision: number)
		known[key] = math.max(known[key] or 0, revision)
	end
	local function scan(): { [string]: boolean }
		local found: { [string]: boolean } = {}
		for _, path in records.list(root) do
			local name = string.match(string.sub(path, #root + 2), "^(.*)%.json$")
			if name == nil then
				continue
			end
			local stem, digits = string.match(name, "^([^%.]*)%.([1-9]%d*)$")
			local key = decodeKey(stem or name)
			local revision = if digits then tonumber(digits) else 1
			if key == nil or revision == nil or (digits ~= nil and revision < 2) then
				error(path .. " is not a file of this journal; keep other files outside its root", 0)
			end
			found[key] = true
			learn(key, revision)
		end
		scanned = true
		return found
	end
	local function latest(key: string, thorough: boolean): (number, Delivery.Record?)
		local revision = 0
		local record: Delivery.Record? = nil
		local listed = false
		while true do
			local following = open(key, revision + 1)
			if following == nil then
				if not listed and (thorough or revision == 0 or not scanned) then
					listed = true
					scan()
				end
				if (known[key] or 0) <= revision then
					local fresh = if record then restore(record) else nil
					if fresh then
						fresh.revision = revision
					end
					return revision, fresh
				end
				following = open(key, revision + 1)
				if following == nil then
					error(("revision %d of the record %s is missing from %s"):format(revision + 1, key, root), 0)
				end
			end
			revision, record = revision + 1, following
			learn(key, revision)
		end
	end
	local function append(key: string, revision: number, record: Delivery.Record): boolean
		local path = pathOf(key, revision)
		local kept, wrong = restore(record)
		if kept == nil then
			error(("the record of %s has a malformed %s"):format(key, wrong), 0)
		end
		local bytes = json.encode {
			contract = CONTRACT,
			key = key,
			revision = revision,
			fingerprint = Generate.fingerprint(kept),
			record = kept,
		}
		if type(bytes) ~= "string" then
			error("the json encoder returned no text", 0)
		end
		local survived, written = pcall(parse, path, bytes, key, revision)
		if not survived then
			error("the record of " .. key .. " does not survive its own encoding", 0)
		end
		local outcome, reason = records.create(path, bytes)
		if outcome == "failed" then
			error(reason, 0)
		end
		learn(key, revision)
		if outcome ~= "created" then
			return false
		end
		parsed[path] = { bytes = bytes, record = written }
		scan()
		return known[key] == revision
	end

	local function claims(key: string): boolean
		if string.find(key, "_retry_%d+$") == nil then
			return false
		end
		local readable, record = pcall(open, key, 1)
		return readable and record ~= nil and record.attempt == "claim"
	end

	return {
		read = function(key: string): Delivery.Record?
			local _, record = latest(key, false)
			return record
		end,
		create = function(key: string, record: Delivery.Record): boolean
			return latest(key, true) == 0 and append(key, 1, record)
		end,
		write = function(key: string, record: Delivery.Record)
			local target = record.revision
			if target == nil or target < 2 or target % 1 ~= 0 then
				error("a journal write must carry the revision that follows the record it replaces", 0)
			end
			if latest(key, true) ~= target - 1 or not append(key, target, record) then
				error(("another writer changed the record %s before revision %d"):format(key, target), 0)
			end
		end,
		list = function(): { string }
			local keys: { string } = {}
			for key in scan() do
				if not claims(key) then
					table.insert(keys, key)
				end
			end
			table.sort(keys)
			return keys
		end,
	}
end

local function doubled(record: Delivery.Record): boolean
	for _, duplicate in record.duplicates or {} do
		if not duplicate.settled then
			return true
		end
	end
	return false
end

local function proven(config: Delivery.Config, key: string, record: Delivery.Record): boolean
	local creator, assetId = record.creator, record.assetId
	if
		record.verdict ~= "approved"
		or doubled(record)
		or record.moderation ~= "Approved"
		or assetId == nil
		or string.match(assetId, "^[1-9]%d*$") == nil
		or creator == nil
		or creator.kind ~= config.creator.kind
		or creator.id ~= config.creator.id
	then
		return false
	end
	local digest = record.sha256
	if digest == nil then
		return record.kind ~= nil
	end
	return (key == digest or key == digest .. "_" .. tostring(record.assetType))
		and record.version ~= nil
		and record.version ~= ""
end

local function reconcile(config: Delivery.Config, options: ReconcileOptions?): ReconcileResult
	local opts: ReconcileOptions = options or {}
	local result: ReconcileResult = {
		status = "stop",
		reason = "",
		rows = {},
		counts = { approved = 0, rejected = 0, failed = 0, unsent = 0, pending = 0, unresolved = 0 },
	}
	local store = config.store
	local list = if type(store) == "table" then store.list else nil
	if list == nil then
		result.reason = "config.store must have list, which returns every key; Roblox.deliveryStore.files has it"
		return result
	end
	local creator = field(config, "creator")
	local creatorKind, creatorId = field(creator, "kind"), field(creator, "id")
	if
		(creatorKind ~= "group" and creatorKind ~= "user")
		or type(creatorId) ~= "string"
		or string.match(creatorId, "^[1-9]%d*$") == nil
	then
		result.reason = "a group or user creator with a numeric id is required"
		return result
	end
	local listed, keys = pcall(list)
	if not listed or type(keys) ~= "table" then
		result.reason = "the journal could not be listed: " .. tostring(keys)
		return result
	end
	local connected = config.send ~= nil and config.headers ~= nil
	local halted: string? = nil
	local reads = 0

	local function describe(key: string, record: Delivery.Record, outcome: Delivery.Result): ReconcileRow
		local kept = outcome.record or record
		local state: State = "unresolved"
		local reason, detail = outcome.reason, outcome.detail
		if outcome.verdict == "approved" then
			if proven(config, key, kept) then
				state = "approved"
			else
				reason, detail = "unproven", "the record does not hold complete evidence of the approval"
			end
		elseif reason == "rejected" then
			state = "rejected"
		elseif kept.attempt == "refused" or kept.attempt == "failed" then
			state = "failed"
		elseif reason == "unsent" then
			state = "unsent"
		elseif outcome.verdict == "hold" then
			state = "pending"
		end
		return {
			key = key,
			state = state,
			reason = reason,
			detail = detail,
			assetId = kept.assetId,
			record = kept,
		}
	end

	local function settle(key: string, record: Delivery.Record, repeated: boolean): ReconcileRow
		local known: Delivery.Result = { verdict = "hold", reason = "pending", retry = "poll", record = record }
		if proven(config, key, record) then
			known.verdict, known.reason, known.retry = "approved", "approved", "never"
			return describe(key, record, known)
		end
		if record.moderation == "Rejected" and record.verdict == "stop" and not doubled(record) then
			known.verdict, known.reason, known.retry = "stop", "rejected", "never"
			return describe(key, record, known)
		end
		local remote = (record.operation ~= nil or record.assetId ~= nil)
			and record.attempt ~= "failed"
			and record.attempt ~= "refused"
		local function reach(): string?
			if not connected then
				return "the configuration has no transport, so the service was not read"
			end
			if halted ~= nil then
				return "not read, because an earlier read ended as " .. halted
			end
			if reads > 0 and opts.spacing ~= nil and config.wait ~= nil then
				config.wait(opts.spacing)
			end
			reads += 1
			return nil
		end
		local function heed(outcome: Delivery.Result): Delivery.Result
			if
				outcome.reason == "rate_limited"
				or outcome.reason == "remote_unreachable"
				or outcome.reason == "refused"
			then
				halted = outcome.reason
			end
			return outcome
		end
		if remote then
			local unread = reach()
			if unread then
				known.detail = unread
				if doubled(record) then
					known.verdict, known.reason, known.retry = "stop", "duplicate", "never"
					known.detail = "the service holds more than one upload for this record; " .. unread
				end
				return describe(key, record, known)
			end
			return describe(key, record, heed(Delivery.resume(config, key)))
		end
		local outcome = Delivery.resume(config, key)
		local resolve = opts.resolve
		if resolve == nil or (outcome.reason ~= "ambiguous" and outcome.reason ~= "concurrent") then
			return describe(key, record, outcome)
		end
		local called, reference = pcall(resolve, key, record)
		if not called then
			outcome.detail = "resolve failed: " .. tostring(reference)
			return describe(key, record, outcome)
		end
		if reference == nil then
			return describe(key, record, outcome)
		end
		if reference.absent == nil then
			local unread = reach()
			if unread then
				outcome.detail = unread
				return describe(key, record, outcome)
			end
		end
		local attached = heed(Delivery.attach(config, key, reference))
		local newest = attached.record
		if attached.reason == "concurrent" and newest ~= nil and not repeated then
			return settle(key, newest, true)
		end
		return describe(key, record, attached)
	end

	local function unreadable(key: string, detail: string): ReconcileRow
		return { key = key, state = "unresolved", reason = "unreadable", detail = detail }
	end

	local waiting: ReconcileRow? = nil
	local blocked: ReconcileRow? = nil
	for _, key in keys do
		local readable, record = pcall(store.read, key)
		if readable and record ~= nil and record.attempt == "claim" then
			continue
		end
		local row: ReconcileRow = if not readable
			then unreadable(key, tostring(record))
			elseif record == nil then unreadable(key, "the listed record is missing")
			else settle(key, record, false)
		result.counts[row.state] = (result.counts[row.state] or 0) + 1
		if row.state == "unresolved" then
			blocked = blocked or row
		elseif row.state == "pending" then
			waiting = waiting or row
		end
		table.insert(result.rows, row)
	end
	local open = blocked or waiting
	if open == nil then
		result.status = "settled"
		result.reason = "every record has a final outcome or was never sent"
		return result
	end
	result.status = if blocked then "stop" else "hold"
	result.reason = ("%d unresolved and %d pending of %d records; first %s: %s"):format(
		result.counts.unresolved,
		result.counts.pending,
		#result.rows,
		open.key,
		open.reason
	)
	return result
end

return table.freeze {
	CONTRACT = CONTRACT,
	files = files,
	reconcile = reconcile,
}
