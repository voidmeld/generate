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

local EMPTY: Object = {}

local function record(value: unknown): Object
	return object(value) or EMPTY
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

local function parseHeader(bytes: string, decode: Decode): (Object?, number, string)
	if #bytes < 20 or u32(bytes, 1) ~= MAGIC then
		return nil, 0, "not a binary glTF file"
	end
	if u32(bytes, 5) ~= 2 then
		return nil, 0, "only glTF version 2 is supported"
	end
	if u32(bytes, 9) ~= #bytes then
		return nil, 0, "the declared length does not match the bytes"
	end
	local chunkLength = u32(bytes, 13)
	if u32(bytes, 17) ~= JSON_CHUNK or 20 + chunkLength > #bytes then
		return nil, 0, "the first chunk is not the JSON chunk"
	end
	local ok, decoded = pcall(decode, string.sub(bytes, 21, 20 + chunkLength))
	local document = if ok then object(decoded) else nil
	if not document then
		return nil, 0, "the JSON chunk does not decode to an object"
	end
	return document, chunkLength, ""
end

local function readDocument(document: Object): Result
	local accessors = list(document.accessors)
	local materials: { Material } = {}
	for index, raw in list(document.materials) do
		local entry = record(raw)
		local pbr = record(entry.pbrMetallicRoughness)
		local factor = list(pbr.baseColorFactor)
		local red, green, blue = factor[1], factor[2], factor[3]
		local color: { number }? = nil
		if type(red) == "number" and type(green) == "number" and type(blue) == "number" then
			color = { red, green, blue }
		end
		local name = entry.name
		table.insert(materials, { name = if type(name) == "string" then name else `material{index}`, color = color })
	end
	local primitives: { Primitive } = {}
	local triangles, vertices = 0, 0
	local low: Vector = { x = math.huge, y = math.huge, z = math.huge }
	local high: Vector = { x = -math.huge, y = -math.huge, z = -math.huge }
	for meshIndex, rawMesh in list(document.meshes) do
		local mesh = record(rawMesh)
		local meshName = if type(mesh.name) == "string" then mesh.name else `mesh{meshIndex}`
		for _, rawPrimitive in list(mesh.primitives) do
			local primitive = record(rawPrimitive)
			local mode = primitive.mode
			if mode ~= nil and mode ~= 4 then
				return { ok = false, reason = `{meshName} has a primitive that is not a triangle list` }
			end
			local attributes = record(primitive.attributes)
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

local function read(bytes: string, decode: Decode): Result
	local document, _, reason = parseHeader(bytes, decode)
	if not document then
		return { ok = false, reason = reason }
	end
	return readDocument(document)
end

export type Geometry = { material: string?, color: { number }?, positions: { number }, indices: { number } }
export type GeometryResult = { ok: true, primitives: { Geometry } } | { ok: false, reason: string }

local COMPONENTS: { [string]: number } = { SCALAR = 1, VEC2 = 2, VEC3 = 3, VEC4 = 4 }
local COMPONENT_SIZES: { [number]: number } = { [5121] = 1, [5123] = 2, [5125] = 4, [5126] = 4 }

local function numbers(
	bin: buffer,
	binLen: number,
	accessors: { unknown },
	bufferViews: { unknown },
	accessorIndex: number,
	expected: string
): { number }?
	local accessor = object(accessors[accessorIndex + 1])
	if not accessor or accessor.type ~= expected then
		return nil
	end
	local viewIndex, count, componentType = accessor.bufferView, accessor.count, accessor.componentType
	if type(viewIndex) ~= "number" or type(count) ~= "number" or type(componentType) ~= "number" then
		return nil
	end
	local view = object(bufferViews[viewIndex + 1])
	local size = COMPONENT_SIZES[componentType]
	local width = COMPONENTS[expected]
	if not view or not size or not width then
		return nil
	end
	local viewOffset = view.byteOffset
	local accessorOffset = accessor.byteOffset
	local stride = view.byteStride
	local start = (if type(viewOffset) == "number" then viewOffset else 0)
		+ (if type(accessorOffset) == "number" then accessorOffset else 0)
	local step = if type(stride) == "number" and stride > 0 then stride else size * width
	if count > 0 and start + (count - 1) * step + width * size > binLen then
		return nil
	end
	local out: { number } = table.create(count * width, 0)
	local n = 0
	for item = 0, count - 1 do
		local base = start + item * step
		for component = 0, width - 1 do
			local at = base + component * size
			n += 1
			if componentType == 5126 then
				out[n] = buffer.readf32(bin, at)
			elseif componentType == 5123 then
				out[n] = buffer.readu16(bin, at)
			elseif componentType == 5125 then
				out[n] = buffer.readu32(bin, at)
			else
				out[n] = buffer.readu8(bin, at)
			end
		end
	end
	return out
end

local function geometry(bytes: string, decode: Decode): GeometryResult
	local document, chunkLength, reason = parseHeader(bytes, decode)
	if not document then
		return { ok = false, reason = reason }
	end
	local measured = readDocument(document)
	if not measured.ok then
		return { ok = false, reason = measured.reason }
	end
	local binStart = 21 + chunkLength
	if binStart + 8 > #bytes + 1 then
		return { ok = false, reason = "the file has no binary chunk" }
	end
	local binLength = u32(bytes, binStart)
	local bin = buffer.fromstring(string.sub(bytes, binStart + 8, binStart + 7 + binLength))
	local binLen = buffer.len(bin)
	local accessors = list(document.accessors)
	local bufferViews = list(document.bufferViews)
	local materials = measured.reading.materials
	local out: { Geometry } = {}
	for _, rawMesh in list(document.meshes) do
		local mesh = record(rawMesh)
		for _, rawPrimitive in list(mesh.primitives) do
			local primitive = record(rawPrimitive)
			local attributes = record(primitive.attributes)
			local positionIndex = attributes.POSITION
			local positions = if type(positionIndex) == "number"
				then numbers(bin, binLen, accessors, bufferViews, positionIndex, "VEC3")
				else nil
			if not positions then
				return { ok = false, reason = "a primitive has positions that cannot be read" }
			end
			local indices: { number }
			local indexed = primitive.indices
			if type(indexed) == "number" then
				local readIndices = numbers(bin, binLen, accessors, bufferViews, indexed, "SCALAR")
				if not readIndices then
					return { ok = false, reason = "a primitive has indices that cannot be read" }
				end
				indices = readIndices
			else
				local vCount = #positions // 3
				indices = table.create(vCount, 0)
				for index = 0, vCount - 1 do
					indices[index + 1] = index
				end
			end
			local materialIndex = primitive.material
			local material = if type(materialIndex) == "number" then materials[materialIndex + 1] else nil
			table.insert(out, {
				material = if material then material.name else nil,
				color = if material then material.color else nil,
				positions = positions,
				indices = indices,
			})
		end
	end
	return { ok = true, primitives = out }
end

return table.freeze { read = read, geometry = geometry }
