--!strict

local Image = require "../../src/image"
local Test = require "../harness"
local sha256 = require "./sha256"

local function chunk(kind: string, payload: string): string
	local body = kind .. payload
	local remainder = 0xFFFFFFFF
	for index = 1, #body do
		remainder = bit32.bxor(remainder, string.byte(body, index))
		for _ = 1, 8 do
			local carry = remainder % 2 == 1
			remainder = bit32.rshift(remainder, 1)
			if carry then remainder = bit32.bxor(remainder, 0xEDB88320) end
		end
	end
	return string.pack(">I4", #payload) .. body .. string.pack(">I4", bit32.bnot(remainder))
end

local function decoded(bytes: string): Image.Image
	local value = Image.png.decode(bytes)
	Test.expect(value.ok):toBe(true)
	assert(value.ok == true)
	return value.image
end

local function pixel(image: Image.Image, x: number, y: number): { number }
	local values: { number } = {}
	for channel = 0, image.channels - 1 do
		values[channel + 1] = buffer.readu8(image.pixels, (y * image.width + x) * image.channels + channel)
	end
	return values
end

return { digest = sha256, chunk = chunk, decoded = decoded, pixel = pixel }
