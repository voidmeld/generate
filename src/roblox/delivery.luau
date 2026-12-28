--!strict

local function field(value: unknown, name: string): unknown
	if type(value) == "table" then
		for key, item in value do
			if key == name then
				return item
			end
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

export type Duplicate = { operation: string?, assetId: string?, settled: boolean? }

export type Reference = { operation: string?, assetId: string?, absent: string? }

export type Store = {
	read: (key: string) -> Record?,
	create: (key: string, record: Record) -> boolean,
	write: (key: string, record: Record) -> (),
	read list: (() -> { string })?,
}

export type Request = {
	method: "GET" | "POST",
	url: string,
	headers: { [string]: string },
	body: string?,
}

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

export type Verdict = "approved" | "hold" | "stop"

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

export type Item = {
	name: string,
	prepare: () -> (UploadRequest?, string?, string?),
}

export type Row = { name: string, operation: string, assetId: string, verdict: Verdict, state: string }

export type QueueOptions = {
	spacing: number?,
	log: ((row: Row) -> ())?,
}

export type QueueResult = {
	verdict: Verdict,
	reason: string,
	name: string?,
	detail: string?,
	rows: { Row },
}

export type Info = {
	assetId: string?,
	creator: Creator?,
	assetType: string?,
	version: string?,
	moderation: string?,
}

