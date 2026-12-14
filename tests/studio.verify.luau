--!strict
local Generate = require "../src/core"
local Studio = require "../src/studio"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local function brief(constraints: { [string]: unknown }?): Generate.Brief
	return Generate.brief {
		id = "town.house.v1",
		kind = "rigid-mesh",
		intent = { role = "A medieval timber house with a thatched roof", style = "painted low-poly" },
		constraints = constraints or { size = { 16, 8, 12 }, triangles = 2000 },
		review = { rubric = "mesh", rubricFingerprint = "mesh-rubric-v1", views = { "three-quarter" } },
		delivery = { semanticId = "town.house", target = "local" },
	}
end

local function facts(change: ((Studio.Facts) -> ())?): Studio.Facts
	local value: Studio.Facts = {
		studioVersion = "0.750.0.7502041",
		path = "Workspace.House",
		className = "Model",
		size = { 9.94, 8, 8.76 },
		triangles = 2000,
		parts = {
			{
				name = "body_geom",
				className = "MeshPart",
				size = { 9.94, 8, 8.76 },
				content = { mesh = "asset://mesh/1", texture = "asset://texture/1" },
			},
		},
	}
	if change then
		change(value)
	end
	return value
end

local job: Studio.Job = {
	artifactId = "town.house.v1.studio",
	digest = function(): string
		return string.rep("e", 64)
	end,
}

describe("Studio generation", function()
	it("makes the Studio tool call a mesh brief asks for", function()
		local made = assert((Studio.call(brief())))
		expect(made.tool):toBe "generate_mesh"
		expect(made.arguments.textPrompt):toBe "A medieval timber house with a thatched roof. painted low-poly"
		expect(made.arguments.size):toEqual { x = 16, y = 8, z = 12 }
		expect(made.arguments.maxTriangles):toBe(2000)
		local parted = assert((Studio.call(brief { parts = { "walls", "roof" } })))
		expect(parted.arguments.segmentation):toBe "explicit"
		expect(parted.arguments.partNames):toBe "walls, roof"
	end)

	it("refuses a brief Studio cannot generate", function()
		local over, reason = Studio.call(brief { triangles = 50000 })
		expect(over):toBeNil()
		expect(reason ~= nil):toBe(true)
		local audio = Generate.brief {
			id = "town.bell.v1",
			kind = "sound-effect",
			intent = { role = "A bell" },
			review = { rubric = "audio", rubricFingerprint = "audio-rubric-v1", views = { "listen" } },
			delivery = { semanticId = "town.bell", target = "local" },
		}
		expect((Studio.call(audio))):toBeNil()
	end)

	it("accepts a readback within the brief and records Studio as the tool", function()
		local request = brief()
		local made = assert((Studio.call(request)))
		local result = Studio.accept(request, made, facts(), job)
		assert(result.ok, "the readback was refused")
		expect(result.artifact.mediaType):toBe(Studio.MEDIA_TYPE)
		expect(result.artifact.semanticId):toBe "town.house"
		expect(result.artifact.metadata.triangles):toBe "2000"
		local invocation = assert(result.derivation.invocation)
		expect(invocation.tool):toBe "roblox-studio"
		expect(invocation.model):toBe "generate_mesh"
		expect(invocation.toolVersion):toBe "0.750.0.7502041"
		expect(invocation.deterministic):toBe(false)
	end)

	it("refuses a readback that does not match the brief", function()
		local request = brief { size = { 16, 8, 12 }, triangles = 2000, parts = { "roof" } }
		local made = assert((Studio.call(request)))
		local missing = Studio.accept(request, made, facts(), job)
		expect(if missing.ok then nil else missing.stage):toBe "parts"
		local plain = brief()
		local plainCall = assert((Studio.call(plain)))
		local empty = Studio.accept(
			plain,
			plainCall,
			facts(function(value)
				value.parts[1].content = { mesh = "", texture = "" }
			end),
			job
		)
		expect(if empty.ok then nil else empty.stage):toBe "parts"
		local large = Studio.accept(
			plain,
			plainCall,
			facts(function(value)
				value.size = { 30, 8, 8 }
			end),
			job
		)
		expect(if large.ok then nil else large.stage):toBe "size"
		local heavy = Studio.accept(
			plain,
			plainCall,
			facts(function(value)
				value.triangles = 2600
			end),
			job
		)
		expect(if heavy.ok then nil else heavy.stage):toBe "budget"
		local other =
			Studio.accept(plain, { tool = "generate_mesh", arguments = { textPrompt = "a castle" } }, facts(), job)
		expect(if other.ok then nil else other.stage):toBe "call"
	end)

	it("writes a readback script that finds the result by its generation tag", function()
		local script = Studio.readback "Assistant-tag"
		expect(string.find(script, 'GetTagged("Assistant-tag")', 1, true) ~= nil):toBe(true)
		expect(string.find(script, "CreateEditableMeshAsync", 1, true) ~= nil):toBe(true)
	end)
end)

return nil
