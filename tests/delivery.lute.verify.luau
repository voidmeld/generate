--!strict

local fs = require "@std/fs"
local json = require "@std/json"
local Lute = require "@verify/src/lute"

local Roblox = require "../src/roblox"
local Test = require "./harness"
local sha256 = require "./fixtures/sha256"
local field = require("../src/roblox/wire").field

local describe, it, expect = Test.describe, Test.it, Test.expect

local Delivery = Roblox.delivery
local resume = require("../src/roblox/delivery").resume

local SECRET = "fixture-secret-value"
local BYTES = "\137PNG\r\n\26\n\0original bytes\255"
local DIGEST = sha256(BYTES)
local GROUP: Roblox.DeliveryCreator = { kind = "group", id = "1234567" }

type Scripted = { throws: string?, status: number?, body: string?, failure: "unknown" | "unsent"?, detail: string? }
type Script = { Scripted }

type Rig = {
	config: Roblox.DeliveryConfig,
	requests: { Roblox.DeliveryRequest },
	records: { [string]: Roblox.DeliveryRecord },
	posts: () -> number,
	waits: { number },
	push: (reply: Scripted) -> (),
}

local function approvedAsset(creator: { groupId: string?, userId: string? }?, state: string?): Scripted
	return {
		status = 200,
		body = Lute.encode {
			assetId = "12345",
			revisionId = "7",
			assetType = "Image",
			creationContext = { creator = creator or { groupId = "1234567" } },
			moderationResult = { moderationState = state or "Approved" },
		},
	}
end

local function operationDone(): Scripted
	return { status = 200, body = Lute.encode { done = true, response = { assetId = "12345" } } }
end

local function created(): Scripted
	return { status = 200, body = Lute.encode { path = "operations/1234-abcd" } }
end

local function rig(options: { creator: Roblox.DeliveryCreator?, polls: number? }?): Rig
	local opts: { creator: Roblox.DeliveryCreator?, polls: number? } = options or {}
	local requests: { Roblox.DeliveryRequest } = {}
	local records: { [string]: Roblox.DeliveryRecord } = {}
	local replies: Script = {}
	local waits: { number } = {}
	local clock = 0
	local value: Rig = {
		requests = requests,
		records = records,
		waits = waits,
		push = function(reply: Scripted)
			table.insert(replies, reply)
		end,
		posts = function()
			local count = 0
			for _, request in requests do
				if request.method == "POST" then
					count += 1
				end
			end
			return count
		end,
		config = {
			creator = opts.creator or GROUP,
			polls = opts.polls or 1,
			interval = 30,
			sha256 = sha256,
			json = {
				encode = function(value: unknown): string
					return Lute.encode(value)
				end,
				decode = json.deserialize,
			},
			now = function()
				return clock
			end,
			wait = function(seconds: number)
				table.insert(waits, seconds)
				clock += seconds
			end,
			headers = function()
				return { ["x-api-key"] = SECRET }
			end,
			store = {
				read = function(key)
					return records[key]
				end,
				create = function(key, record)
					if records[key] then
						return false
					end
					records[key] = record
					return true
				end,
				write = function(key, record)
					records[key] = record
				end,
			},
			send = function(request)
				table.insert(requests, request)
				expect(request.headers["x-api-key"]):toBe(SECRET)
				local reply = table.remove(replies, 1)
				if reply == nil then
					error("no scripted reply for " .. request.method .. " " .. request.url)
				end
				if reply.throws then
					error(reply.throws)
				end
				if reply.failure ~= nil then
					return { failure = reply.failure, detail = assert(reply.detail) }
				end
				return { status = assert(reply.status), body = assert(reply.body) }
			end,
		},
	}
	return value
end

local function review(): Roblox.DeliveryReview
	return { by = "reviewer", verdict = "complies", shows = "a plain fixture square", sha256 = DIGEST }
end

local function request(): Roblox.DeliveryUpload
	return { label = "icons/fixture.png", bytes = BYTES, name = "fixture", format = "png", review = review() }
end

