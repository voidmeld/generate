--!strict

local json = require "@std/json"
local Lute = require "@verify/src/lute"
local Roblox = require "../src/roblox"
local Wire = require "../src/roblox/wire"
local Test = require "./harness"
local Fixture = require "./fixtures/delivery"

type Rig = Fixture.Rig
type Expected = Fixture.Expected
type Record = Roblox.DeliveryRecord
type Json = Roblox.DeliveryAttributeJson
type Instance = Roblox.DeliveryAttributeInstance
type Host = {
	result: string?,
	warnings: { string }?,
	throws: boolean?,
	moderation: string?,
	creator: Roblox.DeliveryCreator?,
	inspect: boolean?,
	assetType: string?,
	assetId: number?,
	readbackId: string?,
	unread: boolean?,
}

local describe, it, expect = Test.describe, Test.it, Test.expect
local Delivery, field = Roblox.delivery, Wire.field
local DIGEST, GROUP, NONE = Fixture.DIGEST, Fixture.GROUP, Fixture.NONE
local request, matches, expectOutcome = Fixture.upload, Fixture.matches, Fixture.expectOutcome

local APPROVED: Host = { moderation = "Approved" }
local REJECTED: Host = { moderation = "Rejected" }
local FOREIGN: Host = { moderation = "Approved", creator = { kind = "user", id = "1" } }
local THROWS: Host = { throws = true }

local function case(name: string, run: (Rig) -> ())
	it(name, function() run(Fixture.rig()) end)
end

local function native(r: Rig, host: Host, assetType: string?): Roblox.DeliveryNativeHost
	return {
		inspect = if host.inspect == false then function() return false, "contains a script" end else nil,
		create = function(_, kind, parameters)
			table.insert(r.native.creates, kind)
			expect(parameters.creator):toEqual(GROUP)
			if host.throws then error "service timeout" end
			return { result = host.result or "Success", assetId = host.assetId or 555, warnings = host.warnings }
		end,
		readback = function(assetId)
			r.native.readbacks += 1
			if host.unread then error "asset read timed out" end
			return {
				assetId = host.readbackId or assetId,
				creator = host.creator or GROUP,
				assetType = host.assetType or assetType or "Model",
				version = "9",
				moderation = host.moderation,
			}
		end,
	}
end

local function saving(key: string?, kind: string?): Roblox.DeliveryNativeRequest
	return {
		key = key or "model-1",
		object = {},
		kind = kind or "Model",
		name = "fixture_model",
		review = request().review,
		identity = { source = "workshop/fixture" },
	}
end

local function saves(r: Rig, host: Host, expected: Expected, value: Roblox.DeliveryNativeRequest?)
	local wanted = value or saving()
	expectOutcome(r, wanted.key, Delivery.native.save(r.config, native(r, host, wanted.kind), wanted), expected)
end

local function attaches(r: Rig, host: Host?, reference: Roblox.DeliveryReference, expected: Expected)
	local given = if host then native(r, host) else nil
	expectOutcome(r, "model-1", Delivery.attach(r.config, "model-1", reference, given), expected)
end

