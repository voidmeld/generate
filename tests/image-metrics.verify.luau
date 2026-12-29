--!strict
local Briefs = require "./fixtures/briefs"
local Image = require "../src/image"
local Test = require "./harness"
local expectFields = Briefs.expectFields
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

local function paint(size: number, sample: (x: number, y: number) -> (number, number, number, number)): Image.Image
	local pixels = buffer.create(size * size * 4)
	for index = 0, size * size - 1 do
		for channel, level in { sample(index % size, index // size) } do
			buffer.writeu8(pixels, index * 4 + channel - 1, level)
		end
	end
	return { width = size, height = size, channels = 4, pixels = pixels }
end

local function gray(size: number, value: (x: number, y: number) -> number): Image.Image
	return paint(size, function(x, y)
		local level = value(x, y)
		return level, level, level, 255
	end)
end

local function wave(x: number, y: number): number
	return math.floor(128 + 60 * math.sin(x * math.pi / 8) + 40 * math.cos(y * math.pi / 8))
end

describe("Image.metrics", function()
	it("separates a texture that wraps from one with a seam at its edge", function()
		local wraps = Image.metrics.tileability(gray(32, wave))
		local seamed = Image.metrics.tileability(gray(32, function(x) return x * 8 end))
		expect(wraps.wrapSeamRatio < 2):toBe(true)
		expect(seamed.wrapSeamRatioX > 20):toBe(true)
		expect(seamed.wrapSeamRatio):toBe(seamed.wrapSeamRatioX)
		expect(seamed.wrapSeamDeltaX):toBe(248)
	end)

	it("finds a straight seam inside an otherwise smooth image", function()
		local function split(x: number, y: number): number
			return math.clamp(wave(x, y) + (if x >= 16 then 50 else 0), 0, 255)
		end
		local clean = Image.metrics.interiorSeams(gray(32, wave))
		local seamed = Image.metrics.interiorSeams(gray(32, split))
		expect(seamed.maxInteriorColumnX):toBe(16)
		expect(seamed.maxInteriorColumnRatio > clean.maxInteriorColumnRatio * 2):toBe(true)
	end)

	it("counts opacity classes and key-colour residue under the consumer's limits", function()
		local sprite = paint(8, function(x, y)
			if x < 4 then return 0, (if x < 2 then 255 else 0), 0, 0 end
			return 200, 200, 200, if x < 6 then 128 else 255
		end)
		expectFields(Image.metrics.opacityCensus(sprite, LIMITS), {
			hasOpacityChannel = true,
			opaqueFraction = 0.25,
			transparentFraction = 0.5,
			semiTransparentFraction = 0.25,
			keyResidueFraction = 0.25,
		})
		local solid = paint(4, function() return 10, 20, 30, 255 end)
		expect(Image.metrics.opacityCensus(solid, LIMITS).hasOpacityChannel):toBe(false)
	end)

	it("measures hue, bright maxima and a periodic screen as plain observations", function()
		local red = paint(8, function() return 220, 30, 30, 255 end)
		local chroma = Image.metrics.chroma(red, LIMITS, { fromDegrees = 340, toDegrees = 20, maxFraction = 0.5 })
		expectFields(chroma, { meanHue = 0, hueBandFraction = 1 })
		expect(Image.metrics.chroma(red, LIMITS).hueBandFraction):toBeNil()
		local speck = gray(8, function(x, y) return if x == 4 and y == 4 then 255 else 40 end)
		expect(Image.metrics.brightMaxima(speck, LIMITS).brightMaximaTexels):toBe(1)
		expect(Image.metrics.brightMaxima(red, LIMITS).brightMaximaTexels):toBe(0)
		local screen = gray(32, function(x, y) return if (x + y) % 2 == 0 then 200 else 60 end)
		local flat, screened = Image.metrics.highFrequencyScreen(red), Image.metrics.highFrequencyScreen(screen)
		expect(screened.hfScreenPatternPeak > flat.hfScreenPatternPeak):toBe(true)
	end)
end)

return nil
