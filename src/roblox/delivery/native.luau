--!strict

local Records = require "./records"
local Http = require "./http"
local Journal = require "./journal"
local Types = require "./types"

type Config = Types.Config
type Result = Types.Result
type NativeHost = Types.NativeHost

local field, stop, hold, copyRecord = Records.field, Records.stop, Records.hold, Records.copyRecord
local ambig, malformed, sameCreator = Records.ambig, Records.malformed, Records.sameCreator
local buildRecord, prepareCall, note, ID_PAT = Records.buildRecord, Records.prepareCall, Records.note, Records.ID_PAT
local moderationVerdict = Http.moderationVerdict
local load, unrecorded, report, accept = Journal.load, Journal.unrecorded, Journal.report, Journal.accept
local settle, release, begin, commitAccepted = Journal.settle, Journal.release, Journal.begin, Journal.commitAccepted
local CLAIM_KEY = Journal.CLAIM_KEY
local api = {}
local function nativeReadback(host: NativeHost, id: string, kind: string, creator: Types.Creator): (Result, boolean)
	local ok, info = pcall(host.readback, id)
	if not ok then return hold("remote_unreachable", "poll", tostring(info), { assetId = id }), false end
	if type(info) ~= "table" then return malformed("the readback is not a record", { assetId = id }), false end
	if info.assetId == nil or tostring(info.assetId) ~= id then
		return stop("identity", "the readback names a different asset", { assetId = id }), false
	end
	return moderationVerdict(info, kind, creator, { assetId = id }, false), true
end
local function native(c: Config, host: NativeHost, kind: string): Types.Read
	return function(r)
		if r.assetId == nil then return stop("ambiguous", "no asset id is recorded"), false end
		local s, ok = nativeReadback(host, r.assetId, kind, c.creator)
		if ok then note(r, s) end
		return s, ok
	end
end
function api.attributeStore(inst: Types.AttributeInstance, http: Types.AttributeJson): Types.Store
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
function api.save(c: Config, host: NativeHost, req: Types.NativeRequest): Result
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
function api.adopt(
	c: Config,
	host: NativeHost,
	key: string,
	id: string,
	rev: Types.Review,
	kind: string,
	prov: Types.Provenance?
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
function api.records(store: Types.Store, keys: { string }): Types.NativeExport
	local records: { Types.NativeEntry }, missing: { string }, seen: { [string]: boolean } = {}, {}, {}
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
return table.freeze { reader = native, api = table.freeze(api) }
