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

local WIDE_THRESHOLD = 262144
type Wide = { low: buffer, high: buffer }
local wide: Wide? = nil

local function wideTables(): Wide
	if wide then return wide end
	local low, high = buffer.create(262144), buffer.create(262144)
	for upper = 0, 255 do
		local lowUpper, highUpper = T2[upper + 1], T0[upper + 1]
		for lower = 0, 255 do
			local at = upper * 1024 + lower * 4
			buffer.writeu32(low, at, bit32.bxor(T3[lower + 1], lowUpper))
			buffer.writeu32(high, at, bit32.bxor(T1[lower + 1], highUpper))
		end
	end
	local made = { low = low, high = high }
	wide = made
	return made
end

local function crc32(data: buffer, first: number, count: number): number
	local remainder = 0xFFFFFFFF
	local stop = first + count
	local aligned = stop - count % 4
	if count >= WIDE_THRESHOLD then
		local tables = wideTables()
		local low, high = tables.low, tables.high
		for offset = first, aligned - 1, 4 do
			remainder = bit32.bxor(remainder, buffer.readu32(data, offset))
			remainder = bit32.bxor(
				buffer.readu32(low, bit32.band(remainder, 0xFFFF) * 4),
				buffer.readu32(high, bit32.rshift(remainder, 16) * 4)
			)
		end
	else
		for offset = first, aligned - 1, 4 do
			remainder = bit32.bxor(remainder, buffer.readu32(data, offset))
			remainder = bit32.bxor(
				T3[bit32.band(remainder, 0xFF) + 1],
				T2[bit32.extract(remainder, 8, 8) + 1],
				T1[bit32.extract(remainder, 16, 8) + 1],
				T0[bit32.rshift(remainder, 24) + 1]
			)
		end
	end
	for tail = aligned, stop - 1 do
		local index = bit32.band(bit32.bxor(remainder, buffer.readu8(data, tail)), 0xFF)
		remainder = bit32.bxor(T0[index + 1], bit32.rshift(remainder, 8))
	end
	return bit32.bxor(remainder, 0xFFFFFFFF)
end

local ADLER_BLOCK = 80
local EVEN_BYTES = 0x00FF00FF

local function adler32(data: buffer): number
	local low, high = 1, 0
	local size = buffer.len(data)
	local aligned = size - size % ADLER_BLOCK
	for start = 0, aligned - 1, ADLER_BLOCK do
		local words, evens, wordPrefix, evenPrefix = 0, 0, 0, 0
		for at = start, start + ADLER_BLOCK - 1, 16 do
			local first, second = buffer.readu32(data, at), buffer.readu32(data, at + 4)
			local third, fourth = buffer.readu32(data, at + 8), buffer.readu32(data, at + 12)
			local a = words + first
			local b = a + second
			local c = b + third
			words = c + fourth
			wordPrefix += a + b + c + words
			a = evens + bit32.band(first, EVEN_BYTES)
			b = a + bit32.band(second, EVEN_BYTES)
			c = b + bit32.band(third, EVEN_BYTES)
			evens = c + bit32.band(fourth, EVEN_BYTES)
			evenPrefix += a + b + c + evens
		end
		local odds, oddPrefix = (words - evens) / 256, (wordPrefix - evenPrefix) / 256
		local byte2, byte3 = evens // 65536, odds // 65536
		local byte0, byte1 = evens - byte2 * 65536, odds - byte3 * 65536
		local prefix = evenPrefix + oddPrefix - 65535 * (evenPrefix // 65536 + oddPrefix // 65536)
		high = (high + ADLER_BLOCK * low + 4 * prefix - byte1 - 2 * byte2 - 3 * byte3) % 65521
		low += byte0 + byte1 + byte2 + byte3
	end
	for offset = aligned, size - 1 do
		low += buffer.readu8(data, offset)
		high += low
	end
	return high % 65521 * 65536 + low % 65521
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