describe("native save", function()
	local ABSENT: Roblox.DeliveryReference = { absent = "the inventory lists no such model" }
	local HELD: Expected = { reason = "invalid", says = "already holds asset 555" }

	case("passes the inspected Model unchanged to group creation", function(r)
		local host, model = native(r, APPROVED), saving()
		local create = host.create
		local inspected: unknown = nil
		host.inspect = function(object)
			inspected = object
			return object == model.object, nil
		end
		host.create = function(object, kind, parameters)
			assert(object == inspected and kind == "Model")
			return create(object, kind, parameters)
		end
		local outcome = Delivery.native.save(r.config, host, model)
		expectOutcome(r, "model-1", outcome, { verdict = "approved", creates = 1 })
	end)

	case("saves once and returns the asset and version after approved readback", function(r)
		local saved = { identity = { source = "workshop/fixture" }, review = { by = "reviewer" } }
		saves(r, APPROVED, { verdict = "approved", assetId = "555", version = "9", creates = 1, saved = saved })
	end)

	case("resumes a saved id by readback without creating again", function(r)
		saves(r, {}, { verdict = "hold", reason = "pending" })
		saves(r, APPROVED, { verdict = "approved", creates = 1 })
	end)

	it("stops on rejection, a foreign creator and a failed readback hold", function()
		saves(Fixture.rig(), REJECTED, { reason = "rejected" })
		saves(Fixture.rig(), FOREIGN, { reason = "identity" })
	end)

	it("holds a warning, a failure result and a throw without retrying", function()
		local warned, failed, thrown = Fixture.rig(), Fixture.rig(), Fixture.rig()
		local warning: Host = { warnings = { "texture downscaled" } }
		saves(warned, warning, { reason = "warning", assetId = "555" })
		saves(warned, warning, { verdict = "hold", creates = 1 })
		saves(failed, { result = "ModerationFailed" }, { reason = "failed" })
		saves(failed, { result = "ModerationFailed" }, { reason = "pending", creates = 1 })
		saves(thrown, THROWS, { reason = "ambiguous" })
		saves(thrown, THROWS, { reason = "ambiguous", creates = 1 })
		attaches(thrown, APPROVED, { assetId = "555" }, { verdict = "approved", assetId = "555" })
		saves(thrown, APPROVED, { verdict = "approved", creates = 1 })
	end)

	local function attributeStore(check: ((name: string) -> ())?): (Roblox.DeliveryStore, { [string]: unknown })
		local attributes: { [string]: unknown } = {}
		local instance: Instance = {
			GetAttribute = function(_self: Instance, name: string): unknown
				if check then check(name) end
				return attributes[name]
			end,
			SetAttribute = function(_self: Instance, name: string, value: string)
				if check then check(name) end
				attributes[name] = value
			end,
		}
		local http: Json = {
			JSONEncode = function(_self: Json, value: Record): string return Lute.encode(value) end,
			JSONDecode = function(_self: Json, text: string): Record
				local decoded = json.deserialize(text)
				local attempt, assetId = field(decoded, "attempt"), field(decoded, "assetId")
				assert(type(attempt) == "string")
				assert(assetId == nil or type(assetId) == "string")
				return { attempt = attempt, assetId = assetId }
			end,
		}
		return Delivery.native.attributeStore(instance, http), attributes
	end

	it("keeps its record on an instance attribute so a Studio session can resume", function()
		local store, attributes = attributeStore()
		expect(store.read "Model"):toBeNil()
		expect(store.create("Model", { attempt = "started" })):toBe(true)
		expect(store.create("Model", { attempt = "again" })):toBe(false)
		store.write("Model", { attempt = "saved", assetId = "5" })
		matches(store.read "Model", { assetId = "5" })
		expect(type(attributes.ModelRecord)):toBe "string"
	end)

	it("keeps a record under a key that the engine would refuse as an attribute name", function()
		local store, attributes = attributeStore(function(name)
			if string.find(name, "^[%w%.%-_/]+$") == nil or #name > 100 then
				error("invalid attribute name " .. name)
			end
		end)
		local keys: { string } = { "icon:search", "icon/3Asearch", "icon/search", "icon.search", "icon search" }
		for _, key in keys do
			expect(store.create(key, { attempt = "for " .. key })):toBe(true)
		end
		for _, key in keys do
			matches(store.read(key), { attempt = "for " .. key })
		end
		expect(attributes["icon/3AsearchRecordKey"]):toBe(Lute.encode { attempt = "for icon:search" })
		expect(attributes["icon/searchRecord"]):toBe(Lute.encode { attempt = "for icon/search" })
	end)

	case("stops when the readback names another asset", function(r)
		local other: Host = { moderation = "Approved", readbackId = "556" }
		saves(r, other, { reason = "identity", assetId = "555", saved = { verdict = NONE } })
	end)

	case("records the verdict of every readback", function(r)
		local rejected = { verdict = "stop", reason = "rejected", moderation = "Rejected" }
		saves(r, APPROVED, { saved = { verdict = "approved" } })
		saves(r, REJECTED, { reason = "rejected", saved = rejected })
	end)

	case("saves again after a statement that an interrupted save created nothing", function(r)
		saves(r, THROWS, { reason = "ambiguous", creates = 1 })
		attaches(r, nil, ABSENT, { reason = "unsent" })
		saves(r, APPROVED, { verdict = "approved", creates = 2 })
	end)

	case("attaches a native asset only after a readback confirmed it", function(r)
		saves(r, THROWS, {})
		r.config.send = nil
		attaches(r, nil, { assetId = "555" }, { reason = "invalid", says = "pass the native host" })
		attaches(r, FOREIGN, { assetId = "555" }, { reason = "identity" })
		local unread = { reason = "remote_unreachable", saved = { attempt = "started", assetId = NONE } }
		attaches(r, { unread = true }, { assetId = "555" }, unread)
		attaches(r, {}, { assetId = "555" }, { reason = "pending", requests = 0, saved = { assetId = "555" } })
	end)

	case("attaches a native asset through the transport when it has no native host", function(r)
		saves(r, THROWS, {})
		r.push { Fixture.readback "Model" }
		attaches(r, nil, { assetId = "12345" }, { verdict = "approved" })
	end)

	case("replaces a recorded asset that no readback confirmed", function(r)
		saves(r, THROWS, {})
		r.records["model-1"].attempt, r.records["model-1"].assetId = "resolved", "111"
		saves(r, FOREIGN, { reason = "identity" })
		attaches(r, APPROVED, { assetId = "555" }, { verdict = "approved" })
		saves(r, APPROVED, { assetId = "555" })
		attaches(r, APPROVED, { assetId = "777" }, HELD)
	end)

	case("refuses an absent statement while a native record names an asset", function(r)
		saves(r, THROWS, { creates = 1 })
		attaches(r, {}, { assetId = "555" }, { reason = "pending" })
		attaches(r, {}, ABSENT, HELD)
		saves(r, APPROVED, { verdict = "approved", assetId = "555", creates = 1 })
	end)

	case("reports both assets when a statement reopens a save that is still running", function(r)
		local slow = native(r, APPROVED)
		local create = slow.create
		slow.create = function(object, kind, parameters)
			attaches(r, nil, ABSENT, { reason = "unsent" })
			saves(r, { moderation = "Approved", assetId = 556 }, { assetId = "556" })
			return create(object, kind, parameters)
		end
		local outcome = Delivery.native.save(r.config, slow, saving())
		expectOutcome(r, "model-1", outcome, { verdict = "stop", creates = 2 })
		Fixture.explains(outcome, "duplicate", "asset 555", "asset 556")
		saves(r, APPROVED, { reason = "duplicate", creates = 2 })
		attaches(r, APPROVED, { assetId = "555" }, { verdict = "approved", assetId = "555" })
		saves(r, APPROVED, { verdict = "approved" })
	end)

	case("returns the asset of a save that cannot be recorded", function(r)
		r.config.store.write = function(): () error "attribute too large" end
		local unrecorded = { verdict = "stop", reason = "unrecorded", assetId = "555", creates = 1 }
		unrecorded.says = "attribute too large"
		saves(r, APPROVED, unrecorded)
	end)

	case("refuses an uninspected object or missing review before any save", function(r)
		saves(r, { inspect = false }, { reason = "inspection" })
		local unreviewed = saving()
		unreviewed.review.verdict = "unsure"
		saves(r, { inspect = false }, { reason = "unreviewed", creates = 0, saved = NONE }, unreviewed)
	end)

	case("saves a keyframe sequence as an Animation and stops a readback of another type", function(r)
		local clip = saving("clip-1", "Animation")
		saves(r, APPROVED, { verdict = "approved", record = { kind = "Animation" } }, clip)
		expect(r.native.creates):toEqual { "Animation" }
		local mistyped: Host = { moderation = "Approved", assetType = "Model" }
		saves(Fixture.rig(), mistyped, { reason = "identity", saved = { assetId = "555" } }, clip)
	end)
end)

