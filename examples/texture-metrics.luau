--!strict

local Image = require "../src/image"

local function texture(sample: (x: number, y: number) -> number): Image.Image
	local bytes = Image.png.encodeRgba(32, 32, function(x: number, y: number): Image.Rgba
		local value = sample(x, y)
		return { r = value, g = value, b = value, a = 255 }
	end)
	local decoded = Image.png.decode(bytes)
	assert(decoded.ok, "the texture did not decode")
	return decoded.image
end

local consumerMaxWrapSeamRatio = 2

local wraps = Image.metrics.tileability(
	texture(function(x, y) return math.floor(128 + 60 * math.sin(x * math.pi / 8) + 40 * math.cos(y * math.pi / 8)) end)
)
assert(wraps.wrapSeamRatio <= consumerMaxWrapSeamRatio, "a periodic texture passes the consumer's seam limit")

local seamed = Image.metrics.tileability(texture(function(x, _) return x * 8 end))
assert(seamed.wrapSeamRatio > consumerMaxWrapSeamRatio, "a ramp fails it: its two edges do not meet")

print(
	("texture metrics example: wrap seam ratio %.2f tiles, %.2f does not"):format(
		wraps.wrapSeamRatio,
		seamed.wrapSeamRatio
	)
)
