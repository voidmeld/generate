--!strict

local Types = require "./types"

type Review = Types.Review
type Provenance = Types.Provenance
type Duplicate = Types.Duplicate
type Record = Types.Record
type Config = Types.Config
type Result = Types.Result
type Extra = Types.Extra
type Format = Types.Format

local FORMATS: { [string]: Types.Format } = {}
local Records = { OP_PAT = "^operations/[%x%-]+$", ID_PAT = "^[1-9]%d*$", FORMATS = FORMATS }
function Records.field(v: unknown, name: string): unknown
	if type(v) == "table" then
		for k, item in v do
			if k == name then return item end
		end
	end
	return nil
end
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
function Records.typeFor(f: Format, kind: string?): string?
	return if kind == nil then f.assetType elseif f.allowed[kind] then kind else nil
end
function Records.keyFor(f: Format, digest: string, assetType: string): string
	return if assetType == f.assetType then digest else digest .. "_" .. assetType
end
function Records.key(format: string, digest: string, kind: string?): string?
	local f = FORMATS[format]
	local assetType = if f then Records.typeFor(f, kind) else nil
	return if assetType then Records.keyFor(f, digest, assetType) else nil
end
function Records.out(v: Types.Verdict, rsn: string, retry: "safe" | "poll" | "never", d: string?, e: Extra?): Result
	local r: Result = { verdict = v, reason = rsn, detail = d, retry = retry }
	if e then
		r.assetId, r.version, r.moderation, r.operation, r.record =
			e.assetId, e.version, e.moderation, e.operation, e.record
	end
	return r
end
function Records.stop(rsn: string, d: string?, e: Extra?): Result return Records.out("stop", rsn, "never", d, e) end
function Records.hold(rsn: string, retry: "safe" | "poll", d: string?, e: Extra?): Result
	return Records.out("hold", rsn, retry, d, e)
end
local function copy(v: unknown, strip: boolean?): unknown
	if strip and type(v) == "userdata" then return nil end
	if type(v) ~= "table" then return v end
	local o: { [unknown]: unknown } = {}
	for k, x in v do
		if not strip or type(k) == "string" or type(k) == "number" then o[k] = copy(x, strip) end
	end
	return o
end
function Records.plain(v: unknown): unknown return copy(v, true) end
function Records.copyRecord(v: Record): Record
	local r = table.clone(v)
	r.creator, r.review = v.creator and table.clone(v.creator), v.review and table.clone(v.review)
	r.identity, r.provenance = v.identity and table.clone(v.identity), v.provenance and table.clone(v.provenance)
	if v.authority then
		local authority: Types.Authority = {}
		for k, x in v.authority do
			authority[k] = copy(x)
		end
		r.authority = authority
	end
	if v.duplicates then
		local duplicates: { Duplicate } = {}
		for i, d in v.duplicates do
			duplicates[i] = table.clone(d)
		end
		r.duplicates = duplicates
	end
	return r
end
function Records.ambig(d: string?, r: Record): Result
	return Records.stop("ambiguous", d, { record = Records.copyRecord(r) })
end
function Records.same(a: unknown, b: unknown): boolean
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end
	local map: { [unknown]: unknown }, n = {}, 0
	for k, v in b do
		map[k], n = v, n + 1
	end
	for k, v in a do
		if map[k] == nil or not Records.same(v, map[k]) then return false end
		n -= 1
	end
	return n == 0
end
function Records.described(res: Result): string
	return if res.detail then res.reason .. " (" .. res.detail .. ")" else res.reason