describe("native adopt", function()
	local function adopts(r: Rig, host: Host, expected: Expected, id: string?, verdict: string?, kind: string?)
		local review: Roblox.DeliveryReview =
			{ by = "reviewer", verdict = verdict or "complies", shows = "a mesh saved by hand before recovery" }
		local given = native(r, host, "Mesh")
		local outcome = Delivery.native.adopt(r.config, given, "mesh-1", id or "777", review, kind or "Mesh")
		expectOutcome(r, "mesh-1", outcome, expected)
	end

	case(
		"records a hand-published asset after its readback confirms the creator and kind",
		function(r)
			adopts(r, APPROVED, {
				verdict = "approved",
				assetId = "777",
				creates = 0,
				saved = {
					attempt = "adopted",
					kind = "Mesh",
					assetId = "777",
					moderation = "Approved",
					review = { by = "reviewer" },
					creator = { id = GROUP.id },
				},
			})
		end
	)

	case("lets save resume an adopted record by readback without creating", function(r)
		adopts(r, { moderation = "Reviewing" }, { verdict = "hold", reason = "pending", saved = { assetId = "777" } })
		local resumed = saving("mesh-1", "Mesh")
		resumed.object, resumed.identity = nil, nil
		saves(r, APPROVED, { verdict = "approved", creates = 0 }, resumed)
		adopts(r, APPROVED, { verdict = "approved", creates = 0 })
	end)

	it("writes no record when the readback names another creator, kind or asset", function()
		local readings: { Host } = {
			FOREIGN,
			{ assetType = "Image", moderation = "Approved" },
			{ readbackId = "778", moderation = "Approved" },
		}
		for _, reading in readings do
			adopts(Fixture.rig(), reading, { verdict = "stop", reason = "identity", saved = NONE })
		end
	end)

	case("holds an unreadable asset without a record and records a rejection", function(r)
		adopts(r, { unread = true }, { verdict = "hold", reason = "remote_unreachable", saved = NONE })
		adopts(r, REJECTED, { reason = "rejected", saved = { moderation = "Rejected" } })
	end)

	case("refuses an unreviewed adoption, a malformed id and a key that names another asset", function(r)
		adopts(r, APPROVED, { reason = "unreviewed" }, nil, "unsure")
		adopts(r, APPROVED, { reason = "invalid" }, "rbx-777")
		adopts(r, APPROVED, { reason = "invalid", readbacks = 0 }, nil, nil, "")
		adopts(r, APPROVED, { verdict = "approved" })
		adopts(r, APPROVED, { reason = "identity", saved = { assetId = "777" } }, "900")
	end)
end)

