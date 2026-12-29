--!strict

local fs = require "@std/fs"
local json = require "@std/json"
local Mesh = require "../src/mesh"

local bytes = fs.readFileToString "tests/fixtures/mesh/house.glb"

local read = Mesh.glb.read(bytes, json.deserialize)
assert(read.ok, "the model did not read")
local reading = read.reading
assert(reading.triangles == 40 and #reading.primitives == 2, "the reading counts triangles and primitives")
local width = reading.bounds.max.x - reading.bounds.min.x
assert(width > 0, "the bounds give the model's size")

local geometry = Mesh.glb.geometry(bytes, json.deserialize)
assert(geometry.ok, "the geometry did not decode")
local source = Mesh.data.emit(geometry.primitives)
assert(string.sub(source, 1, 9) == "--!strict", "the output is a strict Luau module")
assert(Mesh.data.emit(geometry.primitives) == source, "the same geometry gives the same module text")

local refused = Mesh.glb.read("not a model", json.deserialize)
assert(not refused.ok and refused.reason ~= "", "bytes that are not binary glTF are refused with a reason")

local triangles, primitives = reading.triangles, #reading.primitives
print(`mesh data example: {triangles} triangles in {primitives} primitives became {#source} bytes of Luau`)
