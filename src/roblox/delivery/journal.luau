--!strict

local Records = require "./records"
local Http = require "./http"
local Types = require "./types"

type Record = Types.Record
type Config = Types.Config
type Result = Types.Result
type Read = Types.Read

local stop, hold, copyRecord, same = Records.stop, Records.hold, Records.copyRecord, Records.same
local described, stands, matches, named = Records.described, Records.stands, Records.matches, Records.named
local nameless, doubled, knows, promote = Records.nameless, Records.doubled, Records.knows, Records.promote
local readOperation, poll = Http.readOperation, Http.poll
local Journal = { CLAIM_KEY = "this key holds a retry claim; use the key of the record that it belongs to" }
function Journal.load(c: Config, key: string): (Record?, Result?)
	local ok, stored = pcall(c.store.read, key)
	if not ok then return nil, stop("unreadable", "the stored record could not be read: " .. tostring(stored)) end
	return stored, nil
end
local function amend(c: Config, key: string, change: (Record) -> Record?): (Record?, string?)
	for _ = 1, 20 do
		local newest, unread = Journal.load(c, key)
		if newest == nil then
			return nil, if unread and unread.detail then unread.detail else "the record is missing from the store"
		end
		local changed = change(copyRecord(newest))
		if changed == nil then return copyRecord(newest), nil end
		changed.revision = newest.revision
		if same(changed, newest) then return changed, nil end
		changed.revision = (newest.revision or 1) + 1
		local ok, problem = pcall(c.store.write, key, copyRecord(changed))
		if ok then return changed, nil end
		local cur = Journal.load(c, key)
		if cur == nil or stands(cur, newest) then
			return nil, "the record could not be written: " .. tostring(problem)
		end
	end
	return nil, "other invocations kept changing the record"
end
function Journal.update(c: Config, key: string, base: Record, r: Record): (boolean, Record?, string?)
	local cur = true
	local newest, problem = amend(c, key, function(s)
		cur = stands(s, base)
		return if cur then copyRecord(r) else nil
	end)
	return cur, newest, problem
end
function Journal.unrecorded(res: Result, r: Record, problem: string?, resumable: boolean): Result
	res.detail = ("the service answered %s, but %s"):format(described(res), tostring(problem))
	res.verdict, res.retry = if resumable then "hold" else "stop", if resumable then "poll" else "never"
	res.reason, res.record = "unrecorded", copyRecord(r)
	return res
end
function Journal.identify(c: Config, r: Record)
	local listed: { Types.Duplicate }, kept: { Types.Duplicate } = r.duplicates or {}, {}
	r.duplicates = kept
	for _, d in listed do
		local failed = false
		if d.assetId == nil and d.operation ~= nil then
			local found, unf, ok = readOperation(c, d.operation, {})
			d.assetId, failed = found, ok and unf ~= nil and unf.verdict == "stop"
		end
		if not failed and not knows(r, d.operation, d.assetId) then table.insert(kept, d) end
	end
	if #kept == 0 then r.duplicates = nil end
end
function Journal.report(r: Record, res: Result): Result
	res.record = copyRecord(r)
	if not doubled(r) then return res end
	local others: { string } = {}
	for _, d in r.duplicates or {} do
		table.insert(others, named(d))
	end
	local e: Types.Extra =
		{ operation = r.operation, assetId = r.assetId, version = r.version, moderation = r.moderation }
	e.record = res.record
	local list = table.concat(others, ", ")
	if nameless(r) then
		local open = "the service accepted %s, while another upload of this record has no recorded outcome"
		return stop("concurrent", open:format(list), e)
	end
	local both = "the service holds %s and also %s for this record; call attach with the asset to keep"
	return stop("duplicate", both:format(named(r), list), e)
end
function Journal.overtaken(n: Record, d: string): Result
	return Journal.report(n, stop("concurrent", d, { operation = n.operation, assetId = n.assetId }))
end
local function waiting(r: Record): boolean return (r.attempt == "sending" or r.attempt == "started") and nameless(r) end
function Journal.accept(c: Config, key: string, mine: Record): (Record?, string?)
	return amend(c, key, function(newest)
		if knows(newest, mine.operation, mine.assetId) then return nil end
		local free = newest.assetId == nil
			and (newest.operation == nil or newest.attempt == "failed" or newest.attempt == "refused")
		if waiting(newest) then free = (newest.retries or 0) == (mine.retries or 0) end
		if free then
			local r = copyRecord(mine)
			r.retries, r.duplicates = newest.retries, newest.duplicates
			return r
		end
		local dups = newest.duplicates or {}
		table.insert(dups, { operation = mine.operation, assetId = mine.assetId })
		newest.duplicates = dups
		return newest
	end)
