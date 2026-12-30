--!strict

local Records = require "./delivery/records"
local Http = require "./delivery/http"
local Journal = require "./delivery/journal"
local Native = require "./delivery/native"
local Types = require "./delivery/types"

export type Creator = Types.Creator
export type Review = Types.Review
export type Authority = Types.Authority
export type Provenance = Types.Provenance
export type Duplicate = Types.Duplicate
export type Verdict = Types.Verdict
export type Record = Types.Record
export type Reference = Types.Reference
export type Store = Types.Store
export type Request = Types.Request
export type Reply = Types.Reply
export type Json = Types.Json
export type Config = Types.Config
export type Result = Types.Result
export type Quarantine = Types.Quarantine
export type UploadRequest = Types.UploadRequest
export type Item = Types.Item
export type Row = Types.Row
export type QueueOptions = Types.QueueOptions
export type QueueResult = Types.QueueResult
export type Info = Types.Info
export type NativeHost = Types.NativeHost
export type NativeRequest = Types.NativeRequest
export type NativeEntry = Types.NativeEntry
export type NativeExport = Types.NativeExport
export type AttributeInstance = Types.AttributeInstance
export type AttributeJson = Types.AttributeJson

local typeFor, keyFor, stop, hold = Records.typeFor, Records.keyFor, Records.stop, Records.hold
local copyRecord, ambig, sameCreator, now = Records.copyRecord, Records.ambig, Records.sameCreator, Records.now
local quarantineRefusal, badConfig, buildRecord = Records.quarantineRefusal, Records.badConfig, Records.buildRecord
local prepareCall, matches, named, nameless = Records.prepareCall, Records.matches, Records.named, Records.nameless
local doubled, knows, forget, promote = Records.doubled, Records.knows, Records.forget, Records.promote
local FORMATS, OP_PAT, ID_PAT = Records.FORMATS, Records.OP_PAT, Records.ID_PAT
local exchange, decodeBody, statusFailure = Http.exchange, Http.decodeBody, Http.statusFailure
local readAsset, readOperation, poll = Http.readAsset, Http.readOperation, Http.poll
local load, update, unrecorded, identify = Journal.load, Journal.update, Journal.unrecorded, Journal.identify
local report, overtaken, settle, service = Journal.report, Journal.overtaken, Journal.settle, Journal.service
local release, retryKey, claimed, begin = Journal.release, Journal.retryKey, Journal.claimed, Journal.begin
local prior, commitAccepted = Journal.prior, Journal.commitAccepted
local native = Native.reader
local Delivery = {
	key = Records.key,
	provenance = Records.provenance,
	reviewRefusal = Records.reviewRefusal,
	quarantineRefusal = Records.quarantineRefusal,
	plain = Records.plain,
	doubled = Records.doubled,
	badConfig = Records.badConfig,
	native = Native.api,
}
local function deliver(c: Config, req: UploadRequest, beforePost: (() -> ())?): Result
	local inv = badConfig(c)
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
		local q = quarantineRefusal(req.quarantine, req.bytes, digest)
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
	if reply.failure == "unsent" or reply.status == 429 then
		r.attempt = "unsent"
		local reason = if reply.failure then "remote_unreachable" else "rate_limited"
		return release(c, key, r, hold(reason, "safe", reply.detail or "HTTP 429"), service(c))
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
	if st == 408 or st >= 500 then
		return ambig("HTTP " .. tostring(st) .. "; the server may have created the asset", r)
	end
	local refused = assert(statusFailure(reply))
	r.attempt = if refused.reason == "refused" then "refused" else "failed"
	return release(c, key, r, refused, service(c))
end
local function existingRecord(c: Config, key: string, allowClaim: boolean): (Record?, Result?)
	local inv = badConfig(c)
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
	local kept: Types.Extra = { operation = r.operation, assetId = r.assetId }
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
function Delivery.attach(c: Config, key: string, ref: Reference, host: NativeHost?): Result
	local stored, fail = existingRecord(c, key, false)
	if stored == nil then return assert(fail) end
	local open = stored.attempt == "resolved" and stored.moderation == nil and ref.absent == nil
	local ended = stored.attempt == "refused" or stored.attempt == "failed"
	local op, id, absent = ref.operation, ref.assetId, ref.absent
	local choosing = id ~= nil and doubled(stored) and knows(stored, nil, id)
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
	local inv = badConfig(c)
	if inv then return inv end
	local e: Types.Extra, id = {}, ref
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
function Delivery.upload(c: Config, req: UploadRequest): Result return deliver(c, req) end
return table.freeze(Delivery)
