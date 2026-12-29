--!strict
local function field(v: unknown, name: string): unknown
	if type(v) == "table" then
		for k, item in v do
			if k == name then return item end
		end
	end
	return nil
end
export type Creator = { kind: "group" | "user", id: string }
export type Review = { by: string, verdict: string, shows: string, sha256: string? }
export type Authority = { [string]: unknown }
export type Provenance = {
	artifactId: string,
	semanticId: string?,
	sha256: string?,
	receiptId: string?,
	receiptFingerprint: string?,
	manifestId: string?,
	manifestFingerprint: string?,
	reviewId: string?,
	reviewFingerprint: string?,
	derivationFingerprint: string?,
}
export type Duplicate = { operation: string?, assetId: string?, settled: boolean? }
export type Verdict = "approved" | "hold" | "stop"
export type Record = {
	creator: Creator?,
	review: Review?,
	startedAt: number?,
	attempt: string,
	source: string?,
	sha256: string?,
	byteCount: number?,
	assetType: string?,
	displayName: string?,
	description: string?,
	privacy: string?,
	authority: Authority?,
	kind: string?,
	identity: { [string]: string }?,
	provenance: Provenance?,
	operation: string?,
	assetId: string?,
	version: string?,
	moderation: string?,
	verdict: Verdict?,
	reason: string?,
	retries: number?,
	revision: number?,
	duplicates: { Duplicate }?,
}
export type Reference = { operation: string?, assetId: string?, absent: string? }
export type Store = {
	read: (key: string) -> Record?,
	create: (key: string, record: Record) -> boolean,
	write: (key: string, record: Record) -> (),
	read list: (() -> { string })?,
}
export type Request = { method: "GET" | "POST", url: string, headers: { [string]: string }, body: string? }
export type Reply =
	{ status: number, body: string, failure: nil, detail: nil }
	| { failure: "unsent" | "unknown", detail: string, status: nil, body: nil }
export type Json = { encode: (value: unknown) -> string, decode: (text: string) -> unknown }
export type Config = {
	creator: Creator,
	privacy: string?,
	store: Store,
	send: ((request: Request) -> Reply)?,
	headers: ((purpose: "create" | "read") -> { [string]: string })?,
	authorize: ((key: string) -> (Authority?, string?))?,
	json: Json?,
	sha256: ((bytes: string) -> string)?,
	now: (() -> number)?,
	wait: ((seconds: number) -> ())?,
	baseUrl: string?,
	polls: number?,
	interval: number?,
}
export type Result = {
	verdict: Verdict,
	reason: string,
	detail: string?,
	retry: "safe" | "poll" | "never",
	assetId: string?,
	version: string?,
	moderation: string?,
	operation: string?,
	record: Record?,
}
export type Quarantine = {
	path: string,
	sidecar: string?,
	markers: { string }?,
	digests: { [string]: string }?,
	directories: { string }?,
	readModel: ((string) -> { ok: boolean, assetIds: { number } })?,
}
export type UploadRequest = {
	label: string,
	quarantine: Quarantine?,
	bytes: string,
	name: string,
	description: string?,
	format: string,
	assetType: string?,
	review: Review,
	provenance: Provenance?,
}
export type Item = { name: string, prepare: () -> (UploadRequest?, string?, string?) }
export type Row = { name: string, operation: string, assetId: string, verdict: Verdict, state: string }
export type QueueOptions = { spacing: number?, log: ((row: Row) -> ())? }
export type QueueResult = { verdict: Verdict, reason: string, name: string?, detail: string?, rows: { Row } }
export type Info = { assetId: string?, creator: Creator?, assetType: string?, version: string?, moderation: string? }
export type NativeHost = {
	inspect: ((object: unknown) -> (boolean, string?))?,
	create: (
		object: unknown,
		kind: string,
		parameters: { creator: Creator, name: string }
	) -> { result: string, assetId: unknown, warnings: { string }? },
	readback: (assetId: string) -> Info,
}
export type NativeRequest = {
	key: string,
	object: unknown,
	kind: string,
	name: string,
	review: Review,
	identity: { [string]: string }?,
	provenance: Provenance?,
}
export type NativeEntry = { key: string, record: Record }
export type NativeExport = { records: { NativeEntry }, missing: { string } }
export type AttributeInstance = {
	GetAttribute: (self: AttributeInstance, name: string) -> unknown,
	SetAttribute: (self: AttributeInstance, name: string, value: string) -> (),
}
export type AttributeJson = {
	JSONEncode: (self: AttributeJson, value: Record) -> string,
	JSONDecode: (self: AttributeJson, text: string) -> Record,
}
type Read = (record: Record) -> (Result, boolean)
type Extra = { assetId: string?, version: string?, moderation: string?, operation: string?, record: Record? }
type Format = { assetType: string, allowed: { [string]: boolean }, contentType: string }

local Delivery = {}
local BASE_URL, OP_PAT, ID_PAT = "https://apis.roblox.com/assets/v1/", "^operations/[%x%-]+$", "^[1-9]%d*$"
local CLAIM_KEY = "this key holds a retry claim; use the key of the record that it belongs to"
local FORMATS: { [string]: Format } = {}
local FMT = "png:Image:image/png wav:Audio:audio/wav mp3:Audio:audio/mpeg ogg:Audio:audio/ogg"
	.. " rbxm:Animation:model/x-rbxm:Model rbxmx:Animation:model/x-rbxm:Model"
	.. " fbx:Model:model/fbx gltf:Model:model/gltf+json glb:Model:model/gltf-binary"
for row in FMT:gmatch "%S+" do
	local p = row:split ":"
	FORMATS[p[1]] = { assetType = p[2], allowed = { [p[2]] = true, [p[4] or p[2]] = true }, contentType = p[3] }
end
local PROV_KEYS: { [string]: boolean } = {}
local PK = "artifactId semanticId sha256 receiptId receiptFingerprint"
	.. " manifestId manifestFingerprint reviewId reviewFingerprint derivationFingerprint"