end
function Journal.settle(c: Config, key: string, r: Record, read: Read): Result
	local cur = copyRecord(r)
	for _ = 1, 5 do
		local base = copyRecord(cur)
		local res = read(cur)
		while cur.attempt == "failed" and promote(cur) do
			res = read(cur)
		end
		local stood, newest, problem = Journal.update(c, key, base, cur)
		if newest == nil then return Journal.unrecorded(res, cur, problem, true) end
		if stood then return Journal.report(newest, res) end
		if not matches(newest, base.operation, base.assetId) then
			local unconf = base.attempt == "resolved" and base.moderation == nil
			if nameless(base) or knows(newest, base.operation, base.assetId) or cur.attempt == "failed" or unconf then
				return Journal.overtaken(newest, "another invocation changed the record while the service was read")
			end
			local held, lost = Journal.accept(c, key, cur)
			return if held == nil then Journal.unrecorded(res, cur, lost, false) else Journal.report(held, res)
		end
		cur = newest
	end
	return Journal.overtaken(cur, "other invocations kept changing the record while the service was read")
end
function Journal.service(c: Config): Read
	return function(r)
		local s, obs = poll(c, r)
		Journal.identify(c, r)
		return s, obs
	end
end
function Journal.release(c: Config, key: string, mine: Record, res: Result, read: Read): Result
	local owned, promoted = false, false
	local newest, problem = amend(c, key, function(cur)
		owned, promoted = (cur.retries or 0) == (mine.retries or 0), false
		if owned and cur.attempt == mine.attempt then return nil end
		owned = owned and waiting(cur)
		if not owned then return nil end
		promoted = promote(cur)
		return if promoted then cur else copyRecord(mine)
	end)
	if newest == nil then return Journal.unrecorded(res, mine, problem, false) end
	if promoted then return Journal.settle(c, key, newest, read) end
	if not owned then
		local ended = "this upload ended as %s and created nothing; another invocation changed the record"
		return Journal.overtaken(newest, ended:format(described(res)))
	end
	return Journal.report(newest, res)
end
function Journal.retryKey(k: string, n: number): string return ("%s_retry_%d"):format(k, n) end
function Journal.claimed(n: number): Result
	local msg = "another invocation claimed retry %d of this record; "
		.. "if none is running, find out what the service holds and call attach"
	return stop("concurrent", msg:format(n))
end
function Journal.begin(c: Config, key: string, existing: Record?, r: Record): Result?
	local function create(at: string, v: Record): (Result?, boolean)
		local ok, made = pcall(c.store.create, at, v)
		if ok then return nil, made == true end
		local unmade = "nothing was sent, because the write-ahead record could not be created: " .. tostring(made)
		return hold("unrecorded", "safe", unmade), false
	end
	if existing == nil then
		r.revision = 1
		local failed, made = create(key, copyRecord(r))
		return if failed == nil and not made then stop("concurrent", "another invocation owns this record") else failed
	end
	local retry = (existing.retries or 0) + 1
	r.retries, r.duplicates = retry, existing.duplicates
	local claim = copyRecord(r)
	claim.attempt, claim.revision = "claim", 1
	local failed, made = create(Journal.retryKey(key, retry), claim)
	if failed then return failed end
	if not made then return Journal.claimed(retry) end
	local stood, newest = Journal.update(c, key, existing, r)
	if newest == nil then return stop("ambiguous", "the write-ahead record could not be updated") end
	if not stood then
		return Journal.overtaken(newest, "nothing was sent, because another invocation changed the record")
	end
	r.revision = newest.revision
	return nil
end
function Journal.prior(c: Config, key: string, e: Record): Result?
	if e.attempt == "claim" then return stop("invalid", Journal.CLAIM_KEY) end
	if e.attempt == "refused" or e.attempt == "failed" then
		local rsn = if e.verdict == "stop" and e.reason then e.reason else e.attempt
		local ended = "an earlier attempt for this record was refused or failed; nothing is sent again"
		return stop(rsn, ended, { operation = e.operation, assetId = e.assetId, record = e })
	end
	if e.assetId ~= nil or e.operation ~= nil then return Journal.settle(c, key, e, Journal.service(c)) end
	if e.attempt == "unsent" then return nil end
	local lost = "an earlier send has no recorded outcome; resolve it with attach before anything is sent"
	return stop("ambiguous", lost, { record = e })
end
function Journal.commitAccepted(c: Config, key: string, r: Record, msg: string, e: Types.Extra, read: Read): Result
	local held, problem = Journal.accept(c, key, r)
	if held == nil then
		e.record = copyRecord(r)
		return stop("unrecorded", msg:format(tostring(problem)), e)
	end
	return Journal.settle(c, key, held, read)
end
return table.freeze(Journal)
