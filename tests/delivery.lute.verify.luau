--!strict

local fs = require "@std/fs"
local Lute = require "@verify/src/lute"
local Roblox = require "../src/roblox"
local Wire = require "../src/roblox/wire"
local Test = require "./harness"
local Fixture = require "./fixtures/delivery"
local sha256 = require "./fixtures/sha256"

type Rig = Fixture.Rig
type Replies = { Fixture.Scripted }
type Expected = Fixture.Expected
type Upload = Roblox.DeliveryUpload
type Authority = Roblox.DeliveryAuthority

local describe, it, expect = Test.describe, Test.it, Test.expect
local Delivery, field = Roblox.delivery, Wire.field
local resume = require("../src/roblox/delivery").resume
local BYTES, DIGEST, GROUP, NONE = Fixture.BYTES, Fixture.DIGEST, Fixture.GROUP, Fixture.NONE
local rig, http, ok, readback, completed = Fixture.rig, Fixture.http, Fixture.ok, Fixture.readback, Fixture.completed
local request, envelope, matches = Fixture.upload, Fixture.envelope, Fixture.matches

local PENDING: Replies = { Fixture.created, Fixture.running }
local SETTLED: Replies = { Fixture.done, readback "Image" }

local function case(name: string, run: (Rig) -> (), creator: Roblox.DeliveryCreator?, polls: number?)
	it(name, function() run(rig(creator, polls)) end)
end

local function uploads(r: Rig, replies: Replies, expected: Expected, value: Upload?): Roblox.DeliveryResult
	r.push(replies)
	local upload = value or request()
	local outcome = Delivery.upload(r.config, upload)
	local key = Delivery.key(upload.format, sha256(upload.bytes), upload.assetType) or DIGEST
	Fixture.expectOutcome(r, key, outcome, expected)
	return outcome
end

local function single(name: string, replies: Replies, expected: Expected, value: Upload?)
	case(name, function(r) uploads(r, replies, expected, value) end)
end

local function attaches(r: Rig, replies: Replies, reference: Roblox.DeliveryReference, expected: Expected, key: string?)
	r.push(replies)
	local held = key or DIGEST
	Fixture.expectOutcome(r, held, Delivery.attach(r.config, held, reference), expected)
end

local function resumes(r: Rig, replies: Replies, expected: Expected)
	r.push(replies)
	Fixture.expectOutcome(r, DIGEST, resume(r.config, DIGEST), expected)
end

local function instance(format: string, assetType: string?): Upload
	local value = request()
	value.label, value.format, value.assetType = "models/fixture.rbxm", format, assetType
	return value
end