for k in PK:gmatch "%S+" do
	PROV_KEYS[k] = true
end
local function typeFor(f: Format, kind: string?): string?
	return if kind == nil then f.assetType elseif f.allowed[kind] then kind else nil
end
local function keyFor(f: Format, digest: string, assetType: string): string
	return if assetType == f.assetType then digest else digest .. "_" .. assetType
end
function Delivery.key(format: string, digest: string, kind: string?): string?
	local f = FORMATS[format]
	local assetType = if f then typeFor(f, kind) else nil
	return if assetType then keyFor(f, digest, assetType) else nil
end
local function out(v: Verdict, rsn: string, retry: "safe" | "poll" | "never", d: string?, e: Extra?): Result
	local r: Result = { verdict = v, reason = rsn, detail = d, retry = retry }
	if e then
		r.assetId, r.version, r.moderation, r.operation, r.record =
			e.assetId, e.version, e.moderation, e.operation, e.record
	end
	return r
end
local function stop(rsn: string, d: string?, e: Extra?): Result return out("stop", rsn, "never", d, e) end
local function hold(rsn: string, retry: "safe" | "poll", d: string?, e: Extra?): Result
	return out("hold", rsn, retry, d, e)
end
local function deepClone(v: unknown, strip: boolean?): unknown
	if strip and type(v) == "userdata" then return nil end
	if type(v) ~= "table" then return v end
	local o: { [unknown]: unknown } = {}
	for k, x in v do
		if not strip or type(k) == "string" or type(k) == "number" then o[k] = deepClone(x, strip) end
	end
	return o
end
function Delivery.plain(v: unknown): unknown return deepClone(v, true) end
local function copyRecord(v: Record): Record
	local r = table.clone(v)
	r.creator = if v.creator then table.clone(v.creator) else nil
	r.review = if v.review then table.clone(v.review) else nil
	r.identity = if v.identity then table.clone(v.identity) else nil
	r.provenance = if v.provenance then table.clone(v.provenance) else nil
	if v.authority then
		local a: Authority = {}
		for k, x in v.authority do
			a[k] = deepClone(x)
		end
		r.authority = a
	end
	if v.duplicates then
		local d: { Duplicate } = {}
		for _, dup in v.duplicates do
			table.insert(d, table.clone(dup))
		end
		r.duplicates = d
	end
	return r
end
local function ambig(d: string?, r: Record): Result return stop("ambiguous", d, { record = copyRecord(r) }) end
local function same(a: unknown, b: unknown): boolean
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end
	local map: { [unknown]: unknown }, n = {}, 0
	for k, v in b do
		map[k], n = v, n + 1
	end
	for k, v in a do
		if map[k] == nil or not same(v, map[k]) then return false end
		n -= 1
	end
	return n == 0
end
local function described(res: Result): string
	return if res.detail then res.reason .. " (" .. res.detail .. ")" else res.reason
