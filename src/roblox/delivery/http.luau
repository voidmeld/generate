--!strict

local Records = require "./records"
local Types = require "./types"

type Config = Types.Config
type Result = Types.Result
type Extra = Types.Extra

local BASE_URL = "https://apis.roblox.com/assets/v1/"
local field, out, stop, hold, plain = Records.field, Records.out, Records.stop, Records.hold, Records.plain
local malformed, redact, sameCreator = Records.malformed, Records.redact, Records.sameCreator
local refusalText, note, ID_PAT = Records.refusalText, Records.note, Records.ID_PAT
local Http = {}
function Http.exchange(c: Config, path: string, body: string?, ct: string?, prep: { [string]: string }?): Types.Reply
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
	local request: Types.Request =
		{ method = method, url = (c.baseUrl or BASE_URL) .. path, headers = headers, body = body }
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
function Http.decodeBody(c: Config, body: string): { [string]: unknown }?
	if c.json == nil then return nil end
	local ok, val = pcall(c.json.decode, body)
	if not ok or type(val) ~= "table" then return nil end
	local f: { [string]: unknown } = {}
	for k, x in val do
		if type(k) == "string" and type(x) ~= "userdata" then f[k] = x end
	end
	return f
end
function Http.statusFailure(reply: Types.Reply, forRead: boolean?, e: Extra?): Result?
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
	local reply = Http.exchange(c, path)
	local failed = Http.statusFailure(reply, true, e)
	if failed then return nil, failed end
	return Http.decodeBody(c, assert(reply.body)), nil
end
function Http.moderationVerdict(
	info: Types.Info,
	kind: string?,
	creator: Types.Creator,
	e: Extra,
	needVer: boolean
): Result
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
function Http.readAsset(c: Config, id: string, kind: string?, e: Extra): (Result, boolean)
	local body, failed = readJson(c, "assets/" .. id, e)
	if failed then return failed, false end
	local function bad(w: string): (Result, boolean)
		return malformed("the asset readback carries an invalid " .. w, e), false
	end
	if body == nil or tostring(body.assetId) ~= id then
		return malformed("the asset readback is not a matching document", e), false
	end
	if body.creationContext ~= nil and type(body.creationContext) ~= "table" then return bad "creation context" end
	local creator: unknown, actual: Types.Creator? = field(body.creationContext, "creator"), nil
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
	local info: Types.Info = {
		assetId = id,
		creator = actual,
		assetType = if type(body.assetType) == "string" then body.assetType else nil,
		version = if type(body.revisionId) == "string" then body.revisionId else nil,
		moderation = if type(st) == "string" then st else nil,
	}
	return Http.moderationVerdict(info, kind, c.creator, e, true), true
end
function Http.readOperation(c: Config, op: string, e: Extra): (string?, Result?, boolean)
	local body, failed = readJson(c, op, e)
	if failed then return nil, failed, false end
	if body == nil then return nil, malformed("the operation readback is not a document", e), false end
	if body.error ~= nil then
		local ok, txt = pcall(assert(c.json).encode, plain(body.error))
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
local function readState(c: Config, r: Types.Record): (Result, boolean)
	local e: Extra = { operation = r.operation, assetId = r.assetId }
	local function read(id: string): (Result, boolean)
		local s, ok = Http.readAsset(c, id, r.assetType or r.kind, e)
		if ok then note(r, s) end
		return s, ok
	end
	if r.assetId ~= nil then return read(r.assetId) end
	if r.operation == nil then return stop("ambiguous", "no operation or asset id is recorded", e), false end
	local found, unf, ok = Http.readOperation(c, r.operation, e)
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
function Http.poll(c: Config, r: Types.Record): (Result, boolean)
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
return table.freeze(Http)