describe("file upload", function()
	it("loads the standalone delivery source with no package dependencies", function()
		local root = "src/roblox/delivery/"
		for _, entry in fs.listDirectory(root) do
			local pattern = if entry.name == "init.luau" then '^require "@self/(%w+)"$' else '^require "%./(%w+)"$'
			for call in fs.readFileToString(root .. entry.name):gmatch "%f[%w_]require%f[^%w_][^\n]*" do
				local sibling = call:match(pattern) or "a package or parent path"
				expect({ call, fs.exists(root .. sibling .. ".luau") }):toEqual { call, true }
			end
		end
	end)

	case("validates the creator before attaching a reference", function(r)
		r.records[DIGEST] = { attempt = "sending" }
		attaches(r, {}, { assetId = "12345" }, { reason = "invalid", saved = { attempt = "sending" } })
	end, { kind = "user", id = "" })

	case("attaches file and native outcomes without changing the records returned by read", function(r)
		local file: Roblox.DeliveryRecord = { attempt = "sending", assetType = "Image" }
		local native: Roblox.DeliveryRecord = { attempt = "started", kind = "Model" }
		r.records.file, r.records.native = file, native
		attaches(r, { readback "Image" }, { assetId = "12345" }, { saved = { assetId = "12345" } }, "file")
		Delivery.attach(r.config, "native", { assetId = "12345" }, {
			create = function() error "attach never creates" end,
			readback = function(assetId)
				return { assetId = assetId, creator = GROUP, assetType = "Model", moderation = "Approved" }
			end,
		})
		expect({ file.attempt, native.attempt, r.records.native.assetId }):toEqual { "sending", "started", "12345" }
	end)

	local modelFormats: { [string]: string } =
		{ fbx = "model/fbx", gltf = "model/gltf+json", glb = "model/gltf-binary" }
	for format, contentType in modelFormats do
		case("delivers reviewed " .. format .. " model bytes and resumes the same operation", function(r)
			local model = request(if format == "glb" then fs.readFileToString "tests/fixtures/mesh/house.glb" else nil)
			model.label, model.format = "models/fixture." .. format, format
			uploads(r, PENDING, { reason = "pending" }, model)
			local body = r.requests[1].body
			for _, part in { `filename="asset.{format}"`, `Content-Type: {contentType}\r\n`, model.bytes } do
				expect(body):toContain(part)
			end
			matches(envelope(body), { assetType = "Model" })
			local settled = { verdict = "approved", assetId = "12345", version = "7", posts = 1 }
			uploads(r, { Fixture.done, readback "Model" }, settled, model)
		end)
	end

	case("sends rbxm as an Animation under the bare digest key when no asset type is given", function(r)
		uploads(r, PENDING, { reason = "pending" }, instance "rbxm")
		matches(r.records[DIGEST], { assetType = "Animation" })
		matches(envelope(r.requests[1].body), { assetType = "Animation" })
		expect(r.requests[1].body):toContain "Content-Type: model/x-rbxm\r\n"
		local key = Delivery.key
		expect({ key("rbxm", DIGEST, nil), key("rbxm", DIGEST, "Animation") }):toEqual { DIGEST, DIGEST }
		expect({ key("rbxmx", DIGEST, "Model"), key("png", DIGEST, nil) }):toEqual { DIGEST .. "_Model", DIGEST }
		expect(key("rbxm", DIGEST, "Mesh")):toBeNil()
	end)

	for _, format in { "rbxm", "rbxmx" } do
		case("sends " .. format .. " as a Model under its own key", function(r)
			local model = instance(format, "Model")
			uploads(r, PENDING, { reason = "pending" }, model)
			matches(r.records, { [DIGEST] = NONE, [DIGEST .. "_Model"] = { assetType = "Model" } })
			matches(envelope(r.requests[1].body), { assetType = "Model" })
			expect(r.requests[1].body):toContain "Content-Type: model/x-rbxm\r\n"
			uploads(r, { Fixture.done, readback "Model" }, { verdict = "approved", posts = 1 }, model)
		end)
	end

	case("delivers bytes already recorded as an Animation as a Model without touching that record", function(r)
		uploads(r, completed(readback "Animation"), { verdict = "approved" }, instance "rbxm")
		local before = Lute.encode(assert(r.records[DIGEST]))
		uploads(r, completed(readback "Model"), { verdict = "approved", posts = 2 }, instance("rbxm", "Model"))
		expect(Lute.encode(r.records[DIGEST])):toBe(before)
		matches(r.records[DIGEST .. "_Model"], { assetType = "Model" })
		uploads(r, { readback "Animation" }, { verdict = "approved", posts = 2 }, instance "rbxm")
	end)

	case("resolves an ambiguous Model upload through the derived key", function(r)
		uploads(r, { "connection reset" }, { reason = "ambiguous" }, instance("rbxm", "Model"))
		local operation, resolved = "operations/aaaa-0001", { verdict = "approved", posts = 1 }
		local derived = Delivery.key("rbxm", DIGEST, "Model")
		attaches(r, { Fixture.done, readback "Model" }, { operation = operation }, resolved, assert(derived))
	end)

	it("refuses an unsupported asset type before any send", function()
		for _, pair in { { "png", "Model" }, { "rbxm", "Mesh" }, { "rbxmx", "Image" }, { "fbx", "Animation" } } do
			uploads(rig(), {}, { verdict = "stop", reason = "invalid", requests = 0 }, instance(pair[1], pair[2]))
		end
	end)

	local named = request()
	named.assetType = "Image"
	local rejected = { verdict = "stop", reason = "rejected", retry = "never" }
	local mistyped, model = completed(readback "Animation"), instance("rbxm", "Model")
	local accepted = { verdict = "approved", saved = { sha256 = DIGEST } }
	single("accepts the single type of another format when it is named", completed(), accepted, named)
	single("stops a Model readback that reports a different type", mistyped, { reason = "identity" }, model)
	single("stops on a moderation rejection", completed(readback("Image", nil, "Rejected")), rejected)
	single("treats a rate limit as safe to retry", { http(429) }, { reason = "rate_limited", retry = "safe" })
	single("redacts credentials from a failure reply built by the transport", {
		{ failure = "unknown", detail = "reset: " .. Fixture.SECRET },
	}, { reason = "ambiguous", says = "reset: " })

	it("holds malformed readback field shapes without approving delivery", function()
		local shapes: { Expected } = {
			{ creationContext = "context" },
			{ creationContext = { creator = false } },
			{ creationContext = { creator = { groupId = false } } },
			{ assetType = 12 },
			{ moderationResult = "Approved" },
			{ moderationResult = { moderationState = false } },
		}
		for _, shape in shapes do
			local body: Expected = {
				assetId = "12345",
				assetType = "Image",
				creationContext = { creator = { groupId = GROUP.id } },
				moderationResult = { moderationState = "Approved" },
			}
			for name, value in shape do
				body[name] = value
			end
			uploads(rig(), completed(ok(body)), { verdict = "hold", reason = "malformed", posts = 1 })
		end
	end)

	case("sends once, polls the operation and returns the approved asset with provenance", function(r)
		uploads(r, completed(), {
			verdict = "approved",
			assetId = "12345",
			version = "7",
			posts = 1,
			saved = {
				sha256 = DIGEST,
				source = "icons/fixture.png",
				assetId = "12345",
				version = "7",
				operation = "operations/1234-abcd",
				review = { by = "reviewer" },
			},
		})
		local post = r.requests[1]
		expect(post.url):toBe "https://apis.roblox.com/assets/v1/assets"
		expect(post.body):toContain(BYTES)
		matches(envelope(post.body), {
			creationContext = { assetPrivacy = "restricted", creator = { groupId = "1234567", userId = NONE } },
		})
		expect(Lute.encode(r.records[DIGEST])).never:toContain(Fixture.SECRET)
	end)

	case("addresses a user creator only when the consumer names one and never falls back", function(r)
		uploads(r, completed(readback("Image", { userId = "42" })), { verdict = "approved" })
		matches(envelope(r.requests[1].body), { creationContext = { creator = { userId = "42", groupId = NONE } } })
		uploads(rig { kind = "group", id = "" }, {}, { reason = "invalid", requests = 0 })
	end, { kind = "user", id = "42" })

	case("stops on a moderated-account 403 and never sends these bytes again", function(r)
		local refused = { verdict = "stop", reason = "refused", saved = { attempt = "refused" }, posts = 1 }
		uploads(r, { http(403, '{"message":"User is moderated"}') }, refused)
		uploads(r, {}, refused)
	end)

	case("treats a failure before send as safe to retry", function(r)
		local unsent: Replies = { { failure = "unsent", detail = "no route to host" } }
		uploads(r, unsent, { verdict = "hold", reason = "remote_unreachable", retry = "safe" })
		uploads(r, completed(), { verdict = "approved", posts = 2 })
	end)

	case("holds a failure after send as ambiguous, redacts the secret and resolves only by status", function(r)
		local reset = "connection reset while sending "
		uploads(r, { reset .. Fixture.SECRET }, { verdict = "stop", reason = "ambiguous", says = reset })
		uploads(r, {}, { reason = "ambiguous", posts = 1 })
		local resolved = { verdict = "approved", posts = 1, saved = { attempt = "resolved" } }
		attaches(r, SETTLED, { operation = "operations/aaaa-0001" }, resolved)
	end)

	case("treats a server error as ambiguous", function(r)
		uploads(r, { http(502) }, { reason = "ambiguous" })
		uploads(r, {}, { reason = "ambiguous", posts = 1 })
	end)

	case("resumes an interrupted upload from its operation without a second create", function(r)
		local running: Replies = { Fixture.created, Fixture.running, Fixture.running, Fixture.running }
		uploads(r, running, { verdict = "hold", reason = "pending", retry = "poll" })
		expect(r.waits):toEqual { 30, 30 }
		uploads(r, SETTLED, { verdict = "approved", posts = 1 })
	end, nil, 3)

	it("holds while moderation is pending and stops on a foreign creator", function()
		uploads(rig(), completed(readback("Image", nil, "Reviewing")), { reason = "pending" })
		uploads(rig(), completed(readback("Image", { userId = "9" })), { reason = "identity" })
	end)

	case("refuses unreviewed, mismatched and unsupported input before any request", function(r)
		local mismatched, denied, gif = request(), request(), request()
		mismatched.review.sha256, denied.review.verdict, gif.format = string.rep("0", 64), "unsure", "gif"
		uploads(r, {}, { reason = "unreviewed" }, mismatched)
		uploads(r, {}, { reason = "unreviewed" }, denied)
		uploads(r, {}, { reason = "invalid" }, gif)
		r.config.authorize = function() return nil, "not the recorded operator" end
		uploads(r, {}, { reason = "not_authorized", requests = 0, saved = NONE })
	end)

	case("refuses authority evidence that is not a table before anything is written", function(r)
		local config = assert(Wire.object(r.config))
		config.authorize = function(): string return "approved by the operator" end
		local called, outcome = Test.protectedCall(Delivery.upload, config, request())
		expect(called):toBe(true)
		Fixture.expectOutcome(r, DIGEST, outcome, { reason = "not_authorized", requests = 0, saved = NONE })
	end)

	case("records consumer authority evidence in the write-ahead record", function(r)
		r.config.authorize = function(key: string): (Authority?, string?) return { operatorId = 7, key = key }, nil end
		uploads(r, completed(), { saved = { authority = { operatorId = 7, key = DIGEST } } })
	end)

	case("isolates durable records from caller and result mutations", function(r)
		local nested = { decision = "authorized" }
		r.config.authorize = function(): (Authority?, string?) return { nested = nested }, nil end
		local returned = assert(uploads(r, completed(), {}).record)
		local saved = r.records[DIGEST]
		nested.decision = "caller mutation"
		assert(returned.creator).id = "1"
		assert(returned.review).by = "result mutation"
		expect(field(returned.authority, "nested") == field(saved.authority, "nested")):toBe(false)
		assert(returned.authority).nested = "result mutation"
		local kept = { nested = { decision = "authorized" } }
		matches(saved, { authority = kept, creator = { id = GROUP.id }, review = { by = "reviewer" } })
	end)
end)