end
local function malformed(d: string, e: Extra): Result return hold("malformed", "poll", d, e) end
local function redact(t: string, secrets: { [string]: string }?): string
	for _, s in secrets or {} do
		if #s >= 6 and t:find(s, 1, true) then
			t = (t:gsub((s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")), "[redacted]"))
		end
	end
	return t
end
local function sameCreator(e: Creator, a: Creator?): boolean
	return a ~= nil and a.kind == e.kind and tostring(a.id) == e.id
end
local function now(c: Config): number return if c.now then c.now() else 0 end
function Delivery.quarantineRefusal(p: Quarantine, bytes: string, digest: string): string?
	local path = "/" .. p.path:gsub("\\", "/")
	for _, d in p.directories or { "quarantine", "held-back" } do
		if path:find("/" .. d .. "/", 1, true) then return "quarantined source: " .. p.path end
	end
	if p.digests and p.digests[digest] then return "quarantined digest: " .. p.digests[digest] end
	local markers, sidecar = p.markers or {}, p.sidecar or ""
	for _, m in markers do
		if path:find(m, 1, true) or sidecar:find(m, 1, true) or bytes:find(m, 1, true) then
			return "quarantined marker: " .. m
		end
	end
	if bytes:sub(1, 8) == "<roblox!" then
		if not p.readModel then return "binary dependency reader required" end
		local ok, doc = pcall(p.readModel, bytes)
		if not ok or not doc.ok then return "cannot verify binary dependencies" end
		for _, id in doc.assetIds do
			if table.find(markers, tostring(id)) then return "quarantined dependency: " .. tostring(id) end
		end
	end
	return nil
end
function Delivery.reviewRefusal(r: Review, digest: string?): string?
	if type(r) ~= "table" then return "a review record is required" end
	if type(r.by) ~= "string" or r.by == "" then return "the review names no reviewer" end
	if r.verdict ~= "complies" then return "the review verdict is not complies" end
	if type(r.shows) ~= "string" or #r.shows < 8 then return "the review does not describe what the reviewer saw" end
	return if digest ~= nil and r.sha256 ~= digest then "the review does not match these bytes" else nil
end
local function provenanceRefusal(link: unknown, digest: string?): string?
	if link == nil then return nil end
	if type(link) ~= "table" then return "the provenance link must be a record" end
	for k, v in link do
		if type(k) ~= "string" or not PROV_KEYS[k] then
			return "the provenance link carries the unknown field " .. tostring(k)
		end
		if type(v) ~= "string" or v == "" then
			return "the provenance link field " .. k .. " must be a non-empty string"
		end
	end
	if field(link, "artifactId") == nil then return "the provenance link names no artifact" end
	if field(link, "receiptFingerprint") == nil and field(link, "derivationFingerprint") == nil then
		return "the provenance link names neither a receipt nor a derivation"
	end
	local linked = field(link, "sha256")
	return if digest ~= nil and linked ~= nil and linked ~= digest then "the provenance link names other bytes" else nil
end
local function strs(obj: unknown, names: { string }): { [string]: string }?
	local r: { [string]: string } = {}
	for _, k in names do
		local v = field(obj, k)
		if type(v) ~= "string" then return nil end
		r[k] = v
	end
	return r
end
function Delivery.provenance(manifest: unknown, semanticId: string): (Provenance?, string)
	local entries, m =
		field(manifest, "entries"), strs(manifest, { "receiptId", "receiptFingerprint", "id", "fingerprint" })
	if type(entries) ~= "table" or m == nil then return nil, "the manifest is not a delivery manifest" end
	for _, entry in entries do
		if field(entry, "semanticId") == semanticId then
			local e, d =
				strs(entry, { "artifactId", "digest", "reviewId", "reviewFingerprint" }),
				field(entry, "derivationFingerprint")
			if e == nil or (d ~= nil and type(d) ~= "string") then
				return nil, "the manifest entry for " .. semanticId .. " is malformed"
			end
			return {
				artifactId = e.artifactId,
				semanticId = semanticId,
				sha256 = e.digest,
				receiptId = m.receiptId,
				receiptFingerprint = m.receiptFingerprint,
				manifestId = m.id,
				manifestFingerprint = m.fingerprint,
				reviewId = e.reviewId,
				reviewFingerprint = e.reviewFingerprint,
				derivationFingerprint = if type(d) == "string" then d else nil,
			},
				""
		end
	end
	return nil, "the manifest delivers no entry for " .. semanticId
end
local function refusalText(t: string): boolean
	local l = t:lower()
	return l:find("moderat", 1, true) ~= nil or l:find("reject", 1, true) ~= nil or l:find("refus", 1, true) ~= nil
end
function Delivery.badConfig(c: Config): Result?
	local cr = c.creator
	local ok = type(cr) == "table"
		and (cr.kind == "group" or cr.kind == "user")
		and type(cr.id) == "string"
		and cr.id:match(ID_PAT) ~= nil
	if not ok then return stop("invalid", "a group or user creator with a numeric id is required") end
	return if c.store == nil then stop("invalid", "a record store is required") else nil
end
local function buildRecord(c: Config, rev: Review, prov: Provenance?, attempt: string): Record
	return {
		creator = table.clone(c.creator),
		startedAt = now(c),
		attempt = attempt,
		review = { by = rev.by, verdict = rev.verdict, shows = rev.shows },
		provenance = if prov then table.clone(prov) else nil,
	}
end
local function prepareCall(c: Config, rev: Review, prov: Provenance?, digest: string?): Result?
	local inv = Delivery.badConfig(c)
	if inv then return inv end
	local unrev = Delivery.reviewRefusal(rev, digest)
	if unrev then return stop("unreviewed", unrev) end
	local unl = provenanceRefusal(prov, digest)
	return if unl then stop("invalid", unl) else nil
end
local function exchange(c: Config, path: string, body: string?, ct: string?, prep: { [string]: string }?): Reply
	if c.send == nil or c.headers == nil then return { failure = "unsent", detail = "no transport is configured" } end
	local method: "GET" | "POST" = if body then "POST" else "GET"
	local headers = if prep then table.clone(prep) else {}
	if prep == nil then
		local made, given = pcall(c.headers, if body then "create" else "read")
		if not made or type(given) ~= "table" then
			return { failure = "unsent", detail = "the consumer could not make the request headers" }
		end
		headers = table.clone(given)
	end
	headers["Content-Type"] = ct or "application/json"
	local request: Request = { method = method, url = (c.baseUrl or BASE_URL) .. path, headers = headers, body = body }
	local ok, reply = pcall(c.send, request)
	if not ok then return { failure = "unknown", detail = redact(tostring(reply), headers) } end
	local fail = field(reply, "failure")
	if fail ~= nil then
		return {
			failure = if fail == "unsent" then "unsent" else "unknown",
			detail = redact(tostring(field(reply, "detail")), headers),
		}
	end
	if type(field(reply, "status")) ~= "number" or type(field(reply, "body")) ~= "string" then
		return { failure = "unknown", detail = "the transport returned no readable response" }
	end
	return reply
end
local function decodeBody(c: Config, body: string): { [string]: unknown }?
	if c.json == nil then return nil end
	local ok, val = pcall(c.json.decode, body)
	if not ok or type(val) ~= "table" then return nil end
	local f: { [string]: unknown } = {}
	for k, x in val do
		if type(k) == "string" and type(x) ~= "userdata" then f[k] = x end
	end
	return f
end
local function statusFailure(reply: Reply, forRead: boolean?, e: Extra?): Result?
	if reply.failure then return hold("remote_unreachable", "poll", reply.detail, e) end
	local st, body = reply.status, reply.body
	if st >= 200 and st < 300 then return nil end
	if forRead then
		if st == 429 then return hold("rate_limited", "poll", "HTTP 429", e) end
		if st == 408 or st >= 500 then return hold("remote_unreachable", "poll", "HTTP " .. tostring(st), e) end
	end
	local txt = "HTTP " .. tostring(st) .. " " .. body:sub(1, 200)
	if st == 401 or st == 403 or refusalText(body) then return stop("refused", txt, e) end
	return if st == 429 then hold("rate_limited", "safe", txt, e) else stop("failed", txt, e)
end
local function readJson(c: Config, path: string, e: Extra): ({ [string]: unknown }?, Result?)
	local reply = exchange(c, path)
	local failed = statusFailure(reply, true, e)
	if failed then return nil, failed end
	return decodeBody(c, assert(reply.body)), nil
end
local function moderationVerdict(info: Info, kind: string?, creator: Creator, e: Extra, needVer: boolean): Result
	if info.assetId == nil or not sameCreator(creator, info.creator) then
		return stop("identity", "the asset creator is not the configured creator", e)
	end
	if kind ~= nil and info.assetType ~= kind then
		return stop("identity", "the asset type differs from the request", e)
	end
	e.assetId, e.version, e.moderation = info.assetId, info.version, info.moderation
	if info.moderation == "Rejected" then return stop("rejected", "moderation rejected the asset", e) end
	if info.moderation == "Approved" then
		if needVer and (info.version == nil or info.version == "") then
			return stop("identity", "the approved asset has no version", e)
		end
		return out("approved", "approved", "never", nil, e)
	end
	return hold("pending", "poll", info.moderation, e)
end
local function readAsset(c: Config, id: string, kind: string?, e: Extra): (Result, boolean)
	local body, failed = readJson(c, "assets/" .. id, e)
	if failed then return failed, false end
	local function bad(w: string): (Result, boolean)
		return malformed("the asset readback carries an invalid " .. w, e), false
	end
	if body == nil or tostring(body.assetId) ~= id then
		return malformed("the asset readback is not a matching document", e), false
	end
	if body.creationContext ~= nil and type(body.creationContext) ~= "table" then return bad "creation context" end
	local creator: unknown, actual: Creator? = field(body.creationContext, "creator"), nil
	if creator ~= nil then
		if type(creator) ~= "table" then return bad "creator" end
		local g, u = field(creator, "groupId"), field(creator, "userId")
		for _, v in { g, u } do
			if v ~= nil and type(v) ~= "string" and type(v) ~= "number" then return bad "creator id" end
		end
		actual = if g ~= nil and u == nil
			then { kind = "group", id = tostring(g) }
			elseif u ~= nil and g == nil then { kind = "user", id = tostring(u) }
			else nil
	end
	if body.assetType ~= nil and type(body.assetType) ~= "string" then return bad "asset type" end
	if body.moderationResult ~= nil and type(body.moderationResult) ~= "table" then return bad "moderation result" end
	local st = field(body.moderationResult, "moderationState")
	if st ~= nil and type(st) ~= "string" then return bad "moderation state" end
	local info: Info = {
		assetId = id,
		creator = actual,
		assetType = if type(body.assetType) == "string" then body.assetType else nil,
		version = if type(body.revisionId) == "string" then body.revisionId else nil,
		moderation = if type(st) == "string" then st else nil,
	}
	return moderationVerdict(info, kind, c.creator, e, true), true
end
local function readOperation(c: Config, op: string, e: Extra): (string?, Result?, boolean)
	local body, failed = readJson(c, op, e)
	if failed then return nil, failed, false end
	if body == nil then return nil, malformed("the operation readback is not a document", e), false end
	if body.error ~= nil then
		local ok, txt = pcall(assert(c.json).encode, Delivery.plain(body.error))
		local msg = field(body.error, "message")
		local err = if ok and type(txt) == "string"
			then txt
			elseif type(msg) == "string" then msg
			else "the operation ended with an error"
		return nil, stop(if refusalText(err) then "rejected" else "failed", err, e), true
	end
	if body.done ~= true then return nil, hold("pending", "poll", "operation is not done", e), true end
	local found = field(body.response, "assetId")
	local id = if type(found) == "string" or type(found) == "number" then tostring(found) else ""
	if not id:match(ID_PAT) then return nil, stop("failed", "the finished operation returned no asset", e), true end
	return id, nil, true
end
local function note(r: Record, s: Result)
	r.version, r.moderation = s.version or r.version, s.moderation or r.moderation
	if s.moderation ~= nil or s.verdict == "stop" or r.verdict == nil then
		r.verdict, r.reason = s.verdict, s.reason
	end
end
local function readState(c: Config, r: Record): (Result, boolean)
	local e: Extra = { operation = r.operation, assetId = r.assetId }
	local function read(id: string): (Result, boolean)
		local s, ok = readAsset(c, id, r.assetType or r.kind, e)
		if ok then note(r, s) end
		return s, ok
	end
	if r.assetId ~= nil then return read(r.assetId) end
	if r.operation == nil then return stop("ambiguous", "no operation or asset id is recorded", e), false end
	local found, unf, ok = readOperation(c, r.operation, e)
	if found ~= nil then
		r.assetId, e.assetId = found, found
		return read(found)
	end
	local s = unf or stop("failed", "the operation returned no asset id", e)
	if ok then
		note(r, s)
		if s.verdict == "stop" then r.attempt = "failed" end
	end
	return s, ok
end
local function poll(c: Config, r: Record): (Result, boolean)
	local s, obs = readState(c, r)
	for _ = 2, c.polls or 1 do
		if s.verdict ~= "hold" then break end
		if c.wait then c.wait(c.interval or 0) end
		local ok = false
		s, ok = readState(c, r)
		obs = obs or ok
	end
	return s, obs
end
local function load(c: Config, key: string): (Record?, Result?)
	local ok, stored = pcall(c.store.read, key)
	if not ok then return nil, stop("unreadable", "the stored record could not be read: " .. tostring(stored)) end
	return stored, nil
end
local function stands(a: Record, b: Record): boolean
	return a.revision == b.revision and a.attempt == b.attempt and a.operation == b.operation and a.assetId == b.assetId
end
local function amend(c: Config, key: string, change: (Record) -> Record?): (Record?, string?)
	for _ = 1, 20 do
		local newest, unread = load(c, key)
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
		local cur = load(c, key)
		if cur == nil or stands(cur, newest) then
			return nil, "the record could not be written: " .. tostring(problem)
		end
	end
	return nil, "other invocations kept changing the record"
end
local function update(c: Config, key: string, base: Record, r: Record): (boolean, Record?, string?)
	local cur = true
	local newest, problem = amend(c, key, function(s)
		cur = stands(s, base)
		return if cur then copyRecord(r) else nil
	end)
	return cur, newest, problem
end
local function unrecorded(res: Result, r: Record, problem: string?, resumable: boolean): Result
	res.detail = ("the service answered %s, but %s"):format(described(res), tostring(problem))
	res.verdict, res.retry = if resumable then "hold" else "stop", if resumable then "poll" else "never"
	res.reason, res.record = "unrecorded", copyRecord(r)
	return res
end
local function matches(v: Record | Duplicate, op: string?, id: string?): boolean
	return (op ~= nil and v.operation == op) or (id ~= nil and v.assetId == id)
end
local function named(v: Record | Duplicate): string
	return if v.assetId then "asset " .. v.assetId else tostring(v.operation)
end
local function nameless(v: Record | Duplicate): boolean return v.operation == nil and v.assetId == nil end
function Delivery.doubled(r: Record): boolean
	for _, d in r.duplicates or {} do
		if not d.settled then return true end
	end
	return false
end
local function knows(r: Record, op: string?, id: string?): boolean
	if matches(r, op, id) then return true end
	for _, d in r.duplicates or {} do
		if matches(d, op, id) then return true end
	end
	return false
end
local function forget(r: Record)
	r.verdict, r.reason, r.version, r.moderation = nil, nil, nil, nil
end
local function promote(r: Record): boolean
	local dups = r.duplicates
	local first = if dups then table.remove(dups, 1) else nil
	if dups == nil or first == nil then return false end
	r.operation, r.assetId, r.attempt, r.duplicates =
		first.operation, first.assetId, "accepted", if #dups > 0 then dups else nil
	forget(r)
	return true
end
local function identify(c: Config, r: Record)
	local kept: { Duplicate } = {}
	for _, d in r.duplicates or {} do
		local failed = false
		if d.assetId == nil and d.operation ~= nil then
			local found, unf, ok = readOperation(c, d.operation, {})
			d.assetId, failed = found, ok and unf ~= nil and unf.verdict == "stop"
		end
		local rep = matches(r, d.operation, d.assetId)
		for _, o in kept do
			rep = rep or matches(o, d.operation, d.assetId)
		end
		if not failed and not rep then table.insert(kept, d) end
	end
	r.duplicates = if #kept > 0 then kept else nil
end
local function report(r: Record, res: Result): Result
	res.record = copyRecord(r)
	if not Delivery.doubled(r) then return res end
	local others: { string } = {}
	for _, d in r.duplicates or {} do
		table.insert(others, named(d))
	end
	local e: Extra = { operation = r.operation, assetId = r.assetId, version = r.version, moderation = r.moderation }
	e.record = res.record
	local list = table.concat(others, ", ")
	if nameless(r) then
		local open = "the service accepted %s, while another upload of this record has no recorded outcome"
		return stop("concurrent", open:format(list), e)
	end
	local both = "the service holds %s and also %s for this record; call attach with the asset to keep"
	return stop("duplicate", both:format(named(r), list), e)
end
local function overtaken(n: Record, d: string): Result
	return report(n, stop("concurrent", d, { operation = n.operation, assetId = n.assetId }))
end
local function waiting(r: Record): boolean return (r.attempt == "sending" or r.attempt == "started") and nameless(r) end
local function accept(c: Config, key: string, mine: Record): (Record?, string?)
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
local function settle(c: Config, key: string, r: Record, read: Read): Result
	local cur = copyRecord(r)
	for _ = 1, 5 do
		local base = copyRecord(cur)
		local res = read(cur)
		while cur.attempt == "failed" and promote(cur) do
			res = read(cur)
		end
		local stood, newest, problem = update(c, key, base, cur)
		if newest == nil then return unrecorded(res, cur, problem, true) end
		if stood then return report(newest, res) end
		if not matches(newest, base.operation, base.assetId) then
			local unconf = base.attempt == "resolved" and base.moderation == nil
			if nameless(base) or knows(newest, base.operation, base.assetId) or cur.attempt == "failed" or unconf then
				return overtaken(newest, "another invocation changed the record while the service was read")
			end
			local held, lost = accept(c, key, cur)
			return if held == nil then unrecorded(res, cur, lost, false) else report(held, res)
		end
		cur = newest
	end
	return overtaken(cur, "other invocations kept changing the record while the service was read")
end
local function service(c: Config): Read
	return function(r)
		local s, obs = poll(c, r)
		identify(c, r)
		return s, obs
	end
end
local function release(c: Config, key: string, mine: Record, res: Result, read: Read): Result
	local owned, promoted = false, false
	local newest, problem = amend(c, key, function(cur)
		owned, promoted = (cur.retries or 0) == (mine.retries or 0), false
		if owned and cur.attempt == mine.attempt then return nil end
		owned = owned and waiting(cur)
		if not owned then return nil end
		promoted = promote(cur)
		return if promoted then cur else copyRecord(mine)
	end)
	if newest == nil then return unrecorded(res, mine, problem, false) end
	if promoted then return settle(c, key, newest, read) end
	if not owned then
		local ended = "this upload ended as %s and created nothing; another invocation changed the record"
		return overtaken(newest, ended:format(described(res)))
	end
	return report(newest, res)
end
local function retryKey(k: string, n: number): string return ("%s_retry_%d"):format(k, n) end
local function claimed(n: number): Result
	local msg = "another invocation claimed retry %d of this record; "
		.. "if none is running, find out what the service holds and call attach"
	return stop("concurrent", msg:format(n))
end
local function begin(c: Config, key: string, existing: Record?, r: Record): Result?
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
	local failed, made = create(retryKey(key, retry), claim)
	if failed then return failed end
	if not made then return claimed(retry) end
	local stood, newest = update(c, key, existing, r)
	if newest == nil then return stop("ambiguous", "the write-ahead record could not be updated") end
	if not stood then return overtaken(newest, "nothing was sent, because another invocation changed the record") end
	r.revision = newest.revision
	return nil
end
local function prior(c: Config, key: string, e: Record): Result?
	if e.attempt == "claim" then return stop("invalid", CLAIM_KEY) end
	if e.attempt == "refused" or e.attempt == "failed" then
		local rsn = if e.verdict == "stop" and e.reason then e.reason else e.attempt
		local ended = "an earlier attempt for this record was refused or failed; nothing is sent again"
		return stop(rsn, ended, { operation = e.operation, assetId = e.assetId, record = e })
	end
	if e.assetId ~= nil or e.operation ~= nil then return settle(c, key, e, service(c)) end
	if e.attempt == "unsent" then return nil end
	local lost = "an earlier send has no recorded outcome; resolve it with attach before anything is sent"
	return stop("ambiguous", lost, { record = e })
end
local function commitAccepted(c: Config, key: string, r: Record, msg: string, e: Extra, read: Read): Result
	local held, problem = accept(c, key, r)
	if held == nil then
		e.record = copyRecord(r)
		return stop("unrecorded", msg:format(tostring(problem)), e)
	end
	return settle(c, key, held, read)
end
local function deliver(c: Config, req: UploadRequest, beforePost: (() -> ())?): Result
	local inv = Delivery.badConfig(c)
	if inv then return inv end
	if not (c.sha256 and c.json and c.send and c.headers) then
		return stop("invalid", "sha256, json, send and headers are required for a file upload")
	end
	local f = FORMATS[req.format]
	if f == nil then
		return stop("invalid", "supported formats are png, wav, mp3, ogg, rbxm, rbxmx, fbx, gltf and glb")
	end
	local assetType = typeFor(f, req.assetType)
	if assetType == nil then return stop("invalid", "the asset type is not supported for this format") end
	if type(req.name) ~= "string" or req.name == "" or #req.name > 50 then
		return stop("invalid", "the display name must contain 1 to 50 bytes")
	end
	if #req.bytes == 0 or #req.bytes > 20000000 then
		return stop("invalid", "the file must contain 1 to 20,000,000 bytes")
	end
	local digest = c.sha256(req.bytes)
	if req.quarantine then
		local q = Delivery.quarantineRefusal(req.quarantine, req.bytes, digest)
		if q then return stop("quarantined", q) end
	end
	local blocked = prepareCall(c, req.review, req.provenance, digest)
	if blocked then return blocked end
	local key = keyFor(f, digest, assetType)
	local existing, unreadable = load(c, key)
	if unreadable then return unreadable end
	if existing then
		if
			existing.sha256 ~= digest
			or not sameCreator(c.creator, existing.creator)
			or existing.assetType ~= assetType
		then
			return stop("identity", "the stored record names different bytes, creator or type")
		end
		local settled = prior(c, key, existing)
		if settled then return settled end
	end
	if beforePost then beforePost() end
	local evidence: Authority?, unauthorized: string? = nil, nil
	if c.authorize then
		evidence, unauthorized = c.authorize(key)
		if evidence == nil then return stop("not_authorized", unauthorized or "authorization refused") end
		if type(evidence) ~= "table" then
			return stop("not_authorized", "authorize must return a table of evidence, or nil and a reason")
		end
	end
	local r = buildRecord(c, req.review, req.provenance, "sending")
	r.source, r.sha256, r.byteCount, r.assetType = req.label, digest, #req.bytes, assetType
	r.displayName, r.description, r.privacy, r.authority =
		req.name, req.description or "", c.privacy or "restricted", evidence
	local boundary = "generate" .. digest
	local cr = if c.creator.kind == "group" then { groupId = c.creator.id } else { userId = c.creator.id }
	local env = c.json.encode {
		assetType = assetType,
		displayName = req.name,
		description = req.description or "",
		creationContext = { creator = cr, assetPrivacy = c.privacy or "restricted" },
	}
	local h1 =
		'--%s\r\nContent-Disposition: form-data; name="request"\r\nContent-Type: application/json\r\n\r\n%s\r\n--%s\r\n'
	local h2 =
		'Content-Disposition: form-data; name="fileContent"; filename="asset.%s"\r\nContent-Type: %s\r\n\r\n%s\r\n--%s--\r\n'
	local body = h1:format(boundary, env, boundary) .. h2:format(req.format, f.contentType, req.bytes, boundary)
	local headers = c.headers "create"
	local refusal = begin(c, key, existing, r)
	if refusal then return refusal end
	local reply = exchange(c, "assets", body, "multipart/form-data; boundary=" .. boundary, headers)
	if reply.failure == "unsent" then
		r.attempt = "unsent"
		return release(c, key, r, hold("remote_unreachable", "safe", reply.detail), service(c))
	end
	if reply.failure then return ambig(reply.detail, r) end
	local st = reply.status
	if st >= 200 and st < 300 then
		local decoded = decodeBody(c, reply.body)
		local op = decoded and decoded.path
		if type(op) ~= "string" or not op:match(OP_PAT) then
			return ambig("the create call returned no operation", r)
		end
		r.operation, r.attempt = op, "accepted"
		local m = "the service accepted the upload as " .. op .. ", but %s; call attach with that operation"
		return commitAccepted(c, key, r, m, { operation = op }, service(c))
	end
	if st == 429 then
		r.attempt = "unsent"
		return release(c, key, r, hold("rate_limited", "safe", "HTTP 429"), service(c))
	end
	if st == 408 or st >= 500 then
		return ambig("HTTP " .. tostring(st) .. "; the server may have created the asset", r)
	end
	local refused = assert(statusFailure(reply))
	r.attempt = if refused.reason == "refused" then "refused" else "failed"
	return release(c, key, r, refused, service(c))
end
local function existingRecord(c: Config, key: string, allowClaim: boolean): (Record?, Result?)
	local inv = Delivery.badConfig(c)
	if inv then return nil, inv end
	local stored, unreadable = load(c, key)
	if unreadable then return nil, unreadable end
	if stored == nil or (not allowClaim and stored.attempt == "claim") then
		return nil, stop("invalid", "no record exists for this key")
	end
	if stored.creator ~= nil and not sameCreator(c.creator, stored.creator) then
		return nil, stop("identity", "the stored record names a different creator", { record = stored })
	end
	return stored, nil
end
function Delivery.resume(c: Config, key: string): Result
	local stored, fail = existingRecord(c, key, true)
	if stored == nil then return assert(fail) end
	local settled = prior(c, key, stored)
	if settled then return settled end
	local retry = (stored.retries or 0) + 1
	local claim, unread = load(c, retryKey(key, retry))
	if unread then return unread end
	if claim then
		local owned = claimed(retry)
		owned.record = stored
		return owned
	end
	return hold("unsent", "safe", "nothing was created for this record; it can be sent", { record = stored })
end
local function reopen(c: Config, key: string, stored: Record, statement: string): Result
	local r = copyRecord(stored)
	local promoted = promote(r)
	if not promoted then
		r.attempt, r.operation, r.assetId = "unsent", nil, nil
		forget(r)
		r.reason = statement
		local retry = (r.retries or 0) + 1
		local claim, unread = load(c, retryKey(key, retry))
		if unread then return unread end
		if claim then r.retries = retry end
	end
	local kept: Extra = { operation = r.operation, assetId = r.assetId }
	local res = if promoted
		then hold("pending", "poll", "the service holds " .. named(r) .. " for this record", kept)
		else hold("unsent", "safe", statement)
	local stood, newest, problem = update(c, key, stored, r)
	if newest == nil then return unrecorded(res, r, problem, true) end
	if not stood then
		return overtaken(newest, "the record changed after it was read, so nothing was reopened; read it again")
	end
	return if promoted and c.send ~= nil then settle(c, key, newest, service(c)) else report(newest, res)
end
local function nativeReadback(host: NativeHost, id: string, kind: string, creator: Creator): (Result, boolean)
	local ok, info = pcall(host.readback, id)
	if not ok then return hold("remote_unreachable", "poll", tostring(info), { assetId = id }), false end
	if type(info) ~= "table" then return malformed("the readback is not a record", { assetId = id }), false end
	if info.assetId == nil or tostring(info.assetId) ~= id then
		return stop("identity", "the readback names a different asset", { assetId = id }), false
	end
	return moderationVerdict(info, kind, creator, { assetId = id }, false), true
end
local function native(c: Config, host: NativeHost, kind: string): Read
	return function(r)
		if r.assetId == nil then return stop("ambiguous", "no asset id is recorded"), false end
		local s, ok = nativeReadback(host, r.assetId, kind, c.creator)
		if ok then note(r, s) end
		return s, ok
	end
end
function Delivery.attach(c: Config, key: string, ref: Reference, host: NativeHost?): Result
	local stored, fail = existingRecord(c, key, false)
	if stored == nil then return assert(fail) end
	local open = stored.attempt == "resolved" and stored.moderation == nil and ref.absent == nil
	local ended = stored.attempt == "refused" or stored.attempt == "failed"
	local op, id, absent = ref.operation, ref.assetId, ref.absent
	local choosing = id ~= nil and Delivery.doubled(stored) and knows(stored, nil, id)
	if
		not choosing
		and ((stored.assetId ~= nil and not open) or (stored.operation ~= nil and not open and not ended and id == nil))
	then
		local held = "the record already holds " .. named(stored) .. ", so nothing was attached"
		return stop("invalid", held, { record = stored })
	end
	if absent ~= nil then
		if type(absent) ~= "string" or #absent < 8 or op ~= nil or id ~= nil then
			return stop("invalid", "absent takes only a statement of how you know that the service holds no asset")
		end
		return reopen(c, key, stored, absent)
	end
	local r = copyRecord(stored)
	if op ~= nil and op:match(OP_PAT) then
		r.operation, r.assetId = op, nil
	elseif id ~= nil and id:match(ID_PAT) then
		if choosing then
			local kept: { Duplicate } = {}
			for _, d in r.duplicates or {} do
				if d.assetId == id and r.assetId ~= id then
					d.operation, r.operation, d.assetId, r.assetId = r.operation, d.operation, r.assetId, id
				end
				if not nameless(d) then
					d.settled = if d.assetId ~= nil then true else nil
					table.insert(kept, d)
				end
			end
			r.duplicates = if #kept > 0 then kept else nil
		end
		r.assetId = id
	else
		return stop("invalid", "an operation path or numeric asset id is required")
	end
	local read = if host ~= nil and r.kind ~= nil and r.operation == nil then native(c, host, r.kind) else nil
	if read == nil and (c.send == nil or c.headers == nil) then
		local m = if stored.kind == nil
			then "attach reads the reference back before it records it, so send and headers are required"
			else "attach reads the asset back before it records it: pass the native host, or set send and headers"
		return stop("invalid", m, { record = stored })
	end
	r.attempt = "resolved"
	forget(r)
	local s: Result, obs: boolean = (read or function(cur: Record) return poll(c, cur) end)(r)
	if not obs or s.reason == "identity" then
		s.record = copyRecord(stored)
		return s
	end
	while r.attempt == "failed" and promote(r) do
		s = poll(c, r)
	end
	identify(c, r)
	local stood, newest, problem = update(c, key, stored, r)
	if newest == nil then return unrecorded(s, r, problem, true) end
	if stood then return report(newest, s) end
	if matches(newest, r.operation, r.assetId) then return settle(c, key, newest, read or service(c)) end
	return overtaken(newest, "the record changed while the reference was read, so it was not attached; read it again")
end
function Delivery.status(c: Config, ref: string, kind: string?): Result
	local inv = Delivery.badConfig(c)
	if inv then return inv end
	local e: Extra, id = {}, ref
	if ref:match(OP_PAT) then
		e.operation = ref
		local found, pending = readOperation(c, ref, e)
		if pending then return pending end
		if found == nil then return stop("ambiguous", "the operation returned no asset id", e) end
		id = found
	end
	if not id:match(ID_PAT) then return stop("invalid", "expected an asset id or operations/<id>") end
	return (readAsset(c, id, kind, e))
end
function Delivery.queue(c: Config, items: { Item }, options: QueueOptions?): QueueResult
	local opts: QueueOptions, rows: { Row }, lastPost: number? = options or {}, {}, nil
	local function beforePost()
		if lastPost ~= nil and opts.spacing and c.wait then
			local rem = opts.spacing - (now(c) - lastPost)
			if rem > 0 then c.wait(rem) end
		end
		lastPost = now(c)
	end
	for _, item in items do
		local req, rsn, detail = item.prepare()
		local res = if req then deliver(c, req, beforePost) else stop(rsn or "invalid", detail)
		local row: Row = {
			name = item.name,
			operation = res.operation or "",
			assetId = res.assetId or "",
			verdict = res.verdict,
			state = res.moderation or res.reason,
		}
		table.insert(rows, row)
		if opts.log then opts.log(row) end
		if res.verdict ~= "approved" then
			return { verdict = res.verdict, reason = res.reason, name = item.name, detail = res.detail, rows = rows }
		end
	end
	return { verdict = "approved", reason = "approved", rows = rows }
end
local function attributeStore(inst: AttributeInstance, http: AttributeJson): Store
	local function keyName(k: string): string
		if k:find "^[%w%.%-_/]*$" then return k .. "Record" end
		return (k:gsub("[^%w%.%-_]", function(c: string): string return ("/%02X"):format(c:byte()) end)) .. "RecordKey"
	end
	return {
		read = function(k)
			local t = inst:GetAttribute(keyName(k))
			return if type(t) == "string" then http:JSONDecode(t) else nil
		end,
		create = function(k, r)
			if inst:GetAttribute(keyName(k)) ~= nil then return false end
			inst:SetAttribute(keyName(k), http:JSONEncode(r))
			return true
		end,
		write = function(k, r) inst:SetAttribute(keyName(k), http:JSONEncode(r)) end,
	}
end
local function nativeSave(c: Config, host: NativeHost, req: NativeRequest): Result
	local blocked = prepareCall(c, req.review, req.provenance)
	if blocked then return blocked end
	local key, read = req.key, native(c, host, req.kind)
	local existing, unreadable = load(c, key)
	if unreadable then return unreadable end
	if existing then
		if existing.kind ~= req.kind or not sameCreator(c.creator, existing.creator) then
			return stop("identity", "the stored record names a different kind or creator")
		end
		if existing.attempt == "claim" then return stop("invalid", CLAIM_KEY) end
		if existing.assetId ~= nil then return settle(c, key, existing, read) end
		if existing.attempt ~= "unsent" then
			local lost = "an earlier save has no recorded asset id; resolve it with attach before anything is sent"
			return stop("ambiguous", lost, { record = existing })
		end
	end
	if host.inspect then
		local ok, detail = host.inspect(req.object)
		if not ok then return stop("inspection", detail or "inspection refused the object") end
	end
	local r = buildRecord(c, req.review, req.provenance, "started")
	r.kind, r.displayName, r.identity = req.kind, req.name, if req.identity then table.clone(req.identity) else nil
	local refusal = begin(c, key, existing, r)
	if refusal then return refusal end
	local ok, created = pcall(host.create, req.object, req.kind, { creator = table.clone(c.creator), name = req.name })
	if not ok then return ambig(tostring(created), r) end
	local answer, given = field(created, "result"), tostring(field(created, "assetId"))
	if answer == nil then return ambig("the save returned no result", r) end
	local id = given:match(ID_PAT)
	r.assetId = id
	local function keep(res: Result): Result
		local held, problem = accept(c, key, r)
		if held == nil then return unrecorded(res, r, problem, false) end
		return if held.assetId ~= id then settle(c, key, held, read) else report(held, res)
	end
	if answer ~= "Success" then
		r.attempt = tostring(answer)
		local failed = stop("failed", tostring(answer), { assetId = id })
		return if id ~= nil then keep(failed) else release(c, key, r, failed, read)
	end
	if id == nil then return ambig("the save reported success without a usable asset id", r) end
	r.attempt = "saved"
	if created.warnings and #created.warnings > 0 then
		r.verdict, r.reason = "stop", "warning"
		return keep(stop("warning", table.concat(created.warnings, "; "), { assetId = id }))
	end
	local m = "the service saved asset " .. id .. ", but %s; call attach with that asset"
	return commitAccepted(c, key, r, m, { assetId = id }, read)
end
local function nativeAdopt(
	c: Config,
	host: NativeHost,
	key: string,
	id: string,
	rev: Review,
	kind: string,
	prov: Provenance?
): Result
	local blocked = prepareCall(c, rev, prov)
	if blocked then return blocked end
	if type(key) ~= "string" or key == "" then return stop("invalid", "a record key is required") end
	if type(kind) ~= "string" or kind == "" then return stop("invalid", "the expected asset kind is required") end
	if type(id) ~= "string" or not id:match(ID_PAT) then return stop("invalid", "a numeric asset id is required") end
	local existing, unreadable = load(c, key)
	if unreadable then return unreadable end
	if existing then
		if existing.assetId ~= id or existing.kind ~= kind or not sameCreator(c.creator, existing.creator) then
			return stop("identity", "the stored record names a different asset, kind or creator", { record = existing })
		end
		return settle(c, key, existing, native(c, host, kind))
	end
	local s, ok = nativeReadback(host, id, kind, c.creator)
	if not ok or s.reason == "identity" then return s end
	local r = buildRecord(c, rev, prov, "adopted")
	r.kind, r.assetId, r.version, r.moderation, r.verdict, r.reason =
		kind, id, s.version, s.moderation, s.verdict, s.reason
	local refusal = begin(c, key, nil, r)
	if refusal then return refusal end
	s.record = copyRecord(r)
	return s
end
local function nativeRecords(store: Store, keys: { string }): NativeExport
	local records: { NativeEntry }, missing: { string }, seen: { [string]: boolean } = {}, {}, {}
	for _, k in keys do
		if not seen[k] then
			seen[k] = true
			local r = store.read(k)
			if r then
				table.insert(records, { key = k, record = copyRecord(r) })
			else
				table.insert(missing, k)
			end
		end
	end
	return { records = records, missing = missing }
end
function Delivery.upload(c: Config, req: UploadRequest): Result return deliver(c, req) end
Delivery.native = table.freeze {
	save = nativeSave,
	adopt = nativeAdopt,
	records = nativeRecords,
	attributeStore = attributeStore,
}
return table.freeze(Delivery)
