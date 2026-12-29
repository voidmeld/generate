--!strict

local Codec = require "./codec"
local PngFile = require "./png-file"

export type Rgba = Codec.Rgba
export type Image = Codec.Image
export type Decoded = Codec.Decoded

local function finishChunk(file: buffer, at: number, kind: string, size: number)
	buffer.writeu32(file, at, bit32.byteswap(size))
	buffer.writestring(file, at + 4, kind)
	buffer.writeu32(file, at + 8 + size, bit32.byteswap(PngFile.crc32(file, at + 4, size + 4)))
end
local function zlibStored(raw: buffer, width: number, height: number): string
	local size = buffer.len(raw)
	local blocks = math.max(1, math.ceil(size / 65535))
	local length = size + blocks * 5 + 6
	local stream = buffer.create(57 + length)
	buffer.writestring(stream, 0, PngFile.SIGNATURE)
	buffer.writestring(stream, 16, string.pack(">I4I4BBBBB", width, height, 8, 6, 0, 0, 0))
	finishChunk(stream, 8, "IHDR", 13)
	buffer.writeu16(stream, 41, 0x0178)
	local at, position = 43, 0
	for block = 1, blocks do
		local take = math.min(65535, size - position)
		buffer.writeu8(stream, at, if block == blocks then 1 else 0)
		buffer.writeu16(stream, at + 1, take)
		buffer.writeu16(stream, at + 3, 65535 - take)
		buffer.copy(stream, at + 5, raw, position, take)
		at += take + 5
		position += take
	end
	buffer.writeu32(stream, at, bit32.byteswap(PngFile.adler32(raw)))
	finishChunk(stream, 33, "IDAT", length)
	finishChunk(stream, 45 + length, "IEND", 0)
	return buffer.tostring(stream)
end

local function encodeRgba(width: number, height: number, pixel: (x: number, y: number) -> Codec.Rgba): string
	local rowBytes = width * 4 + 1
	local raw = buffer.create(height * rowBytes)
	for y = 0, height - 1 do
		local base = y * rowBytes + 1
		for x = 0, width - 1 do
			local color = pixel(x, y)
			local at = base + x * 4
			buffer.writeu8(raw, at, color.r)
			buffer.writeu8(raw, at + 1, color.g)
			buffer.writeu8(raw, at + 2, color.b)
			buffer.writeu8(raw, at + 3, color.a)
		end
	end
	return zlibStored(raw, width, height)
end