describe("native records", function()
	case("exports the named records in order as plain copies and lists missing keys", function(r)
		r.records.texture = { attempt = "saved", kind = "Image", assetId = "2", creator = GROUP }
		r.records.mesh = { attempt = "adopted", kind = "Mesh", assetId = "1", creator = GROUP }
		local exported = Delivery.native.records(r.config.store, { "mesh", "texture", "model", "mesh" })
		local first, second = exported.records[1], exported.records[2]
		expect({ #exported.records, first.key, second.key }):toEqual { 2, "mesh", "texture" }
		expect(first.record.assetId):toBe "1"
		expect(exported.missing):toEqual { "model" }
		assert(first.record.creator).id = "changed"
		expect(assert(r.records.mesh.creator).id):toBe "1234567"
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
		expect((Delivery.provenance(manifest, "fixture.icon"))):toEqual {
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

	case("keeps the link in the upload record from the write-ahead onward", function(r)
		r.push(Fixture.completed())
		local linked = request()
		linked.provenance = Delivery.provenance(manifest, "fixture.icon")
		local outcome = Delivery.upload(r.config, linked)
		assert(linked.provenance).receiptId = "changed after the call"
		expectOutcome(r, DIGEST, outcome, {
			verdict = "approved",
			record = { provenance = { artifactId = "fixture.icon.v1" } },
			saved = {
				provenance = {
					receiptId = "fixture.run",
					receiptFingerprint = "gen-fp2-receipt",
					derivationFingerprint = "gen-fp2-derivation",
				},
			},
		})
	end)

	it("refuses a link to other bytes or to no record before anything is sent", function()
		local links: { [string]: { [string]: unknown } } = {
			["other bytes"] = { artifactId = "a", receiptFingerprint = "r", sha256 = string.rep("0", 64) },
			["neither a receipt nor a derivation"] = { artifactId = "a" },
			["names no artifact"] = { receiptFingerprint = "r" },
			["unknown field"] = { artifactId = "a", receiptFingerprint = "r", apiKey = "x" },
			["non-empty string"] = { artifactId = "a", derivationFingerprint = 7 },
		}
		for says, link in links do
			local r = Fixture.rig()
			local upload = assert(Wire.object(request()))
			upload.provenance = link
			local called, outcome = Test.protectedCall(Delivery.upload, r.config, upload)
			expect(called):toBe(true)
			expectOutcome(r, DIGEST, outcome, { verdict = "stop", reason = "invalid", says = says, posts = 0 })
			expect(next(r.records)):toBeNil()
		end
	end)

	case("records a derivation link on a native save and on an adoption", function(r)
		local host, review = native(r, APPROVED), request().review
		local link: Roblox.DeliveryProvenance =
			{ artifactId = "fixture.model.v1", derivationFingerprint = "gen-fp2-derivation" }
		local linked = saving()
		linked.identity, linked.provenance = nil, link
		saves(r, APPROVED, { verdict = "approved" }, linked)
		expect(r.records["model-1"].provenance):toEqual(link)
		local adopted = Delivery.native.adopt(r.config, host, "model-2", "777", review, "Model", link)
		matches(adopted, { verdict = "approved", record = { provenance = { artifactId = "fixture.model.v1" } } })
		local exported = Delivery.native.records(r.config.store, { "model-1" })
		matches(exported.records[1].record.provenance, { derivationFingerprint = "gen-fp2-derivation" })
		local unlinked = Delivery.native.adopt(r.config, host, "model-3", "778", review, "Model", { artifactId = "x" })
		expectOutcome(r, "model-3", unlinked, { reason = "invalid", saved = NONE })
	end)
end)

return nil
