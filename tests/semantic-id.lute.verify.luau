--!strict

local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"
local Briefs = require "./fixtures/briefs"
local Test = require "./harness"

local describe, it, expect = Test.describe, Test.it, Test.expect
local DIGEST = string.rep("a", 64)
local URI = "rbxassetid" .. "://"
local STYLE: Generate.NeedStyle = {
	version = "v1",
	role = "An interface icon",
	target = "local",
	review = {
		rubric = "icon",
		rubricFingerprint = "icon-rubric-v1",
		views = { "front" },
		blindness = "optional",
		independence = "optional",
	},
	kinds = { image = "image" },
}

local function manifestFor(id: string): Generate.DeliveryManifest
	local drafted = Generate.needs.briefs({ { id = id, kind = "image", node = "Bar", size = { 64, 64, 1 } } }, STYLE)
	assert(drafted.ok, "the need did not map")
	local brief = Generate.brief(drafted.briefs[1])
	local plan = Generate.plan(brief, { { id = "candidate", operation = "generate" } })
	local artifact: Generate.Artifact = {
		id = id .. ".candidate",
		locator = "out/icon.png",
		digest = DIGEST,
		digestAlgorithm = "sha256",
		mediaType = "image/png",
		semanticId = id,
		metadata = { width = "64" },
	}
	local derivation = Generate.derivation {
		artifactId = artifact.id,
		artifactDigest = DIGEST,
		origin = "original",
		invocation = { tool = "fixture", toolVersion = "1", parametersFingerprint = "fixture", deterministic = true },
	}
	local stage = Briefs.reviewedStage(brief, plan, artifact, derivation, "approved")
	local receipt = Briefs.receipt(brief, plan, { stage })
	expect(receipt.status):toBe "accepted"
	return Generate.manifest(receipt, { artifact.id })
end

describe("semantic IDs", function()
	for _, id in { "icon.search", "icon:search", "icon.set:nav.search" } do
		it("carries " .. id .. " from a need to a closed asset scan", function()
			local manifest = manifestFor(id)
			expect(manifest.entries[1].semanticId):toBe(id)
			local stored = json.deserialize(Generate.orderedJson.value(manifest))
			local link = { semanticId = id, receiptFingerprint = manifest.receiptFingerprint }
			Briefs.expectFields(Roblox.delivery.provenance(stored, id), link)

			local function address(entry: Generate.DeliveryEntry): string?
				return if entry.semanticId == id then URI .. "77" else nil
			end
			local held = { { semanticId = "icon.other", address = URI .. "55" } }
			local addresses = Generate.needs.catalog(held, Generate.needs.lookup(manifest, address))
			local source = ('return { icon = "asset:%s", other = "asset:icon.other" }'):format(id)
			local scan = Roblox.assetClosure.scan { ["ui/Bar.luau"] = source }
			expect(scan.semanticIds):toEqual(if id < "icon.other" then { id, "icon.other" } else { "icon.other", id })
			expect(scan.computed):toEqual {}
			local needs: { Generate.Need } = {}
			for index, semanticId in scan.semanticIds do
				needs[index] = { id = semanticId, kind = "image" }
			end
			expect(Generate.needs.coverage(needs, addresses)):toEqual { missing = {}, unused = {} }
			expect(Generate.needs.coverage(needs, {}).missing):toEqual(scan.semanticIds)
		end)
	end

	it("keeps the fingerprints that the previous release gave an ID without a colon", function()
		local manifest = manifestFor "icon.search"
		expect(manifest.receiptFingerprint):toBe "gen-fp2-9451f33f1283cd71aca2b137f14cd509"
		expect(manifest.entries[1].reviewFingerprint):toBe "gen-fp2-58b7b8c36d9dd0b5142ab47b211f19fb"
		expect(manifest.fingerprint):toBe "gen-fp2-87f87c854e5c39146595554f659638a6"
	end)
end)

return nil
