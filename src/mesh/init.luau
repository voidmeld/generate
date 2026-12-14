--!strict

local Data = require "./mesh/data"
local Glb = require "./mesh/glb"

export type Bounds = Glb.Bounds
export type Decode = Glb.Decode
export type Geometry = Glb.Geometry
export type GeometryResult = Glb.GeometryResult
export type Material = Glb.Material
export type Primitive = Glb.Primitive
export type Reading = Glb.Reading
export type Result = Glb.Result
export type Vector = Glb.Vector

return table.freeze { glb = Glb, data = Data }