describe("delivery records", function()
	case("sends one retry when a second flow starts from the same unsent record", function(r)
		uploads(r, { http(429) }, { retry = "safe" })
		local approved = false
		local first = table.clone(r.config)
		first.authorize = function(): (Authority?, string?)
			uploads(r, completed(), { verdict = "approved" })
			approved = true
			return {}, nil
		end
		r.push(completed())
		local outer = Delivery.upload(first, request())
		expect(approved):toBe(true)
		Fixture.expectOutcome(r, DIGEST, outer, {
			reason = "concurrent",
			says = "another invocation claimed retry 1",
			posts = 2,
			saved = { verdict = "approved" },
		})
	end)

	case("holds a retry that was claimed and then abandoned until attach settles it", function(r)
		uploads(r, { http(429) }, {})
		local write = r.config.store.write
		r.config.store.write = function(): () error "process ended" end
		uploads(r, {}, { verdict = "stop", posts = 1 })
		r.config.store.write = write
		uploads(r, {}, { reason = "concurrent" })
		resumes(r, {}, { reason = "concurrent" })
		local reopened = { verdict = "hold", reason = "unsent", retry = "safe" }
		attaches(r, {}, { absent = "the inventory lists no such asset" }, reopened)
		resumes(r, {}, { reason = "unsent" })
		uploads(r, completed(), { verdict = "approved", posts = 2 })
	end)

	it("keeps the last proven verdict when a later read fails", function()
		local proven = { verdict = "approved", reason = "approved", moderation = "Approved" }
		local failures: { { reply: Fixture.Scripted, verdict: string, reason: string, retry: string } } = {
			{ reply = http(503), verdict = "hold", reason = "remote_unreachable", retry = "poll" },
			{ reply = http(429), verdict = "hold", reason = "rate_limited", retry = "poll" },
			{ reply = "timeout", verdict = "hold", reason = "remote_unreachable", retry = "poll" },
			{ reply = http(401), verdict = "stop", reason = "refused", retry = "never" },
			{ reply = http(404), verdict = "stop", reason = "failed", retry = "never" },
			{ reply = http(200, "{}"), verdict = "hold", reason = "malformed", retry = "poll" },
		}
		for _, row in failures do
			local r = rig()
			uploads(r, completed(), {})
			local failed = { verdict = row.verdict, reason = row.reason, retry = row.retry, saved = proven }
			uploads(r, { row.reply }, failed)
		end
	end)

	case("holds a read whose transport returns no usable reply", function(r)
		uploads(r, PENDING, {})
		local broken = assert(Wire.object(r.config))
		broken.send = function() end
		local called, outcome = Test.protectedCall(Delivery.upload, broken, request())
		expect({ called, field(outcome, "reason") }):toEqual { true, "remote_unreachable" }
	end)

	single("reads a JSON null as an absent field", {
		Fixture.created,
		http(200, '{ "done": true, "error": null, "response": { "assetId": "12345" } }'),
		readback "Image",
	}, { verdict = "approved" })

	case("records a finished operation without an asset and never reads or sends again", function(r)
		local failed = { reason = "failed", saved = { attempt = "failed" }, requests = 2 }
		uploads(r, { Fixture.created, ok { done = true, error = { message = "conversion failed" } } }, failed)
		uploads(r, {}, failed)
		resumes(r, {}, failed)
		attaches(r, {}, { absent = "the operation ended with an error" }, {})
		uploads(r, completed(), { verdict = "approved", posts = 2 })
	end)

	case("does not record a reference that the service does not confirm", function(r)
		uploads(r, { http(502) }, { reason = "ambiguous" })
		attaches(r, { readback("Image", { groupId = "1" }) }, { assetId = "12345" }, { reason = "identity" })
		local unconfirmed = { verdict = "hold", saved = { attempt = "sending", assetId = NONE } }
		attaches(r, { http(503) }, { assetId = "12345" }, unconfirmed)
		local resolved = { verdict = "approved", saved = { attempt = "resolved" } }
		attaches(r, { readback "Image" }, { assetId = "12345" }, resolved)
		attaches(r, {}, { assetId = "12346" }, { reason = "invalid" })
	end)

	case("replaces a reference that an earlier release recorded without confirming it", function(r)
		uploads(r, { http(502) }, { reason = "ambiguous" })
		r.records[DIGEST].attempt, r.records[DIGEST].assetId = "resolved", "999"
		local replaced = { verdict = "approved", saved = { assetId = "12345" } }
		attaches(r, { readback "Image" }, { assetId = "12345" }, replaced)
	end)

	case("attaches an asset to an accepted upload whose operation is gone", function(r)
		uploads(r, { Fixture.created, http(404) }, { verdict = "stop" })
		attaches(r, {}, { absent = "the operation is gone" }, { reason = "invalid" })
		local attached = { verdict = "approved", posts = 1, saved = { operation = "operations/1234-abcd" } }
		attaches(r, { readback "Image" }, { assetId = "12345" }, attached)
	end)

	case("sends again after a refusal only on a statement that nothing was created", function(r)
		local statement = "the key had no write scope"
		uploads(r, { http(401) }, { reason = "refused" })
		attaches(r, {}, { absent = "no" }, { reason = "invalid" })
		uploads(r, {}, { reason = "refused" })
		attaches(r, {}, { absent = statement }, { reason = "unsent", saved = { reason = statement } })
		uploads(r, completed(), { verdict = "approved", posts = 2 })
	end)

	case("stops on a store that cannot be read", function(r)
		r.config.store.read = function(): Roblox.DeliveryRecord? error "permission denied" end
		local unreadable = { reason = "unreadable", says = "permission denied", requests = 0 }
		uploads(r, {}, unreadable)
		resumes(r, {}, unreadable)
		attaches(r, {}, { assetId = "12345" }, unreadable)
	end)

	case("resumes a key without its bytes", function(r)
		resumes(r, {}, { reason = "invalid" })
		uploads(r, PENDING, {})
		resumes(r, SETTLED, { verdict = "approved", saved = { verdict = "approved" } })
		r.config.creator = { kind = "user", id = "4" }
		resumes(r, {}, { reason = "identity", posts = 1 })
	end)
end)

