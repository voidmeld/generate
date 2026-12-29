--!strict
local Fixture = require "./fixtures/image-codec"
local Image = require "../src/image"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local Png = Image.png
local decoded = Fixture.decoded

local COMPRESSED =
	"89504e470d0a1a0a0000000d49484452000000040000000308020000003b963991000000154944415478da6364b0a9d08001267624c082cc01004e6202cc2010842e0000000049454e44ae426082"

local function fromHex(hex: string): string
	return (string.gsub(hex, "%x%x", function(pair: string): string return string.char(assert(tonumber(pair, 16))) end))
end

local function refusal(bytes: string): string
	local result = Png.decode(bytes)
	assert(result.ok == false, "the PNG was decoded")
	return result.reason
end

describe("Image.png", function()
	it("decodes authored RGBA pixels without losing colour or alpha", function()
		local authored: { Image.Rgba } = { { r = 12, g = 34, b = 56, a = 78 }, { r = 90, g = 123, b = 145, a = 167 } }
		local image = decoded(Png.encodeRgba(2, 1, function(x) return authored[x + 1] end))
		expect({ image.width, image.height, image.channels }):toEqual { 2, 1, 4 }
		expect({ Png.sample(image, 0, 0, 0), Png.sample(image, 0, 0, 3) }):toEqual { 12, 78 }
		expect({ Png.sample(image, 1, 0, 1), Png.sample(image, 1, 0, 3) }):toEqual { 123, 167 }
	end)

	it("decodes a deflate-compressed RGB image through Sub, Up and Paeth rows", function()
		local image = decoded(fromHex(COMPRESSED))
		expect({ image.width, image.height, image.channels }):toEqual { 4, 3, 3 }
		for y = 0, 2 do
			for x = 0, 3 do
				for channel = 0, 2 do
					expect(Png.sample(image, x, y, channel)):toBe((x * 40 + y * 7 + channel * 60) % 256)
				end
			end
		end
	end)

	it("joins IDAT chunks split inside the zlib header", function()
		local bytes = fromHex(COMPRESSED)
		local split = bytes:sub(1, 33)
			.. Fixture.chunk("IDAT", bytes:sub(42, 42))
			.. Fixture.chunk("IDAT", bytes:sub(43, 62))
			.. bytes:sub(67)
		expect(buffer.tostring(decoded(split).pixels)):toBe(buffer.tostring(decoded(bytes).pixels))
	end)
	local function withData(change: (data: string) -> string): string
		local bytes = Png.encodeRgba(1, 1, function(): Image.Rgba return { r = 12, g = 34, b = 56, a = 255 } end)
		local found = string.find(bytes, "IDAT", 1, true)
		assert(found ~= nil)
		local length = string.unpack(">I4", bytes, found - 4)
		assert(type(length) == "number")
		local data = change(string.sub(bytes, found + 4, found + 3 + length))
		return string.sub(bytes, 1, found - 5) .. Fixture.chunk("IDAT", data) .. string.sub(bytes, found + 8 + length)
	end

	it("returns the inflater refusal when a PNG carries an invalid compressed stream", function()
		local changed = withData(function(data) return "\0\0" .. string.sub(data, 3) end)
		expect(refusal(changed)):toBe "the compressed stream is not zlib deflate"
	end)

	it("refuses pixels that changed after they were compressed", function()
		expect(Png.decode(withData(function(data) return data end)).ok):toBe(true)
		local changed = withData(function(data) return (string.gsub(data, "\12\34\56", "\12\35\56")) end)
		expect(refusal(changed)):toBe "the image data does not match its zlib checksum"
		local cut = withData(function(data) return string.sub(data, 1, -3) end)
		expect(refusal(cut)):toBe "the zlib stream ends before its checksum"
	end)

	it("refuses a damaged chunk, a cut file and a chunk before the header", function()
		local whole = fromHex(COMPRESSED)
		expect(Png.decode(whole).ok):toBe(true)
		local cases = {
			{ string.sub(whole, 1, 60) .. "\0" .. string.sub(whole, 62), "does not match its checksum" },
			{ string.sub(whole, 1, -13), "stops before its IEND chunk" },
			{ string.sub(whole, 1, 8) .. string.sub(whole, 34), "does not open with an IHDR chunk" },
		}
		for _, case in cases do
			expect(refusal(case[1])):toContain(case[2])
		end
	end)

	it(
		"refuses bytes without a PNG signature",
		function() expect(refusal "invalid"):toBe "the file does not carry a PNG signature" end
	)

	it("satisfies the image codec interface", function()
		local codec: Image.Codec = Png
		local bytes = codec.encodeRgba(1, 1, function(): Image.Rgba return { r = 1, g = 2, b = 3, a = 4 } end)
		expect(codec.decode(bytes).ok):toBe(true)
	end)
end)

return nil
