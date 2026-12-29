--!strict
local Roblox = require "../src/roblox"
local Test = require "./harness"
local World = require "./fixtures/permission-world"
local sha256 = require "./fixtures/sha256"
local describe, it, expect = Test.describe, Test.it, Test.expect

local Flow = Roblox.permissionFlow
local OTHER_UNIVERSE = 5555
local SCOPE, world = World.SCOPE, World.world

local function elsewhere(): World.World
	local w = world()
	w.config.universeId = OTHER_UNIVERSE
	w.config.scope = { root = "other", source = SCOPE.source, closure = SCOPE.closure }
	return w
end

describe("channel planning", function()
	local function module(id: number): string return string.format('return "rbxassetid://%d"', id) end

	local function selection(): Roblox.AssetSelection
		return Roblox.assetClosure.scenario({
			["a.lua"] = module(9002),
			["b.lua"] = module(9001),
			["unused.lua"] = module(9999),
		}, { entries = { "a.lua" }, dependencies = { ["a.lua"] = { "b.lua" }, ["b.lua"] = { "a.lua" } } })
	end

	it("unions reachable places once per universe before sending", function()
		local first, second = world(), elsewhere()
		first.config.chunkSize = 1
		local place = selection()
		local channels: { [string]: Roblox.PermissionChannel } = {
			z = { config = second.config, places = { place } },
			a = { config = first.config, places = { place, place } },
		}
		local plans = Flow.plan(channels)
		expect({ plans = #plans, chunks = #plans[1].chunks }):toEqual { plans = 2, chunks = 2 }
		expect(plans[1].name):toBe "a"
		expect(plans[1].assetIds):toEqual { "9001", "9002" }
		expect(plans[1].grantSetSha256):toBe(sha256 "9001\n9002")
		expect(#first.patches + #second.patches):toBe(0)
		second.config.scope = first.config.scope
		expect((pcall(Flow.runChannels, channels))):toBe(false)
		expect(#first.patches + #second.patches):toBe(0)
	end)

	it("refuses incomplete reachability before granting", function()
		local w = world()
		local place = Roblox.assetClosure.scenario({}, { entries = { "absent.lua" }, dependencies = {} })
		expect(table.concat(place.open)):toContain "absent.lua"
		expect((pcall(Flow.runChannels, { a = { config = w.config, places = { place } } }))):toBe(false)
		expect(#w.patches):toBe(0)
	end)

	it("stops after an unproven grant", function()
		local w, other = world(), elsewhere()
		w.config.holds = { source = "observer", read = function() return {} end }
		local results = Flow.runChannels {
			a = { config = w.config, places = { selection() } },
			b = { config = other.config, places = { selection() } },
		}
		expect(results.b):toBe(nil)
		expect(#other.patches):toBe(0)
		expect({ status = results.a.status, sent = results.a.sent }):toEqual { status = "unproven", sent = 1 }
	end)
end)

return nil
