--!strict
local Image = require "../src/image"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local LIMITS: Image.MetricThresholds = {
	opaqueAlpha = 250,
	transparentAlpha = 5,
	keyResidueSaturation = 60,
	gutterLumaRange = 4,
	brightMaximaLuma = 240,
	chromaSaturationFloor = 0.05,
	maxWrapSeamRatio = 2,
	maxInteriorSeamRatio = 6,
	maxFractionalSeamRatio = 6,
	maxUnlitVignetteRatio = 1.2,
	maxUnlitLightingGradient = 0.2,
	maxBrightMaximaFraction = 0.01,
	minEdgeBlurRatio = 0.5,
	maxHfScreenPatternPeakRatio = 8,
	maxEdgeMirrorCorrelation = 0.9,
	minMedianLuma = 20,
	minPairedLuminanceRatio = 0.5,
	maxPairedLuminanceRatio = 2,
	minPairedRegistrationCorrelation = 0.5,
	minSemiTransparentFraction = 0,
	maxKeyResidueFraction = 0.01,
	maxHaloRatio = 1.5,
	maxPanels = 16,
	minGutterBand = 2,
	warnVignetteRatio = 1.1,
	warnLightingGradient = 0.1,
	warnLumaSpread = 200,
}

local function paint(
	width: number,
	height: number,
	sample: (x: number, y: number) -> (number, number, number, number)
): Image.Image
	local pixels = buffer.create(width * height * 4)
	for y = 0, height - 1 do
		for x = 0, width - 1 do
			local r, g, b, a = sample(x, y)
			local base = (y * width + x) * 4
			buffer.writeu8(pixels, base, r)
			buffer.writeu8(pixels, base + 1, g)
			buffer.writeu8(pixels, base + 2, b)
			buffer.writeu8(pixels, base + 3, a)
		end
	end
	return { width = width, height = height, channels = 4, pixels = pixels }
end

local function wave(x: number, y: number): number
	return math.floor(128 + 60 * math.sin(x * math.pi / 8) + 40 * math.cos(y * math.pi / 8))
end

describe("Image.metrics", function()
	it("separates a texture that wraps from one with a seam at its edge", function()
		local periodic = paint(32, 32, function(x, y)
			local value = wave(x, y)
			return value, value, value, 255
		end)
		local ramp = paint(32, 32, function(x, _)
			local value = x * 8
			return value, value, value, 255
		end)
		local wraps = Image.metrics.tileability(periodic)
		local seamed = Image.metrics.tileability(ramp)
		expect(wraps.wrapSeamRatio < 2):toBe(true)
		expect(seamed.wrapSeamRatioX > 20):toBe(true)
		expect(seamed.wrapSeamRatio):toBe(seamed.wrapSeamRatioX)
		expect(seamed.wrapSeamDeltaX):toBe(248)
	end)

	it("finds a straight seam inside an otherwise smooth image", function()
		local smooth = paint(32, 32, function(x, y)
			local value = wave(x, y)
			return value, value, value, 255
		end)
		local split = paint(32, 32, function(x, y)
			local value = math.clamp(wave(x, y) + (if x >= 16 then 50 else 0), 0, 255)
			return value, value, value, 255
		end)
		local clean = Image.metrics.interiorSeams(smooth)
		local seamed = Image.metrics.interiorSeams(split)
		expect(seamed.maxInteriorColumnX):toBe(16)
		expect(seamed.maxInteriorColumnRatio > clean.maxInteriorColumnRatio * 2):toBe(true)
	end)

	it("counts opacity classes and key-colour residue under the consumer's limits", function()
		local sprite = paint(8, 8, function(x, y)
			if x < 2 then
				return 0, 255, 0, 0
			elseif x < 4 then
				return 0, 0, 0, 0
			elseif x < 6 then
				return 200, 200, 200, 128
			end
			return 200, 200, 200, 255
		end)
		local census = Image.metrics.opacityCensus(sprite, LIMITS)
		expect(census.hasOpacityChannel):toBe(true)
		expect(census.opaqueFraction):toBe(0.25)
		expect(census.transparentFraction):toBe(0.5)
		expect(census.semiTransparentFraction):toBe(0.25)
		expect(census.keyResidueFraction):toBe(0.25)
		local solid = paint(4, 4, function()
			return 10, 20, 30, 255
		end)
		expect(Image.metrics.opacityCensus(solid, LIMITS).hasOpacityChannel):toBe(false)
	end)

	it("measures hue, bright maxima and a periodic screen as plain observations", function()
		local red = paint(8, 8, function()
			return 220, 30, 30, 255
		end)
		local chroma = Image.metrics.chroma(red, LIMITS, { fromDegrees = 340, toDegrees = 20, maxFraction = 0.5 })
		expect(chroma.meanHue):toBe(0)
		expect(chroma.hueBandFraction):toBe(1)
		expect(Image.metrics.chroma(red, LIMITS).hueBandFraction):toBeNil()
		local speck = paint(8, 8, function(x, y)
			local value = if x == 4 and y == 4 then 255 else 40
			return value, value, value, 255
		end)
		expect(Image.metrics.brightMaxima(speck, LIMITS).brightMaximaTexels):toBe(1)
		expect(Image.metrics.brightMaxima(red, LIMITS).brightMaximaTexels):toBe(0)
		local flat = Image.metrics.highFrequencyScreen(red)
		local screened = Image.metrics.highFrequencyScreen(paint(32, 32, function(x, y)
			local value = if (x + y) % 2 == 0 then 200 else 60
			return value, value, value, 255
		end))
		expect(screened.hfScreenPatternPeak > flat.hfScreenPatternPeak):toBe(true)
	end)
end)

return nil
