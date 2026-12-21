--!strict

local fs = require "@std/fs"
local json = require "@std/json"
local Blender = require "../src/blender"

local exported = fs.readFileToString "tests/fixtures/mesh/house.glb"
local files: { [string]: string } = {}
local commands: { { string } } = {}

local fakeHost: Blender.Host = {
	run = function(arguments: { string }): Blender.Ran
		table.insert(commands, table.clone(arguments))
		if arguments[2] == "--version" then
			return { ok = true, stdout = "Blender 5.1.2\n", stderr = "" }
		end
		files[arguments[#arguments]] = exported
		return { ok = true, stdout = "generate-blender: exported", stderr = "" }
	end,
	write = function(path: string, text: string)
		files[path] = text
	end,
	read = function(path: string): string
		return assert(files[path], "missing file " .. path)
	end,
	digest = function(): string
		return string.rep("a", 64)
	end,
	decode = json.deserialize,
}

local recipe: Blender.Recipe = {
	parts = {
		{ name = "Wall", shape = "block", size = { 4, 3, 4 }, position = { 0, 0, 1.5 }, color = { 0.88, 0.84, 0.75 } },
		{ name = "Roof", shape = "wedge", size = { 4.4, 3.4, 2 }, position = { 0, 0, 4 }, color = { 0.6, 0.3, 0.2 } },
	},
}
assert(Blender.validate(recipe) == nil, "the recipe is valid")

local config: Blender.Config = { binary = "blender", scratch = "tmp/example", host = fakeHost }
local result = Blender.run(config, {
	artifactId = "example.house.v1",
	locator = "out/house.glb",
	semanticId = "example.house",
	recipe = recipe,
	budget = { triangles = 100, size = { 6, 6, 6 } },
})
assert(result.ok, "the run was refused")
assert(#commands == 2 and commands[2][2] == "--background", "Blender runs headless after the version read")
assert(result.artifact.mediaType == Blender.MEDIA_TYPE, "the artifact is a binary glTF")
local invocation = assert(result.derivation.invocation)
assert(invocation.tool == "blender" and invocation.toolVersion == "5.1.2", "the derivation names the tool version")

local over = Blender.run(config, {
	artifactId = "example.house.v2",
	locator = "out/house.glb",
	recipe = recipe,
	budget = { triangles = 10 },
})
assert(not over.ok and over.stage == "budget", "a model over its triangle budget is refused")

local invalid = Blender.validate { parts = {} }
assert(invalid ~= nil, "an empty recipe names its problem")

print(
	("blender recipe example: %d triangles recorded with a derivation; an over-budget run refused"):format(
		result.reading.triangles
	)
)
