--!strict

local parser = require "@std/syntax/parser"
local Rule = require "../src/checks/lint-rules/generate_boundaries"
local Test = require "./harness"

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("semantic content lint", function()
	it("recognizes content constants and asset tables without treating place IDs or times as art", function()
		local hits = Rule.lint(
			parser.parse([[
			local PANEL_MESH_ID = 123
			local ASSET_IDS = { sky = 45, lamp = "46" }
			local modelByKey = { house = 78 }
			return { modelAssetId = 234, mesh = 1, texture = 123456789, phoneMeshId = 42 }
		]]).root,
			nil
		)
		expect(#hits):toBe(7)
		expect(#Rule.lint(
			parser.parse([[
			local PLACE_ID = 123456789
			local assetId = resolved[key]
			return { time = 123456789, normal = 1, color = 255, mesh = meshId }
		]]).root,
			nil
		)):toBe(0)
	end)
	it("finds literal addresses and numeric content properties but accepts delivery lookups", function()
		local hits = Rule.lint(
			parser.parse(string.format(
				[[
			local x = { Image = "rbxassetid://%d", meshId = 123, ["TextureID"] = "125" }
			x.SoundId = 456
			x.Image = `rbxassetid://{42}`
			x.AnimationId = "rbxassetid://" .. 99
		]],
				42
			)).root,
			nil
		)
		expect(#hits):toBe(6)
		expect(hits[1].message):toContain "Generate.needs.lookup"
		expect(#Rule.lint(
			parser.parse([[
			local resolved = Generate.needs.lookup(manifest, address)
			return "asset:inventory.map", resolved[name], "rbxassetid://" .. tostring(delivered), { count = 123 }
		]]).root,
			nil
		)):toBe(0)
	end)
end)

return nil
