--!strict
local References = require "./asset-references"
local Wire = require "./wire"

type Kind = "content" | "string" | "shared"
export type Reference = { assetId: number, className: string, property: string, kind: Kind, uri: string }
export type Class = { classId: number, className: string, instanceCount: number }
export type Script = { className: string, name: string, source: string }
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
export type Tree = { ok: boolean, instances: { Instance }, diagnostics: { string } }
type Cursor = { data: buffer, at: number }
type Chunk = { name: string, payload: buffer }

local MAGIC, HEADER_SIZE, ZSTD_MAGIC = "<roblox!\137\255\r\n\26\n", 32, "\40\181\47\253"
local TYPE_STRING, TYPE_INT64, TYPE_SHARED_STRING, TYPE_CONTENT, CONTENT_SOURCE_URI = 1, 27, 28, 34, 2
local SCRIPT_CLASSES = Wire.wordSet "Script LocalScript ModuleScript"
local CONTENT_PROPERTY_NAMES = Wire.wordSet(
	"MeshId MeshContent TextureID TextureContent CageMeshId CageMeshContent ReferenceMeshId ReferenceMeshContent"
		.. " TemporaryCageMeshId HSRAssetId ColorMap ColorMapContent NormalMap NormalMapContent"
		.. " MetalnessMap MetalnessMapContent RoughnessMap RoughnessMapContent EmissiveMask EmissiveMaskContent"
		.. " TexturePack TexturePackContent SoundId AnimationId Image Texture Graphic Face"
)

local function namesAsset(prop: string): boolean
	return CONTENT_PROPERTY_NAMES[prop] == true or References.property(prop)
