--!strict

local References = require "./asset-references"

local MAGIC = "<roblox!\137\255\r\n\26\n"
local HEADER_SIZE = 32
local ZSTD_MAGIC = "\40\181\47\253"
local createNumbers: (number, number?) -> { number } = table.create
local createStrings: (number, string?) -> { string } = table.create

export type Reference = {
	assetId: number,
	className: string,
	property: string,
	kind: "content" | "string" | "shared",
	uri: string,
}

export type Class = {
	classId: number,
	className: string,
	instanceCount: number,
}

export type Script = {
	className: string,
	name: string,
	source: string,
}

export type Semantic = { semanticId: string, className: string, property: string }

export type Document = {
	ok: boolean,
	classes: { Class },
	references: { Reference },
	assetIds: { number },
	scripts: { Script },
	semantics: { Semantic },
	unread: { string },
	diagnostics: { string },
}

export type Instance = {
	referent: number,
	className: string,
	name: string,
	parent: number,
	content: { [string]: string },
}

export type Tree = {
	ok: boolean,
	instances: { Instance },
	diagnostics: { string },
}

local TYPE_STRING = 1
local TYPE_INT64 = 27
local TYPE_SHARED_STRING = 28
local TYPE_CONTENT = 34
local CONTENT_SOURCE_URI = 2
local EMPTY_ADDRESS = "rbxassetid://"
local SCRIPT_CLASSES: { [string]: boolean } = { Script = true, LocalScript = true, ModuleScript = true }

local CONTENT_PROPERTY_NAMES: { [string]: boolean } = {
	MeshId = true,
	MeshContent = true,
	TextureID = true,
	TextureContent = true,
	CageMeshId = true,
	CageMeshContent = true,
	ReferenceMeshId = true,
	ReferenceMeshContent = true,
	TemporaryCageMeshId = true,
	HSRAssetId = true,
	ColorMap = true,
	ColorMapContent = true,
	NormalMap = true,
	NormalMapContent = true,
	MetalnessMap = true,
	MetalnessMapContent = true,
	RoughnessMap = true,
	RoughnessMapContent = true,
	EmissiveMask = true,
	EmissiveMaskContent = true,
	TexturePack = true,
	TexturePackContent = true,
	SoundId = true,
	AnimationId = true,
	Image = true,
	Texture = true,
	Graphic = true,
	Face = true,
}

local function namesAsset(property: string): boolean
	return CONTENT_PROPERTY_NAMES[property] == true or References.property(property)
end

local function decompressLz4Range(source: buffer, startOffset: number, sourceLength: number, outLength: number): buffer
	local out = buffer.create(outLength)
	local limit = startOffset + sourceLength
	local read = startOffset
	local written = 0
	while written < outLength do
		if read >= limit then
			error "rbxm: truncated lz4 block"
		end
		local token = buffer.readu8(source, read)
		read += 1
		local literalLength = bit32.rshift(token, 4)
		if literalLength == 15 then
			while true do
				local extra = buffer.readu8(source, read)
				read += 1
				literalLength += extra
				if extra ~= 255 then
					break
				end
			end
		end
		if literalLength > 0 then
			buffer.copy(out, written, source, read, literalLength)
			read += literalLength
			written += literalLength
		end
		if written >= outLength then
			break
		end
		local offset = buffer.readu16(source, read)
		read += 2
		if offset == 0 or offset > written then
			error "rbxm: lz4 match offset out of range"
		end
		local matchLength = bit32.band(token, 15) + 4
		if bit32.band(token, 15) == 15 then
			while true do
				local extra = buffer.readu8(source, read)
				read += 1
				matchLength += extra
				if extra ~= 255 then
					break
				end
			end
		end
		local from = written - offset
		if offset >= matchLength then
			buffer.copy(out, written, out, from, matchLength)
		else
			for index = 0, matchLength - 1 do
				buffer.writeu8(out, written + index, buffer.readu8(out, from + index))
			end
		end
		written += matchLength
	end
	return out
