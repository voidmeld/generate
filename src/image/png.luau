--!strict

local Codec = require "./codec"
local PngFile = require "./png-file"

export type Rgba = Codec.Rgba
export type Image = Codec.Image
export type Decoded = Codec.Decoded

local function unpackNumber(format: string, bytes: string, position: number): number
	local value = string.unpack(format, bytes, position)
	assert(type(value) == "number", "PNG integer format returned a non-number")
	return value
end

local function chunk(kind: string, size: number, fill: (body: buffer) -> ()?): string
	local body = buffer.create(size + 12)
	buffer.writeu32(body, 0, bit32.byteswap(size))
	buffer.writestring(body, 4, kind)
	if fill then
		fill(body)
	end
	buffer.writeu32(body, size + 8, bit32.byteswap(PngFile.crc32(body, 4, size + 4)))
	return buffer.tostring(body)
end

local function zlibStored(raw: buffer): string
	local n = buffer.len(raw)
	local blocks = math.max(1, math.ceil(n / 65535))
	return chunk("IDAT", n + blocks * 5 + 6, function(body: buffer)
		buffer.writeu16(body, 8, 0x0178)
		local at, pos = 10, 0
		for block = 1, blocks do
			local take = math.min(65535, n - pos)
			buffer.writeu8(body, at, if block == blocks then 1 else 0)
			buffer.writeu16(body, at + 1, take)
			buffer.writeu16(body, at + 3, bit32.band(bit32.bnot(take), 0xFFFF))
			buffer.copy(body, at + 5, raw, pos, take)
			at += take + 5
			pos += take
		end
		buffer.writeu32(body, at, bit32.byteswap(PngFile.adler32(raw)))
	end)
end

local function encodeRgba(width: number, height: number, pixel: (x: number, y: number) -> Rgba): string
	local rowBytes = width * 4 + 1
	local raw = buffer.create(height * rowBytes)
	for y = 0, height - 1 do
		local base = y * rowBytes + 1
		for x = 0, width - 1 do
			local c = pixel(x, y)
			local at = base + x * 4
			buffer.writeu8(raw, at, c.r)
			buffer.writeu8(raw, at + 1, c.g)
			buffer.writeu8(raw, at + 2, c.b)
			buffer.writeu8(raw, at + 3, c.a)
		end
	end
	local ihdr = chunk("IHDR", 13, function(body: buffer)
		buffer.writestring(body, 8, string.pack(">I4I4BBBBB", width, height, 8, 6, 0, 0, 0))
	end)
	return PngFile.SIGNATURE .. ihdr .. zlibStored(raw) .. chunk("IEND", 0)
end

local MAX_BITS = 15

