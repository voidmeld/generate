--!strict

export type Chunk = { kind: string, first: number, length: number }

local SIGNATURE = "\137PNG\r\n\26\n"
local T0, T1, T2, T3 = table.create(256, 0), table.create(256, 0), table.create(256, 0), table.create(256, 0)
for value = 0, 255 do
	local remainder = value
	for _ = 1, 8 do
		local shifted = bit32.rshift(remainder, 1)
		remainder = if remainder % 2 == 1 then bit32.bxor(0xEDB88320, shifted) else shifted
	end
	T0[value + 1] = remainder
end
for index = 1, 256 do
	T1[index] = bit32.bxor(bit32.rshift(T0[index], 8), T0[bit32.band(T0[index], 0xFF) + 1])
	T2[index] = bit32.bxor(bit32.rshift(T1[index], 8), T0[bit32.band(T1[index], 0xFF) + 1])
	T3[index] = bit32.bxor(bit32.rshift(T2[index], 8), T0[bit32.band(T2[index], 0xFF) + 1])
end

local function crc32(data: buffer, first: number, count: number): number
	local remainder = 0xFFFFFFFF
	local offset, stop = first, first + count
	while offset + 4 <= stop do
		remainder = bit32.bxor(remainder, buffer.readu32(data, offset))
		remainder = bit32.bxor(
			T3[bit32.band(remainder, 0xFF) + 1],
			T2[bit32.band(bit32.rshift(remainder, 8), 0xFF) + 1],
			T1[bit32.band(bit32.rshift(remainder, 16), 0xFF) + 1],
			T0[bit32.rshift(remainder, 24) + 1]
		)
		offset += 4
	end
	for tail = offset, stop - 1 do
		local index = bit32.band(bit32.bxor(remainder, buffer.readu8(data, tail)), 0xFF)
		remainder = bit32.bxor(T0[index + 1], bit32.rshift(remainder, 8))
	end
	return bit32.bxor(remainder, 0xFFFFFFFF)
end

local function adler32(data: buffer): number
	local low, high = 1, 0
	local size = buffer.len(data)
	for start = 0, size - 1, 5552 do
		for offset = start, math.min(start + 5552, size) - 1 do
			low += buffer.readu8(data, offset)
			high += low
		end
		low %= 65521
		high %= 65521
	end
	return high * 65536 + low
end

local function word(data: buffer, offset: number): number return bit32.byteswap(buffer.readu32(data, offset)) end

local function chunks(bytes: string, file: buffer?): ({ Chunk }?, string)
	if string.sub(bytes, 1, #SIGNATURE) ~= SIGNATURE then return nil, "the file does not carry a PNG signature" end
	local data = file or buffer.fromstring(bytes)
	local size = #bytes
	local found: { Chunk } = {}
	local offset = #SIGNATURE
	while offset + 8 <= size do
		local length = word(data, offset)
		local kind = string.sub(bytes, offset + 5, offset + 8)
		local first = offset + 8
		if first + length + 4 > size then
			return nil, ("chunk %s declares %d bytes the file does not carry"):format(kind, length)
		end
		if crc32(data, offset + 4, length + 4) ~= word(data, first + length) then
			return nil, ("chunk %s at byte %d does not match its checksum"):format(kind, offset)
		end
		if #found == 0 and kind ~= "IHDR" then return nil, "the PNG does not open with an IHDR chunk" end
		table.insert(found, { kind = kind, first = first, length = length })
		if kind == "IEND" then return found, "" end
		offset = first + length + 4
	end
	return nil, "the PNG stops before its IEND chunk"
end

return { SIGNATURE = SIGNATURE, word = word, crc32 = crc32, adler32 = adler32, chunks = chunks }
