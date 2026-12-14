--!strict

export type Vector = { x: number, y: number, z: number }
export type Bounds = { min: Vector, max: Vector }
export type Primitive = { mesh: string, vertices: number, triangles: number, material: string?, bounds: Bounds }
export type Material = { name: string, color: { number }? }
export type Reading = {
	primitives: { Primitive },
	materials: { Material },
	triangles: number,
	vertices: number,
	bounds: Bounds,
}
export type Decode = (text: string) -> unknown
export type Result = { ok: true, reading: Reading } | { ok: false, reason: string }

local MAGIC = 0x46546C67
local JSON_CHUNK = 0x4E4F534A

type Object = { [string]: unknown }

local function object(value: unknown): Object?
	if type(value) ~= "table" then
		return nil
	end
	local out: Object = {}
	for key, item in value do
		if type(key) == "string" then
			out[key] = item
		end
	end
	return out
end

local function list(value: unknown): { unknown }
	local out: { unknown } = {}
	if type(value) == "table" then
		for _, item in value do
			table.insert(out, item)
		end
	end
	return out
end

local function vector(value: unknown): Vector?
	local items = list(value)
	local x, y, z = items[1], items[2], items[3]
	if type(x) == "number" and type(y) == "number" and type(z) == "number" then
		return { x = x, y = y, z = z }
	end
	return nil
end

local function u32(bytes: string, at: number): number
	local a, b, c, d = string.byte(bytes, at, at + 3)
	return a + b * 0x100 + c * 0x10000 + d * 0x1000000
end

local function read(bytes: string, decode: Decode): Result
	if #bytes < 20 or u32(bytes, 1) ~= MAGIC then
		return { ok = false, reason = "not a binary glTF file" }
	end
	if u32(bytes, 5) ~= 2 then
		return { ok = false, reason = "only glTF version 2 is supported" }
	end
	local declared = u32(bytes, 9)
	if declared ~= #bytes then
		return { ok = false, reason = "the declared length does not match the bytes" }
	end
	local chunkLength = u32(bytes, 13)
	if u32(bytes, 17) ~= JSON_CHUNK or 20 + chunkLength > #bytes then
		return { ok = false, reason = "the first chunk is not the JSON chunk" }
	end
	local ok, decoded = pcall(decode, string.sub(bytes, 21, 20 + chunkLength))
	local document = if ok then object(decoded) else nil
	if not document then
		return { ok = false, reason = "the JSON chunk does not decode to an object" }
	end
	local accessors = list(document.accessors)
	local materials: { Material } = {}
	for index, raw in list(document.materials) do
		local entry = object(raw) or {}
		local pbr = object(entry.pbrMetallicRoughness) or {}
		local factor = list(pbr.baseColorFactor)
		local color: { number }? = nil
		if #factor >= 3 and type(factor[1]) == "number" and type(factor[2]) == "number" and type(factor[3]) == "number" then
			color = { factor[1], factor[2], factor[3] }
		end
		local name = entry.name
		table.insert(materials, { name = if type(name) == "string" then name else `material{index}`, color = color })
	end
	local primitives: { Primitive } = {}
	local triangles, vertices = 0, 0
	local low: Vector = { x = math.huge, y = math.huge, z = math.huge }
	local high: Vector = { x = -math.huge, y = -math.huge, z = -math.huge }
	for meshIndex, rawMesh in list(document.meshes) do
		local mesh = object(rawMesh) or {}
		local meshName = if type(mesh.name) == "string" then mesh.name else `mesh{meshIndex}`
		for _, rawPrimitive in list(mesh.primitives) do
			local primitive = object(rawPrimitive) or {}
			local mode = primitive.mode
			if mode ~= nil and mode ~= 4 then
				return { ok = false, reason = `{meshName} has a primitive that is not a triangle list` }
			end
			local attributes = object(primitive.attributes) or {}
			local positionIndex = attributes.POSITION
			local position = if type(positionIndex) == "number" then object(accessors[positionIndex + 1]) else nil
			if not position then
				return { ok = false, reason = `{meshName} has a primitive without positions` }
			end
			local count = position.count
			local min, max = vector(position.min), vector(position.max)
			if type(count) ~= "number" or not min or not max then
				return { ok = false, reason = `{meshName} has positions without a count or bounds` }
			end
			local indexed = primitive.indices
			local corners = count
			if type(indexed) == "number" then
				local indices = object(accessors[indexed + 1])
				local indexCount = if indices then indices.count else nil
				if type(indexCount) ~= "number" then
					return { ok = false, reason = `{meshName} has indices without a count` }
				end
				corners = indexCount
			end
			if corners % 3 ~= 0 then
				return { ok = false, reason = `{meshName} has a corner count that is not a multiple of three` }
			end
			local materialIndex = primitive.material
			local material = if type(materialIndex) == "number" and materials[materialIndex + 1]
				then materials[materialIndex + 1].name
				else nil
			table.insert(primitives, {
				mesh = meshName,
				vertices = count,
				triangles = corners // 3,
				material = material,
				bounds = { min = min, max = max },
			})
			triangles += corners // 3
			vertices += count
			low = { x = math.min(low.x, min.x), y = math.min(low.y, min.y), z = math.min(low.z, min.z) }
			high = { x = math.max(high.x, max.x), y = math.max(high.y, max.y), z = math.max(high.z, max.z) }
		end
	end
	if #primitives == 0 then
		return { ok = false, reason = "the file has no mesh primitives" }
	end
	return {
		ok = true,
		reading = {
			primitives = primitives,
			materials = materials,
			triangles = triangles,
			vertices = vertices,
			bounds = { min = low, max = high },
		},
	}
end

return table.freeze({ read = read })