end
function Records.malformed(d: string, e: Extra): Result return Records.hold("malformed", "poll", d, e) end
function Records.redact(t: string, secrets: { [string]: string }?): string
	for _, s in secrets or {} do
		if #s >= 6 and t:find(s, 1, true) then
			t = (t:gsub((s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")), "[redacted]"))
		end
	end
	return t
end
function Records.sameCreator(e: Types.Creator, a: Types.Creator?): boolean
	return a ~= nil and a.kind == e.kind and tostring(a.id) == e.id
end
function Records.now(c: Config): number return if c.now then c.now() else 0 end
function Records.quarantineRefusal(p: Types.Quarantine, bytes: string, digest: string): string?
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
function Records.reviewRefusal(r: Review, digest: string?): string?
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
	if Records.field(link, "artifactId") == nil then return "the provenance link names no artifact" end
	if Records.field(link, "receiptFingerprint") == nil and Records.field(link, "derivationFingerprint") == nil then
		return "the provenance link names neither a receipt nor a derivation"
	end
	local linked = Records.field(link, "sha256")
	return if digest ~= nil and linked ~= nil and linked ~= digest then "the provenance link names other bytes" else nil
end
local function strs(obj: unknown, names: { string }): { [string]: string }?
	local r: { [string]: string } = {}
	for _, k in names do
		local v = Records.field(obj, k)
		if type(v) ~= "string" then return nil end
		r[k] = v
	end
	return r
end
function Records.provenance(manifest: unknown, semanticId: string): (Provenance?, string)
	local entries, m =
		Records.field(manifest, "entries"), strs(manifest, { "receiptId", "receiptFingerprint", "id", "fingerprint" })
	if type(entries) ~= "table" or m == nil then return nil, "the manifest is not a delivery manifest" end
	for _, entry in entries do
		if Records.field(entry, "semanticId") == semanticId then
			local e, d =
				strs(entry, { "artifactId", "digest", "reviewId", "reviewFingerprint" }),
				Records.field(entry, "derivationFingerprint")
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
function Records.refusalText(t: string): boolean
	local l = t:lower()
	return l:find("moderat", 1, true) ~= nil or l:find("reject", 1, true) ~= nil or l:find("refus", 1, true) ~= nil
end
function Records.badConfig(c: Config): Result?
	local cr = c.creator
	local ok = type(cr) == "table"
		and (cr.kind == "group" or cr.kind == "user")
		and type(cr.id) == "string"
		and cr.id:match(Records.ID_PAT) ~= nil
	if not ok then return Records.stop("invalid", "a group or user creator with a numeric id is required") end
	return if c.store == nil then Records.stop("invalid", "a record store is required") else nil
end
function Records.buildRecord(c: Config, rev: Review, prov: Provenance?, attempt: string): Record
	return {
		creator = table.clone(c.creator),
		startedAt = Records.now(c),
		attempt = attempt,
		review = { by = rev.by, verdict = rev.verdict, shows = rev.shows },
		provenance = if prov then table.clone(prov) else nil,
	}
end
function Records.prepareCall(c: Config, rev: Review, prov: Provenance?, digest: string?): Result?
	local inv = Records.badConfig(c)
	if inv then return inv end
	local unrev = Records.reviewRefusal(rev, digest)
	if unrev then return Records.stop("unreviewed", unrev) end
	local unl = provenanceRefusal(prov, digest)
	return if unl then Records.stop("invalid", unl) else nil
end
function Records.note(r: Record, s: Result)
	r.version, r.moderation = s.version or r.version, s.moderation or r.moderation
	if s.moderation ~= nil or s.verdict == "stop" or r.verdict == nil then
		r.verdict, r.reason = s.verdict, s.reason
	end
end
function Records.stands(a: Record, b: Record): boolean
	return a.revision == b.revision and a.attempt == b.attempt and a.operation == b.operation and a.assetId == b.assetId
end
function Records.matches(v: Record | Duplicate, op: string?, id: string?): boolean
	return (op ~= nil and v.operation == op) or (id ~= nil and v.assetId == id)
end
function Records.named(v: Record | Duplicate): string
	return if v.assetId then "asset " .. v.assetId else tostring(v.operation)
end
function Records.nameless(v: Record | Duplicate): boolean return v.operation == nil and v.assetId == nil end
function Records.doubled(r: Record): boolean
	for _, d in r.duplicates or {} do
		if not d.settled then return true end
	end
	return false
end
function Records.knows(r: Record, op: string?, id: string?): boolean
	if Records.matches(r, op, id) then return true end
	for _, d in r.duplicates or {} do
		if Records.matches(d, op, id) then return true end
	end
	return false
end
function Records.forget(r: Record)
	r.verdict, r.reason, r.version, r.moderation = nil, nil, nil, nil
end
function Records.promote(r: Record): boolean
	local dups = r.duplicates
	local first = if dups then table.remove(dups, 1) else nil
	if dups == nil or first == nil then return false end
	r.operation, r.assetId, r.attempt, r.duplicates =
		first.operation, first.assetId, "accepted", if #dups > 0 then dups else nil
	Records.forget(r)
	return true
end
return table.freeze(Records)
