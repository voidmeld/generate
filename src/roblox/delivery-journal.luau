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
local TEXT_KEYS =
	"source sha256 assetType displayName description privacy kind operation assetId version moderation reason"
local unwrap = Wire.unwrap
local function field(v: unknown, name: string): unknown return unwrap(Wire.field(v, name)) end
local function encodeKey(key: string): string
	return if key:find "^[%w_%-]*$" then key else Wire.percentEncode(key, "[^%w_%-]")
end
local function decodeKey(name: string): string?
	if not name:find("%", 1, true) then return if name ~= "" and name:find "^[%w_%-]*$" then name else nil end
	local key = Wire.percentDecode(name)
	return if key ~= "" and encodeKey(key) == name then key else nil
end

local function restore(value: unknown): (Delivery.Record?, string)
	local obj = Wire.object(value)
	if obj == nil then return nil, "attempt" end
	local attempt = unwrap(obj.attempt)
	if type(attempt) ~= "string" or attempt == "" then return nil, "attempt" end
	local t: { [string]: string } = {}
	for k in TEXT_KEYS:gmatch "%S+" do
		local item = unwrap(obj[k])
		if type(item) == "string" then
			t[k] = item
		elseif item ~= nil then
			return nil, k
		end
	end
	local startedAt, byteCount, retries = unwrap(obj.startedAt), unwrap(obj.byteCount), unwrap(obj.retries)
	if startedAt ~= nil and type(startedAt) ~= "number" then return nil, "startedAt" end
	if byteCount ~= nil and type(byteCount) ~= "number" then return nil, "byteCount" end
	if retries ~= nil and (type(retries) ~= "number" or not Wire.positiveInt(retries)) then return nil, "retries" end
	local r: Delivery.Record = {
		attempt = attempt,
		source = t.source,
		sha256 = t.sha256,
		assetType = t.assetType,
		displayName = t.displayName,
		description = t.description,
		privacy = t.privacy,
		kind = t.kind,
		operation = t.operation,
		assetId = t.assetId,
		version = t.version,
		moderation = t.moderation,
		reason = t.reason,
		startedAt = startedAt,
		byteCount = byteCount,
		retries = retries,
	}
	local verdict = unwrap(obj.verdict)
	if verdict == "approved" or verdict == "hold" or verdict == "stop" then
		r.verdict = verdict
	elseif verdict ~= nil then
		return nil, "verdict"
	end
	local creator = unwrap(obj.creator)
	if creator ~= nil then
		local kind, id = field(creator, "kind"), field(creator, "id")
		if type(id) ~= "string" or (kind ~= "group" and kind ~= "user") then return nil, "creator" end
		r.creator = { kind = kind, id = id }
	end
	local rev = unwrap(obj.review)
	if rev ~= nil then
		local by, dec, shows, dig = field(rev, "by"), field(rev, "verdict"), field(rev, "shows"), field(rev, "sha256")
		if
			type(by) ~= "string"
			or type(dec) ~= "string"
			or type(shows) ~= "string"
			or (dig ~= nil and type(dig) ~= "string")
		then
			return nil, "review"
		end
		r.review = { by = by, verdict = dec, shows = shows, sha256 = dig }
	end
	local identity = unwrap(obj.identity)
	if identity ~= nil then
		r.identity = Wire.textMap(identity)
		if r.identity == nil then return nil, "identity" end
	end
	local prov = unwrap(obj.provenance)
	if prov ~= nil then
		local l, aid = Wire.textMap(prov), field(prov, "artifactId")
		if l == nil or type(aid) ~= "string" then return nil, "provenance" end
		r.provenance = {
			artifactId = aid,
			semanticId = l.semanticId,
			sha256 = l.sha256,
			receiptId = l.receiptId,
			receiptFingerprint = l.receiptFingerprint,
			manifestId = l.manifestId,
			manifestFingerprint = l.manifestFingerprint,
			reviewId = l.reviewId,
			reviewFingerprint = l.reviewFingerprint,
			derivationFingerprint = l.derivationFingerprint,
		}
	end
	local dups = unwrap(obj.duplicates)
	if dups ~= nil then
		if type(dups) ~= "table" then return nil, "duplicates" end
		local held: { Delivery.Duplicate } = {}
		for _, d in dups do
			local op, id, settled = field(d, "operation"), field(d, "assetId"), field(d, "settled")
			if
				(op ~= nil and type(op) ~= "string")
				or (id ~= nil and type(id) ~= "string")
				or (op == nil and id == nil)
			then
				return nil, "duplicates"
			end
			table.insert(held, { operation = op, assetId = id, settled = if settled == true then true else nil })
		end
		r.duplicates = held
	end
	local auth = unwrap(obj.authority)
	if auth ~= nil then
		if type(auth) ~= "table" then return nil, "authority" end
		local ev: Delivery.Authority = {}
		for k, item in auth do
			if type(k) == "string" then ev[k] = Delivery.plain(item) end
		end
		r.authority = ev
	end
	return r, ""