describe("file upload", function()
	it("loads the standalone delivery source with no package dependencies", function()
		local source = fs.readFileToString "src/roblox/delivery.luau"
		expect(source:match "%f[%w_]require%f[^%w_]%s*[\"'(]" == nil):toBe(true)
	end)

	it("validates the creator before attaching a reference", function()
		local r = rig { creator = { kind = "user", id = "" } }
		r.records.key = { attempt = "sending" }
		local outcome = Delivery.attach(r.config, "key", { assetId = "12345" })
		expect(outcome.reason):toBe "invalid"
		expect(r.records.key.attempt):toBe "sending"
	end)

	it("attaches file and native outcomes without changing the records returned by read", function()
		local r = rig()
		local file: Roblox.DeliveryRecord = { attempt = "sending", assetType = "Image" }
		local native: Roblox.DeliveryRecord = { attempt = "started", kind = "Model" }
		r.records.file = file
		r.records.native = native
		r.push(approvedAsset())
		Delivery.attach(r.config, "file", { assetId = "12345" })
		Delivery.attach(r.config, "native", { assetId = "12345" }, {
			create = function()
				error "attach never creates"
			end,
			readback = function(assetId)
				return { assetId = assetId, creator = GROUP, assetType = "Model", moderation = "Approved" }
			end,
		})
		expect({ file.attempt, native.attempt }):toEqual { "sending", "started" }
		expect({ r.records.file.assetId, r.records.native.assetId }):toEqual { "12345", "12345" }
	end)

	local modelFormats: { [string]: string } =
		{ fbx = "model/fbx", gltf = "model/gltf+json", glb = "model/gltf-binary" }
	for format, contentType in modelFormats do
		it("delivers reviewed " .. format .. " model bytes and resumes the same operation", function()
			local r = rig()
			local model = request()
			model.label = "models/fixture." .. format
			model.format = format
			if format == "glb" then
				model.bytes = fs.readFileToString "tests/fixtures/mesh/house.glb"
				model.review.shows = "walls and roof"
				model.review.sha256 = sha256(model.bytes)
			end
			r.push(created())
			r.push { status = 200, body = Lute.encode { done = false } }
			expect(Delivery.upload(r.config, model).reason):toBe "pending"
			local body = assert(r.requests[1].body)
			expect(string.find(body, 'filename="asset.' .. format .. '"', 1, true) ~= nil):toBe(true)
			expect(string.find(body, "Content-Type: " .. contentType .. "\r\n", 1, true) ~= nil):toBe(true)
			expect(string.find(body, model.bytes, 1, true) ~= nil):toBe(true)
			local envelope = json.deserialize(assert(string.match(body, "application/json\r\n\r\n(.-)\r\n%-%-")))
			expect(field(envelope, "assetType")):toBe "Model"
			r.push(operationDone())
			r.push {
				status = 200,
				body = Lute.encode {
					assetId = "12345",
					revisionId = "7",
					assetType = "Model",
					creationContext = { creator = { groupId = "1234567" } },
					moderationResult = { moderationState = "Approved" },
				},
			}
			local settled = Delivery.upload(r.config, model)
			expect(settled.verdict):toBe "approved"
			expect(settled.assetId):toBe "12345"
			expect(settled.version):toBe "7"
			expect(r.posts()):toBe(1)
		end)
	end

	local function instanceRequest(assetType: string?): Roblox.DeliveryUpload
		local value = request()
		value.label = "models/fixture.rbxm"
		value.format = "rbxm"
		value.assetType = assetType
		return value
	end

	local function readback(assetType: string): Scripted
		return {
			status = 200,
			body = Lute.encode {
				assetId = "12345",
				revisionId = "7",
				assetType = assetType,
				creationContext = { creator = { groupId = "1234567" } },
				moderationResult = { moderationState = "Approved" },
			},
		}
	end

	local function envelopeOf(body: string): unknown
		return json.deserialize(assert(string.match(body, "application/json\r\n\r\n(.-)\r\n%-%-")))
	end

	it("sends rbxm as an Animation under the bare digest key when no asset type is given", function()
		local r = rig()
		r.push(created())
		r.push { status = 200, body = Lute.encode { done = false } }
		expect(Delivery.upload(r.config, instanceRequest(nil)).reason):toBe "pending"
		local body = assert(r.requests[1].body)
		expect(field(envelopeOf(body), "assetType")):toBe "Animation"
		expect(string.find(body, "Content-Type: model/x-rbxm\r\n", 1, true) ~= nil):toBe(true)
		expect(assert(r.records[DIGEST]).assetType):toBe "Animation"
		expect(Delivery.key("rbxm", DIGEST, nil)):toBe(DIGEST)
		expect(Delivery.key("rbxm", DIGEST, "Animation")):toBe(DIGEST)
		expect(Delivery.key("rbxmx", DIGEST, "Model")):toBe(DIGEST .. "_Model")
		expect(Delivery.key("rbxm", DIGEST, "Mesh")):toBeNil()
		expect(Delivery.key("png", DIGEST, nil)):toBe(DIGEST)
	end)

	for _, format in { "rbxm", "rbxmx" } do
		it("sends " .. format .. " as a Model under its own key", function()
			local r = rig()
			local model = instanceRequest "Model"
			model.format = format
			r.push(created())
			r.push { status = 200, body = Lute.encode { done = false } }
			expect(Delivery.upload(r.config, model).reason):toBe "pending"
			local body = assert(r.requests[1].body)
			expect(string.find(body, '"assetType":"Model"', 1, true) ~= nil):toBe(true)
			expect(string.find(body, "Content-Type: model/x-rbxm\r\n", 1, true) ~= nil):toBe(true)
			expect(r.records[DIGEST]):toBeNil()
			expect(assert(r.records[DIGEST .. "_Model"]).assetType):toBe "Model"
			r.push(operationDone())
			r.push(readback "Model")
			local settled = Delivery.upload(r.config, model)
			expect(settled.verdict):toBe "approved"
			expect(r.posts()):toBe(1)
		end)
	end

	it("delivers bytes already recorded as an Animation as a Model without touching that record", function()
		local r = rig()
		r.push(created())
		r.push(operationDone())
		r.push(readback "Animation")
		expect(Delivery.upload(r.config, instanceRequest(nil)).verdict):toBe "approved"
		local animation = assert(r.records[DIGEST])
		local before = Lute.encode(animation)
		r.push(created())
		r.push(operationDone())
		r.push(readback "Model")
		local model = Delivery.upload(r.config, instanceRequest "Model")
		expect(model.verdict):toBe "approved"
		expect(r.posts()):toBe(2)
		expect(Lute.encode(r.records[DIGEST])):toBe(before)
		expect(assert(r.records[DIGEST .. "_Model"]).assetType):toBe "Model"
		r.push(readback "Animation")
		expect(Delivery.upload(r.config, instanceRequest(nil)).verdict):toBe "approved"
		expect(r.posts()):toBe(2)
	end)

	it("stops a Model readback that reports a different type", function()
		local r = rig()
		r.push(created())
		r.push(operationDone())
		r.push(readback "Animation")
		local outcome = Delivery.upload(r.config, instanceRequest "Model")
		expect(outcome.reason):toBe "identity"
	end)

	it("resolves an ambiguous Model upload through the derived key", function()
		local r = rig()
		r.push { throws = "connection reset" }
		expect(Delivery.upload(r.config, instanceRequest "Model").reason):toBe "ambiguous"
		local derived = assert(Delivery.key("rbxm", DIGEST, "Model"))
		r.push(operationDone())
		r.push(readback "Model")
		local resolved = Delivery.attach(r.config, derived, { operation = "operations/aaaa-0001" })
		expect(resolved.verdict):toBe "approved"
		expect(r.posts()):toBe(1)
	end)

	it("refuses an unsupported asset type before any send", function()
		local cases: { { format: string, assetType: string } } = {
			{ format = "png", assetType = "Model" },
			{ format = "rbxm", assetType = "Mesh" },
			{ format = "rbxmx", assetType = "Image" },
			{ format = "fbx", assetType = "Animation" },
		}
		for _, case in cases do
			local r = rig()
			local value = instanceRequest(case.assetType)
			value.format = case.format
			local outcome = Delivery.upload(r.config, value)
			expect(outcome.verdict):toBe "stop"
			expect(outcome.reason):toBe "invalid"
			expect(#r.requests):toBe(0)
		end
	end)

	it("accepts the single type of another format when it is named", function()
		local r = rig()
		local value = request()
		value.assetType = "Image"
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		expect(Delivery.upload(r.config, value).verdict):toBe "approved"
		expect(r.records[DIGEST] ~= nil):toBe(true)
	end)

	it("holds malformed readback field shapes without approving delivery", function()
		local cases: { { field: string, value: unknown } } = {
			{ field = "creationContext", value = "context" },
			{ field = "creationContext", value = { creator = false } },
			{ field = "creationContext", value = { creator = { groupId = false } } },
			{ field = "assetType", value = 12 },
			{ field = "moderationResult", value = "Approved" },
			{ field = "moderationResult", value = { moderationState = false } },
		}
		for _, case in cases do
			local r = rig()
			local body: { [string]: unknown } = {
				assetId = "12345",
				assetType = "Image",
				creationContext = { creator = { groupId = "1234567" } },
				moderationResult = { moderationState = "Approved" },
			}
			body[case.field] = case.value
			r.push(created())
			r.push(operationDone())
			r.push { status = 200, body = Lute.encode(body) }
			local outcome = Delivery.upload(r.config, request())
			expect(outcome.verdict):toBe "hold"
			expect(outcome.reason):toBe "malformed"
			expect(r.posts()):toBe(1)
		end
	end)

	it("sends once, polls the operation and returns the approved asset with provenance", function()
		local r = rig()
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		local outcome = Delivery.upload(r.config, request())
		expect(outcome.verdict):toBe "approved"
		expect(outcome.assetId):toBe "12345"
		expect(outcome.version):toBe "7"
		expect(r.posts()):toBe(1)
		local post = r.requests[1]
		expect(post.url):toBe "https://apis.roblox.com/assets/v1/assets"
		local envelope = json.deserialize(assert(string.match(post.body or "", "application/json\r\n\r\n(.-)\r\n%-%-")))
		expect(field(field(field(envelope, "creationContext"), "creator"), "groupId")):toBe "1234567"
		expect(field(field(field(envelope, "creationContext"), "creator"), "userId")):toBeNil()
		expect(field(field(envelope, "creationContext"), "assetPrivacy")):toBe "restricted"
		expect(string.find(post.body or "", BYTES, 1, true) ~= nil):toBe(true)
		local record = r.records[DIGEST]
		expect(record.sha256):toBe(DIGEST)
		expect(record.source):toBe "icons/fixture.png"
		expect(assert(record.review).by):toBe "reviewer"
		expect(record.operation):toBe "operations/1234-abcd"
		expect(record.assetId):toBe "12345"
		expect(record.version):toBe "7"
		expect((string.find(Lute.encode(record), SECRET, 1, true))):toBeNil()
	end)

	it("addresses a user creator only when the consumer names one and never falls back", function()
		local r = rig { creator = { kind = "user", id = "42" } }
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset { userId = "42" })
		expect(Delivery.upload(r.config, request()).verdict):toBe "approved"
		local envelope =
			json.deserialize(assert(string.match(r.requests[1].body or "", "application/json\r\n\r\n(.-)\r\n%-%-")))
		expect(field(field(field(envelope, "creationContext"), "creator"), "userId")):toBe "42"
		expect(field(field(field(envelope, "creationContext"), "creator"), "groupId")):toBeNil()
		local missing = rig { creator = { kind = "group", id = "" } }
		local outcome = Delivery.upload(missing.config, request())
		expect(outcome.reason):toBe "invalid"
		expect(#missing.requests):toBe(0)
	end)

	it("stops on a moderation rejection", function()
		local r = rig()
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset(nil, "Rejected"))
		local outcome = Delivery.upload(r.config, request())
		expect(outcome.verdict):toBe "stop"
		expect(outcome.reason):toBe "rejected"
		expect(outcome.retry):toBe "never"
	end)

	it("stops on a moderated-account 403 and never sends these bytes again", function()
		local r = rig()
		r.push { status = 403, body = '{"message":"User is moderated"}' }
		local outcome = Delivery.upload(r.config, request())
		expect(outcome.verdict):toBe "stop"
		expect(outcome.reason):toBe "refused"
		expect(r.records[DIGEST].attempt):toBe "refused"
		local again = Delivery.upload(r.config, request())
		expect(again.reason):toBe "refused"
		expect(r.posts()):toBe(1)
	end)

	it("treats a failure before send as safe to retry", function()
		local r = rig()
		r.push { failure = "unsent", detail = "no route to host" }
		local first = Delivery.upload(r.config, request())
		expect(first.verdict):toBe "hold"
		expect(first.reason):toBe "remote_unreachable"
		expect(first.retry):toBe "safe"
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		expect(Delivery.upload(r.config, request()).verdict):toBe "approved"
		expect(r.posts()):toBe(2)
	end)

	it("treats a rate limit as safe to retry", function()
		local r = rig()
		r.push { status = 429, body = "" }
		local outcome = Delivery.upload(r.config, request())
		expect(outcome.reason):toBe "rate_limited"
		expect(outcome.retry):toBe "safe"
	end)

	it("holds a failure after send as ambiguous, redacts the secret and resolves only by status", function()
		local r = rig()
		r.push { throws = "connection reset while sending " .. SECRET }
		local first = Delivery.upload(r.config, request())
		expect(first.verdict):toBe "stop"
		expect(first.reason):toBe "ambiguous"
		expect((string.find(first.detail or "", SECRET, 1, true))):toBeNil()
		local second = Delivery.upload(r.config, request())
		expect(second.reason):toBe "ambiguous"
		expect(r.posts()):toBe(1)
		r.push(operationDone())
		r.push(approvedAsset())
		local resolved = Delivery.attach(r.config, DIGEST, { operation = "operations/aaaa-0001" })
		expect(resolved.verdict):toBe "approved"
		expect(r.posts()):toBe(1)
		expect(r.records[DIGEST].attempt):toBe "resolved"
	end)

	it("redacts credentials from a failure reply built by the transport", function()
		local r = rig()
		r.push { failure = "unknown", detail = "reset: " .. SECRET }
		local outcome = Delivery.upload(r.config, request())
		expect(outcome.reason):toBe "ambiguous"
		expect((string.find(outcome.detail or "", SECRET, 1, true))):toBeNil()
	end)

	it("treats a server error as ambiguous", function()
		local r = rig()
		r.push { status = 502, body = "" }
		local outcome = Delivery.upload(r.config, request())
		expect(outcome.reason):toBe "ambiguous"
		expect(Delivery.upload(r.config, request()).reason):toBe "ambiguous"
		expect(r.posts()):toBe(1)
	end)

	it("resumes an interrupted upload from its operation without a second create", function()
		local r = rig { polls = 3 }
		r.push(created())
		r.push { status = 200, body = Lute.encode { done = false } }
		r.push { status = 200, body = Lute.encode { done = false } }
		r.push { status = 200, body = Lute.encode { done = false } }
		local first = Delivery.upload(r.config, request())
		expect(first.verdict):toBe "hold"
		expect(first.reason):toBe "pending"
		expect(first.retry):toBe "poll"
		expect(r.waits):toEqual { 30, 30 }
		r.push(operationDone())
		r.push(approvedAsset())
		local second = Delivery.upload(r.config, request())
		expect(second.verdict):toBe "approved"
		expect(r.posts()):toBe(1)
	end)

	it("holds while moderation is pending and stops on a foreign creator", function()
		local pending = rig()
		pending.push(created())
		pending.push(operationDone())
		pending.push(approvedAsset(nil, "Reviewing"))
		expect(Delivery.upload(pending.config, request()).reason):toBe "pending"
		local foreign = rig()
		foreign.push(created())
		foreign.push(operationDone())
		foreign.push(approvedAsset { userId = "9" })
		expect(Delivery.upload(foreign.config, request()).reason):toBe "identity"
	end)

	it("refuses unreviewed, mismatched and unsupported input before any request", function()
		local r = rig()
		local mismatched = request()
		mismatched.review.sha256 = string.rep("0", 64)
		expect(Delivery.upload(r.config, mismatched).reason):toBe "unreviewed"
		local denied = request()
		denied.review.verdict = "unsure"
		expect(Delivery.upload(r.config, denied).reason):toBe "unreviewed"
		local gif = request()
		gif.format = "gif"
		expect(Delivery.upload(r.config, gif).reason):toBe "invalid"
		r.config.authorize = function()
			return nil, "not the recorded operator"
		end
		expect(Delivery.upload(r.config, request()).reason):toBe "not_authorized"
		expect(#r.requests):toBe(0)
		expect(r.records[DIGEST]):toBeNil()
	end)

	it("refuses authority evidence that is not a table before anything is written", function()
		local r = rig()
		local base = r.config
		local config = {
			creator = base.creator,
			store = base.store,
			json = base.json,
			sha256 = base.sha256,
			send = base.send,
			headers = base.headers,
			authorize = function(): string
				return "approved by the operator"
			end,
		}
		local called, outcome = Test.protectedCall(Delivery.upload, config, request())
		expect(called):toBe(true)
		expect(field(outcome, "reason")):toBe "not_authorized"
		expect(#r.requests):toBe(0)
		expect(r.records[DIGEST]):toBeNil()
	end)

	it("records consumer authority evidence in the write-ahead record", function()
		local r = rig()
		r.config.authorize = function(key)
			local evidence: Roblox.DeliveryAuthority = { operatorId = 7, key = key }
			return evidence, nil
		end
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		Delivery.upload(r.config, request())
		expect(assert(r.records[DIGEST].authority).operatorId):toBe(7)
	end)

	it("isolates durable records from caller and result mutations", function()
		local r = rig()
		local nested = { decision = "authorized" }
		r.config.authorize = function(): (Roblox.DeliveryAuthority?, string?)
			return { nested = nested }, nil
		end
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		local outcome = Delivery.upload(r.config, request())
		local saved = r.records[DIGEST]
		local returned = assert(outcome.record)
		nested.decision = "caller mutation"
		assert(returned.creator).id = "1"
		assert(returned.review).by = "result mutation"
		expect(field(returned.authority, "nested") == field(saved.authority, "nested")):toBe(false)
		assert(returned.authority).nested = "result mutation"
		expect(field(field(saved.authority, "nested"), "decision")):toBe "authorized"
		expect(assert(saved.creator).id):toBe(GROUP.id)
		expect(assert(saved.review).by):toBe "reviewer"
	end)
end)

describe("delivery records", function()
	local function ambiguous(): Rig
		local r = rig()
		r.push { status = 502, body = "" }
		expect(Delivery.upload(r.config, request()).reason):toBe "ambiguous"
		return r
	end

	it("sends one retry when a second flow starts from the same unsent record", function()
		local r = rig()
		r.push { status = 429, body = "" }
		expect(Delivery.upload(r.config, request()).retry):toBe "safe"
		for _ = 1, 2 do
			r.push(created())
			r.push(operationDone())
			r.push(approvedAsset())
		end
		local inner: Roblox.DeliveryResult? = nil
		local first = table.clone(r.config)
		first.authorize = function(): (Roblox.DeliveryAuthority?, string?)
			inner = Delivery.upload(r.config, request())
			local evidence: Roblox.DeliveryAuthority = {}
			return evidence, nil
		end
		local outer = Delivery.upload(first, request())
		expect(assert(inner).verdict):toBe "approved"
		expect(outer.reason):toBe "concurrent"
		expect(outer.detail):toContain "another invocation claimed retry 1"
		expect(r.posts()):toBe(2)
		expect(r.records[DIGEST].verdict):toBe "approved"
	end)

	it("holds a retry that was claimed and then abandoned until attach settles it", function()
		local r = rig()
		r.push { status = 429, body = "" }
		Delivery.upload(r.config, request())
		local write = r.config.store.write
		r.config.store.write = function(): ()
			error "process ended"
		end
		expect(Delivery.upload(r.config, request()).verdict):toBe "stop"
		r.config.store.write = write
		expect(r.posts()):toBe(1)
		expect(Delivery.upload(r.config, request()).reason):toBe "concurrent"
		expect(resume(r.config, DIGEST).reason):toBe "concurrent"
		local reopened = Delivery.attach(r.config, DIGEST, { absent = "the inventory lists no such asset" })
		expect({ reopened.verdict, reopened.reason, reopened.retry }):toEqual { "hold", "unsent", "safe" }
		expect(resume(r.config, DIGEST).reason):toBe "unsent"
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		expect(Delivery.upload(r.config, request()).verdict):toBe "approved"
		expect(r.posts()):toBe(2)
	end)

	it("keeps the last proven verdict when a later read fails", function()
		local failures: { { reply: Scripted, verdict: string, reason: string, retry: string } } = {
			{ reply = { status = 503, body = "" }, verdict = "hold", reason = "remote_unreachable", retry = "poll" },
			{ reply = { status = 429, body = "" }, verdict = "hold", reason = "rate_limited", retry = "poll" },
			{ reply = { throws = "timeout" }, verdict = "hold", reason = "remote_unreachable", retry = "poll" },
			{ reply = { status = 401, body = "" }, verdict = "stop", reason = "refused", retry = "never" },
			{ reply = { status = 404, body = "" }, verdict = "stop", reason = "failed", retry = "never" },
			{ reply = { status = 200, body = "{}" }, verdict = "hold", reason = "malformed", retry = "poll" },
		}
		for _, failure in failures do
			local r = rig()
			r.push(created())
			r.push(operationDone())
			r.push(approvedAsset())
			Delivery.upload(r.config, request())
			r.push(failure.reply)
			local outcome = Delivery.upload(r.config, request())
			expect({ outcome.verdict, outcome.reason, outcome.retry }):toEqual {
				failure.verdict,
				failure.reason,
				failure.retry,
			}
			local record = r.records[DIGEST]
			expect({ record.verdict, record.reason, record.moderation }):toEqual { "approved", "approved", "Approved" }
		end
	end)

	it("holds a read whose transport returns no usable reply", function()
		local r = rig()
		r.push(created())
		r.push { status = 200, body = Lute.encode { done = false } }
		Delivery.upload(r.config, request())
		local broken: unknown = {
			creator = r.config.creator,
			store = r.config.store,
			json = r.config.json,
			sha256 = r.config.sha256,
			headers = r.config.headers,
			send = function() end,
		}
		local called, outcome = Test.protectedCall(Delivery.upload, broken, request())
		expect(called):toBe(true)
		expect(field(outcome, "reason")):toBe "remote_unreachable"
	end)

	it("reads a JSON null as an absent field", function()
		local r = rig()
		r.push(created())
		r.push { status = 200, body = '{ "done": true, "error": null, "response": { "assetId": "12345" } }' }
		r.push(approvedAsset())
		expect(Delivery.upload(r.config, request()).verdict):toBe "approved"
	end)

	it("records a finished operation without an asset and never reads or sends again", function()
		local r = rig()
		r.push(created())
		r.push { status = 200, body = Lute.encode { done = true, error = { message = "conversion failed" } } }
		expect(Delivery.upload(r.config, request()).reason):toBe "failed"
		expect(r.records[DIGEST].attempt):toBe "failed"
		local before = #r.requests
		expect(Delivery.upload(r.config, request()).reason):toBe "failed"
		expect(resume(r.config, DIGEST).reason):toBe "failed"
		expect(#r.requests):toBe(before)
		Delivery.attach(r.config, DIGEST, { absent = "the operation ended with an error" })
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		expect(Delivery.upload(r.config, request()).verdict):toBe "approved"
		expect(r.posts()):toBe(2)
	end)

	it("does not record a reference that the service does not confirm", function()
		local r = ambiguous()
		r.push(approvedAsset { groupId = "1" })
		expect(Delivery.attach(r.config, DIGEST, { assetId = "12345" }).reason):toBe "identity"
		r.push { status = 503, body = "" }
		expect(Delivery.attach(r.config, DIGEST, { assetId = "12345" }).verdict):toBe "hold"
		expect(r.records[DIGEST].assetId):toBeNil()
		expect(r.records[DIGEST].attempt):toBe "sending"
		r.push(approvedAsset())
		expect(Delivery.attach(r.config, DIGEST, { assetId = "12345" }).verdict):toBe "approved"
		expect(r.records[DIGEST].attempt):toBe "resolved"
		expect(Delivery.attach(r.config, DIGEST, { assetId = "12346" }).reason):toBe "invalid"
	end)

	it("replaces a reference that an earlier release recorded without confirming it", function()
		local r = ambiguous()
		r.records[DIGEST].attempt = "resolved"
		r.records[DIGEST].assetId = "999"
		r.push(approvedAsset())
		expect(Delivery.attach(r.config, DIGEST, { assetId = "12345" }).verdict):toBe "approved"
		expect(r.records[DIGEST].assetId):toBe "12345"
	end)

	it("attaches an asset to an accepted upload whose operation is gone", function()
		local r = rig()
		r.push(created())
		r.push { status = 404, body = "" }
		expect(Delivery.upload(r.config, request()).verdict):toBe "stop"
		expect(Delivery.attach(r.config, DIGEST, { absent = "the operation is gone" }).reason):toBe "invalid"
		r.push(approvedAsset())
		expect(Delivery.attach(r.config, DIGEST, { assetId = "12345" }).verdict):toBe "approved"
		expect(r.records[DIGEST].operation):toBe "operations/1234-abcd"
		expect(r.posts()):toBe(1)
	end)

	it("sends again after a refusal only on a statement that nothing was created", function()
		local r = rig()
		r.push { status = 401, body = "" }
		expect(Delivery.upload(r.config, request()).reason):toBe "refused"
		expect(Delivery.attach(r.config, DIGEST, { absent = "no" }).reason):toBe "invalid"
		expect(Delivery.upload(r.config, request()).reason):toBe "refused"
		expect(Delivery.attach(r.config, DIGEST, { absent = "the key had no write scope" }).reason):toBe "unsent"
		expect(r.records[DIGEST].reason):toBe "the key had no write scope"
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		expect(Delivery.upload(r.config, request()).verdict):toBe "approved"
		expect(r.posts()):toBe(2)
	end)

	it("stops on a store that cannot be read", function()
		local r = rig()
		r.config.store.read = function(): Roblox.DeliveryRecord?
			error "permission denied"
		end
		for _, outcome in
			{
				Delivery.upload(r.config, request()),
				resume(r.config, DIGEST),
				Delivery.attach(r.config, DIGEST, { assetId = "12345" }),
			}
		do
			expect(outcome.reason):toBe "unreadable"
			expect(outcome.detail):toContain "permission denied"
		end
		expect(#r.requests):toBe(0)
	end)

	it("resumes a key without its bytes", function()
		local r = rig()
		expect(resume(r.config, DIGEST).reason):toBe "invalid"
		r.push(created())
		r.push { status = 200, body = Lute.encode { done = false } }
		Delivery.upload(r.config, request())
		r.push(operationDone())
		r.push(approvedAsset())
		local outcome = resume(r.config, DIGEST)
		expect(outcome.verdict):toBe "approved"
		expect(r.records[DIGEST].verdict):toBe "approved"
		local other = table.clone(r.config)
		other.creator = { kind = "user", id = "4" }
		expect(resume(other, DIGEST).reason):toBe "identity"
		expect(r.posts()):toBe(1)
	end)
end)

describe("status", function()
	it("reads an operation or asset id and checks the creator", function()
		local r = rig()
		r.push(operationDone())
		r.push(approvedAsset())
		expect(Delivery.status(r.config, "operations/1234-abcd", "Image").verdict):toBe "approved"
		r.push(approvedAsset { groupId = "1" })
		expect(Delivery.status(r.config, "12345", "Image").reason):toBe "identity"
		expect(Delivery.status(r.config, "not-an-id").reason):toBe "invalid"
		r.push { failure = "unknown", detail = "timeout" }
		expect(Delivery.status(r.config, "12345").reason):toBe "remote_unreachable"
	end)
end)

describe("queue", function()
	local function item(name: string, bytes: string, log: { string }): Roblox.DeliveryItem
		return {
			name = name,
			prepare = function()
				table.insert(log, name)
				local value = request()
				value.bytes = bytes
				value.name = name
				value.review.sha256 = sha256(bytes)
				return value, nil, nil
			end,
		}
	end

	it("advances only on approval, spaces fresh sends and logs each row", function()
		local r = rig()
		local prepared: { string } = {}
		for _ = 1, 2 do
			r.push(created())
			r.push(operationDone())
			r.push(approvedAsset())
		end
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
		local outcome = Delivery.queue(r.config, { item("a", "one", prepared), item("b", "two", prepared) }, {
			spacing = 75,
			log = function(row)
				table.insert(rows, row)
			end,
		})
		expect(outcome.verdict):toBe "approved"
		expect({ hashes, reads }):toEqual { 2, 6 }
		expect(r.waits):toEqual { 75 }
		expect(#rows):toBe(2)
		expect(rows[1].assetId):toBe "12345"
		expect(rows[1].state):toBe "Approved"
	end)

	it("stops at the first moderation refusal and never prepares or sends the next item", function()
		local r = rig()
		local prepared: { string } = {}
		r.push { status = 403, body = "User is moderated" }
		local outcome = Delivery.queue(r.config, { item("a", "one", prepared), item("b", "two", prepared) })
		expect(outcome.verdict):toBe "stop"
		expect(outcome.name):toBe "a"
		expect(prepared):toEqual { "a" }
		expect(r.posts()):toBe(1)
	end)

	it("holds on a pending item without sending the next", function()
		local r = rig()
		local prepared: { string } = {}
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset(nil, "Reviewing"))
		local outcome = Delivery.queue(r.config, { item("a", "one", prepared), item("b", "two", prepared) })
		expect(outcome.verdict):toBe "hold"
		expect(prepared):toEqual { "a" }
	end)

	it("stops on an item the consumer refuses to prepare", function()
		local r = rig()
		local outcome = Delivery.queue(r.config, {
			{
				name = "held",
				prepare = function()
					return nil, "quarantined", "bytes match a held-back file"
				end,
			},
		})
		expect(outcome.verdict):toBe "stop"
		expect(outcome.reason):toBe "quarantined"
		expect(#r.requests):toBe(0)
	end)
end)

describe("native save", function()
	type Host = Roblox.DeliveryNativeHost

	type NativeOptions = {
		result: string?,
		warnings: { string }?,
		throws: boolean?,
		moderation: string?,
		creator: Roblox.DeliveryCreator?,
		inspect: boolean?,
		assetType: string?,
		assetId: number?,
		unread: boolean?,
	}

	local function native(options: NativeOptions?)
		local opts: NativeOptions = options or {}
		local calls: { create: number, readback: number, kinds: { string } } = { create = 0, readback = 0, kinds = {} }
		local host: Host = {
			inspect = if opts.inspect == false
				then function()
					return false, "contains a script"
				end
				else nil,
			create = function(_, kind, parameters)
				calls.create += 1
				table.insert(calls.kinds, kind)
				expect(parameters.creator):toEqual(GROUP)
				if opts.throws then
					error "service timeout"
				end
				return { result = opts.result or "Success", assetId = opts.assetId or 555, warnings = opts.warnings }
			end,
			readback = function(assetId)
				calls.readback += 1
				if opts.unread then
					error "asset read timed out"
				end
				return {
					assetId = assetId,
					creator = opts.creator or GROUP,
					assetType = opts.assetType or "Model",
					version = "9",
					moderation = opts.moderation,
				}
			end,
		}
		return host, calls
	end

	local function nativeRequest(): Roblox.DeliveryNativeRequest
		return {
			key = "model-1",
			object = {},
			kind = "Model",
			name = "fixture_model",
			review = review(),
			identity = { source = "workshop/fixture" },
		}
	end

	it("passes the inspected Model unchanged to group creation", function()
		local r = rig()
		local host, calls = native { moderation = "Approved" }
		local model = nativeRequest()
		local inspected: unknown = nil
		host.inspect = function(object)
			inspected = object
			return object == model.object, nil
		end
		local create = host.create
		host.create = function(object, kind, parameters)
			assert(object == inspected and kind == "Model")
			return create(object, kind, parameters)
		end
		expect(Delivery.native.save(r.config, host, model).verdict):toBe "approved"
		expect(calls.create):toBe(1)
	end)

	it("saves once and returns the asset and version after approved readback", function()
		local r = rig()
		local host, calls = native { moderation = "Approved" }
		local outcome = Delivery.native.save(r.config, host, nativeRequest())
		expect(outcome.verdict):toBe "approved"
		expect(outcome.assetId):toBe "555"
		expect(outcome.version):toBe "9"
		expect(calls.create):toBe(1)
		expect(assert(r.records["model-1"].identity).source):toBe "workshop/fixture"
		expect(assert(r.records["model-1"].review).by):toBe "reviewer"
	end)

	it("resumes a saved id by readback without creating again", function()
		local r = rig()
		local pendingHost, pendingCalls = native {}
		local first = Delivery.native.save(r.config, pendingHost, nativeRequest())
		expect(first.verdict):toBe "hold"
		expect(first.reason):toBe "pending"
		local approvedHost, approvedCalls = native { moderation = "Approved" }
		local second = Delivery.native.save(r.config, approvedHost, nativeRequest())
		expect(second.verdict):toBe "approved"
		expect(pendingCalls.create + approvedCalls.create):toBe(1)
	end)

	it("stops on rejection, a foreign creator and a failed readback hold", function()
		local rejected = rig()
		local host = native { moderation = "Rejected" }
		expect(Delivery.native.save(rejected.config, host, nativeRequest()).reason):toBe "rejected"
		local foreign = rig()
		local foreignHost = native { moderation = "Approved", creator = { kind = "user", id = "1" } }
		expect(Delivery.native.save(foreign.config, foreignHost, nativeRequest()).reason):toBe "identity"
	end)

	it("holds a warning, a failure result and a throw without retrying", function()
		local warned = rig()
		local warnHost, warnCalls = native { warnings = { "texture downscaled" } }
		local warning = Delivery.native.save(warned.config, warnHost, nativeRequest())
		expect(warning.reason):toBe "warning"
		expect(warning.assetId):toBe "555"
		expect(Delivery.native.save(warned.config, warnHost, nativeRequest()).verdict):toBe "hold"
		expect(warnCalls.create):toBe(1)

		local failed = rig()
		local failHost, failCalls = native { result = "ModerationFailed" }
		expect(Delivery.native.save(failed.config, failHost, nativeRequest()).reason):toBe "failed"
		expect(Delivery.native.save(failed.config, failHost, nativeRequest()).reason):toBe "pending"
		expect(failCalls.create):toBe(1)

		local thrown = rig()
		local throwHost, throwCalls = native { throws = true }
		expect(Delivery.native.save(thrown.config, throwHost, nativeRequest()).reason):toBe "ambiguous"
		expect(Delivery.native.save(thrown.config, throwHost, nativeRequest()).reason):toBe "ambiguous"
		expect(throwCalls.create):toBe(1)
		local approvedHost, approvedCalls = native { moderation = "Approved" }
		local resolved = Delivery.attach(thrown.config, "model-1", { assetId = "555" }, approvedHost)
		expect({ resolved.verdict, resolved.assetId }):toEqual { "approved", "555" }
		expect(Delivery.native.save(thrown.config, approvedHost, nativeRequest()).verdict):toBe "approved"
		expect(approvedCalls.create):toBe(0)
	end)

	it("keeps its record on an instance attribute so a Studio session can resume", function()
		local attributes: { [string]: unknown } = {}
		local instance: Roblox.DeliveryAttributeInstance = {
			GetAttribute = function(_self: Roblox.DeliveryAttributeInstance, key: string): unknown
				return attributes[key]
			end,
			SetAttribute = function(_self: Roblox.DeliveryAttributeInstance, key: string, value: string)
				attributes[key] = value
			end,
		}
		local http: Roblox.DeliveryAttributeJson = {
			JSONEncode = function(_self: Roblox.DeliveryAttributeJson, value: Roblox.DeliveryRecord): string
				return Lute.encode(value)
			end,
			JSONDecode = function(_self: Roblox.DeliveryAttributeJson, text: string): Roblox.DeliveryRecord
				local decoded = json.deserialize(text)
				local attempt, assetId = field(decoded, "attempt"), field(decoded, "assetId")
				assert(type(attempt) == "string")
				assert(assetId == nil or type(assetId) == "string")
				return { attempt = attempt, assetId = assetId }
			end,
		}
		local store = Delivery.native.attributeStore(instance, http)
		expect(store.read "Model"):toBeNil()
		expect(store.create("Model", { attempt = "started" })):toBe(true)
		expect(store.create("Model", { attempt = "again" })):toBe(false)
		store.write("Model", { attempt = "saved", assetId = "5" })
		expect(assert(store.read "Model").assetId):toBe "5"
		expect(type(attributes.ModelRecord)):toBe "string"
	end)

	it("keeps a record under a key that the engine would refuse as an attribute name", function()
		local attributes: { [string]: unknown } = {}
		local function name(key: string): string
			if string.find(key, "^[%w%.%-_/]+$") == nil or #key > 100 then
				error("invalid attribute name " .. key)
			end
			return key
		end
		local instance: Roblox.DeliveryAttributeInstance = {
			GetAttribute = function(_self: Roblox.DeliveryAttributeInstance, key: string): unknown
				return attributes[name(key)]
			end,
			SetAttribute = function(_self: Roblox.DeliveryAttributeInstance, key: string, value: string)
				attributes[name(key)] = value
			end,
		}
		local http: Roblox.DeliveryAttributeJson = {
			JSONEncode = function(_self: Roblox.DeliveryAttributeJson, value: Roblox.DeliveryRecord): string
				return value.attempt
			end,
			JSONDecode = function(_self: Roblox.DeliveryAttributeJson, text: string): Roblox.DeliveryRecord
				return { attempt = text }
			end,
		}
		local store = Delivery.native.attributeStore(instance, http)
		local keys: { string } = { "icon:search", "icon/3Asearch", "icon/search", "icon.search", "icon search" }
		for _, key in keys do
			expect(store.create(key, { attempt = "for " .. key })):toBe(true)
		end
		for _, key in keys do
			expect(assert(store.read(key)).attempt):toBe("for " .. key)
		end
		expect(attributes["icon/3AsearchRecordKey"]):toBe "for icon:search"
		expect(attributes["icon/searchRecord"]):toBe "for icon/search"
	end)

	it("stops when the readback names another asset", function()
		local r = rig()
		local host = native { moderation = "Approved" }
		local readback = host.readback
		host.readback = function(assetId)
			local info = readback(assetId)
			info.assetId = "556"
			return info
		end

		local outcome = Delivery.native.save(r.config, host, nativeRequest())
		expect(outcome.reason):toBe "identity"
		expect(outcome.assetId):toBe "555"
		expect(r.records["model-1"].verdict):toBeNil()
	end)

	it("records the verdict of every readback", function()
		local r = rig()
		local approving = native { moderation = "Approved" }
		Delivery.native.save(r.config, approving, nativeRequest())
		expect(r.records["model-1"].verdict):toBe "approved"
		local rejecting = native { moderation = "Rejected" }
		expect(Delivery.native.save(r.config, rejecting, nativeRequest()).reason):toBe "rejected"
		local record = r.records["model-1"]
		expect({ record.verdict, record.reason, record.moderation }):toEqual { "stop", "rejected", "Rejected" }
	end)

	it("saves again after a statement that an interrupted save created nothing", function()
		local r = rig()
		local throwing = native { throws = true }
		expect(Delivery.native.save(r.config, throwing, nativeRequest()).reason):toBe "ambiguous"
		local reopened = Delivery.attach(r.config, "model-1", { absent = "the inventory lists no such model" })
		expect(reopened.reason):toBe "unsent"
		local host, calls = native { moderation = "Approved" }
		expect(Delivery.native.save(r.config, host, nativeRequest()).verdict):toBe "approved"
		expect(calls.create):toBe(1)
	end)

	it("attaches a native asset only after a readback confirmed it", function()
		local r = rig()
		local host = native { throws = true }
		Delivery.native.save(r.config, host, nativeRequest())
		local offline = table.clone(r.config)
		offline.send = nil
		local unread = Delivery.attach(offline, "model-1", { assetId = "555" })
		expect(unread.reason):toBe "invalid"
		expect(unread.detail):toContain "pass the native host"
		local foreign = native { moderation = "Approved", creator = { kind = "user", id = "1" } }
		expect(Delivery.attach(offline, "model-1", { assetId = "555" }, foreign).reason):toBe "identity"
		local broken = native { unread = true }
		expect(Delivery.attach(offline, "model-1", { assetId = "555" }, broken).reason):toBe "remote_unreachable"
		expect(r.records["model-1"].attempt):toBe "started"
		expect(r.records["model-1"].assetId):toBeNil()
		local waiting = native {}
		expect(Delivery.attach(offline, "model-1", { assetId = "555" }, waiting).reason):toBe "pending"
		expect(r.records["model-1"].assetId):toBe "555"
		expect(#r.requests):toBe(0)
	end)

	it("attaches a native asset through the transport when it has no native host", function()
		local r = rig()
		local throwing = native { throws = true }
		Delivery.native.save(r.config, throwing, nativeRequest())
		local asset = approvedAsset()
		asset.body = string.gsub(assert(asset.body), '"Image"', '"Model"')
		r.push(asset)
		expect(Delivery.attach(r.config, "model-1", { assetId = "12345" }).verdict):toBe "approved"
	end)

	it("replaces a recorded asset that no readback confirmed", function()
		local r = rig()
		local throwing = native { throws = true }
		Delivery.native.save(r.config, throwing, nativeRequest())
		r.records["model-1"].attempt = "resolved"
		r.records["model-1"].assetId = "111"
		local foreign = native { moderation = "Approved", creator = { kind = "user", id = "1" } }
		expect(Delivery.native.save(r.config, foreign, nativeRequest()).reason):toBe "identity"
		local host = native { moderation = "Approved" }
		expect(Delivery.attach(r.config, "model-1", { assetId = "555" }, host).verdict):toBe "approved"
		expect(Delivery.native.save(r.config, host, nativeRequest()).assetId):toBe "555"
		local again = Delivery.attach(r.config, "model-1", { assetId = "777" }, host)
		expect(again.reason):toBe "invalid"
		expect(again.detail):toContain "already holds asset 555"
	end)

	it("refuses an absent statement while a native record names an asset", function()
		local r = rig()
		local throwing = native { throws = true }
		Delivery.native.save(r.config, throwing, nativeRequest())
		local waiting = native {}
		expect(Delivery.attach(r.config, "model-1", { assetId = "555" }, waiting).reason):toBe "pending"
		local refused = Delivery.attach(r.config, "model-1", { absent = "the inventory lists no such model" }, waiting)
		expect(refused.reason):toBe "invalid"
		expect(refused.detail):toContain "already holds asset 555"
		local host, calls = native { moderation = "Approved" }
		local saved = Delivery.native.save(r.config, host, nativeRequest())
		expect({ saved.verdict, saved.assetId }):toEqual { "approved", "555" }
		expect(calls.create):toBe(0)
	end)

	it("reports both assets when a statement reopens a save that is still running", function()
		local r = rig()
		local host, calls = native { moderation = "Approved" }
		local slow = table.clone(host)
		slow.create = function(object, kind, parameters)
			local reopened = Delivery.attach(r.config, "model-1", { absent = "the inventory lists no such model" })
			expect(reopened.reason):toBe "unsent"
			local other = native { moderation = "Approved", assetId = 556 }
			expect(Delivery.native.save(r.config, other, nativeRequest()).assetId):toBe "556"
			return host.create(object, kind, parameters)
		end
		local outcome = Delivery.native.save(r.config, slow, nativeRequest())
		expect({ outcome.verdict, outcome.reason }):toEqual { "stop", "duplicate" }
		expect(outcome.detail):toContain "asset 555"
		expect(outcome.detail):toContain "asset 556"
		expect(Delivery.native.save(r.config, host, nativeRequest()).reason):toBe "duplicate"
		expect(calls.create):toBe(1)
		local kept = Delivery.attach(r.config, "model-1", { assetId = "555" }, host)
		expect({ kept.verdict, kept.assetId }):toEqual { "approved", "555" }
		expect(Delivery.native.save(r.config, host, nativeRequest()).verdict):toBe "approved"
	end)

	it("returns the asset of a save that cannot be recorded", function()
		local r = rig()
		local host, calls = native { moderation = "Approved" }
		r.config.store.write = function(): ()
			error "attribute too large"
		end
		local outcome = Delivery.native.save(r.config, host, nativeRequest())
		expect({ outcome.verdict, outcome.reason, outcome.assetId }):toEqual { "stop", "unrecorded", "555" }
		expect(outcome.detail):toContain "attribute too large"
		expect(calls.create):toBe(1)
	end)

	it("refuses an uninspected object or missing review before any save", function()
		local r = rig()
		local host, calls = native { inspect = false }
		expect(Delivery.native.save(r.config, host, nativeRequest()).reason):toBe "inspection"
		local unreviewed = nativeRequest()
		unreviewed.review.verdict = "unsure"
		expect(Delivery.native.save(r.config, host, unreviewed).reason):toBe "unreviewed"
		expect(calls.create):toBe(0)
		expect(r.records["model-1"]):toBeNil()
	end)

	it("saves a keyframe sequence as an Animation and stops a readback of another type", function()
		local r = rig()
		local clip = nativeRequest()
		clip.key = "clip-1"
		clip.kind = "Animation"
		clip.name = "fixture_clip"
		local host, calls = native { moderation = "Approved", assetType = "Animation" }
		local outcome = Delivery.native.save(r.config, host, clip)
		expect(outcome.verdict):toBe "approved"
		expect(calls.kinds):toEqual { "Animation" }
		expect(assert(outcome.record).kind):toBe "Animation"
		local other = rig()
		local modelHost = native { moderation = "Approved", assetType = "Model" }
		local mismatch = Delivery.native.save(other.config, modelHost, clip)
		expect(mismatch.reason):toBe "identity"
		expect(assert(other.records["clip-1"]).assetId):toBe "555"
	end)
end)

describe("native adopt", function()
	type Host = Roblox.DeliveryNativeHost

	type Reading = {
		creator: Roblox.DeliveryCreator?,
		assetType: string?,
		moderation: string?,
		id: string?,
		throws: boolean?,
	}

	local function reader(info: Reading)
		local calls = { create = 0, readback = 0 }
		local host: Host = {
			create = function()
				calls.create += 1
				return { result = "Success", assetId = 1 }
			end,
			readback = function(assetId)
				calls.readback += 1
				if info.throws then
					error "asset read timed out"
				end
				return {
					assetId = info.id or assetId,
					creator = info.creator or GROUP,
					assetType = info.assetType or "Mesh",
					version = "3",
					moderation = info.moderation,
				}
			end,
		}
		return host, calls
	end

	local function adoption(): Roblox.DeliveryReview
		return { by = "reviewer", verdict = "complies", shows = "a mesh saved by hand before recovery" }
	end

	it("records a hand-published asset after its readback confirms the creator and kind", function()
		local r = rig()
		local host, calls = reader { moderation = "Approved" }
		local outcome = Delivery.native.adopt(r.config, host, "mesh-1", "777", adoption(), "Mesh")
		expect(outcome.verdict):toBe "approved"
		expect(outcome.assetId):toBe "777"
		expect(calls.create):toBe(0)
		local record = assert(r.records["mesh-1"])
		expect(record.attempt):toBe "adopted"
		expect(record.kind):toBe "Mesh"
		expect(record.assetId):toBe "777"
		expect(record.moderation):toBe "Approved"
		expect(assert(record.review).by):toBe "reviewer"
		expect(assert(record.creator).id):toBe(GROUP.id)
	end)

	it("lets save resume an adopted record by readback without creating", function()
		local r = rig()
		local pendingHost = reader { moderation = "Reviewing" }
		local pending = Delivery.native.adopt(r.config, pendingHost, "mesh-1", "777", adoption(), "Mesh")
		expect(pending.verdict):toBe "hold"
		expect(pending.reason):toBe "pending"
		expect(assert(r.records["mesh-1"]).assetId):toBe "777"
		local approvedHost, calls = reader { moderation = "Approved" }
		local resumed = Delivery.native.save(r.config, approvedHost, {
			key = "mesh-1",
			object = nil,
			kind = "Mesh",
			name = "fixture_mesh",
			review = review(),
		})
		expect(resumed.verdict):toBe "approved"
		expect(calls.create):toBe(0)
		local again = Delivery.native.adopt(r.config, approvedHost, "mesh-1", "777", adoption(), "Mesh")
		expect(again.verdict):toBe "approved"
		expect(calls.create):toBe(0)
	end)

	it("writes no record when the readback names another creator, kind or asset", function()
		local cases: { Reading } = {
			{ creator = { kind = "user", id = "42" }, moderation = "Approved" },
			{ assetType = "Image", moderation = "Approved" },
			{ id = "778", moderation = "Approved" },
		}
		for _, case in cases do
			local r = rig()
			local host = reader(case)
			local outcome = Delivery.native.adopt(r.config, host, "mesh-1", "777", adoption(), "Mesh")
			expect(outcome.verdict):toBe "stop"
			expect(outcome.reason):toBe "identity"
			expect(r.records["mesh-1"]):toBeNil()
		end
	end)

	it("holds an unreadable asset without a record and records a rejection", function()
		local r = rig()
		local host = reader { throws = true }
		local unreachable = Delivery.native.adopt(r.config, host, "mesh-1", "777", adoption(), "Mesh")
		expect(unreachable.verdict):toBe "hold"
		expect(unreachable.reason):toBe "remote_unreachable"
		expect(r.records["mesh-1"]):toBeNil()
		local rejected =
			Delivery.native.adopt(r.config, reader { moderation = "Rejected" }, "mesh-1", "777", adoption(), "Mesh")
		expect(rejected.reason):toBe "rejected"
		expect(assert(r.records["mesh-1"]).moderation):toBe "Rejected"
	end)

	it("refuses an unreviewed adoption, a malformed id and a key that names another asset", function()
		local r = rig()
		local host, calls = reader { moderation = "Approved" }
		local unsure = adoption()
		unsure.verdict = "unsure"
		expect(Delivery.native.adopt(r.config, host, "mesh-1", "777", unsure, "Mesh").reason):toBe "unreviewed"
		expect(Delivery.native.adopt(r.config, host, "mesh-1", "rbx-777", adoption(), "Mesh").reason):toBe "invalid"
		expect(Delivery.native.adopt(r.config, host, "mesh-1", "777", adoption(), "").reason):toBe "invalid"
		expect(calls.readback):toBe(0)
		expect(Delivery.native.adopt(r.config, host, "mesh-1", "777", adoption(), "Mesh").verdict):toBe "approved"
		local other = Delivery.native.adopt(r.config, host, "mesh-1", "900", adoption(), "Mesh")
		expect(other.reason):toBe "identity"
		expect(assert(r.records["mesh-1"]).assetId):toBe "777"
	end)
end)

describe("native records", function()
	it("exports the named records in order as plain copies and lists missing keys", function()
		local r = rig()
		r.records.texture = { attempt = "saved", kind = "Image", assetId = "2", creator = GROUP }
		r.records.mesh = { attempt = "adopted", kind = "Mesh", assetId = "1", creator = GROUP }
		local exported = Delivery.native.records(r.config.store, { "mesh", "texture", "model", "mesh" })
		expect(#exported.records):toBe(2)
		expect(exported.records[1].key):toBe "mesh"
		expect(exported.records[2].key):toBe "texture"
		expect(exported.records[1].record.assetId):toBe "1"
		expect(exported.missing):toEqual { "model" }
		assert(exported.records[1].record.creator).id = "changed"
		expect(assert(r.records.mesh.creator).id):toBe(GROUP.id)
		local encoded = Lute.encode(exported)
		local meshAt = string.find(encoded, '"key":"mesh"', 1, true)
		local textureAt = string.find(encoded, '"key":"texture"', 1, true)
		expect(meshAt ~= nil and textureAt ~= nil and meshAt < textureAt):toBe(true)
		expect(field(json.deserialize(encoded), "missing")):toEqual { "model" }
	end)
end)

describe("provenance link", function()
	local manifest = {
		id = "fixture.brief.v1/delivery",
		receiptId = "fixture.run",
		receiptFingerprint = "gen-fp2-receipt",
		fingerprint = "gen-fp2-manifest",
		entries = {
			{
				semanticId = "fixture.icon",
				artifactId = "fixture.icon.v1",
				digest = DIGEST,
				reviewId = "fixture.review",
				reviewFingerprint = "gen-fp2-review",
				derivationFingerprint = "gen-fp2-derivation",
			},
		},
	}

	it("builds a link from a manifest entry and refuses an entry the manifest does not deliver", function()
		local link = assert((Delivery.provenance(manifest, "fixture.icon")))
		expect(link):toEqual {
			artifactId = "fixture.icon.v1",
			semanticId = "fixture.icon",
			sha256 = DIGEST,
			receiptId = "fixture.run",
			receiptFingerprint = "gen-fp2-receipt",
			manifestId = "fixture.brief.v1/delivery",
			manifestFingerprint = "gen-fp2-manifest",
			reviewId = "fixture.review",
			reviewFingerprint = "gen-fp2-review",
			derivationFingerprint = "gen-fp2-derivation",
		}
		local absent, reason = Delivery.provenance(manifest, "fixture.other")
		expect(absent):toBeNil()
		expect(reason):toContain "fixture.other"
		expect((Delivery.provenance({ entries = {} }, "fixture.icon"))):toBeNil()
	end)

	it("keeps the link in the upload record from the write-ahead onward", function()
		local r = rig()
		r.push(created())
		r.push(operationDone())
		r.push(approvedAsset())
		local linked = request()
		linked.provenance = Delivery.provenance(manifest, "fixture.icon")
		local outcome = Delivery.upload(r.config, linked)
		expect(outcome.verdict):toBe "approved"
		local stored = assert(r.records[DIGEST].provenance)
		expect(stored.receiptFingerprint):toBe "gen-fp2-receipt"
		expect(stored.derivationFingerprint):toBe "gen-fp2-derivation"
		expect(assert(assert(outcome.record).provenance).artifactId):toBe "fixture.icon.v1"
		assert(linked.provenance).receiptId = "changed after the call"
		expect(stored.receiptId):toBe "fixture.run"
	end)

	it("refuses a link to other bytes or to no record before anything is sent", function()
		local cases: { { link: { [string]: unknown }, detail: string } } = {
			{
				link = { artifactId = "a", receiptFingerprint = "r", sha256 = string.rep("0", 64) },
				detail = "other bytes",
			},
			{ link = { artifactId = "a" }, detail = "neither a receipt nor a derivation" },
			{ link = { receiptFingerprint = "r" }, detail = "names no artifact" },
			{ link = { artifactId = "a", receiptFingerprint = "r", apiKey = "x" }, detail = "unknown field" },
			{ link = { artifactId = "a", derivationFingerprint = 7 }, detail = "non-empty string" },
		}
		for _, case in cases do
			local r = rig()
			local upload: { [string]: unknown } = {
				label = "icons/fixture.png",
				bytes = BYTES,
				name = "fixture",
				format = "png",
				review = review(),
				provenance = case.link,
			}
			local ok, outcome = Test.protectedCall(Delivery.upload, r.config, upload)
			expect(ok):toBe(true)
			expect(field(outcome, "verdict")):toBe "stop"
			expect(field(outcome, "reason")):toBe "invalid"
			expect(field(outcome, "detail")):toContain(case.detail)
			expect(r.posts()):toBe(0)
			expect(next(r.records)):toBeNil()
		end
	end)

	it("records a derivation link on a native save and on an adoption", function()
		local r = rig()
		local host: Roblox.DeliveryNativeHost = {
			create = function()
				return { result = "Success", assetId = 555 }
			end,
			readback = function(assetId)
				return {
					assetId = assetId,
					creator = GROUP,
					assetType = "Model",
					version = "1",
					moderation = "Approved",
				}
			end,
		}
		local link: Roblox.DeliveryProvenance =
			{ artifactId = "fixture.model.v1", derivationFingerprint = "gen-fp2-derivation" }
		local saved = Delivery.native.save(r.config, host, {
			key = "model-1",
			object = {},
			kind = "Model",
			name = "fixture_model",
			review = review(),
			provenance = link,
		})
		expect(saved.verdict):toBe "approved"
		expect(assert(r.records["model-1"].provenance)):toEqual(link)
		local adopted = Delivery.native.adopt(r.config, host, "model-2", "777", review(), "Model", link)
		expect(adopted.verdict):toBe "approved"
		expect(assert(assert(adopted.record).provenance).artifactId):toBe "fixture.model.v1"
		local exported = Delivery.native.records(r.config.store, { "model-1" })
		expect(assert(exported.records[1].record.provenance).derivationFingerprint):toBe "gen-fp2-derivation"
		local unlinked =
			Delivery.native.adopt(r.config, host, "model-3", "778", review(), "Model", { artifactId = "x" })
		expect(unlinked.reason):toBe "invalid"
		expect(r.records["model-3"]):toBeNil()
	end)
end)

return nil
