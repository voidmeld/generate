--!strict
local Generate = require "../src/core"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local style: Generate.NeedStyle = {
	version = "v1",
	role = "A modular piece for a medieval town",
	style = "painted low-poly",
	target = "local",
	review = { rubric = "mesh", rubricFingerprint = "mesh-rubric-v1", views = { "front", "three-quarter" } },
	kinds = { mesh = "rigid-mesh", texture = "texture" },
}

local needs: { Generate.Need } = {
	{ id = "town.roof.thatch", kind = "mesh", field = "meshId", node = "Roof", size = { 8, 3, 4 } },
	{ id = "town.thatch", kind = "texture", field = "textureId", node = "Roof" },
	{ id = "town.roof.thatch", kind = "mesh", field = "meshId", node = "Granary", size = { 6, 4, 4 } },
}

describe("asset needs", function()
	it("merges repeated needs into one brief per semantic asset with the largest size and every user", function()
		local result = Generate.needs.briefs(needs, style)
		assert(result.ok, "briefs failed")
		expect(#result.briefs):toBe(2)
		local roof = result.briefs[1]
		expect(roof.id):toBe "town.roof.thatch.v1"
		expect(roof.kind):toBe "rigid-mesh"
		expect(roof.delivery.semanticId):toBe "town.roof.thatch"
		expect(roof.intent.role):toBe "A modular piece for a medieval town: town.roof.thatch"
		expect(roof.constraints):toEqual { size = { 8, 4, 4 }, usedBy = { "Granary", "Roof" } }
		expect(result.briefs[2].kind):toBe "texture"
		for _, draft in result.briefs do
			expect(Generate.brief(draft).delivery.semanticId):toBe(draft.delivery.semanticId)
		end
	end)

	it("refuses a need the style cannot map and one asset needed as two kinds", function()
		local unknown = Generate.needs.briefs({ { id = "town.bell", kind = "sound" } }, style)
		expect(unknown.ok):toBe(false)
		local clash = Generate.needs.briefs({
			{ id = "town.roof", kind = "mesh" },
			{ id = "town.roof", kind = "texture" },
		}, style)
		expect(clash.ok):toBe(false)
	end)

	it("resolves existing addresses alongside reviewed deliveries without changing their lookup", function()
		local delivered = { ["town.thatch"] = "store://7" }
		local resolved = Generate.needs.catalog({
			{ semanticId = "town.roof.thatch", address = "store://987" },
			{ semanticId = "town.thatch", address = "store://7" },
		}, delivered)
		expect(resolved["town.roof.thatch"]):toBe "store://987"
		expect(Generate.needs.coverage(needs, resolved).missing):toEqual {}
		expect(delivered):toEqual { ["town.thatch"] = "store://7" }
	end)

	it("refuses conflicting addresses and blank catalog fields", function()
		local entry = { semanticId = "town.thatch", address = "store://8" }
		expect(function()
			Generate.needs.catalog({ entry }, { ["town.thatch"] = "store://7" })
		end):toThrow "town.thatch"
		expect(function()
			Generate.needs.catalog { entry, { semanticId = "town.thatch", address = "store://9" } }
		end):toThrow "town.thatch"
		expect(function()
			Generate.needs.catalog { { semanticId = "", address = "store://7" } }
		end):toThrow "semantic ID"
		expect(function()
			Generate.needs.catalog { { semanticId = "town.thatch", address = "  " } }
		end):toThrow "address"
	end)

	it("maps delivered entries to addresses and reports missing and unused assets", function()
		local manifest: Generate.DeliveryManifest = {
			schemaVersion = 1,
			id = "manifest",
			receiptId = "receipt",
			receiptFingerprint = "fp",
			fingerprint = "fp",
			entries = {
				{
					semanticId = "town.roof.thatch",
					artifactId = "a1",
					digest = string.rep("a", 64),
					digestAlgorithm = "sha256",
					mediaType = "model/gltf-binary",
					reviewId = "r1",
					reviewFingerprint = "rf",
					candidateFingerprint = "cf",
					metadata = { assetId = "987" },
				},
				{
					semanticId = "town.old",
					artifactId = "a2",
					digest = string.rep("b", 64),
					digestAlgorithm = "sha256",
					mediaType = "image/png",
					reviewId = "r2",
					reviewFingerprint = "rf",
					candidateFingerprint = "cf",
					metadata = { assetId = "654" },
				},
			},
		}
		local resolved = Generate.needs.lookup(manifest, function(entry: Generate.DeliveryEntry): string?
			local asset = entry.metadata.assetId
			return if asset then `store://{asset}` else nil
		end)
		expect(resolved["town.roof.thatch"]):toBe "store://987"
		local coverage = Generate.needs.coverage(needs, resolved)
		expect(coverage.missing):toEqual { "town.thatch" }
		expect(coverage.unused):toEqual { "town.old" }
	end)
end)

return nil