end

local function decompressLz4(source: buffer, outLength: number): buffer
	return decompressLz4Range(source, 0, buffer.len(source), outLength)
end

type Cursor = { data: buffer, at: number }

local function cursor(data: buffer): Cursor
	return { data = data, at = 0 }
end

local function readU8(state: Cursor): number
	local value = buffer.readu8(state.data, state.at)
	state.at += 1
	return value
end

local function readU32(state: Cursor): number
	local value = buffer.readu32(state.data, state.at)
	state.at += 4
	return value
end

local function readI32(state: Cursor): number
	local value = buffer.readi32(state.data, state.at)
	state.at += 4
	return value
end

local function readString(state: Cursor): string
	local length = readU32(state)
	local value = buffer.readstring(state.data, state.at, length)
	state.at += length
	return value
end

local function readInterleavedU32(state: Cursor, count: number): { number }
	local values = createNumbers(count)
	local base = state.at
	for index = 0, count - 1 do
		local value = bit32.bor(
			bit32.lshift(buffer.readu8(state.data, base + index), 24),
			bit32.lshift(buffer.readu8(state.data, base + count + index), 16),
			bit32.lshift(buffer.readu8(state.data, base + 2 * count + index), 8),
			buffer.readu8(state.data, base + 3 * count + index)
		)
		table.insert(values, value)
	end
	state.at = base + 4 * count
	return values
end

local function readIntegers(state: Cursor, count: number): { number }
	local high = readInterleavedU32(state, count)
	local low = readInterleavedU32(state, count)
	local values = createNumbers(count)
	for index, upper in high do
		local lower = low[index]
		local whole = upper * 2 ^ 31 + bit32.rshift(lower, 1)
		table.insert(values, if bit32.band(lower, 1) == 1 then -whole - 1 else whole)
	end
	return values
end

local function readReferents(state: Cursor, count: number): { number }
	local values = readInterleavedU32(state, count)
	local accumulated = 0
	for index, raw in values do
		local delta = bit32.rshift(raw, 1)
		if bit32.band(raw, 1) == 1 then
			delta = -delta - 1
		end
		accumulated += delta
		values[index] = accumulated
	end
	return values
end

type Chunk = { name: string, payload: buffer }

local function chunks(bytes: string): { Chunk }
	local data = buffer.fromstring(bytes)
	local total = buffer.len(data)
	local out: { Chunk } = {}
	local at = HEADER_SIZE
	local ended = false
	while not ended and at + 16 <= total do
		local name = string.gsub(buffer.readstring(data, at, 4), "%z", "")
		local compressedLength = buffer.readu32(data, at + 4)
		local uncompressedLength = buffer.readu32(data, at + 8)
		at += 16
		local stored = if compressedLength == 0 then uncompressedLength else compressedLength
		if at + stored > total then
			error("rbxm: truncated chunk " .. name)
		end
		local payload
		if compressedLength == 0 then
			payload = buffer.create(uncompressedLength)
			buffer.copy(payload, 0, data, at, uncompressedLength)
		elseif buffer.readstring(data, at, 4) == ZSTD_MAGIC then
			error("rbxm: zstd-compressed chunk " .. name .. " is unsupported")
		else
			payload = decompressLz4Range(data, at, compressedLength, uncompressedLength)
		end
		at += stored
		table.insert(out, { name = name, payload = payload })
		ended = name == "END"
	end
	if not ended then
		error "rbxm: the file stops before its END chunk"
	end
	return out
end