end
local function isBinary(bytes: string): boolean return bytes:sub(1, #MAGIC) == MAGIC end

local function lz4Len(src: buffer, at: number, len: number): (number, number)
	if len ~= 15 then return at, len end
	local extra = 255
	while extra == 255 do
		extra = buffer.readu8(src, at)
		at += 1
		len += extra
	end
	return at, len
end

local function decompressLz4(src: buffer, outLen: number, first: number?, size: number?): buffer
	local r, w = first or 0, 0
	local out, limit = buffer.create(outLen), r + (size or buffer.len(src))
	while w < outLen do
		if r >= limit then error "rbxm: truncated lz4 block" end
		local tok = buffer.readu8(src, r)
		local litLen: number, matchLen: number
		r, litLen = lz4Len(src, r + 1, bit32.rshift(tok, 4))
		if litLen > 0 then
			buffer.copy(out, w, src, r, litLen)
			r += litLen
			w += litLen
		end
		if w >= outLen then break end
		local offset = buffer.readu16(src, r)
		if offset == 0 or offset > w then error "rbxm: lz4 match offset out of range" end
		r, matchLen = lz4Len(src, r + 2, bit32.band(tok, 15))
		matchLen += 4
		if offset == 1 then
			buffer.fill(out, w, buffer.readu8(out, w - 1), matchLen)
		else
			local from = w - offset
			local copied = math.min(offset, matchLen)
			buffer.copy(out, w, out, from, copied)
			while copied < matchLen do
				local nextSize = math.min(copied, matchLen - copied)
				buffer.copy(out, w + copied, out, w, nextSize)
				copied += nextSize
			end
		end
		w += matchLen
	end
	return out
end

local function advance(s: Cursor, size: number): number
	local at = s.at
	s.at += size
	return at
end
local function readU8(s: Cursor): number return buffer.readu8(s.data, advance(s, 1)) end
local function readU32(s: Cursor): number return buffer.readu32(s.data, advance(s, 4)) end
local function readI32(s: Cursor): number return buffer.readi32(s.data, advance(s, 4)) end
local function readString(s: Cursor): string
	local len, at = buffer.readu32(s.data, s.at), s.at + 4
	s.at = at + len
	return buffer.readstring(s.data, at, len)
end
local function readInterleavedU32(s: Cursor, count: number): { number }
	local out = table.create(count, 0)
	local base, d = s.at, s.data
	local second, third, fourth = base + count, base + 2 * count, base + 3 * count
	for i = 0, count - 1 do
		out[i + 1] = buffer.readu8(d, base + i) * 0x1000000
			+ buffer.readu8(d, second + i) * 0x10000
			+ buffer.readu8(d, third + i) * 0x100
			+ buffer.readu8(d, fourth + i)
	end
	s.at = base + 4 * count
	return out
end
local function readIntegers(s: Cursor, count: number): { number }
	local hi, lo = readInterleavedU32(s, count), readInterleavedU32(s, count)
	for i, u in hi do
		local l = lo[i]
		local w = u * 2 ^ 31 + bit32.rshift(l, 1)
		hi[i] = if bit32.band(l, 1) == 1 then -w - 1 else w
	end
	return hi
end
local function readReferents(s: Cursor, count: number): { number }
	local vals, acc = readInterleavedU32(s, count), 0
	for i, raw in vals do
		local d = bit32.rshift(raw, 1)
		acc += if bit32.band(raw, 1) == 1 then -d - 1 else d
		vals[i] = acc
	end
	return vals
end

local function chunks(bytes: string): { Chunk }
	local data = buffer.fromstring(bytes)
	local total, out: { Chunk }, at, ended = buffer.len(data), {}, HEADER_SIZE, false
	while not ended and at + 16 <= total do
		local name = buffer.readstring(data, at, 4):gsub("%z", "")
		local compLen, uncompLen = buffer.readu32(data, at + 4), buffer.readu32(data, at + 8)
		at += 16
		local stored = if compLen == 0 then uncompLen else compLen
		if at + stored > total then error("rbxm: truncated chunk " .. name) end
		local payload: buffer
		if compLen == 0 then
			payload = buffer.create(uncompLen)
			buffer.copy(payload, 0, data, at, uncompLen)
		elseif buffer.readstring(data, at, 4) == ZSTD_MAGIC then
			error("rbxm: zstd-compressed chunk " .. name .. " is unsupported")
		else
			payload = decompressLz4(data, uncompLen, at, compLen)
		end
		at += stored
		table.insert(out, { name = name, payload = payload })
		ended = name == "END"
	end
	if not ended then error "rbxm: the file stops before its END chunk" end
	return out
end

local function eachString(
	s: Cursor,
	valueType: number,
	count: number,
	shared: { string },
	take: (index: number, value: string?) -> ()
)
	if valueType == TYPE_STRING then
		for i = 1, count do
			take(i, readString(s))
		end
	elseif valueType == TYPE_SHARED_STRING then
		for i, idx in readInterleavedU32(s, count) do
			local v = shared[idx + 1]
			if v == nil then error(("shared string %d is absent"):format(idx)) end
			take(i, v)
		end
	elseif valueType == TYPE_CONTENT then
		local origins, uriCount, consumed = readInterleavedU32(s, count), readU32(s), 0
		local uris = table.create(uriCount, "")
		for i = 1, uriCount do
			uris[i] = readString(s)
		end
		for i, origin in origins do
			local uri: string? = nil
			if origin == CONTENT_SOURCE_URI then
				consumed += 1
				uri = uris[consumed]
				if uri == nil then error(("content uri %d is absent"):format(consumed)) end
			end
			take(i, uri)
		end
	end
end

local function declare(c: Chunk, shared: { string }, take: (Class, Cursor) -> ())
	local s: Cursor = { data = c.payload, at = 0 }
	if c.name == "SSTR" then
		readU32(s)
		for _ = 1, readU32(s) do
			advance(s, 16)
			table.insert(shared, readString(s))
		end
	elseif c.name == "INST" then
		local classId, className = readI32(s), readString(s)
		readU8(s)
		take({ classId = classId, className = className, instanceCount = readI32(s) }, s)
	end
end

local function idsInUri(uri: string, prop: string): ({ number }, boolean)
	local ids: { number }, seen: { [number]: boolean } = {}, {}
	local found, malformed = References.uris(uri)
	local function push(raw: string)
		local id = tonumber(raw)
		if id and id > 0 and id == math.floor(id) and not seen[id] then
			seen[id] = true
			table.insert(ids, id)
		end
	end
	for _, raw in found do
		push(raw)
	end
	if uri:lower() == "rbxassetid://" then return ids, false end
	if namesAsset(prop) then
		local d, unread = References.weigh(uri)
		if d then push(d) end
		malformed = malformed or unread
	end
	return ids, malformed
end

local function read(bytes: string): Document
	local document: Document = {
		ok = false,
		classes = {},
		references = {},
		assetIds = {},
		scripts = {},
		semantics = {},
		unread = {},
		diagnostics = {},
	}
	local diags, refs, assetIds, unread = document.diagnostics, document.references, document.assetIds, document.unread
	local function refused(diag: string): Document
		table.clear(document.classes)
		table.insert(diags, diag)
		return document
	end
	if not isBinary(bytes) then return refused "rbxm: missing binary signature" end
	local decoded, parsed = pcall(chunks, bytes)
	if not decoded then return refused(tostring(parsed)) end
	local shared: { string }, classes: { [number]: Class }, order = {}, {}, document.classes
	for _, c in parsed do
		local ok, err = pcall(declare, c, shared, function(cls)
			classes[cls.classId] = cls
			table.insert(order, cls)
		end)
		if not ok then return refused(("rbxm: chunk %s refused: %s"):format(c.name, tostring(err))) end
	end
	local names: { [number]: { string } }, sources: { [number]: { string } } = {}, {}
	local seen: { [string]: boolean } = {}
	for _, c in parsed do
		if c.name ~= "PROP" then continue end
		local s: Cursor, classId, prop, vt = { data = c.payload, at = 0 }, 0, "", 0
		local headed, errH = pcall(function()
			classId, prop, vt = readI32(s), readString(s), readU8(s)
		end)
		if not headed then
			table.insert(diags, "rbxm: property header refused: " .. tostring(errH))
			continue
		end
		local cls = classes[classId]
		if cls == nil then
			table.insert(diags, ("rbxm: property %s references unknown class %d"):format(prop, classId))
			continue
		end
		local className, count = cls.className, cls.instanceCount
		local kind: Kind = if vt == TYPE_STRING
			then "string"
			elseif vt == TYPE_SHARED_STRING then "shared"
			else "content"
		local isSource = vt == TYPE_STRING and prop == "Source" and SCRIPT_CLASSES[className] == true
		local function push(id: number, uri: string)
			local key = `{id}\0{className}\0{prop}\0{kind}`
			if seen[key] then return end
			seen[key] = true
			table.insert(refs, { assetId = id, className = className, property = prop, kind = kind, uri = uri })
		end
		local function markUnread()
			local place = className .. "." .. prop
			if table.find(unread, place) == nil then table.insert(unread, place) end
		end
		local function scan(_: number, v: string?)
			if v == nil then return end
			local ids, bad = idsInUri(v, prop)
			for _, id in ids do
				push(id, v)
			end
			if isSource then return end
			local sem = v:match "^asset:(%w[%w%._%-:]*)$"
			if sem and sem:sub(-1) ~= ":" then
				table.insert(document.semantics, { semanticId = sem, className = className, property = prop })
			elseif bad or v:find "^asset:%S" then
				markUnread()
			end
		end
		local ok, err = pcall(function()
			if vt == TYPE_INT64 and namesAsset(prop) then
				for _, id in readIntegers(s, count) do
					if id > 0 then
						push(id, ("%.0f"):format(id))
					elseif id < -1 then
						markUnread()
					end
				end
			elseif vt == TYPE_STRING then
				local vals: { string } = {}
				for _ = 1, count do
					table.insert(vals, readString(s))
				end
				if prop == "Name" then names[classId] = vals end
				if isSource then sources[classId] = vals end
				for i, v in vals do
					scan(i, v)
				end
			else
				eachString(s, vt, count, shared, scan)
			end
		end)
		if not ok then
			table.insert(diags, ("rbxm: %s.%s (type %d) refused: %s"):format(className, prop, vt, tostring(err)))
		end
	end
	for _, cls in order do
		local named = names[cls.classId]
		for i, source in sources[cls.classId] or {} do
			local name = if named then named[i] or "" else ""
			table.insert(document.scripts, { className = cls.className, name = name, source = source })
		end
	end
	table.sort(unread)
	table.sort(order, function(a: Class, b: Class) return a.className < b.className end)
	table.sort(refs, function(a: Reference, b: Reference)
		if a.assetId ~= b.assetId then return a.assetId < b.assetId end
		return if a.className ~= b.className then a.className < b.className else a.property < b.property
	end)
	for _, r in refs do
		if assetIds[#assetIds] ~= r.assetId then table.insert(assetIds, r.assetId) end
	end
	table.sort(diags)
	document.ok = #diags == 0
	return document
end

local function readTree(parsed: { Chunk }): Tree
	local sorted, last = true, -math.huge
	local shared: { string }, refsByClass: { [number]: { number } } = {}, {}
	local diags: { string }, byRef: { [number]: Instance }, order: { Instance } = {}, {}, {}
	for _, c in parsed do
		declare(c, shared, function(cls, s)
			local refs = readReferents(s, cls.instanceCount)
			refsByClass[cls.classId] = refs
			for _, ref in refs do
				if ref <= last then sorted = false end
				last = ref
				local made = { referent = ref, className = cls.className, name = "", parent = -1, content = {} }
				byRef[ref] = made
				table.insert(order, made)
			end
		end)
	end
	for _, c in parsed do
		local s: Cursor = { data = c.payload, at = 0 }
		if c.name == "PRNT" then
			readU8(s)
			local count = readU32(s)
			local children, parents = readReferents(s, count), readReferents(s, count)
			for i = 1, count do
				local ch = byRef[children[i]]
				if ch then ch.parent = parents[i] end
			end
		elseif c.name == "PROP" then
			local classId, prop, vt = readI32(s), readString(s), readU8(s)
			local refs = refsByClass[classId]
			if refs == nil then
				table.insert(diags, ("rbxm: property %s references unknown class %d"):format(prop, classId))
				continue
			end
			if prop ~= "Name" and not CONTENT_PROPERTY_NAMES[prop] then continue end
			local ok, err = pcall(eachString, s, vt, #refs, shared, function(i: number, v: string?)
				local inst = byRef[refs[i]]
				if vt == TYPE_STRING and prop == "Name" then
					inst.name = v or ""
				else
					inst.content[prop] = v or ""
				end
			end)
			if not ok then table.insert(diags, ("rbxm: %s (type %d) refused: %s"):format(prop, vt, tostring(err))) end
		end
	end
	if not sorted then table.sort(order, function(a: Instance, b: Instance) return a.referent < b.referent end) end
	table.sort(diags)
	return { ok = #diags == 0, instances = order, diagnostics = diags }
end

local function instances(bytes: string): Tree
	local ok, result = pcall(function(): Tree
		if not isBinary(bytes) then error("rbxm: missing binary signature", 0) end
		return readTree(chunks(bytes))
	end)
	return if ok then result else { ok = false, instances = {}, diagnostics = { tostring(result) } }
end

local function instancePath(tree: Tree, referent: number): string
	local byRef: { [number]: Instance }, names: { string } = {}, {}
	for _, inst in tree.instances do
		byRef[inst.referent] = inst
	end
	local cur, guard = byRef[referent], 0
	while cur ~= nil and guard < 64 do
		table.insert(names, 1, cur.name)
		cur, guard = byRef[cur.parent], guard + 1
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
