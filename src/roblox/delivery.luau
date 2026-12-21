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
}

export type Store = {
	read: (key: string) -> Record?,
	create: (key: string, record: Record) -> boolean,
	write: (key: string, record: Record) -> (),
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

export type UploadRequest = {
	label: string,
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
	return result
end

local function redact(text: string, secrets: { [string]: string }?): string
	if secrets then
		for _, secret in secrets do
			if #secret >= 6 then
				local from = 1
				while true do
					local first, last = string.find(text, secret, from, true)
					if first == nil or last == nil then
						break
					end
					text = string.sub(text, 1, first - 1) .. "[redacted]" .. string.sub(text, last + 1)
					from = first + #"[redacted]"
				end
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
	contentType: string?
): (Reply, { [string]: string }?)
	local send = config.send
	if send == nil or config.headers == nil then
		return { failure = "unsent", detail = "no transport is configured" }, nil
	end
	local headers = table.clone(config.headers(purpose))
	headers["Content-Type"] = contentType or "application/json"
	local request: Request = {
		method = method,
		url = (config.baseUrl or DEFAULT_BASE_URL) .. path,
		headers = headers,
		body = body,
	}
	local ok, reply = pcall(send, request)
	if not ok then
		return { failure = "unknown", detail = redact(tostring(reply), headers) }, headers
	end
	if type(reply) == "table" and reply.failure then
		reply.detail = redact(tostring(reply.detail), headers)
	end
	return reply, headers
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
			if type(key) == "string" then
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

local function readAsset(config: Config, assetId: string, expectedType: string?, extra: Extra): Result
	local reply = exchange(config, "read", "GET", "assets/" .. assetId, nil, nil)
	local failed = statusFailure(reply)
	if failed then
		applyExtra(failed, extra)
		return failed
	end
	local body = decodeBody(config, assert(reply.body))
	if body == nil or tostring(body.assetId) ~= assetId then
		return hold("malformed", "poll", "the asset readback is not a matching document", extra)
	end
	local context = body.creationContext
	if context ~= nil and type(context) ~= "table" then
		return hold("malformed", "poll", "the asset readback carries an invalid creation context", extra)
	end
	local creator = field(context, "creator")
	local actual: Creator? = nil
	if creator ~= nil then
		if type(creator) ~= "table" then
			return hold("malformed", "poll", "the asset readback carries an invalid creator", extra)
		end
		local groupId, userId = field(creator, "groupId"), field(creator, "userId")
		for _, id in { groupId, userId } do
			if id ~= nil and type(id) ~= "string" and type(id) ~= "number" then
				return hold("malformed", "poll", "the asset readback carries an invalid creator id", extra)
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
		return hold("malformed", "poll", "the asset readback carries an invalid asset type", extra)
	end
	if body.moderationResult ~= nil then
		if type(body.moderationResult) ~= "table" then
			return hold("malformed", "poll", "the asset readback carries an invalid moderation result", extra)
		end
		local state = field(body.moderationResult, "moderationState")
		if state ~= nil and type(state) ~= "string" then
			return hold("malformed", "poll", "the asset readback carries an invalid moderation state", extra)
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
	return moderationVerdict(info, expectedType, config.creator, extra, true)
end

local function readOperation(config: Config, operation: string, extra: Extra): (string?, Result?)
	local reply = exchange(config, "read", "GET", operation, nil, nil)
	local failed = statusFailure(reply)
	if failed then
		applyExtra(failed, extra)
		return nil, failed
	end
	local body = decodeBody(config, assert(reply.body))
	if body == nil then
		return nil, hold("malformed", "poll", "the operation readback is not a document", extra)
	end
	if body.error ~= nil then
		local text = if config.json then config.json.encode(body.error) else tostring(body.error)
		if refusalText(text) then
			return nil, stop("rejected", text, extra)
		end
		return nil, stop("failed", text, extra)
	end
	if body.done ~= true then
		return nil, hold("pending", "poll", "operation is not done", extra)
	end
	local response = body.response
	local assetId = field(response, "assetId")
	if type(response) ~= "table" or assetId == nil then
		return nil, stop("failed", "the finished operation returned no asset", extra)
	end
	return tostring(assetId), nil
end

local function readState(config: Config, record: Record): Result
	local extra: Extra = { operation = record.operation }
	local assetId = record.assetId
	if assetId == nil then
		if record.operation == nil then
			return stop("ambiguous", "no operation or asset id is recorded", extra)
		end
		local found, pending = readOperation(config, record.operation, extra)
		if pending then
			return pending
		end
		assetId = found
		record.assetId = found
	end
	if type(assetId) ~= "string" then
		return stop("ambiguous", "the operation returned no asset id", extra)
	end
	local state = readAsset(config, assetId, record.assetType, extra)
	if state.version ~= nil then
		record.version = state.version
	end
	if state.moderation ~= nil then
		record.moderation = state.moderation
	end
	return state
end

local function pollSettled(config: Config, key: string, record: Record): Result
	local polls = config.polls or 1
	local interval = config.interval or 0
	local state = readState(config, record)
	for _ = 2, polls do
		if state.verdict ~= "hold" then
			break
		end
		if config.wait then
			config.wait(interval)
		end
		state = readState(config, record)
	end
	record.verdict = state.verdict
	record.reason = state.reason
	config.store.write(key, copyRecord(record))
	state.record = copyRecord(record)
	return state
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
	local unreviewed = reviewRefusal(request.review, digest)
	if unreviewed then
		return stop("unreviewed", unreviewed)
	end
	local unlinked = provenanceRefusal(request.provenance, digest)
	if unlinked then
		return stop("invalid", unlinked)
	end
	local key = recordKey(format, digest, assetType)
	local existing = config.store.read(key)
	if existing then
		if
			existing.sha256 ~= digest
			or not creatorMatches(config.creator, existing.creator)
			or existing.assetType ~= assetType
		then
			return stop("identity", "the stored record names different bytes, creator or type")
		end
		if existing.attempt == "refused" or existing.attempt == "failed" then
			return stop(
				existing.attempt,
				"an earlier attempt for these bytes was refused; nothing is sent again",
				{ record = existing }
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
	if existing then
		if not pcall(config.store.write, key, copyRecord(record)) then
			return stop("ambiguous", "the write-ahead record could not be updated")
		end
	elseif not config.store.create(key, copyRecord(record)) then
		return stop("concurrent", "another invocation owns these bytes")
	end
	local body, contentType = multipart(config, request, digest, format, assetType)
	local reply = exchange(config, "create", "POST", "assets", body, contentType)
	local failure = reply.failure
	if failure == "unsent" then
		record.attempt = "unsent"
		config.store.write(key, copyRecord(record))
		return hold("remote_unreachable", "safe", reply.detail, { record = copyRecord(record) })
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
		if type(operation) ~= "string" or string.match(operation, "^operations/[%x%-]+$") == nil then
			return stop("ambiguous", "the create call returned no operation", { record = copyRecord(record) })
		end
		record.operation = operation
		record.attempt = "accepted"
		config.store.write(key, copyRecord(record))
		return pollSettled(config, key, record)
	end
	if status == 429 then
		record.attempt = "unsent"
		config.store.write(key, copyRecord(record))
		return hold("rate_limited", "safe", "HTTP 429", { record = copyRecord(record) })
	end
	if status >= 500 then
		return stop(
			"ambiguous",
			"HTTP " .. tostring(status) .. "; the server may have created the asset",
			{ record = copyRecord(record) }
		)
	end
	local refused = assert(statusFailure(reply))
	record.attempt = if refused.reason == "refused" then "refused" else "failed"
	config.store.write(key, copyRecord(record))
	refused.record = copyRecord(record)
	return refused
end

local function upload(config: Config, request: UploadRequest): Result
	return deliver(config, request, nil)
end

local function attach(config: Config, key: string, reference: { operation: string?, assetId: string? }): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local stored = config.store.read(key)
	if stored == nil then
		return stop("invalid", "no record exists for this key")
	end
	local record = copyRecord(stored)
	if record.assetId ~= nil or record.operation ~= nil then
		return stop("invalid", "the record already has an outcome")
	end
	if reference.operation ~= nil and string.match(reference.operation, "^operations/[%x%-]+$") then
		record.operation = reference.operation
	elseif reference.assetId ~= nil and string.match(reference.assetId, "^[1-9]%d*$") then
		record.assetId = reference.assetId
	else
		return stop("invalid", "an operation path or numeric asset id is required")
	end
	record.attempt = "resolved"
	config.store.write(key, copyRecord(record))
	return pollSettled(config, key, record)
end

local function nativeAttach(config: Config, key: string, assetId: string): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local stored = config.store.read(key)
	if stored == nil or stored.assetId ~= nil then
		return stop("invalid", "an unresolved record is required")
	end
	if string.match(assetId, "^[1-9]%d*$") == nil then
		return stop("invalid", "a numeric asset id is required")
	end
	local record = copyRecord(stored)
	record.assetId = assetId
	record.attempt = "resolved"
	config.store.write(key, copyRecord(record))
	return hold(
		"pending",
		"poll",
		"save again to read back the attached asset",
		{ assetId = assetId, record = copyRecord(record) }
	)
end

local function status(config: Config, reference: string, expectedType: string?): Result
	local invalid = validateConfig(config)
	if invalid then
		return stop("invalid", invalid)
	end
	local extra: Extra = {}
	local assetId = reference
	if string.match(reference, "^operations/[%x%-]+$") then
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
	if string.match(assetId, "^[1-9]%d*$") == nil then
		return stop("invalid", "expected an asset id or operations/<id>")
	end
	return readAsset(config, assetId, expectedType, extra)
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

local function attributeStore(instance: AttributeInstance, http: AttributeJson): Store
	return {
		read = function(key)
			local text = instance:GetAttribute(key .. "Record")
			return if type(text) == "string" then http:JSONDecode(text) else nil
		end,
		create = function(key, record)
			if instance:GetAttribute(key .. "Record") ~= nil then
				return false
			end
			instance:SetAttribute(key .. "Record", http:JSONEncode(record))
			return true
		end,
		write = function(key, record)
			instance:SetAttribute(key .. "Record", http:JSONEncode(record))
		end,
	}
end

local function nativeReadback(host: NativeHost, assetId: string, kind: string, creator: Creator): Result
	local ok, info = pcall(host.readback, assetId)
	if not ok then
		return hold("remote_unreachable", "poll", tostring(info), { assetId = assetId })
	end
	return moderationVerdict(info, kind, creator, {}, false)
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
	local existing = config.store.read(key)
	if existing then
		if existing.kind ~= request.kind or not creatorMatches(config.creator, existing.creator) then
			return stop("identity", "the stored record names a different kind or creator")
		end
		if existing.assetId ~= nil then
			local record = copyRecord(existing)
			local state = nativeReadback(host, existing.assetId, request.kind, config.creator)
			record.moderation = state.moderation or record.moderation
			record.version = state.version or record.version
			config.store.write(key, copyRecord(record))
			state.record = copyRecord(record)
			return state
		end
		return stop(
			"ambiguous",
			"an earlier save has no recorded asset id; resolve it with attach before anything is sent",
			{ record = existing }
		)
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
	if not config.store.create(key, copyRecord(record)) then
		return stop("concurrent", "another invocation owns this key")
	end
	local ok, created =
		pcall(host.create, request.object, request.kind, { creator = table.clone(config.creator), name = request.name })
	if not ok then
		return stop("ambiguous", tostring(created), { record = copyRecord(record) })
	end
	local assetId = if created.assetId ~= nil and string.match(tostring(created.assetId), "^[1-9]%d*$")
		then tostring(created.assetId)
		else nil
	if assetId ~= nil then
		record.assetId = assetId
	end
	if created.result ~= "Success" then
		record.attempt = tostring(created.result)
		config.store.write(key, copyRecord(record))
		return stop("failed", tostring(created.result), { record = copyRecord(record), assetId = assetId })
	end
	if assetId == nil then
		return stop("ambiguous", "the save reported success without a usable asset id", { record = copyRecord(record) })
	end
	record.attempt = "saved"
	config.store.write(key, copyRecord(record))
	if created.warnings and #created.warnings > 0 then
		return stop("warning", table.concat(created.warnings, "; "), { record = copyRecord(record), assetId = assetId })
	end
	local state = nativeReadback(host, assetId, request.kind, config.creator)
	record.moderation = state.moderation
	record.version = state.version
	config.store.write(key, copyRecord(record))
	state.record = copyRecord(record)
	return state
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
	if type(assetId) ~= "string" or string.match(assetId, "^[1-9]%d*$") == nil then
		return stop("invalid", "a numeric asset id is required")
	end
	local existing = config.store.read(key)
	if existing then
		if
			existing.assetId ~= assetId
			or existing.kind ~= kind
			or not creatorMatches(config.creator, existing.creator)
		then
			return stop("identity", "the stored record names a different asset, kind or creator", { record = existing })
		end
		local record = copyRecord(existing)
		local state = nativeReadback(host, assetId, kind, config.creator)
		record.moderation = state.moderation or record.moderation
		record.version = state.version or record.version
		config.store.write(key, copyRecord(record))
		state.record = copyRecord(record)
		return state
	end
	local ok, info = pcall(host.readback, assetId)
	if not ok then
		return hold("remote_unreachable", "poll", tostring(info), { assetId = assetId })
	end
	if info.assetId == nil or tostring(info.assetId) ~= assetId then
		return stop("identity", "the readback names a different asset", { assetId = assetId })
	end
	local state = moderationVerdict(info, kind, config.creator, {}, false)
	if state.reason == "identity" then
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
	if not config.store.create(key, copyRecord(record)) then
		return stop("concurrent", "another invocation owns this key")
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
	upload = upload,
	provenance = provenanceOf,
	key = storeKey,
	status = status,
	attach = attach,
	queue = queue,
	native = table.freeze {
		save = nativeSave,
		adopt = nativeAdopt,
		attach = nativeAttach,
		records = nativeRecords,
		attributeStore = attributeStore,
	},
}