local LENGTH_BASE: { number } = {
	3,
	4,
	5,
	6,
	7,
	8,
	9,
	10,
	11,
	13,
	15,
	17,
	19,
	23,
	27,
	31,
	35,
	43,
	51,
	59,
	67,
	83,
	99,
	115,
	131,
	163,
	195,
	227,
	258,
}
local LENGTH_EXTRA: { number } =
	{ 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DIST_BASE: { number } = {
	1,
	2,
	3,
	4,
	5,
	7,
	9,
	13,
	17,
	25,
	33,
	49,
	65,
	97,
	129,
	193,
	257,
	385,
	513,
	769,
	1025,
	1537,
	2049,
	3073,
	4097,
	6145,
	8193,
	12289,
	16385,
	24577,
}
local DIST_EXTRA: { number } =
	{ 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local CODE_LENGTH_ORDER: { number } = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

export type Huffman = { counts: { [number]: number }, symbols: { [number]: number } }

local function huffman(lengths: { [number]: number }, count: number): Huffman
	local counts: { [number]: number } = {}
	for length = 0, MAX_BITS do
		counts[length] = 0
	end
	for index = 0, count - 1 do
		counts[lengths[index]] += 1
	end
	counts[0] = 0
	local offsets: { [number]: number } = { [1] = 0 }
	for length = 1, MAX_BITS - 1 do
		offsets[length + 1] = offsets[length] + counts[length]
	end
	local symbols: { [number]: number } = {}
	for index = 0, count - 1 do
		local length = lengths[index]
		if length ~= 0 then
			symbols[offsets[length]] = index
			offsets[length] += 1
		end
	end
	return { counts = counts, symbols = symbols }
end

export type Inflated = { ok: true, bytes: buffer } | { ok: false, reason: string }

local FIXED_LITERALS: Huffman
local FIXED_DISTANCES: Huffman
do
	local literals: { [number]: number } = {}
	for symbol = 0, 143 do
		literals[symbol] = 8
	end
	for symbol = 144, 255 do
		literals[symbol] = 9
	end
	for symbol = 256, 279 do
		literals[symbol] = 7
	end
	for symbol = 280, 287 do
		literals[symbol] = 8
	end
	local distances: { [number]: number } = {}
	for symbol = 0, 29 do
		distances[symbol] = 5
	end
	FIXED_LITERALS = huffman(literals, 288)
	FIXED_DISTANCES = huffman(distances, 30)
end

local function inflate(bytes: string, expected: number): Inflated
	local total = #bytes
	if total < 2 then
		return { ok = false, reason = "the compressed stream is too short to carry a zlib header" }
	end
	local input = buffer.fromstring(bytes)
	local cmf = buffer.readu8(input, 0)
	local flg = buffer.readu8(input, 1)
	if cmf % 16 ~= 8 then
		return { ok = false, reason = "the compressed stream is not zlib deflate" }
	end
	if (cmf * 256 + flg) % 31 ~= 0 then
		return { ok = false, reason = "the zlib header check bits do not agree" }
	end
	if flg % 64 >= 32 then
		return { ok = false, reason = "the zlib stream needs a preset dictionary, which this decoder has none of" }
	end

	local out = buffer.create(expected)
	local written = 0
	local position = 2
	local bitBuffer, bitCount = 0, 0

	local function readBit(): number
		if bitCount == 0 then
			if position >= total then
				error("the deflate stream ended inside a code", 0)
			end
			bitBuffer = buffer.readu8(input, position)
			position += 1
			bitCount = 8
		end
		local bit = bit32.band(bitBuffer, 1)
		bitBuffer = bit32.rshift(bitBuffer, 1)
		bitCount -= 1
		return bit
	end

	local function readBits(width: number): number
		if width == 0 then
			return 0
		end
		while bitCount < width do
			if position >= total then
				error("the deflate stream ended inside a code", 0)
			end
			bitBuffer = bit32.bor(bitBuffer, bit32.lshift(buffer.readu8(input, position), bitCount))
			position += 1
			bitCount += 8
		end
		local value = bit32.band(bitBuffer, bit32.lshift(1, width) - 1)
		bitBuffer = bit32.rshift(bitBuffer, width)
		bitCount -= width
		return value
	end

	local function put(byte: number)
		if written >= expected then
			error("the deflate stream produced more bytes than the image header declares", 0)
		end
		buffer.writeu8(out, written, byte)
		written += 1
	end

	local function decodeSymbol(table_: Huffman): number
		local code, first, index = 0, 0, 0
		local counts, symbols = table_.counts, table_.symbols
		for length = 1, MAX_BITS do
			if bitCount == 0 then
				if position >= total then
					error("the deflate stream ended inside a code", 0)
				end
				bitBuffer = buffer.readu8(input, position)
				position += 1
				bitCount = 8
			end
			code += bit32.band(bitBuffer, 1)
			bitBuffer = bit32.rshift(bitBuffer, 1)
			bitCount -= 1
			local count = counts[length]
			if code - first < count then
				return symbols[index + code - first]
			end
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
		local codeLengths: { [number]: number } = {}
		for symbol = 0, 18 do
			codeLengths[symbol] = 0
		end
		for index = 1, codeCount do
			codeLengths[CODE_LENGTH_ORDER[index]] = readBits(3)
		end
		local codeTable = huffman(codeLengths, 19)
		local lengths: { [number]: number } = {}
		local index = 0
		while index < literalCount + distanceCount do
			local symbol = decodeSymbol(codeTable)
			if symbol < 16 then
				lengths[index] = symbol
				index += 1
			else
				local repeated, times
				if symbol == 16 then
					if index == 0 then
						error("the deflate stream repeats a code length before declaring one", 0)
					end
					repeated = lengths[index - 1]
					times = 3 + readBits(2)
				elseif symbol == 17 then
					repeated = 0
					times = 3 + readBits(3)
				else
					repeated = 0
					times = 11 + readBits(7)
				end
				for _ = 1, times do
					if index >= literalCount + distanceCount then
						error("the deflate stream repeats past its own code count", 0)
					end
					lengths[index] = repeated
					index += 1
				end
			end
		end
		local literalLengths: { [number]: number } = {}
		for symbol = 0, literalCount - 1 do
			literalLengths[symbol] = lengths[symbol]
		end
		local distanceLengths: { [number]: number } = {}
		for symbol = 0, distanceCount - 1 do
			distanceLengths[symbol] = lengths[literalCount + symbol]
		end
		return huffman(literalLengths, literalCount), huffman(distanceLengths, distanceCount)
	end

	local ok, failure = pcall(function()
		repeat
			local final = readBit()
			local kind = readBits(2)
			if kind == 0 then
				position -= bitCount // 8
				bitBuffer = 0
				bitCount = 0
				if position + 4 > total then
					error("the deflate stream ended inside a stored block header", 0)
				end
				local length = buffer.readu16(input, position)
				position += 4
				if position + length > total then
					error("the deflate stream ended inside a stored block", 0)
				end
				if written + length > expected then
					error("the deflate stream produced more bytes than the image header declares", 0)
				end
				if length > 0 then
					buffer.copy(out, written, input, position, length)
					written += length
					position += length
				end
			elseif kind == 1 or kind == 2 then
				local literals, distances
				if kind == 1 then
					literals, distances = FIXED_LITERALS, FIXED_DISTANCES
				else
					literals, distances = dynamicTables()
				end
				while true do
					local symbol = decodeSymbol(literals)
					if symbol < 256 then
						put(symbol)
					elseif symbol == 256 then
						break
					else
						local lengthSymbol = symbol - 256
						if lengthSymbol > 29 then
							error("the deflate stream carries a reserved length symbol", 0)
						end
						local length = LENGTH_BASE[lengthSymbol] + readBits(LENGTH_EXTRA[lengthSymbol])
						local distanceSymbol = decodeSymbol(distances) + 1
						if distanceSymbol < 1 or distanceSymbol > 30 then
							error("the deflate stream carries a reserved distance symbol", 0)
						end
						local distance = DIST_BASE[distanceSymbol] + readBits(DIST_EXTRA[distanceSymbol])
						if distance > written then
							error("the deflate stream refers behind the start of its own output", 0)
						end
						if written + length > expected then
							error("the deflate stream produced more bytes than the image header declares", 0)
						end
						if distance >= length then
							buffer.copy(out, written, out, written - distance, length)
							written += length
						else
							for _ = 1, length do
								buffer.writeu8(out, written, buffer.readu8(out, written - distance))
								written += 1
							end
						end
					end
				end
			else
				error("the deflate stream carries a reserved block type", 0)
			end
		until final == 1
	end)
	if not ok then
		return { ok = false, reason = tostring(failure) }
	end
	position -= bitCount // 8
	if written ~= expected then
		return {
			ok = false,
			reason = ("the deflate stream produced %d bytes where the image header declares %d"):format(
				written,
				expected
			),
		}
	end
	if position + 4 > total then
		return { ok = false, reason = "the zlib stream ends before its checksum" }
	end
	if unpackNumber(">I4", bytes, position + 1) ~= PngFile.adler32(out) then
		return { ok = false, reason = "the image data does not match its zlib checksum" }
	end
	return { ok = true, bytes = out }
end

local function refuse(reason: string): Decoded
	return { ok = false, reason = reason }
end

local function unfilter(raw: buffer, width: number, height: number, channels: number): Decoded
	local stride = width * channels
	local pixels = buffer.create(stride * height)
	local offset = 0
	for y = 0, height - 1 do
		local filter = buffer.readu8(raw, offset)
		offset += 1
		local rowStart = y * stride
		local priorStart = rowStart - stride
		local lead = math.min(channels, stride)
		if y == 0 and (filter == 2 or filter == 4) then
			filter = if filter == 2 then 0 else 1
		end
		if filter == 0 then
			buffer.copy(pixels, rowStart, raw, offset, stride)
		elseif filter == 1 then
			buffer.copy(pixels, rowStart, raw, offset, lead)
			for index = lead, stride - 1 do
				local left = buffer.readu8(pixels, rowStart + index - channels)
				buffer.writeu8(pixels, rowStart + index, (buffer.readu8(raw, offset + index) + left) % 256)
			end
		elseif filter == 2 or filter == 4 then
			local upTo = if filter == 2 then stride else lead
			for index = 0, upTo - 1 do
				local up = buffer.readu8(pixels, priorStart + index)
				buffer.writeu8(pixels, rowStart + index, (buffer.readu8(raw, offset + index) + up) % 256)
			end
			for index = upTo, stride - 1 do
				local x = buffer.readu8(raw, offset + index)
				local left = buffer.readu8(pixels, rowStart + index - channels)
				local up = buffer.readu8(pixels, priorStart + index)
				local corner = buffer.readu8(pixels, priorStart + index - channels)
				local predicted = left + up - corner
				local toLeft = math.abs(predicted - left)
				local toUp = math.abs(predicted - up)
				local toCorner = math.abs(predicted - corner)
				local value = if toLeft <= toUp and toLeft <= toCorner
					then x + left
					elseif toUp <= toCorner then x + up
					else x + corner
				buffer.writeu8(pixels, rowStart + index, value % 256)
			end
		elseif filter == 3 then
			for index = 0, stride - 1 do
				local left = if index >= channels then buffer.readu8(pixels, rowStart + index - channels) else 0
				local up = if y > 0 then buffer.readu8(pixels, priorStart + index) else 0
				buffer.writeu8(pixels, rowStart + index, (buffer.readu8(raw, offset + index) + (left + up) // 2) % 256)
			end
		else
			return refuse(("row %d carries filter type %d, which PNG does not define"):format(y, filter))
		end
		offset += stride
	end
	return { ok = true, image = { width = width, height = height, channels = channels, pixels = pixels } }
end

local function decode(bytes: string): Decoded
	local chunks, malformed = PngFile.chunks(bytes)
	if chunks == nil then
		return refuse(malformed)
	end
	local width, height, channels = 0, 0, 0
	local compressed: { string } = {}
	for index, entry in chunks do
		local payloadStart = entry.first + 1
		if index == 1 then
			if entry.length < 13 then
				return refuse "the IHDR chunk is shorter than PNG defines"
			end
			width = unpackNumber(">I4", bytes, payloadStart)
			height = unpackNumber(">I4", bytes, payloadStart + 4)
			local depth, colorType, compression, filter, interlace =
				string.byte(bytes, payloadStart + 8, payloadStart + 12)
			if width == 0 or height == 0 then
				return refuse "the PNG declares a zero dimension"
			end
			if depth ~= 8 then
				return refuse(("the PNG carries %d-bit samples; this decoder reads 8-bit only"):format(depth))
			end
			if colorType == 2 then
				channels = 3
			elseif colorType == 6 then
				channels = 4
			else
				return refuse(
					("the PNG carries colour type %d; this decoder reads RGB (2) and RGBA (6) only"):format(colorType)
				)
			end
			if compression ~= 0 or filter ~= 0 then
				return refuse "the PNG declares a compression or filter method PNG does not define"
			end
			if interlace ~= 0 then
				return refuse "the PNG is interlaced; this decoder reads non-interlaced only"
			end
		elseif entry.kind == "IDAT" then
			table.insert(compressed, string.sub(bytes, payloadStart, payloadStart + entry.length - 1))
		end
	end
	if #compressed == 0 then
		return refuse "the PNG carries no IDAT chunk"
	end
	local expected = height * (1 + width * channels)
	local inflated = inflate(table.concat(compressed), expected)
	if inflated.ok == false then
		return refuse(inflated.reason)
	end
	return unfilter(inflated.bytes, width, height, channels)
end

local function sample(image: Image, x: number, y: number, channel: number): number
	return buffer.readu8(image.pixels, (y * image.width + x) * image.channels + channel)
end

return {
	decode = decode,
	encodeRgba = encodeRgba,
	sample = sample,
}