export type NativeHost = {
	inspect: ((object: unknown) -> (boolean, string?))?,
	create: (
		object: unknown,
		kind: string,
		parameters: { creator: Creator, name: string }
	) -> {
		result: string,
		assetId: unknown,
		warnings: { string }?,
	},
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

type Extra = {
	assetId: string?,
	version: string?,
	moderation: string?,
	operation: string?,
	record: Record?,
}

local DEFAULT_BASE_URL = "https://apis.roblox.com/assets/v1/"
local MAX_BYTES = 20000000
local OPERATION = "^operations/[%x%-]+$"
local ASSET_ID = "^[1-9]%d*$"
local MAX_CHANGES = 20
local MAX_READS = 5

type Format = { assetType: string, allowed: { [string]: boolean }, contentType: string }

local function single(assetType: string, contentType: string): Format
	return { assetType = assetType, allowed = { [assetType] = true }, contentType = contentType }
end

local function instance(contentType: string): Format
	return { assetType = "Animation", allowed = { Animation = true, Model = true }, contentType = contentType }
end

local FORMATS: { [string]: Format } = {
	png = single("Image", "image/png"),
	wav = single("Audio", "audio/wav"),
	mp3 = single("Audio", "audio/mpeg"),
	ogg = single("Audio", "audio/ogg"),
	rbxm = instance "model/x-rbxm",
	rbxmx = instance "model/x-rbxm",
	fbx = single("Model", "model/fbx"),
	gltf = single("Model", "model/gltf+json"),
	glb = single("Model", "model/gltf-binary"),
}

local function resolveType(format: Format, requested: unknown): string?
	if requested == nil then
		return format.assetType
	end
	if type(requested) == "string" and format.allowed[requested] then
		return requested
	end
	return nil
end

local function recordKey(format: Format, digest: string, assetType: string): string
	if assetType == format.assetType then
		return digest
	end
	return digest .. "_" .. assetType
end

local function storeKey(format: string, digest: string, assetType: string?): string?
	local entry = FORMATS[format]
	if entry == nil then
		return nil
	end
	local resolved = resolveType(entry, assetType)
	if resolved == nil then
		return nil
	end
	return recordKey(entry, digest, resolved)
end

local function applyExtra(value: Result, extra: Extra)
	value.assetId = extra.assetId
	value.version = extra.version
	value.moderation = extra.moderation
	value.operation = extra.operation
	value.record = extra.record
end

local function result(verdict: Verdict, reason: string, retry: "safe" | "poll" | "never", extra: Extra?): Result
	local value: Result = { verdict = verdict, reason = reason, retry = retry }
	if extra then
		applyExtra(value, extra)
	end
	return value
end

local function stop(reason: string, detail: string?, extra: Extra?): Result
	local value = result("stop", reason, "never", extra)
	value.detail = detail
	return value
end

local function hold(reason: string, retry: "safe" | "poll", detail: string?, extra: Extra?): Result
	local value = result("hold", reason, retry, extra)
	value.detail = detail
	return value
end

local function copy(value: unknown): unknown
	if type(value) ~= "table" then
		return value
	end
	local clone: { [unknown]: unknown } = {}
	for key, item in value do
		clone[key] = copy(item)
	end
	return clone
end

local function plain(value: unknown): unknown
	if type(value) == "userdata" then
		return nil
	end
	if type(value) ~= "table" then
		return value
	end
	local out: { [unknown]: unknown } = {}
	for key, item in value do
		if type(key) == "string" or type(key) == "number" then
			out[key] = plain(item)
		end
	end
	return out
end

local function copyRecord(value: Record): Record
	local result = table.clone(value)
	result.creator = if value.creator then table.clone(value.creator) else nil
	result.review = if value.review then table.clone(value.review) else nil
	result.identity = if value.identity then table.clone(value.identity) else nil
	result.provenance = if value.provenance then table.clone(value.provenance) else nil
	if value.authority then
		local authority: Authority = {}
		for key, item in value.authority do
			authority[key] = copy(item)
		end
		result.authority = authority
	end
	if value.duplicates then
		local duplicates: { Duplicate } = {}
		for _, duplicate in value.duplicates do
			table.insert(duplicates, table.clone(duplicate))
		end
		result.duplicates = duplicates
	end
	return result
end

local function same(left: unknown, right: unknown): boolean
	if type(left) ~= "table" or type(right) ~= "table" then
		return left == right
	end
	local rightMap: { [unknown]: unknown } = {}
	local count = 0
	for otherKey, other in right do
		rightMap[otherKey] = other
		count += 1
	end
	for key, value in left do
		local other = rightMap[key]
		if other == nil or not same(value, other) then
			return false
		end
		count -= 1
	end
	return count == 0
end

local function redact(text: string, secrets: { [string]: string }?): string
	if secrets then
		for _, secret in secrets do
			if #secret >= 6 and string.find(text, secret, 1, true) ~= nil then
				local pieces: { string } = {}
				local from = 1
				while true do
					local first, last = string.find(text, secret, from, true)
					if first == nil or last == nil then
						table.insert(pieces, string.sub(text, from))
						break
					end
					table.insert(pieces, string.sub(text, from, first - 1))
					table.insert(pieces, "[redacted]")
					from = last + 1
				end
				text = table.concat(pieces)
			end
		end
	end
	return text
end

local function validCreator(creator: Creator): boolean
	return type(creator) == "table"
		and (creator.kind == "group" or creator.kind == "user")
		and type(creator.id) == "string"
		and string.match(creator.id, "^[1-9]%d*$") ~= nil
end

local function creatorMatches(expected: Creator, actual: Creator?): boolean
	return actual ~= nil and actual.kind == expected.kind and tostring(actual.id) == expected.id
end

local function quarantineRefusal(policy: Quarantine, bytes: string, digest: string): string?
	local path = "/" .. string.gsub(policy.path, "\\", "/")
	for _, directory in policy.directories or { "quarantine", "held-back" } do
		if string.find(path, "/" .. directory .. "/", 1, true) then
			return "quarantined source: " .. policy.path
		end
	end
	if policy.digests and policy.digests[digest] then
		return "quarantined digest: " .. policy.digests[digest]
	end
	local markers = policy.markers or {}
	for _, marker in markers do
		if
			string.find(path, marker, 1, true)
			or string.find(policy.sidecar or "", marker, 1, true)
			or string.find(bytes, marker, 1, true)
		then
			return "quarantined marker: " .. marker
		end
	end
	if string.sub(bytes, 1, 8) == "<roblox!" then
		local read = policy.readModel
		if not read then
			return "binary dependency reader required"
		end
		local ok, document = pcall(read, bytes)
		if not ok or not document.ok then
			return "cannot verify binary dependencies"
		end
		for _, id in document.assetIds do
			if table.find(markers, tostring(id)) then
				return "quarantined dependency: " .. tostring(id)
			end
		end
	end
	return nil
end

local function reviewRefusal(review: Review, digest: string?): string?
	if type(review) ~= "table" then
		return "a review record is required"
	end
	if type(review.by) ~= "string" or review.by == "" then
		return "the review names no reviewer"
	end
	if review.verdict ~= "complies" then
		return "the review verdict is not complies"
	end
	if type(review.shows) ~= "string" or #review.shows < 8 then
		return "the review does not describe what the reviewer saw"
	end
	if digest ~= nil and review.sha256 ~= digest then
		return "the review does not match these bytes"
	end
	return nil
end

local PROVENANCE_FIELDS: { string } = {
	"artifactId",
	"semanticId",
	"sha256",
	"receiptId",
	"receiptFingerprint",
	"manifestId",
	"manifestFingerprint",
	"reviewId",
	"reviewFingerprint",
	"derivationFingerprint",
}

local function provenanceRefusal(link: unknown, digest: string?): string?
	if link == nil then
		return nil
	end
	if type(link) ~= "table" then
		return "the provenance link must be a record"
	end
	for key, value in link do
		if type(key) ~= "string" or table.find(PROVENANCE_FIELDS, key) == nil then
			return "the provenance link carries the unknown field " .. tostring(key)
		end
		if type(value) ~= "string" or value == "" then
			return "the provenance link field " .. key .. " must be a non-empty string"
		end
	end
	if field(link, "artifactId") == nil then
		return "the provenance link names no artifact"
	end
	if field(link, "receiptFingerprint") == nil and field(link, "derivationFingerprint") == nil then
		return "the provenance link names neither a receipt nor a derivation"
	end
	local linked = field(link, "sha256")
	if digest ~= nil and linked ~= nil and linked ~= digest then
		return "the provenance link names other bytes"
	end
	return nil
end

local function provenanceOf(manifest: unknown, semanticId: string): (Provenance?, string)
	local entries = field(manifest, "entries")
	local receiptId, receiptFingerprint = field(manifest, "receiptId"), field(manifest, "receiptFingerprint")
	local manifestId, manifestFingerprint = field(manifest, "id"), field(manifest, "fingerprint")
	if
		type(entries) ~= "table"
		or type(receiptId) ~= "string"
		or type(receiptFingerprint) ~= "string"
		or type(manifestId) ~= "string"
		or type(manifestFingerprint) ~= "string"
	then
		return nil, "the manifest is not a delivery manifest"
	end
	for _, entry in entries do
		if field(entry, "semanticId") == semanticId then
			local artifactId, digest = field(entry, "artifactId"), field(entry, "digest")
			local reviewId, reviewFingerprint = field(entry, "reviewId"), field(entry, "reviewFingerprint")
			local derivation = field(entry, "derivationFingerprint")
			if
				type(artifactId) ~= "string"
				or type(digest) ~= "string"
				or type(reviewId) ~= "string"
				or type(reviewFingerprint) ~= "string"
				or (derivation ~= nil and type(derivation) ~= "string")
			then
				return nil, "the manifest entry for " .. semanticId .. " is malformed"
			end
			return {
				artifactId = artifactId,
				semanticId = semanticId,
				sha256 = digest,
				receiptId = receiptId,
				receiptFingerprint = receiptFingerprint,
				manifestId = manifestId,
				manifestFingerprint = manifestFingerprint,
				reviewId = reviewId,
				reviewFingerprint = reviewFingerprint,
				derivationFingerprint = if type(derivation) == "string" then derivation else nil,
			},
				""
		end
	end
	return nil, "the manifest delivers no entry for " .. semanticId
end

local function refusalText(text: string): boolean
	local lower = string.lower(text)
	return string.find(lower, "moderat", 1, true) ~= nil
		or string.find(lower, "reject", 1, true) ~= nil
		or string.find(lower, "refus", 1, true) ~= nil
end

local function now(config: Config): number
	return if config.now then config.now() else 0
end

local function exchange(
	config: Config,
	purpose: "create" | "read",
	method: "GET" | "POST",
	path: string,
	body: string?,
	contentType: string?,
	prepared: { [string]: string }?
): Reply
	local send, authenticate = config.send, config.headers
	if send == nil or authenticate == nil then
		return { failure = "unsent", detail = "no transport is configured" }
	end
	local headers: { [string]: string } = {}
	if prepared then
		headers = table.clone(prepared)
	else
		local made, given = pcall(authenticate, purpose)
		if not made or type(given) ~= "table" then
			return { failure = "unsent", detail = "the consumer could not make the request headers" }
		end
		headers = table.clone(given)
	end
	headers["Content-Type"] = contentType or "application/json"
	local request: Request = {
		method = method,
		url = (config.baseUrl or DEFAULT_BASE_URL) .. path,
		headers = headers,
		body = body,
	}
	local ok, reply = pcall(send, request)
	if not ok then
		return { failure = "unknown", detail = redact(tostring(reply), headers) }
	end
	local failure = field(reply, "failure")
	if failure ~= nil then
		return {
			failure = if failure == "unsent" then "unsent" else "unknown",
			detail = redact(tostring(field(reply, "detail")), headers),
		}
	end
	if type(field(reply, "status")) ~= "number" or type(field(reply, "body")) ~= "string" then
		return { failure = "unknown", detail = "the transport returned no readable response" }
	end
	return reply
end

local function decodeBody(config: Config, body: string): { [string]: unknown }?
	local json = config.json
	if json == nil then
		return nil
	end
	local ok, value = pcall(json.decode, body)
	if ok and type(value) == "table" then
		local fields: { [string]: unknown } = {}
		for key, item in value do
			if type(key) == "string" and type(item) ~= "userdata" then
				fields[key] = item
			end
		end
		return fields
	end
	return nil
end

local function statusFailure(reply: Reply): Result?
	if reply.failure then
		return hold("remote_unreachable", "poll", reply.detail)
	end
	local status = reply.status
	local body = reply.body
	if status >= 200 and status < 300 then
		return nil
	end
	local text = "HTTP " .. tostring(status) .. " " .. string.sub(body, 1, 200)
	if status == 401 or status == 403 or refusalText(body) then
		return stop("refused", text)
	end
	if status == 429 then
		return hold("rate_limited", "safe", text)
	end
	return stop("failed", text)
end

local function readFailure(reply: Reply): Result?
	local status = reply.status
	if reply.failure == nil and status ~= nil then
		if status == 429 then
			return hold("rate_limited", "poll", "HTTP 429")
		end
		if status == 408 or status >= 500 then
			return hold("remote_unreachable", "poll", "HTTP " .. tostring(status))
		end
	end
	return statusFailure(reply)
end

local function moderationVerdict(
	info: Info,
	expectedType: string?,
	creator: Creator,
	extra: Extra,
	needVersion: boolean
): Result
	if info.assetId == nil or not creatorMatches(creator, info.creator) then
		return stop("identity", "the asset creator is not the configured creator", extra)
	end
	if expectedType ~= nil and info.assetType ~= expectedType then
		return stop("identity", "the asset type differs from the request", extra)
	end
	extra.assetId = info.assetId
	extra.version = info.version
	extra.moderation = info.moderation
	if info.moderation == "Rejected" then
		return stop("rejected", "moderation rejected the asset", extra)
	end
	if info.moderation == "Approved" then
		if needVersion and (info.version == nil or info.version == "") then
			return stop("identity", "the approved asset has no version", extra)
		end
		return result("approved", "approved", "never", extra)
	end
	return hold("pending", "poll", info.moderation, extra)
end

local function readAsset(config: Config, assetId: string, expectedType: string?, extra: Extra): (Result, boolean)
	local reply = exchange(config, "read", "GET", "assets/" .. assetId, nil, nil)
	local failed = readFailure(reply)
	if failed then
		applyExtra(failed, extra)
		return failed, false
	end
	local body = decodeBody(config, assert(reply.body))
	if body == nil or tostring(body.assetId) ~= assetId then
		return hold("malformed", "poll", "the asset readback is not a matching document", extra), false
	end
	local context = body.creationContext
	if context ~= nil and type(context) ~= "table" then
		return hold("malformed", "poll", "the asset readback carries an invalid creation context", extra), false
	end
	local creator = field(context, "creator")
	local actual: Creator? = nil
	if creator ~= nil then
		if type(creator) ~= "table" then
			return hold("malformed", "poll", "the asset readback carries an invalid creator", extra), false
		end
		local groupId, userId = field(creator, "groupId"), field(creator, "userId")
		for _, id in { groupId, userId } do
			if id ~= nil and type(id) ~= "string" and type(id) ~= "number" then
				return hold("malformed", "poll", "the asset readback carries an invalid creator id", extra), false
			end
		end
		if groupId ~= nil and userId == nil then
			actual = { kind = "group", id = tostring(groupId) }
		elseif userId ~= nil and groupId == nil then
			actual = { kind = "user", id = tostring(userId) }
		end
	end
	local assetType = body.assetType
	local moderation: string? = nil
	if assetType ~= nil and type(assetType) ~= "string" then
		return hold("malformed", "poll", "the asset readback carries an invalid asset type", extra), false
	end
	if body.moderationResult ~= nil then
		if type(body.moderationResult) ~= "table" then
			return hold("malformed", "poll", "the asset readback carries an invalid moderation result", extra), false
		end
		local state = field(body.moderationResult, "moderationState")
		if state ~= nil and type(state) ~= "string" then
			return hold("malformed", "poll", "the asset readback carries an invalid moderation state", extra), false
		end
		moderation = if type(state) == "string" then state else nil
	end
	local info: Info = {
		assetId = assetId,
		creator = actual,
		assetType = if type(assetType) == "string" then assetType else nil,
		version = if type(body.revisionId) == "string" then body.revisionId else nil,
		moderation = moderation,
	}
	return moderationVerdict(info, expectedType, config.creator, extra, true), true
end

local function errorText(json: Json?, value: unknown): string
	local encoded, text = pcall(assert(json).encode, plain(value))
	if encoded and type(text) == "string" then
		return text
	end
	local message = field(value, "message")
	return if type(message) == "string" then message else "the operation ended with an error"
end

local function readOperation(config: Config, operation: string, extra: Extra): (string?, Result?, boolean)
	local reply = exchange(config, "read", "GET", operation, nil, nil)
	local failed = readFailure(reply)
	if failed then
		applyExtra(failed, extra)
		return nil, failed, false
	end
	local body = decodeBody(config, assert(reply.body))
	if body == nil then
		return nil, hold("malformed", "poll", "the operation readback is not a document", extra), false
	end
	if body.error ~= nil then
		local text = errorText(config.json, body.error)
		return nil, stop(if refusalText(text) then "rejected" else "failed", text, extra), true
	end
	if body.done ~= true then
		return nil, hold("pending", "poll", "operation is not done", extra), true
	end
	local found = field(body.response, "assetId")
	local assetId = if type(found) == "string" or type(found) == "number" then tostring(found) else ""
	if string.match(assetId, ASSET_ID) == nil then
		return nil, stop("failed", "the finished operation returned no asset", extra), true
	end
	return assetId, nil, true
end

local function note(record: Record, state: Result)
	record.version = state.version or record.version
	record.moderation = state.moderation or record.moderation
	if state.moderation ~= nil or state.verdict == "stop" or record.verdict == nil then
		record.verdict = state.verdict
		record.reason = state.reason
	end
end

local function readState(config: Config, record: Record): (Result, boolean)
	local extra: Extra = { operation = record.operation, assetId = record.assetId }
	local function read(assetId: string): (Result, boolean)
		local state, answered = readAsset(config, assetId, record.assetType or record.kind, extra)
		if answered then
			note(record, state)
		end
		return state, answered
	end
	if record.assetId ~= nil then
		return read(record.assetId)
	end
	if record.operation == nil then
		return stop("ambiguous", "no operation or asset id is recorded", extra), false
	end
	local found, unfinished, answered = readOperation(config, record.operation, extra)
	if found ~= nil then
		record.assetId = found
		extra.assetId = found
		return read(found)
	end
	local state = unfinished or stop("failed", "the operation returned no asset id", extra)
	if answered then
		note(record, state)
		if state.verdict == "stop" then
			record.attempt = "failed"
		end
	end
	return state, answered
end

local function poll(config: Config, record: Record): (Result, boolean)
	local state, observed = readState(config, record)
	for _ = 2, config.polls or 1 do
		if state.verdict ~= "hold" then
			break
		end
		if config.wait then
			config.wait(config.interval or 0)
		end
		local answered = false
		state, answered = readState(config, record)
		observed = observed or answered
	end
	return state, observed
end

local function load(config: Config, key: string): (Record?, Result?)
	local ok, stored = pcall(config.store.read, key)
	if not ok then
		return nil, stop("unreadable", "the stored record could not be read: " .. tostring(stored))
	end
	return stored, nil
end

local function stands(newest: Record, base: Record): boolean
	return newest.revision == base.revision
		and newest.attempt == base.attempt
		and newest.operation == base.operation
		and newest.assetId == base.assetId
end

local function amend(config: Config, key: string, change: (newest: Record) -> Record?): (Record?, string?)
	for _ = 1, MAX_CHANGES do
		local newest, unread = load(config, key)
		if newest == nil then
			return nil, if unread and unread.detail then unread.detail else "the record is missing from the store"
		end
		local changed = change(copyRecord(newest))
		if changed == nil then
			return copyRecord(newest), nil
		end
		changed.revision = newest.revision
		if same(changed, newest) then
			return changed, nil
		end
		changed.revision = (newest.revision or 1) + 1
		local ok, problem = pcall(config.store.write, key, copyRecord(changed))
		if ok then
			return changed, nil
		end
		local current = load(config, key)
		if current == nil or stands(current, newest) then
			return nil, "the record could not be written: " .. tostring(problem)
		end
	end
	return nil, "other invocations kept changing the record"
end

local function update(config: Config, key: string, base: Record, record: Record): (boolean, Record?, string?)
	local current = true
	local newest, problem = amend(config, key, function(stored)
		current = stands(stored, base)
		return if current then copyRecord(record) else nil
	end)
	return current, newest, problem
end

local function unrecorded(outcome: Result, record: Record, problem: string?, resumable: boolean): Result
	local seen = if outcome.detail then outcome.reason .. " (" .. outcome.detail .. ")" else outcome.reason
	outcome.verdict = if resumable then "hold" else "stop"
	outcome.retry = if resumable then "poll" else "never"
	outcome.detail = ("the service answered %s, but %s"):format(seen, tostring(problem))
	outcome.reason = "unrecorded"
	outcome.record = copyRecord(record)
	return outcome
end

local function matches(value: Record | Duplicate, operation: string?, assetId: string?): boolean
	return (operation ~= nil and value.operation == operation) or (assetId ~= nil and value.assetId == assetId)
end

local function named(value: Record | Duplicate): string
	return if value.assetId then "asset " .. value.assetId else tostring(value.operation)
end

local function doubled(record: Record): boolean
	for _, duplicate in record.duplicates or {} do
		if not duplicate.settled then
			return true
		end
	end
	return false
end

local function knows(record: Record, operation: string?, assetId: string?): boolean
	if matches(record, operation, assetId) then
		return true
	end
	for _, duplicate in record.duplicates or {} do
		if matches(duplicate, operation, assetId) then
			return true
		end
	end
	return false
end

local function forget(record: Record)
	record.verdict, record.reason, record.version, record.moderation = nil, nil, nil, nil
end

local function promote(record: Record): boolean
	local duplicates = record.duplicates
	local first = if duplicates then table.remove(duplicates, 1) else nil
	if duplicates == nil or first == nil then
		return false
	end
	record.operation, record.assetId = first.operation, first.assetId
	record.attempt = "accepted"
	record.duplicates = if #duplicates > 0 then duplicates else nil
	forget(record)
	return true
end

local function identify(config: Config, record: Record)
	local kept: { Duplicate } = {}
	for _, duplicate in record.duplicates or {} do
		local failed = false
		if duplicate.assetId == nil and duplicate.operation ~= nil then
			local found, unfinished, answered = readOperation(config, duplicate.operation, {})
			duplicate.assetId = found
			failed = answered and unfinished ~= nil and unfinished.verdict == "stop"
		end
		local repeated = matches(record, duplicate.operation, duplicate.assetId)
		for _, other in kept do
			repeated = repeated or matches(other, duplicate.operation, duplicate.assetId)
		end
		if not failed and not repeated then
			table.insert(kept, duplicate)
		end
	end
	record.duplicates = if #kept > 0 then kept else nil
end

local function nameless(value: Record | Duplicate): boolean
	return value.operation == nil and value.assetId == nil
end

local function report(record: Record, outcome: Result): Result
	outcome.record = copyRecord(record)
	if not doubled(record) then
		return outcome
	end
	local others: { string } = {}
	for _, duplicate in record.duplicates or {} do
		table.insert(others, named(duplicate))
	end
	local extra: Extra = {
		operation = record.operation,
		assetId = record.assetId,
		version = record.version,
		moderation = record.moderation,
		record = copyRecord(record),
	}
	if nameless(record) then
		return stop(
			"concurrent",
			("the service accepted %s, while another upload of this record has no recorded outcome"):format(
				table.concat(others, ", ")
			),
			extra
		)
	end
	return stop(
		"duplicate",
		("the service holds %s and also %s for this record; call attach with the asset to keep"):format(
			named(record),
			table.concat(others, ", ")
		),
		extra
	)
end

local function overtaken(newest: Record, detail: string): Result
	return report(newest, stop("concurrent", detail, { operation = newest.operation, assetId = newest.assetId }))
end

local function unconfirmed(record: Record): boolean
	return record.attempt == "resolved" and record.moderation == nil
end

local function waiting(record: Record): boolean
	return (record.attempt == "sending" or record.attempt == "started") and nameless(record)
end

local function accept(config: Config, key: string, mine: Record): (Record?, string?)
	return amend(config, key, function(newest)
		if knows(newest, mine.operation, mine.assetId) then
			return nil
		end
		local free = newest.assetId == nil
			and (newest.operation == nil or newest.attempt == "failed" or newest.attempt == "refused")
		if waiting(newest) then
			free = (newest.retries or 0) == (mine.retries or 0)
		end
		if free then
			local record = copyRecord(mine)
			record.retries, record.duplicates = newest.retries, newest.duplicates
			return record
		end
		local duplicates = newest.duplicates or {}
		table.insert(duplicates, { operation = mine.operation, assetId = mine.assetId })
		newest.duplicates = duplicates
		return newest
	end)
end

local function settle(config: Config, key: string, record: Record, read: (Record) -> Result): Result
	local current = copyRecord(record)
	for _ = 1, MAX_READS do
		local base = copyRecord(current)
		local outcome = read(current)
		while current.attempt == "failed" and promote(current) do
			outcome = read(current)
		end
		local stood, newest, problem = update(config, key, base, current)
		if newest == nil then
			return unrecorded(outcome, current, problem, true)
		end
		if stood then
			return report(newest, outcome)
		end
		if not matches(newest, base.operation, base.assetId) then
			if
				nameless(base)
				or knows(newest, base.operation, base.assetId)
				or current.attempt == "failed"
				or unconfirmed(base)
			then
				return overtaken(newest, "another invocation changed the record while the service was read")
			end
			local held, lost = accept(config, key, current)
			if held == nil then
				return unrecorded(outcome, current, lost, false)
			end
			return report(held, outcome)
		end
		current = newest
	end
	return overtaken(current, "other invocations kept changing the record while the service was read")
end

local function pollSettled(config: Config, key: string, record: Record): Result
	return settle(config, key, record, function(current)
		local state = poll(config, current)
		identify(config, current)
		return state
	end)
end

local function release(
	config: Config,
	key: string,
	mine: Record,
	outcome: Result,
	resettle: (config: Config, key: string, record: Record) -> Result
): Result
	local owned, promoted = false, false
	local newest, problem = amend(config, key, function(current)
		owned, promoted = (current.retries or 0) == (mine.retries or 0), false
		if owned and current.attempt == mine.attempt then
			return nil
		end
		owned = owned and waiting(current)
		if not owned then
			return nil
		end
		promoted = promote(current)
		if promoted then
			return current
		end
		return copyRecord(mine)
	end)
	if newest == nil then
		return unrecorded(outcome, mine, problem, false)
	end
	if promoted then
		return resettle(config, key, newest)
	end
	if not owned then
		local seen = if outcome.detail then outcome.reason .. " (" .. outcome.detail .. ")" else outcome.reason
		return overtaken(
			newest,
			("this upload ended as %s and created nothing; another invocation changed the record"):format(seen)
		)
	end
	return report(newest, outcome)
end

local function retryKey(key: string, retry: number): string
	return ("%s_retry_%d"):format(key, retry)
end

local function claimed(retry: number): Result
	return stop(
		"concurrent",
		("another invocation claimed retry %d of this record; "):format(retry)
			.. "if none is running, find out what the service holds and call attach"
	)
end

local function begin(config: Config, key: string, existing: Record?, record: Record): Result?
	local function create(at: string, value: Record): (Result?, boolean)
		local ok, made = pcall(config.store.create, at, value)
		if not ok then
			local detail = "nothing was sent, because the write-ahead record could not be created: " .. tostring(made)
			return hold("unrecorded", "safe", detail), false
		end
		return nil, made == true
	end
	if existing == nil then
		record.revision = 1
		local failed, made = create(key, copyRecord(record))
		if failed == nil and not made then
			return stop("concurrent", "another invocation owns this record")
		end
		return failed
	end
	local retry = (existing.retries or 0) + 1
	record.retries = retry
	record.duplicates = existing.duplicates
	local claim = copyRecord(record)
	claim.attempt = "claim"
	claim.revision = 1
	local failed, made = create(retryKey(key, retry), claim)
	if failed then
		return failed
	end
	if not made then
		return claimed(retry)
	end
	local stood, newest = update(config, key, existing, record)
	if newest == nil then
		return stop("ambiguous", "the write-ahead record could not be updated")
	end
	if not stood then
		return overtaken(newest, "nothing was sent, because another invocation changed the record")
	end
	record.revision = newest.revision
	return nil
end

local function prior(config: Config, key: string, existing: Record): Result?
	if existing.attempt == "claim" then
		return stop("invalid", "this key holds a retry claim; use the key of the record that it belongs to")
	end
	if existing.attempt == "refused" or existing.attempt == "failed" then
		return stop(
			if existing.verdict == "stop" and existing.reason then existing.reason else existing.attempt,
			"an earlier attempt for this record was refused or failed; nothing is sent again",
			{ operation = existing.operation, assetId = existing.assetId, record = existing }
		)
	end
	if existing.assetId ~= nil or existing.operation ~= nil then
		return pollSettled(config, key, copyRecord(existing))
	end
	if existing.attempt ~= "unsent" then
		return stop(
			"ambiguous",
			"an earlier send has no recorded outcome; resolve it with attach before anything is sent",
			{ record = existing }
		)
	end
	return nil
end

local function multipart(
	config: Config,
	request: UploadRequest,
	digest: string,
	format: Format,
	assetType: string
): (string, string)
	local json = assert(config.json)
	local boundary = "generate" .. digest
	local creator = if config.creator.kind == "group"
		then { groupId = config.creator.id }
		else { userId = config.creator.id }
	local envelope = json.encode {
		assetType = assetType,
		displayName = request.name,
		description = request.description or "",
		creationContext = { creator = creator, assetPrivacy = config.privacy or "restricted" },
	}
	local body = table.concat {
		"--",
		boundary,
		'\r\nContent-Disposition: form-data; name="request"\r\nContent-Type: application/json\r\n\r\n',
		envelope,
		"\r\n--",
		boundary,
		'\r\nContent-Disposition: form-data; name="fileContent"; filename="asset.',
		request.format,
		'"\r\nContent-Type: ',
		format.contentType,
		"\r\n\r\n",
		request.bytes,
		"\r\n--",
		boundary,
		"--\r\n",
	}
	return body, "multipart/form-data; boundary=" .. boundary
end

local function validateConfig(config: Config): string?
	if not validCreator(config.creator) then
		return "a group or user creator with a numeric id is required"
	end
	if config.store == nil then
		return "a record store is required"
	end
	return nil
end

local function deliver(config: Config, request: UploadRequest, beforePost: (() -> ())?): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	if config.sha256 == nil or config.json == nil or config.send == nil or config.headers == nil then
		return stop("invalid", "sha256, json, send and headers are required for a file upload")
	end
	local format = FORMATS[request.format]
	if format == nil then
		return stop("invalid", "supported formats are png, wav, mp3, ogg, rbxm, rbxmx, fbx, gltf and glb")
	end
	local assetType = resolveType(format, request.assetType)
	if assetType == nil then
		return stop("invalid", "the asset type is not supported for this format")
	end
	if type(request.name) ~= "string" or request.name == "" or #request.name > 50 then
		return stop("invalid", "the display name must contain 1 to 50 bytes")
	end
	if #request.bytes == 0 or #request.bytes > MAX_BYTES then
		return stop("invalid", "the file must contain 1 to 20,000,000 bytes")
	end
	local digest = config.sha256(request.bytes)
	if request.quarantine then
		local reason = quarantineRefusal(request.quarantine, request.bytes, digest)
		if reason then
			return stop("quarantined", reason)
		end
	end
	local unreviewed = reviewRefusal(request.review, digest)
	if unreviewed then
		return stop("unreviewed", unreviewed)
	end
	local unlinked = provenanceRefusal(request.provenance, digest)
	if unlinked then
		return stop("invalid", unlinked)
	end
	local key = recordKey(format, digest, assetType)
	local existing, unreadable = load(config, key)
	if unreadable then
		return unreadable
	end
	if existing then
		if
			existing.sha256 ~= digest
			or not creatorMatches(config.creator, existing.creator)
			or existing.assetType ~= assetType
		then
			return stop("identity", "the stored record names different bytes, creator or type")
		end
		local settled = prior(config, key, existing)
		if settled then
			return settled
		end
	end
	if beforePost then
		beforePost()
	end
	local evidence: Authority? = nil
	if config.authorize then
		local granted, reason = config.authorize(key)
		if granted == nil then
			return stop("not_authorized", reason or "authorization refused")
		end
		if type(granted) ~= "table" then
			return stop("not_authorized", "authorize must return a table of evidence, or nil and a reason")
		end
		evidence = granted
	end
	local record: Record = {
		source = request.label,
		sha256 = digest,
		byteCount = #request.bytes,
		assetType = assetType,
		displayName = request.name,
		description = request.description or "",
		creator = table.clone(config.creator),
		privacy = config.privacy or "restricted",
		review = { by = request.review.by, verdict = request.review.verdict, shows = request.review.shows },
		authority = evidence,
		provenance = if request.provenance then table.clone(request.provenance) else nil,
		startedAt = now(config),
		attempt = "sending",
	}
	local body, contentType = multipart(config, request, digest, format, assetType)
	local headers = config.headers "create"
	local refusal = begin(config, key, existing, record)
	if refusal then
		return refusal
	end
	local reply = exchange(config, "create", "POST", "assets", body, contentType, headers)
	local failure = reply.failure
	if failure == "unsent" then
		record.attempt = "unsent"
		return release(config, key, record, hold("remote_unreachable", "safe", reply.detail), pollSettled)
	end
	if failure == "unknown" then
		return stop("ambiguous", reply.detail, { record = copyRecord(record) })
	end
	local status = reply.status
	if type(status) ~= "number" or type(reply.body) ~= "string" then
		return stop("ambiguous", "the create call returned no readable response", { record = copyRecord(record) })
	end
	if status >= 200 and status < 300 then
		local decoded = decodeBody(config, assert(reply.body))
		local operation = decoded and decoded.path
		if type(operation) ~= "string" or string.match(operation, OPERATION) == nil then
			return stop("ambiguous", "the create call returned no operation", { record = copyRecord(record) })
		end
		record.operation = operation
		record.attempt = "accepted"
		local held, problem = accept(config, key, record)
		if held == nil then
			return stop(
				"unrecorded",
				("the service accepted the upload as %s, but %s; call attach with that operation"):format(
					operation,
					tostring(problem)
				),
				{ operation = operation, record = copyRecord(record) }
			)
		end
		return pollSettled(config, key, held)
	end
	if status == 429 then
		record.attempt = "unsent"
		return release(config, key, record, hold("rate_limited", "safe", "HTTP 429"), pollSettled)
	end
	if status == 408 or status >= 500 then
		return stop(
			"ambiguous",
			"HTTP " .. tostring(status) .. "; the server may have created the asset",
			{ record = copyRecord(record) }
		)
	end
	local refused = assert(statusFailure(reply))
	record.attempt = if refused.reason == "refused" then "refused" else "failed"
	return release(config, key, record, refused, pollSettled)
end

local function upload(config: Config, request: UploadRequest): Result
	return deliver(config, request, nil)
end

local function resume(config: Config, key: string): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local stored, unreadable = load(config, key)
	if unreadable then
		return unreadable
	end
	if stored == nil then
		return stop("invalid", "no record exists for this key")
	end
	if stored.creator ~= nil and not creatorMatches(config.creator, stored.creator) then
		return stop("identity", "the stored record names a different creator", { record = stored })
	end
	local settled = prior(config, key, stored)
	if settled then
		return settled
	end
	local retry = (stored.retries or 0) + 1
	local claim, unread = load(config, retryKey(key, retry))
	if unread then
		return unread
	end
	if claim then
		local owned = claimed(retry)
		owned.record = stored
		return owned
	end
	return hold("unsent", "safe", "nothing was created for this record; it can be sent", { record = stored })
end

local function reopen(config: Config, key: string, stored: Record, statement: string): Result
	local record = copyRecord(stored)
	local promoted = promote(record)
	if not promoted then
		record.attempt = "unsent"
		record.operation, record.assetId = nil, nil
		forget(record)
		record.reason = statement
		local retry = (record.retries or 0) + 1
		local claim, unread = load(config, retryKey(key, retry))
		if unread then
			return unread
		end
		if claim then
			record.retries = retry
		end
	end
	local outcome = if promoted
		then hold("pending", "poll", "the service holds " .. named(record) .. " for this record", {
			operation = record.operation,
			assetId = record.assetId,
		})
		else hold("unsent", "safe", statement)
	local stood, newest, problem = update(config, key, stored, record)
	if newest == nil then
		return unrecorded(outcome, record, problem, true)
	end
	if not stood then
		return overtaken(newest, "the record changed after it was read, so nothing was reopened; read it again")
	end
	if promoted and config.send ~= nil then
		return pollSettled(config, key, newest)
	end
	return report(newest, outcome)
end

local function choose(record: Record, assetId: string)
	local kept: { Duplicate } = {}
	for _, duplicate in record.duplicates or {} do
		if duplicate.assetId == assetId and record.assetId ~= assetId then
			duplicate.operation, record.operation = record.operation, duplicate.operation
			duplicate.assetId, record.assetId = record.assetId, assetId
		end
		if not nameless(duplicate) then
			duplicate.settled = if duplicate.assetId ~= nil then true else nil
			table.insert(kept, duplicate)
		end
	end
	record.duplicates = if #kept > 0 then kept else nil
end

local function nativeReadback(host: NativeHost, assetId: string, kind: string, creator: Creator): (Result, boolean)
	local ok, info = pcall(host.readback, assetId)
	if not ok then
		return hold("remote_unreachable", "poll", tostring(info), { assetId = assetId }), false
	end
	if type(info) ~= "table" then
		return hold("malformed", "poll", "the readback is not a record", { assetId = assetId }), false
	end
	if info.assetId == nil or tostring(info.assetId) ~= assetId then
		return stop("identity", "the readback names a different asset", { assetId = assetId }), false
	end
	return moderationVerdict(info, kind, creator, { assetId = assetId }, false), true
end

local function nativeRead(config: Config, host: NativeHost, record: Record, kind: string): (Result, boolean)
	if record.assetId == nil then
		return stop("ambiguous", "no asset id is recorded"), false
	end
	local state, observed = nativeReadback(host, record.assetId, kind, config.creator)
	if observed then
		note(record, state)
	end
	return state, observed
end

local function nativeSettle(config: Config, host: NativeHost, key: string, record: Record, kind: string): Result
	return settle(config, key, record, function(current)
		local state = nativeRead(config, host, current, kind)
		return state
	end)
end

local function attach(config: Config, key: string, reference: Reference, host: NativeHost?): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local stored, unreadable = load(config, key)
	if unreadable then
		return unreadable
	end
	if stored == nil or stored.attempt == "claim" then
		return stop("invalid", "no record exists for this key")
	end
	if stored.creator ~= nil and not creatorMatches(config.creator, stored.creator) then
		return stop("identity", "the stored record names a different creator", { record = stored })
	end
	local open = unconfirmed(stored) and reference.absent == nil
	local ended = stored.attempt == "refused" or stored.attempt == "failed"
	local settled = stored.assetId ~= nil and not open
	local operating = stored.operation ~= nil and not open and not ended
	local operation, assetId, absent = reference.operation, reference.assetId, reference.absent
	local choosing = assetId ~= nil and doubled(stored) and knows(stored, nil, assetId)
	if not choosing and (settled or (operating and assetId == nil)) then
		return stop(
			"invalid",
			("the record already holds %s, so nothing was attached"):format(named(stored)),
			{ record = stored }
		)
	end
	if absent ~= nil then
		if type(absent) ~= "string" or #absent < 8 or operation ~= nil or assetId ~= nil then
			return stop("invalid", "absent takes only a statement of how you know that the service holds no asset")
		end
		return reopen(config, key, stored, absent)
	end
	local record = copyRecord(stored)
	if operation ~= nil and string.match(operation, OPERATION) then
		record.operation, record.assetId = operation, nil
	elseif assetId ~= nil and string.match(assetId, ASSET_ID) then
		if choosing then
			choose(record, assetId)
		end
		record.assetId = assetId
	else
		return stop("invalid", "an operation path or numeric asset id is required")
	end
	local kind = record.kind
	local reader = if kind ~= nil and record.operation == nil then host else nil
	if reader == nil and (config.send == nil or config.headers == nil) then
		return stop(
			"invalid",
			if stored.kind == nil
				then "attach reads the reference back before it records it, so send and headers are required"
				else "attach reads the asset back before it records it: pass the native host, or set send and headers",
			{ record = stored }
		)
	end
	record.attempt = "resolved"
	forget(record)
	local state: Result, observed: boolean
	if reader ~= nil and kind ~= nil then
		state, observed = nativeRead(config, reader, record, kind)
	else
		state, observed = poll(config, record)
	end
	if not observed or state.reason == "identity" then
		state.record = copyRecord(stored)
		return state
	end
	while record.attempt == "failed" and promote(record) do
		state = poll(config, record)
	end
	identify(config, record)
	local stood, newest, problem = update(config, key, stored, record)
	if newest == nil then
		return unrecorded(state, record, problem, true)
	end
	if stood then
		return report(newest, state)
	end
	if matches(newest, record.operation, record.assetId) then
		return if reader ~= nil and kind ~= nil
			then nativeSettle(config, reader, key, newest, kind)
			else pollSettled(config, key, newest)
	end
	return overtaken(newest, "the record changed while the reference was read, so it was not attached; read it again")
end

local function status(config: Config, reference: string, expectedType: string?): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local extra: Extra = {}
	local assetId = reference
	if string.match(reference, OPERATION) then
		extra.operation = reference
		local found, pending = readOperation(config, reference, extra)
		if pending then
			return pending
		end
		if found == nil then
			return stop("ambiguous", "the operation returned no asset id", extra)
		end
		assetId = found
	end
	if string.match(assetId, ASSET_ID) == nil then
		return stop("invalid", "expected an asset id or operations/<id>")
	end
	local state = readAsset(config, assetId, expectedType, extra)
	return state
end

local function queue(config: Config, items: { Item }, options: QueueOptions?): QueueResult
	local opts: QueueOptions = options or {}
	local rows: { Row } = {}
	local lastPost: number? = nil
	local function record(name: string, outcome: Result?, reason: string, verdict: Verdict)
		local row: Row = {
			name = name,
			operation = if outcome and outcome.operation then outcome.operation else "",
			assetId = if outcome and outcome.assetId then outcome.assetId else "",
			verdict = verdict,
			state = if outcome and outcome.moderation then outcome.moderation else reason,
		}
		table.insert(rows, row)
		if opts.log then
			opts.log(row)
		end
	end
	local function beforePost()
		if lastPost ~= nil and opts.spacing and config.wait then
			local remaining = opts.spacing - (now(config) - lastPost)
			if remaining > 0 then
				config.wait(remaining)
			end
		end
		lastPost = now(config)
	end
	for _, item in items do
		local request, reason, detail = item.prepare()
		if request == nil then
			record(item.name, nil, reason or "invalid", "stop")
			return { verdict = "stop", reason = reason or "invalid", name = item.name, detail = detail, rows = rows }
		end
		local outcome = deliver(config, request, beforePost)
		record(item.name, outcome, outcome.reason, outcome.verdict)
		if outcome.verdict ~= "approved" then
			return {
				verdict = outcome.verdict,
				reason = outcome.reason,
				name = item.name,
				detail = outcome.detail,
				rows = rows,
			}
		end
	end
	return { verdict = "approved", reason = "approved", rows = rows }
end

export type AttributeInstance = {
	GetAttribute: (self: AttributeInstance, name: string) -> unknown,
	SetAttribute: (self: AttributeInstance, name: string, value: string) -> (),
}

export type AttributeJson = {
	JSONEncode: (self: AttributeJson, value: Record) -> string,
	JSONDecode: (self: AttributeJson, text: string) -> Record,
}

local function attributeName(key: string): string
	if string.find(key, "^[%w%.%-_/]*$") ~= nil then
		return key .. "Record"
	end
	local encoded = string.gsub(key, "[^%w%.%-_]", function(character: string): string
		return ("/%02X"):format(string.byte(character))
	end)
	return encoded .. "RecordKey"
end

local function attributeStore(instance: AttributeInstance, http: AttributeJson): Store
	return {
		read = function(key)
			local text = instance:GetAttribute(attributeName(key))
			return if type(text) == "string" then http:JSONDecode(text) else nil
		end,
		create = function(key, record)
			if instance:GetAttribute(attributeName(key)) ~= nil then
				return false
			end
			instance:SetAttribute(attributeName(key), http:JSONEncode(record))
			return true
		end,
		write = function(key, record)
			instance:SetAttribute(attributeName(key), http:JSONEncode(record))
		end,
	}
end

local function nativeSave(config: Config, host: NativeHost, request: NativeRequest): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local unreviewed = reviewRefusal(request.review, nil)
	if unreviewed then
		return stop("unreviewed", unreviewed)
	end
	local unlinked = provenanceRefusal(request.provenance, nil)
	if unlinked then
		return stop("invalid", unlinked)
	end
	local key = request.key
	local existing, unreadable = load(config, key)
	if unreadable then
		return unreadable
	end
	if existing then
		if existing.kind ~= request.kind or not creatorMatches(config.creator, existing.creator) then
			return stop("identity", "the stored record names a different kind or creator")
		end
		if existing.attempt == "claim" then
			return stop("invalid", "this key holds a retry claim; use the key of the record that it belongs to")
		end
		if existing.assetId ~= nil then
			return nativeSettle(config, host, key, copyRecord(existing), request.kind)
		end
		if existing.attempt ~= "unsent" then
			return stop(
				"ambiguous",
				"an earlier save has no recorded asset id; resolve it with attach before anything is sent",
				{ record = existing }
			)
		end
	end
	if host.inspect then
		local ok, detail = host.inspect(request.object)
		if not ok then
			return stop("inspection", detail or "inspection refused the object")
		end
	end
	local record: Record = {
		kind = request.kind,
		displayName = request.name,
		creator = table.clone(config.creator),
		review = { by = request.review.by, verdict = request.review.verdict, shows = request.review.shows },
		identity = if request.identity then table.clone(request.identity) else nil,
		provenance = if request.provenance then table.clone(request.provenance) else nil,
		startedAt = now(config),
		attempt = "started",
	}
	local refusal = begin(config, key, existing, record)
	if refusal then
		return refusal
	end
	local ok, created =
		pcall(host.create, request.object, request.kind, { creator = table.clone(config.creator), name = request.name })
	if not ok then
		return stop("ambiguous", tostring(created), { record = copyRecord(record) })
	end
	local answer, given = field(created, "result"), tostring(field(created, "assetId"))
	if answer == nil then
		return stop("ambiguous", "the save returned no result", { record = copyRecord(record) })
	end
	local assetId = if string.match(given, ASSET_ID) then given else nil
	if assetId ~= nil then
		record.assetId = assetId
	end
	local function keep(outcome: Result): Result
		local held, problem = accept(config, key, record)
		if held == nil then
			return unrecorded(outcome, record, problem, false)
		end
		if held.assetId ~= assetId then
			return nativeSettle(config, host, key, held, request.kind)
		end
		return report(held, outcome)
	end
	if answer ~= "Success" then
		record.attempt = tostring(answer)
		local failed = stop("failed", tostring(answer), { assetId = assetId })
		if assetId ~= nil then
			return keep(failed)
		end
		return release(config, key, record, failed, function(_, _, held)
			return nativeSettle(config, host, key, held, request.kind)
		end)
	end
	if assetId == nil then
		return stop("ambiguous", "the save reported success without a usable asset id", { record = copyRecord(record) })
	end
	record.attempt = "saved"
	if created.warnings and #created.warnings > 0 then
		record.verdict, record.reason = "stop", "warning"
		return keep(stop("warning", table.concat(created.warnings, "; "), { assetId = assetId }))
	end
	local held, problem = accept(config, key, record)
	if held == nil then
		return stop(
			"unrecorded",
			("the service saved asset %s, but %s; call attach with that asset"):format(assetId, tostring(problem)),
			{ assetId = assetId, record = copyRecord(record) }
		)
	end
	return nativeSettle(config, host, key, held, request.kind)
end

local function nativeAdopt(
	config: Config,
	host: NativeHost,
	key: string,
	assetId: string,
	review: Review,
	kind: string,
	provenance: Provenance?
): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local unreviewed = reviewRefusal(review, nil)
	if unreviewed then
		return stop("unreviewed", unreviewed)
	end
	local unlinked = provenanceRefusal(provenance, nil)
	if unlinked then
		return stop("invalid", unlinked)
	end
	if type(key) ~= "string" or key == "" then
		return stop("invalid", "a record key is required")
	end
	if type(kind) ~= "string" or kind == "" then
		return stop("invalid", "the expected asset kind is required")
	end
	if type(assetId) ~= "string" or string.match(assetId, ASSET_ID) == nil then
		return stop("invalid", "a numeric asset id is required")
	end
	local existing, unreadable = load(config, key)
	if unreadable then
		return unreadable
	end
	if existing then
		if
			existing.assetId ~= assetId
			or existing.kind ~= kind
			or not creatorMatches(config.creator, existing.creator)
		then
			return stop("identity", "the stored record names a different asset, kind or creator", { record = existing })
		end
		return nativeSettle(config, host, key, copyRecord(existing), kind)
	end
	local state, observed = nativeReadback(host, assetId, kind, config.creator)
	if not observed or state.reason == "identity" then
		return state
	end
	local record: Record = {
		kind = kind,
		creator = table.clone(config.creator),
		review = { by = review.by, verdict = review.verdict, shows = review.shows },
		provenance = if provenance then table.clone(provenance) else nil,
		startedAt = now(config),
		attempt = "adopted",
		assetId = assetId,
		version = state.version,
		moderation = state.moderation,
		verdict = state.verdict,
		reason = state.reason,
	}
	local refusal = begin(config, key, nil, record)
	if refusal then
		return refusal
	end
	state.record = copyRecord(record)
	return state
end

local function nativeRecords(store: Store, keys: { string }): NativeExport
	local records: { NativeEntry } = {}
	local missing: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, key in keys do
		if not seen[key] then
			seen[key] = true
			local record = store.read(key)
			if record then
				table.insert(records, { key = key, record = copyRecord(record) })
			else
				table.insert(missing, key)
			end
		end
	end
	return { records = records, missing = missing }
end

return table.freeze {
	quarantineRefusal = quarantineRefusal,
	reviewRefusal = reviewRefusal,
	upload = upload,
	provenance = provenanceOf,
	key = storeKey,
	status = status,
	resume = resume,
	attach = attach,
	plain = plain,
	queue = queue,
	native = table.freeze {
		save = nativeSave,
		adopt = nativeAdopt,
		records = nativeRecords,
		attributeStore = attributeStore,
	},
}