local MAX_BITS = 15
local CODE_LENGTH_ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local function codeRanges(count: number, first: number, codesPerWidth: number): ({ number }, { number })
	local bases, extraBits = table.create(count, 0), table.create(count, 0)
	local base = first
	for index = 1, count do
		local extra = math.max(0, (index - 1) // codesPerWidth - 1)
		bases[index], extraBits[index] = base, extra
		base += 2 ^ extra
	end
	return bases, extraBits
end

local LENGTH_BASE, LENGTH_EXTRA = codeRanges(29, 3, 4)
LENGTH_BASE[29], LENGTH_EXTRA[29] = 258, 0
local DISTANCE_BASE, DISTANCE_EXTRA = codeRanges(30, 1, 2)

type Huffman = { counts: { number }, symbols: { number } }

local function huffman(lengths: { number }, first: number, count: number): Huffman
	local counts = table.create(MAX_BITS, 0)
	for index = first, first + count - 1 do
		local length = lengths[index]
		if length ~= 0 then
			counts[length] += 1
		end
	end
	local offsets = { 0 }
	for length = 1, MAX_BITS - 1 do
		offsets[length + 1] = offsets[length] + counts[length]
	end
	local symbols: { number } = {}
	for symbol = 0, count - 1 do
		local length = lengths[first + symbol]
		if length ~= 0 then
			symbols[offsets[length]] = symbol
			offsets[length] += 1
		end
	end
	return { counts = counts, symbols = symbols }
end

local fixedLengths: { number } = {}
for symbol = 0, 287 do
	fixedLengths[symbol] = if symbol < 144 then 8 elseif symbol < 256 then 9 elseif symbol < 280 then 7 else 8
end
local FIXED_LITERALS = huffman(fixedLengths, 0, 288)
local FIXED_DISTANCES = huffman(table.create(30, 5), 1, 30)

local function inflate(input: buffer, start: number, size: number, expected: number): (buffer?, string)
	local total = start + size
	if size < 2 then return nil, "the compressed stream is too short to carry a zlib header" end
	local method, flags = buffer.readu8(input, start), buffer.readu8(input, start + 1)
	if method % 16 ~= 8 then return nil, "the compressed stream is not zlib deflate" end
	if (method * 256 + flags) % 31 ~= 0 then return nil, "the zlib header check bits do not agree" end
	if flags % 64 >= 32 then return nil, "the zlib stream needs a preset dictionary, which this decoder has none of" end

	local out = buffer.create(expected)
	local written = 0
	local position = start + 2
	local bitBuffer, bitCount = 0, 0

	local function readBits(width: number): number
		while bitCount < width do
			if position >= total then error("the deflate stream ended inside a code", 0) end
			bitBuffer = bit32.bor(bitBuffer, bit32.lshift(buffer.readu8(input, position), bitCount))
			position += 1
			bitCount += 8
		end
		local value = bit32.band(bitBuffer, bit32.lshift(1, width) - 1)
		bitBuffer = bit32.rshift(bitBuffer, width)
		bitCount -= width
		return value
	end

	local function reserve(count: number)
		if written + count > expected then
			error("the deflate stream produced more bytes than the image header declares", 0)
		end
	end

	local function decodeSymbol(codes: Huffman): number
		local code, first, index = 0, 0, 0
		local counts, symbols = codes.counts, codes.symbols
		for length = 1, MAX_BITS do
			if bitCount == 0 then
				if position >= total then error("the deflate stream ended inside a code", 0) end
				bitBuffer = buffer.readu8(input, position)
				position += 1
				bitCount = 8
			end
			code += bit32.band(bitBuffer, 1)
			bitBuffer = bit32.rshift(bitBuffer, 1)
			bitCount -= 1
			local count = counts[length]
			if code - first < count then return symbols[index + code - first] end
			index += count
			first = (first + count) * 2
			code *= 2
		end
		error("the deflate stream carries a Huffman code no table decodes", 0)
	end

	local function dynamicTables(): (Huffman, Huffman)
		local literalCount = readBits(5) + 257
		local distanceCount = readBits(5) + 1
		local codeCount = readBits(4) + 4
		if literalCount > 286 or distanceCount > 30 then
			error("the deflate stream declares more codes than RFC 1951 allows", 0)
		end
		local codeLengths = table.create(18, 0)
		codeLengths[0] = 0
		for index = 1, codeCount do
			codeLengths[CODE_LENGTH_ORDER[index]] = readBits(3)
		end
		local codes = huffman(codeLengths, 0, 19)
		local lengths: { number } = {}
		local index = 0
		while index < literalCount + distanceCount do
			local length, times = decodeSymbol(codes), 1
			if length == 16 then
				if index == 0 then error("the deflate stream repeats a code length before declaring one", 0) end
				length, times = lengths[index - 1], 3 + readBits(2)
			elseif length > 16 then
				times = if length == 17 then 3 + readBits(3) else 11 + readBits(7)
				length = 0
			end
			if index + times > literalCount + distanceCount then
				error("the deflate stream repeats past its own code count", 0)
			end
			for _ = 1, times do
				lengths[index] = length
				index += 1
			end
		end
		return huffman(lengths, 0, literalCount), huffman(lengths, literalCount, distanceCount)
	end

	local function copyStored()
		bitBuffer, bitCount = 0, 0
		if position + 4 > total then error("the deflate stream ended inside a stored block header", 0) end
		local length = buffer.readu16(input, position)
		position += 4
		if position + length > total then error("the deflate stream ended inside a stored block", 0) end
		reserve(length)
		buffer.copy(out, written, input, position, length)
		written += length
		position += length
	end

	local function copyCompressed(literals: Huffman, distances: Huffman)
		while true do
			local symbol = decodeSymbol(literals)
			if symbol < 256 then
				reserve(1)
				buffer.writeu8(out, written, symbol)
				written += 1
				continue
			elseif symbol == 256 then
				return
			end
			local lengthCode = symbol - 256
			if lengthCode > 29 then error("the deflate stream carries a reserved length symbol", 0) end
			local length = LENGTH_BASE[lengthCode] + readBits(LENGTH_EXTRA[lengthCode])
			local distanceCode = decodeSymbol(distances) + 1
			local distance = DISTANCE_BASE[distanceCode] + readBits(DISTANCE_EXTRA[distanceCode])
			if distance > written then error("the deflate stream refers behind the start of its own output", 0) end
			reserve(length)
			if distance == 1 then
				buffer.fill(out, written, buffer.readu8(out, written - 1), length)
			else
				local from = written - distance
				local copied = math.min(distance, length)
				buffer.copy(out, written, out, from, copied)
				while copied < length do
					local nextSize = math.min(copied, length - copied)
					buffer.copy(out, written + copied, out, written, nextSize)
					copied += nextSize
				end
			end
			written += length
		end
	end

	local ok, failure = pcall(function()
		repeat
			local final, kind = readBits(1), readBits(2)
			if kind == 0 then
				copyStored()
			elseif kind == 1 then
				copyCompressed(FIXED_LITERALS, FIXED_DISTANCES)
			elseif kind == 2 then
				copyCompressed(dynamicTables())
			else
				error("the deflate stream carries a reserved block type", 0)
			end
		until final == 1
	end)
	if not ok then return nil, tostring(failure) end
	if written ~= expected then
		return nil,
			("the deflate stream produced %d bytes where the image header declares %d"):format(written, expected)
	end
	if position + 4 > total then return nil, "the zlib stream ends before its checksum" end
	if PngFile.word(input, position) ~= PngFile.adler32(out) then
		return nil, "the image data does not match its zlib checksum"
	end
	return out, ""
end

local function refuse(reason: string): Codec.Decoded return { ok = false, reason = reason } end

local function unfilter(raw: buffer, width: number, height: number, channels: number): Codec.Decoded
	local stride = width * channels
	local pixels = buffer.create(stride * height)
	local prior, row = buffer.create(channels + stride), buffer.create(channels + stride)
	for y = 0, height - 1 do
		local offset = y * (stride + 1)
		local filter = buffer.readu8(raw, offset)
		local shift = offset + 1 - channels
		if filter == 0 then
			buffer.copy(row, channels, raw, offset + 1, stride)
		elseif filter == 1 then
			for at = channels, channels + stride - 1 do
				buffer.writeu8(row, at, buffer.readu8(raw, shift + at) + buffer.readu8(row, at - channels))
			end
		elseif filter == 2 then
			for at = channels, channels + stride - 1 do
				buffer.writeu8(row, at, buffer.readu8(raw, shift + at) + buffer.readu8(prior, at))
			end
		elseif filter == 3 then
			for at = channels, channels + stride - 1 do
				local average = (buffer.readu8(row, at - channels) + buffer.readu8(prior, at)) // 2
				buffer.writeu8(row, at, buffer.readu8(raw, shift + at) + average)
			end
		elseif filter == 4 then
			for at = channels, channels + stride - 1 do
				local left, up = buffer.readu8(row, at - channels), buffer.readu8(prior, at)
				local corner = buffer.readu8(prior, at - channels)
				local toLeft, toUp = math.abs(up - corner), math.abs(left - corner)
				local toCorner = math.abs(left + up - corner - corner)
				local predicted = if toLeft <= toUp and toLeft <= toCorner
					then left
					elseif toUp <= toCorner then up
					else corner
				buffer.writeu8(row, at, buffer.readu8(raw, shift + at) + predicted)
			end
		else
			return refuse(("row %d carries filter type %d, which PNG does not define"):format(y, filter))
		end
		buffer.copy(pixels, y * stride, row, channels, stride)
		prior, row = row, prior
	end
	return { ok = true, image = { width = width, height = height, channels = channels, pixels = pixels } }
end

local function decode(bytes: string): Codec.Decoded
	local file = buffer.fromstring(bytes)
	local chunks, malformed = PngFile.chunks(bytes, file)
	if chunks == nil then return refuse(malformed) end
	local first = chunks[1].first
	if chunks[1].length < 13 then return refuse "the IHDR chunk is shorter than PNG defines" end
	local width, height = PngFile.word(file, first), PngFile.word(file, first + 4)
	if width == 0 or height == 0 then return refuse "the PNG declares a zero dimension" end
	local depth, colorType = buffer.readu8(file, first + 8), buffer.readu8(file, first + 9)
	if depth ~= 8 then
		return refuse(("the PNG carries %d-bit samples; this decoder reads 8-bit only"):format(depth))
	end
	if colorType ~= 2 and colorType ~= 6 then
		return refuse(
			("the PNG carries colour type %d; this decoder reads RGB (2) and RGBA (6) only"):format(colorType)
		)
	end
	if buffer.readu16(file, first + 10) ~= 0 then
		return refuse "the PNG declares a compression or filter method PNG does not define"
	end
	if buffer.readu8(file, first + 12) ~= 0 then
		return refuse "the PNG is interlaced; this decoder reads non-interlaced only"
	end
	local start, size, count = 0, 0, 0
	for _, entry in chunks do
		if entry.kind == "IDAT" then
			start, size, count = entry.first, size + entry.length, count + 1
		end
	end
	if count == 0 then return refuse "the PNG carries no IDAT chunk" end
	local input = file
	if count > 1 then
		input = buffer.create(size)
		start = 0
		local at = 0
		for _, entry in chunks do
			if entry.kind == "IDAT" then
				buffer.copy(input, at, file, entry.first, entry.length)
				at += entry.length
			end
		end
	end
	local channels = if colorType == 2 then 3 else 4
	local raw, reason = inflate(input, start, size, height * (1 + width * channels))
	if raw == nil then return refuse(reason) end
	return unfilter(raw, width, height, channels)
end

local function sample(image: Codec.Image, x: number, y: number, channel: number): number
	return buffer.readu8(image.pixels, (y * image.width + x) * image.channels + channel)
end

return { decode = decode, encodeRgba = encodeRgba, sample = sample }
