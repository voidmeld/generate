--!strict
local Blender = require "../src/blender"
local Briefs = require "./fixtures/briefs"
local Test = require "./harness"
local fs = require "@std/fs"
local json = require "@std/json"
local describe, it, expect = Test.describe, Test.it, Test.expect
local expectShape = Briefs.expectShape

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
			if exported == false then return { ok = false, stdout = "", stderr = "failed" } end
			files[arguments[#arguments]] = HOUSE
			return { ok = true, stdout = "generate-blender: exported", stderr = "" }
		end,
		write = function(path: string, text: string) files[path] = text end,
		read = function(path: string): string return assert(files[path], "missing file " .. path) end,
		digest = function(): string return string.rep("d", 64) end,
		decode = json.deserialize,
	}
	return { host = host, calls = calls, files = files }
end

local function job(change: ((Blender.Job) -> ())?): Blender.Job
	local wall: Blender.Part =
		{ name = "Wall", shape = "block", size = { 4, 3, 4 }, position = { 0, 0, 1.5 }, color = { 0.88, 0.84, 0.75 } }
	local value: Blender.Job = {
		artifactId = "town.wall.v1",
		locator = "out/wall.glb",
		semanticId = "town.wall",
		recipe = { parts = { wall } },
		budget = { triangles = 100, size = { 5, 5, 5 } },
	}
	if change then change(value) end
	return value
end

local function run(world: Fake, change: ((Blender.Job) -> ())?)
	return Blender.run({ binary = "blender", scratch = "tmp", host = world.host }, job(change))
end

local function refusedAt(stage: string, world: Fake, change: ((Blender.Job) -> ())?)
	expectShape(run(world, change), { ok = false, stage = stage })
end

describe("Blender generation", function()
	it("runs Blender headless with its own script and records the measured artifact and derivation", function()
		local world = fake "5.1.2"
		local result = run(world)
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
		expect(world.files["tmp/town.wall.v1.recipe.json"]):toContain '"shape": "block"'
		expectShape(result, {
			artifact = { mediaType = "model/gltf-binary", semanticId = "town.wall", metadata = { triangles = "40" } },
			derivation = { invocation = { tool = "blender", toolVersion = "5.1.2", deterministic = true } },
		})
		local fingerprint = assert(result.derivation.invocation).parametersFingerprint
		local again = { invocation = { parametersFingerprint = fingerprint } }
		expectShape(run(fake "5.1.2"), { ok = true, derivation = again })
	end)

	it("writes the recipe of an artifact ID with a colon to a portable file name", function()
		local world = fake "5.1.2"
		local result = run(world, function(value)
			value.artifactId = "prop:town/wall.v1"
			value.semanticId = "prop:town/wall"
		end)
		expect(world.files["tmp/prop%3Atown%2Fwall.v1.recipe.json"]).never:toBeNil()
		expect(world.calls[2][7]):toBe "tmp/prop%3Atown%2Fwall.v1.recipe.json"
		expectShape(result, { ok = true, artifact = { id = "prop:town/wall.v1", semanticId = "prop:town/wall" } })
	end)

	it("refuses an invalid recipe before running anything", function()
		local world = fake "5.1.2"
		refusedAt("recipe", world, function(value) value.recipe.parts[1].size = { 4, 0, 4 } end)
		expect(#world.calls):toBe(0)
	end)

	it("stops at the tool, run and budget stages", function()
		refusedAt("tool", fake(nil))
		refusedAt("run", fake("5.1.2", false))
		refusedAt("budget", fake "5.1.2", function(value) value.budget = { triangles = 10 } end)
		refusedAt("budget", fake "5.1.2", function(value) value.budget = { triangles = 100, size = { 1, 1, 1 } } end)
	end)
end)

return nil