end

local function files(host: Host): Journal
	local records = RecordFiles.open(host.fs, "delivery store")
	local root, json = host.root, host.json
	if type(root) ~= "string" or root == "" or root:sub(-1) == "/" then
		error("Generate delivery store requires a root path without a final slash", 2)
	end
	if not Wire.hasFunctions(json, { "encode", "decode" }) then
		error("Generate delivery store requires json with encode and decode", 2)
	end
	local function pathOf(key: string, rev: number): string
		local stem = root .. "/" .. encodeKey(key)
		return if rev == 1 then stem .. ".json" else ("%s.%d.json"):format(stem, rev)
	end
	local function parse(path: string, bytes: string, key: string, rev: number): Delivery.Record
		local ok, val = pcall(json.decode, bytes)
		if not ok or type(val) ~= "table" then error(path .. " is not a delivery record", 0) end
		local body: unknown = val
		if rev > 1 or field(val, "contract") ~= nil then
			if field(val, "contract") ~= CONTRACT or field(val, "revision") ~= rev then
				error(path .. " is not a record of this contract and revision", 0)
			end
			if field(val, "key") ~= key then
				error(("%s holds the key %s, not %s"):format(path, tostring(field(val, "key")), key), 0)
			end
			body = field(val, "record")
		end
		local r, wrong = restore(body)
		if r == nil then error(("%s has a malformed %s"):format(path, wrong), 0) end
		if body ~= val and field(val, "fingerprint") ~= Generate.fingerprint(r) then
			error(path .. " changed after it was written; its record does not match its fingerprint", 0)
		end
		r.revision = rev
		return r
	end
	local parsed: { [string]: { bytes: string, record: Delivery.Record } }, known: { [string]: number }, scanned =
		{}, {}, false
	local function learn(k: string, rev: number) known[k] = math.max(known[k] or 0, rev) end
	local function open(key: string, rev: number): Delivery.Record?
		local path = pathOf(key, rev)
		local bytes = records.read(path)
		if bytes == nil then return nil end
		local held = parsed[path]
		if held == nil or held.bytes ~= bytes then
			held = { bytes = bytes, record = parse(path, bytes, key, rev) }
			parsed[path] = held
		end
		return held.record
	end
	local function scan(): { [string]: boolean }
		local found: { [string]: boolean } = {}
		for _, path in records.list(root) do
			local name = path:sub(#root + 2):match "^(.*)%.json$"
			if name == nil then continue end
			local stem, digits = name:match "^([^%.]*)%.([1-9]%d*)$"
			local key, rev = decodeKey(stem or name), if digits then tonumber(digits) else 1
			if key == nil or rev == nil or (digits ~= nil and rev < 2) then
				error(path .. " is not a file of this journal; keep other files outside its root", 0)
			end
			found[key] = true
			learn(key, rev)
		end
		scanned = true
		return found
	end
	local function latest(key: string, thorough: boolean): (number, Delivery.Record?)
		local rev, rec: Delivery.Record?, listed = 0, nil, false
		while true do
			local nxt = open(key, rev + 1)
			if nxt == nil then
				if not listed and (thorough or rev == 0 or not scanned) then
					listed = true
					scan()
				end
				if (known[key] or 0) <= rev then
					local fresh = if rec then restore(rec) else nil
					if fresh then fresh.revision = rev end
					return rev, fresh
				end
				nxt = open(key, rev + 1)
				if nxt == nil then
					error(("revision %d of the record %s is missing from %s"):format(rev + 1, key, root), 0)
				end
			end
			rev, rec = rev + 1, nxt
			learn(key, rev)
		end
	end
	local function append(key: string, rev: number, record: Delivery.Record): boolean
		local path = pathOf(key, rev)
		local kept, wrong = restore(record)
		if kept == nil then error(("the record of %s has a malformed %s"):format(key, wrong), 0) end
		local bytes = json.encode {
			contract = CONTRACT,
			key = key,
			revision = rev,
			fingerprint = Generate.fingerprint(kept),
			record = kept,
		}
		if type(bytes) ~= "string" then error("the json encoder returned no text", 0) end
		local ok, written = pcall(parse, path, bytes, key, rev)
		if not ok then error("the record of " .. key .. " does not survive its own encoding", 0) end
		local outcome, reason = records.create(path, bytes)
		if outcome == "failed" then error(reason, 0) end
		learn(key, rev)
		if outcome ~= "created" then return false end
		parsed[path] = { bytes = bytes, record = written }
		scan()
		return known[key] == rev
	end
	return {
		read = function(key: string): Delivery.Record?
			local _, r = latest(key, false)
			return r
		end,
		create = function(key: string, r: Delivery.Record): boolean return latest(key, true) == 0 and append(key, 1, r) end,
		write = function(key: string, r: Delivery.Record)
			local target = r.revision
			if target == nil or target < 2 or target % 1 ~= 0 then
				error("a journal write must carry the revision that follows the record it replaces", 0)
			end
			if latest(key, true) ~= target - 1 or not append(key, target, r) then
				error(("another writer changed the record %s before revision %d"):format(key, target), 0)
			end
		end,
		list = function(): { string }
			local keys: { string } = {}
			for key in scan() do
				local isClaim = false
				if key:find "_retry_%d+$" then
					local ok, r = pcall(open, key, 1)
					isClaim = ok and r ~= nil and r.attempt == "claim"
				end
				if not isClaim then table.insert(keys, key) end
			end
			table.sort(keys)
			return keys
		end,
	}
end

local function proven(c: Delivery.Config, key: string, r: Delivery.Record): boolean
	local cr, id = r.creator, r.assetId
	if
		r.verdict ~= "approved"
		or Delivery.doubled(r)
		or r.moderation ~= "Approved"
		or id == nil
		or not id:match "^[1-9]%d*$"
		or cr == nil
		or cr.kind ~= c.creator.kind
		or cr.id ~= c.creator.id
	then
		return false
	end
	if r.sha256 == nil then return r.kind ~= nil end
	return (key == r.sha256 or key == r.sha256 .. "_" .. tostring(r.assetType)) and r.version ~= nil and r.version ~= ""
end

local function reconcile(config: Delivery.Config, options: ReconcileOptions?): ReconcileResult
	local opts: ReconcileOptions = options or {}
	local counts = { approved = 0, rejected = 0, failed = 0, unsent = 0, pending = 0, unresolved = 0 }
	local res: ReconcileResult = { status = "stop", reason = "", rows = {}, counts = counts }
	local store = config.store
	local list = if type(store) == "table" then store.list else nil
	if list == nil then
		res.reason = "config.store must have list, which returns every key; Roblox.deliveryStore.files has it"
		return res
	end
	local invalid = Delivery.badConfig(config)
	if invalid then
		res.reason = invalid.detail or invalid.reason
		return res
	end
	local listed, keys = pcall(list)
	if not listed or type(keys) ~= "table" then
		res.reason = "the journal could not be listed: " .. tostring(keys)
		return res
	end
	local connected, halted: string?, reads = config.send ~= nil and config.headers ~= nil, nil, 0
	local function describe(key: string, r: Delivery.Record, o: Delivery.Result): ReconcileRow
		local kept, st: State, rsn, det = o.record or r, "unresolved", o.reason, o.detail
		if o.verdict == "approved" then
			if proven(config, key, kept) then
				st = "approved"
			else
				rsn, det = "unproven", "the record does not hold complete evidence of the approval"
			end
		elseif rsn == "rejected" then
			st = "rejected"
		elseif kept.attempt == "refused" or kept.attempt == "failed" then
			st = "failed"
		elseif rsn == "unsent" then
			st = "unsent"
		elseif o.verdict == "hold" then
			st = "pending"
		end
		return { key = key, state = st, reason = rsn, detail = det, assetId = kept.assetId, record = kept }
	end
	local function reach(): string?
		if not connected then return "the configuration has no transport, so the service was not read" end
		if halted then return "not read, because an earlier read ended as " .. halted end
		if reads > 0 and opts.spacing and config.wait then config.wait(opts.spacing) end
		reads += 1
		return nil
	end
	local function heed(o: Delivery.Result): Delivery.Result
		if o.reason == "rate_limited" or o.reason == "remote_unreachable" or o.reason == "refused" then
			halted = o.reason
		end
		return o
	end
	local function settle(key: string, r: Delivery.Record, repeated: boolean): ReconcileRow
		local function recorded(verdict: Delivery.Verdict, reason: string, detail: string?): ReconcileRow
			return describe(key, r, { verdict = verdict, reason = reason, detail = detail, retry = "never" })
		end
		if proven(config, key, r) then return recorded("approved", "approved") end
		local twice = Delivery.doubled(r)
		if r.moderation == "Rejected" and r.verdict == "stop" and not twice then return recorded("stop", "rejected") end
		if (r.operation ~= nil or r.assetId ~= nil) and r.attempt ~= "failed" and r.attempt ~= "refused" then
			local unread = reach()
			if unread == nil then return describe(key, r, heed(Delivery.resume(config, key))) end
			if not twice then return recorded("hold", "pending", unread) end
			local both = "the service holds more than one upload for this record; "
			return recorded("stop", "duplicate", both .. unread)
		end
		local o, resolve = Delivery.resume(config, key), opts.resolve
		if resolve == nil or (o.reason ~= "ambiguous" and o.reason ~= "concurrent") then return describe(key, r, o) end
		local ok, ref = pcall(resolve, key, r)
		local unread: string? = nil
		if not ok then
			unread = "resolve failed: " .. tostring(ref)
		elseif ref == nil then
			unread = o.detail
		elseif ref.absent == nil then
			unread = reach()
		end
		if unread or ref == nil then
			o.detail = unread
			return describe(key, r, o)
		end
		local attached = heed(Delivery.attach(config, key, ref))
		if attached.reason == "concurrent" and attached.record ~= nil and not repeated then
			return settle(key, attached.record, true)
		end
		return describe(key, r, attached)
	end
	local waiting: ReconcileRow?, blocked: ReconcileRow? = nil, nil
	for _, key in keys do
		local ok, r = pcall(store.read, key)
		if ok and r ~= nil and r.attempt == "claim" then continue end
		local missing = if ok then "the listed record is missing" else tostring(r)
		local row: ReconcileRow = if ok and r ~= nil
			then settle(key, r, false)
			else { key = key, state = "unresolved", reason = "unreadable", detail = missing }
		res.counts[row.state] = (res.counts[row.state] or 0) + 1
		if row.state == "unresolved" then
			blocked = blocked or row
		elseif row.state == "pending" then
			waiting = waiting or row
		end
		table.insert(res.rows, row)
	end
	local open = blocked or waiting
	if open == nil then
		res.status, res.reason = "settled", "every record has a final outcome or was never sent"
		return res
	end
	res.status = if blocked then "stop" else "hold"
	res.reason = ("%d unresolved and %d pending of %d records; first %s: %s"):format(
		res.counts.unresolved,
		res.counts.pending,
		#res.rows,
		open.key,
		open.reason
	)
	return res
end

return table.freeze { CONTRACT = CONTRACT, files = files, reconcile = reconcile }
