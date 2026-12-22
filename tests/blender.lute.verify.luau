--!strict
local Blender = require "../src/blender"
local Test = require "./harness"
local fs = require "@std/fs"
local json = require "@std/json"
local describe, it, expect = Test.describe, Test.it, Test.expect

local HOUSE = fs.readFileToString "tests/fixtures/mesh/house.glb"

type Fake = { host: Blender.Host, calls: { { string } }, files: { [string]: string } }

local function fake(version: string?, exported: boolean?): Fake
	local calls: { { string } } = {}
	local files: { [string]: string } = {}
	local host: Blender.Host = {
		run = function(arguments: { string }): Blender.Ran
			table.insert(calls, table.clone(arguments))
			if arguments[2] == "--version" then
				return { ok = version ~= nil, stdout = if version then `Blender {version}\n` else "", stderr = "" }
			end
			if exported == false then
				return { ok = false, stdout = "", stderr = "failed" }
			end
			files[arguments[#arguments]] = HOUSE
			return { ok = true, stdout = "generate-blender: exported", stderr = "" }
		end,
		write = function(path: string, text: string)
			files[path] = text
		end,
		read = function(path: string): string
			return assert(files[path], "missing file " .. path)
		end,
		digest = function(): string
			return string.rep("d", 64)
		end,
		decode = json.deserialize,
	}
	return { host = host, calls = calls, files = files }
end

local function job(change: ((Blender.Job) -> ())?): Blender.Job
	local value: Blender.Job = {
		artifactId = "town.wall.v1",
		locator = "out/wall.glb",
		semanticId = "town.wall",
		recipe = {
			parts = {
				{
					name = "Wall",
					shape = "block",
					size = { 4, 3, 4 },
					position = { 0, 0, 1.5 },
					color = { 0.88, 0.84, 0.75 },
				},
			},
		},
		budget = { triangles = 100, size = { 5, 5, 5 } },
	}
	if change then
		change(value)
	end
	return value
end

describe("Blender generation", function()
	it("runs Blender headless with its own script and records the measured artifact and derivation", function()
		local world = fake "5.1.2"
		local result = Blender.run({ binary = "blender", scratch = "tmp", host = world.host }, job())
		assert(result.ok, "the run failed")
		expect(world.calls[2]):toEqual {
			"blender",
			"--background",
			"--factory-startup",
			"--python",
			"tmp/generate-blender.py",
			"--",
			"tmp/town.wall.v1.recipe.json",
			"out/wall.glb",
		}
		expect(world.files["tmp/generate-blender.py"]):toBe(Blender.script)
		expect(string.find(world.files["tmp/town.wall.v1.recipe.json"], '"shape": "block"', 1, true) ~= nil):toBe(true)
		expect(result.artifact.mediaType):toBe "model/gltf-binary"
		expect(result.artifact.semanticId):toBe "town.wall"
		expect(result.artifact.metadata.triangles):toBe "40"
		local invocation = assert(result.derivation.invocation)
		expect(invocation.tool):toBe "blender"
		expect(invocation.toolVersion):toBe "5.1.2"
		expect(invocation.deterministic):toBe(true)
		local again = Blender.run({ binary = "blender", scratch = "tmp", host = fake("5.1.2").host }, job())
		assert(again.ok, "the second run failed")
		expect(assert(again.derivation.invocation).parametersFingerprint):toBe(invocation.parametersFingerprint)
	end)

	it("writes the recipe of an artifact ID with a colon to a portable file name", function()
		local world = fake "5.1.2"
		local result = Blender.run(
			{ binary = "blender", scratch = "tmp", host = world.host },
			job(function(value)
				value.artifactId = "prop:town/wall.v1"
				value.semanticId = "prop:town/wall"
			end)
		)
		assert(result.ok, "the run failed")
		expect(world.files["tmp/prop%3Atown%2Fwall.v1.recipe.json"] ~= nil):toBe(true)
		expect(world.calls[2][7]):toBe "tmp/prop%3Atown%2Fwall.v1.recipe.json"
		expect(result.artifact.id):toBe "prop:town/wall.v1"
		expect(result.artifact.semanticId):toBe "prop:town/wall"
	end)

	it("refuses an invalid recipe before running anything", function()
		local world = fake "5.1.2"
		local result = Blender.run(
			{ binary = "blender", scratch = "tmp", host = world.host },
			job(function(value)
				value.recipe.parts[1].size = { 4, 0, 4 }
			end)
		)
		expect(result.ok):toBe(false)
		expect(if result.ok then nil else result.stage):toBe "recipe"
		expect(#world.calls):toBe(0)
	end)

	it("stops at the tool, run and budget stages", function()
		local missing = Blender.run({ binary = "blender", scratch = "tmp", host = fake(nil).host }, job())
		expect(if missing.ok then nil else missing.stage):toBe "tool"
		local failed = Blender.run({ binary = "blender", scratch = "tmp", host = fake("5.1.2", false).host }, job())
		expect(if failed.ok then nil else failed.stage):toBe "run"
		local heavy = Blender.run(
			{ binary = "blender", scratch = "tmp", host = fake("5.1.2").host },
			job(function(value)
				value.budget = { triangles = 10 }
			end)
		)
		expect(if heavy.ok then nil else heavy.stage):toBe "budget"
		local small = Blender.run(
			{ binary = "blender", scratch = "tmp", host = fake("5.1.2").host },
			job(function(value)
				value.budget = { triangles = 100, size = { 1, 1, 1 } }
			end)
		)
		expect(if small.ok then nil else small.stage):toBe "budget"
	end)
end)

return nil
