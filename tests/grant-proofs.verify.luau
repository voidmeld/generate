--!strict
local Test = require "./harness"
local Proofs = require "../src/roblox/grant-proofs"

Test.describe("retained grant proofs", function()
	Test.it("subtracts individually verified assets in request order", function()
		local proof = { path = "receipt", sha256 = "digest", assetIds = { "2" } }
		local function verify(item: Proofs.GrantProof): { string }?
			return if item == proof then { "1", "2" } else nil
		end
		Test.expect((Proofs.pending({ proof }, { "3", "2", "1" }, verify))):toEqual { "3", "1" }
		Test.expect((Proofs.pending({ proof, proof }, { "2" }, verify)) == nil):toEqual(true)
		Test.expect((Proofs.pending({ proof }, { "1" }, verify)) == nil):toEqual(true)
		Test.expect((Proofs.pending({ proof }, { "2" }, function()
			error "changed receipt"
		end)) == nil):toEqual(true)
	end)
end)