local function isBinary(bytes: string): boolean
	return string.sub(bytes, 1, #MAGIC) == MAGIC
end

local function sharedStrings(payload: buffer, shared: { string })
	local state = cursor(payload)
	readU32(state)
	for _ = 1, readU32(state) do
		state.at += 16
		table.insert(shared, readString(state))
	end
end

local function idsInUri(uri: string, property: string): ({ number }, boolean)
	local ids: { number } = {}
	local seen: { [number]: boolean } = {}
	local found, malformed = References.uris(uri)
	local function push(raw: string)
		local assetId = tonumber(raw)
		if assetId ~= nil and assetId > 0 and assetId == math.floor(assetId) and not seen[assetId] then
			seen[assetId] = true
			table.insert(ids, assetId)
		end
	end
	for _, raw in found do
		push(raw)
	end
	if string.lower(uri) == EMPTY_ADDRESS then
		return ids, false
	end
	if namesAsset(property) then
		local digits, unread = References.weigh(uri)
		if digits ~= nil then
			push(digits)
		end
		malformed = malformed or unread
	end
	return ids, malformed
end

local function refused(diagnostic: string): Document
	return {
		ok = false,
		classes = {},
		references = {},
		assetIds = {},
		scripts = {},
		semantics = {},
		unread = {},
		diagnostics = { diagnostic },
	}
end

local function read(bytes: string): Document
	local diagnostics: { string } = {}
	if not isBinary(bytes) then
		return refused "rbxm: missing binary signature"
	end
	local decoded, parsed = pcall(chunks, bytes)
	if not decoded then
		return refused(tostring(parsed))
	end
	local shared: { string } = {}
	local classes: { [number]: Class } = {}
	local order: { Class } = {}
	for _, chunk in parsed do
		local ok, failure = pcall(function()
			if chunk.name == "SSTR" then
				sharedStrings(chunk.payload, shared)
			elseif chunk.name == "INST" then
				local state = cursor(chunk.payload)
				local classId = readI32(state)
				local className = readString(state)
				readU8(state)
				local instanceCount = readI32(state)
				local class: Class = { classId = classId, className = className, instanceCount = instanceCount }
				classes[classId] = class
				table.insert(order, class)
			end
		end)
		if not ok then
			return refused(("rbxm: chunk %s refused: %s"):format(chunk.name, tostring(failure)))
		end
	end
	local names: { [number]: { string } } = {}
	local sources: { [number]: { string } } = {}
	local semantics: { Semantic } = {}
	local unread: { string } = {}
	local seenUnread: { [string]: boolean } = {}
	local references: { Reference } = {}
	local seenReference: { [string]: boolean } = {}
	local function push(
		assetId: number,
		className: string,
		property: string,
		kind: "content" | "shared" | "string",
		uri: string
	)
		local key = `{assetId}\0{className}\0{property}\0{kind}`
		if seenReference[key] then
			return
		end
		seenReference[key] = true
		table.insert(references, {
			assetId = assetId,
			className = className,
			property = property,
			kind = kind,
			uri = uri,
		})
	end
	local function refuse(className: string, property: string)
		local place = className .. "." .. property
		if not seenUnread[place] then
			seenUnread[place] = true
			table.insert(unread, place)
		end
	end
	local function scan(value: string, className: string, property: string, kind: "content" | "shared" | "string")
		local ids, malformed = idsInUri(value, property)
		for _, assetId in ids do
			push(assetId, className, property, kind, value)
		end
		local semanticId = string.match(value, "^asset:(%w[%w%._%-:]*)$")
		if semanticId ~= nil and string.sub(semanticId, -1) ~= ":" then
			table.insert(semantics, { semanticId = semanticId, className = className, property = property })
		elseif malformed or string.find(value, "^asset:%S") ~= nil then
			refuse(className, property)
		end
	end
	for _, chunk in parsed do
		if chunk.name ~= "PROP" then
			continue
		end
		local state = cursor(chunk.payload)
		local classId, property, valueType = 0, "", 0
		local headed, unheaded = pcall(function()
			classId = readI32(state)
			property = readString(state)
			valueType = readU8(state)
		end)
		if not headed then
			table.insert(diagnostics, "rbxm: property header refused: " .. tostring(unheaded))
			continue
		end
		local class = classes[classId]
		if class == nil then
			table.insert(diagnostics, ("rbxm: property %s references unknown class %d"):format(property, classId))
			continue
		end
		local count = class.instanceCount
		local ok, failure = pcall(function()
			if valueType == TYPE_STRING then
				local values: { string } = {}
				for _ = 1, count do
					table.insert(values, readString(state))
				end
				if property == "Name" then
					names[classId] = values
				end
				if property == "Source" and SCRIPT_CLASSES[class.className] then
					sources[classId] = values
					for _, value in values do
						for _, assetId in idsInUri(value, property) do
							push(assetId, class.className, property, "string", value)
						end
					end
					return
				end
				for _, value in values do
					scan(value, class.className, property, "string")
				end
			elseif valueType == TYPE_SHARED_STRING then
				for _, index in readInterleavedU32(state, count) do
					local value = shared[index + 1]
					if value == nil then
						error(("shared string %d is absent"):format(index))
					end
					scan(value, class.className, property, "shared")
				end
			elseif valueType == TYPE_INT64 and namesAsset(property) then
				for _, assetId in readIntegers(state, count) do
					if assetId > 0 then
						push(assetId, class.className, property, "content", string.format("%.0f", assetId))
					elseif assetId < -1 then
						refuse(class.className, property)
					end
				end
			elseif valueType == TYPE_CONTENT then
				local origins = readInterleavedU32(state, count)
				local uriCount = readU32(state)
				local uris = createStrings(uriCount)
				for _ = 1, uriCount do
					table.insert(uris, readString(state))
				end
				local consumed = 0
				for _, origin in origins do
					if origin ~= CONTENT_SOURCE_URI then
						continue
					end
					consumed += 1
					local uri = uris[consumed]
					if uri == nil then
						error(("content uri %d is absent"):format(consumed))
					end
					scan(uri, class.className, property, "content")
				end
			end
		end)
		if not ok then
			table.insert(
				diagnostics,
				("rbxm: %s.%s (type %d) refused: %s"):format(class.className, property, valueType, tostring(failure))
			)
		end
	end
	local scripts: { Script } = {}
	for _, class in order do
		local held, named = sources[class.classId], names[class.classId]
		if held == nil then
			continue
		end
		for index, source in held do
			local name = if named == nil then "" else named[index] or ""
			table.insert(scripts, { className = class.className, name = name, source = source })
		end
	end
	table.sort(unread)
	table.sort(order, function(a: Class, b: Class): boolean
		return a.className < b.className
	end)
	table.sort(references, function(a: Reference, b: Reference): boolean
		if a.assetId ~= b.assetId then
			return a.assetId < b.assetId
		end
		if a.className ~= b.className then
			return a.className < b.className
		end
		return a.property < b.property
	end)
	local assetIds: { number } = {}
	local seenId: { [number]: boolean } = {}
	for _, reference in references do
		if not seenId[reference.assetId] then
			seenId[reference.assetId] = true
			table.insert(assetIds, reference.assetId)
		end
	end
	table.sort(diagnostics)
	return {
		ok = #diagnostics == 0,
		classes = order,
		references = references,
		assetIds = assetIds,
		scripts = scripts,
		semantics = semantics,
		unread = unread,
		diagnostics = diagnostics,
	}
end

local function readTree(parsed: { Chunk }): Tree
	local diagnostics: { string } = {}
	local shared: { string } = {}
	local referentsByClass: { [number]: { number } } = {}
	local byReferent: { [number]: Instance } = {}
	local order: { Instance } = {}
	for _, chunk in parsed do
		if chunk.name == "SSTR" then
			sharedStrings(chunk.payload, shared)
		elseif chunk.name == "INST" then
			local state = cursor(chunk.payload)
			local classId = readI32(state)
			local className = readString(state)
			readU8(state)
			local count = readI32(state)
			local referents = readReferents(state, count)
			referentsByClass[classId] = referents
			for _, referent in referents do
				local instance: Instance =
					{ referent = referent, className = className, name = "", parent = -1, content = {} }
				byReferent[referent] = instance
				table.insert(order, instance)
			end
		end
	end
	for _, chunk in parsed do
		if chunk.name == "PRNT" then
			local state = cursor(chunk.payload)
			readU8(state)
			local count = readU32(state)
			local children = readReferents(state, count)
			local parents = readReferents(state, count)
			for index = 1, count do
				local child = byReferent[children[index]]
				if child ~= nil then
					child.parent = parents[index]
				end
			end
		elseif chunk.name == "PROP" then
			local state = cursor(chunk.payload)
			local classId = readI32(state)
			local property = readString(state)
			local valueType = readU8(state)
			local referents = referentsByClass[classId]
			if referents == nil then
				table.insert(diagnostics, ("rbxm: property %s references unknown class %d"):format(property, classId))
				continue
			end
			local wanted = property == "Name" or CONTENT_PROPERTY_NAMES[property] == true
			if not wanted then
				continue
			end
			local ok, failure = pcall(function()
				if valueType == TYPE_STRING then
					for _, referent in referents do
						local value = readString(state)
						if property == "Name" then
							byReferent[referent].name = value
						else
							byReferent[referent].content[property] = value
						end
					end
				elseif valueType == TYPE_SHARED_STRING then
					for index, sharedIndex in readInterleavedU32(state, #referents) do
						local value = shared[sharedIndex + 1]
						if value == nil then
							error(("shared string %d is absent"):format(sharedIndex))
						end
						byReferent[referents[index]].content[property] = value
					end
				elseif valueType == TYPE_CONTENT then
					local sources = readInterleavedU32(state, #referents)
					local uriCount = readU32(state)
					local uris = createStrings(uriCount)
					for _ = 1, uriCount do
						table.insert(uris, readString(state))
					end
					local consumed = 0
					for index, source in sources do
						local value = ""
						if source == CONTENT_SOURCE_URI then
							consumed += 1
							if uris[consumed] == nil then
								error(("content uri %d is absent"):format(consumed))
							end
							value = uris[consumed]
						end
						byReferent[referents[index]].content[property] = value
					end
				end
			end)
			if not ok then
				table.insert(
					diagnostics,
					("rbxm: %s (type %d) refused: %s"):format(property, valueType, tostring(failure))
				)
			end
		end
	end
	table.sort(order, function(a: Instance, b: Instance): boolean
		return a.referent < b.referent
	end)
	table.sort(diagnostics)
	return { ok = #diagnostics == 0, instances = order, diagnostics = diagnostics }
end

local function instances(bytes: string): Tree
	if not isBinary(bytes) then
		return { ok = false, instances = {}, diagnostics = { "rbxm: missing binary signature" } }
	end
	local ok, result = pcall(function(): Tree
		return readTree(chunks(bytes))
	end)
	if not ok then
		return { ok = false, instances = {}, diagnostics = { tostring(result) } }
	end
	return result
end

local function instancePath(tree: Tree, referent: number): string
	local byReferent: { [number]: Instance } = {}
	for _, instance in tree.instances do
		byReferent[instance.referent] = instance
	end
	local names: { string } = {}
	local current = byReferent[referent]
	local guard = 0
	while current ~= nil and guard < 64 do
		table.insert(names, 1, current.name)
		current = byReferent[current.parent]
		guard += 1
	end
	return table.concat(names, ".")
end

return {
	MAGIC = MAGIC,
	CONTENT_PROPERTY_NAMES = CONTENT_PROPERTY_NAMES,
	decompressLz4 = decompressLz4,
	isBinary = isBinary,
	read = read,
	instances = instances,
	instancePath = instancePath,
}
