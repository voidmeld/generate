--!strict
local Mesh = require "../src/mesh"
local Test = require "./harness"
local fs = require "@std/fs"
local json = require "@std/json"
local describe, it, expect = Test.describe, Test.it, Test.expect

local HOUSE = fs.readFileToString "tests/fixtures/mesh/house.glb"

describe("binary glTF meshes", function()
	it("measures triangles, vertices, materials and bounds", function()
		local result = Mesh.glb.read(HOUSE, json.deserialize)
		assert(result.ok, "the fixture did not read")
		local reading = result.reading
		expect(reading.triangles):toBe(40)
		expect(reading.vertices):toBe(72)
		expect(#reading.primitives):toBe(2)
		expect(#reading.materials):toBe(2)
		expect(reading.bounds.min.x):toBe(-2)
		expect(math.abs(reading.bounds.max.y - 3.5) < 1e-4):toBe(true)
	end)

	it("refuses bytes that are not a version 2 binary glTF", function()
		local notGlb = Mesh.glb.read("not a mesh at all", json.deserialize)
		expect(notGlb.ok):toBe(false)
		local truncated = Mesh.glb.read(string.sub(HOUSE, 1, 40), json.deserialize)
		expect(truncated.ok):toBe(false)
	end)

	it("decodes geometry and emits runtime mesh data with colours, positions and indices", function()
		local result = Mesh.glb.geometry(HOUSE, json.deserialize)
		assert(result.ok, "the fixture geometry did not decode")
		local wall = result.primitives[1]
		expect(#wall.positions):toBe(72)
		expect(#wall.indices):toBe(36)
		expect(wall.color):toEqual { 0.8799999952316284, 0.8399999737739563, 0.75 }
		local source = Mesh.data.emit(result.primitives)
		expect(string.find(source, "color = { 0.88, 0.84, 0.75 },", 1, true) ~= nil):toBe(true)
		expect(string.sub(source, 1, 9)):toBe "--!strict"
		expect(Mesh.data.emit(result.primitives)):toBe(source)
	end)
end)

return nil