describe("status", function()
	case("reads an operation or asset id and checks the creator", function(r)
		r.push(SETTLED)
		r.push { readback("Image", { groupId = "1" }), { failure = "unknown", detail = "timeout" } }
		expect(Delivery.status(r.config, "operations/1234-abcd", "Image").verdict):toBe "approved"
		expect(Delivery.status(r.config, "12345", "Image").reason):toBe "identity"
		expect(Delivery.status(r.config, "not-an-id").reason):toBe "invalid"
		expect(Delivery.status(r.config, "12345").reason):toBe "remote_unreachable"
	end)
end)

describe("queue", function()
	local function items(prepared: { string }): { Roblox.DeliveryItem }
		local function item(name: string, bytes: string): Roblox.DeliveryItem
			local function prepare(): (Upload?, string?, string?)
				table.insert(prepared, name)
				local value = request(bytes)
				value.name = name
				return value, nil, nil
			end
			return { name = name, prepare = prepare }
		end
		return { item("a", "one"), item("b", "two") }
	end

	case("advances only on approval, spaces fresh sends and logs each row", function(r)
		r.push(completed())
		r.push(completed())
		local hashes, reads = 0, 0
		r.config.sha256 = function(bytes: string)
			hashes += 1
			return sha256(bytes)
		end
		r.config.store.read = function(key: string)
			reads += 1
			return r.records[key]
		end
		local rows: { Roblox.DeliveryRow } = {}
		local function log(row: Roblox.DeliveryRow) table.insert(rows, row) end
		local outcome = Delivery.queue(r.config, items {}, { spacing = 75, log = log })
		expect(outcome.verdict):toBe "approved"
		expect({ hashes, reads, #rows }):toEqual { 2, 6, 2 }
		expect(r.waits):toEqual { 75 }
		matches(rows[1], { assetId = "12345", state = "Approved" })
	end)

	case("stops at the first moderation refusal and never prepares or sends the next item", function(r)
		local prepared: { string } = {}
		r.push { http(403, "User is moderated") }
		local outcome = Delivery.queue(r.config, items(prepared))
		Fixture.expectOutcome(r, DIGEST, outcome, { verdict = "stop", name = "a", posts = 1 })
		expect(prepared):toEqual { "a" }
	end)

	case("holds on a pending item without sending the next", function(r)
		local prepared: { string } = {}
		r.push(completed(readback("Image", nil, "Reviewing")))
		expect(Delivery.queue(r.config, items(prepared)).verdict):toBe "hold"
		expect(prepared):toEqual { "a" }
	end)

	case("stops on an item the consumer refuses to prepare", function(r)
		local function prepare() return nil, "quarantined", "bytes match a held-back file" end
		local outcome = Delivery.queue(r.config, { { name = "held", prepare = prepare } })
		Fixture.expectOutcome(r, DIGEST, outcome, { verdict = "stop", reason = "quarantined", requests = 0 })
	end)
end)

return nil
