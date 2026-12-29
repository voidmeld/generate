--!strict
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local Proofs = require "../src/roblox/grant-proofs"

describe("retained grant proofs", function()
	it("subtracts individually verified assets in request order", function()
		local proof = { path = "receipt", sha256 = "digest", assetIds = { "2" } }
		local function verify(item: Proofs.GrantProof): { string }? return if item == proof then { "1", "2" } else nil end
		expect((Proofs.pending({ proof }, { "3", "2", "1" }, verify))):toEqual { "3", "1" }
		expect((Proofs.pending({ proof, proof }, { "2" }, verify))):toBeNil()
		expect((Proofs.pending({ proof }, { "1" }, verify))):toBeNil()
		expect((Proofs.pending({ proof }, { "2" }, function() error "changed receipt" end))):toBeNil()
	end)
	it("selects disjoint grants in path order and keeps witnesses pending", function()
		local visited = {}
		local proofs, pending, rejected = Proofs.select({ "1", "2" }, { "c", "b", "a" }, function(path)
			table.insert(visited, path)
			return {
				digest = function() return path end,
				claimed = { "1" },
				readVerified = function() return if path == "a" then nil else { "1" } end,
				witnessed = function() return { "2" } end,
			}
		end, nil, nil)
		expect(visited):toEqual { "a", "b" }
		expect(rejected.a):toEqual "scope, binding or digest checks refused it"
		expect(proofs):toEqual { { path = "b", sha256 = "b", assetIds = { "1" } } }
		expect(pending):toEqual { "2" }
	end)
end)
return nil
