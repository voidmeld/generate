--!strict
local Generate = require "../src/core"
local Roblox = require "../src/roblox"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

describe("delivery evidence", function()
	it("rejects held paths, copied payloads and sidecar references", function()
		local check = Roblox.delivery.quarantineRefusal
		expect(check({ path = "a\\held-back\\x" }, "bytes", "d")):toContain "source"
		expect(check({ path = "x", digests = { d = "held" } }, "bytes", "d")):toContain "held"
		expect(check({ path = "x", sidecar = "blocked", markers = { "blocked" } }, "bytes", "d")):toContain "marker"
		expect(check({ path = "x", markers = { "abc" } }, "abc", "d")):toContain "marker"
		expect(check({ path = "x" }, "bytes", "d")):toBe(nil)
	end)
	it("requires a readable dependency list for binary sources", function()
		local check = Roblox.delivery.quarantineRefusal
		expect(check({ path = "m" }, "<roblox!", "d")):toContain "reader"
		expect(check({ path = "m", readModel = Roblox.rbxm.read }, "<roblox!", "d")):toContain "dependencies"
		expect(check({
			path = "m",
			markers = { "42" },
			readModel = function(_: string)
				return { ok = true, assetIds = { 42 } }
			end,
		}, "<roblox!", "d")):toContain "dependency"
	end)
	it("binds review to exact bytes", function()
		local review: Roblox.DeliveryReview =
			{ by = "observer", verdict = "complies", shows = "blue square", sha256 = "a" }
		expect(Roblox.delivery.reviewRefusal(review, "b")):toContain "bytes"
		expect(Roblox.delivery.reviewRefusal(review, "a")):toBe(nil)
		review.verdict = "hold"
		expect(Roblox.delivery.reviewRefusal(review, "a")):toContain "verdict"
	end)
	it("retains evidence paths and enforces owner and coverage", function()
		local entry = { semanticId = "icon", evidence = "recorded", evidencePath = "source.json" }
		local row = {
			schema = "v1",
			id = "r",
			basis = "authored",
			policy = "policy",
			statement = "original",
			ownership = { owner = "studio" },
			evidenceField = "source",
			covers = { entry },
		}
		local function parse(): Generate.RightsRecord
			return Generate.parseRightsRecord(row, "v1", function(owner)
				return owner.owner == "studio"
			end)
		end
		expect(parse().coverPaths.icon):toBe "source.json"
		expect(parse().covers.icon):toBe "recorded"
		row.ownership.owner = "other"
		expect((pcall(parse))):toBe(false)
		row.ownership.owner = "studio"
		table.insert(row.covers, entry)
		expect((pcall(parse))):toBe(false)
		table.remove(row.covers)
		entry.evidence = " "
		expect((pcall(parse))):toBe(false)
	end)
	it("bakes sorted escaped literals and refuses nonfinite numbers", function()
		local source = Generate.bakeManifest { z = {}, a = { y = 42, x = 'a"b' } }
		expect(source):toBe '--!strict\n\nreturn table.freeze {\n\t["a"] = table.freeze {\n\t\t["x"] = "a\\"b",\n\t\t["y"] = 42,\n\t},\n\t["z"] = table.freeze {\n\t},\n}\n'
		expect((pcall(Generate.bakeManifest, { a = { x = math.huge } }))):toBe(false)
	end)
end)
return nil
