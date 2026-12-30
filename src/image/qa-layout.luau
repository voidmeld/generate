--!strict

local Codec = require "./codec"

local rounded = Codec.rounded
export type Thresholds = {
	opaqueAlpha: number,
	transparentAlpha: number,
	keyResidueSaturation: number,
	gutterLumaRange: number,
	brightMaximaLuma: number,
	chromaSaturationFloor: number,
	maxWrapSeamRatio: number,
	maxInteriorSeamRatio: number,
	maxFractionalSeamRatio: number,
	maxUnlitVignetteRatio: number,
	maxUnlitLightingGradient: number,
	maxBrightMaximaFraction: number,
	minEdgeBlurRatio: number,
	maxHfScreenPatternPeakRatio: number,
	maxEdgeMirrorCorrelation: number,
	minMedianLuma: number,
	minPairedLuminanceRatio: number,
	maxPairedLuminanceRatio: number,
	minPairedRegistrationCorrelation: number,
	minSemiTransparentFraction: number,
	maxKeyResidueFraction: number,
	maxHaloRatio: number,
	maxPanels: number,
	minGutterBand: number,
	warnVignetteRatio: number,
	warnLightingGradient: number,
	warnLumaSpread: number,
}
export type Axis = { lines: number, span: number, lineStep: number, step: number }

local function axesOf(image: Codec.Image): (Axis, Axis)
	local width, height = image.width, image.height
	return { lines = height, span = width, lineStep = width, step = 1 }, {
		lines = width,
		span = height,
		lineStep = 1,
		step = width,
	}
end

local function lumaAt(pixels: buffer, base: number): number
	local r, g, b = buffer.readu8(pixels, base), buffer.readu8(pixels, base + 1), buffer.readu8(pixels, base + 2)
	return (299 * r + 587 * g + 114 * b) / 1000
end

type Census = {
	[string]: number | boolean | nil,
	hasOpacityChannel: boolean,
	opaqueFraction: number,
	transparentFraction: number,
	semiTransparentFraction: number,
	keyResidueFraction: number,
	haloRatio: number,
	keyResidueTexels: number?,
	boundaryLuminance: number?,
	interiorLuminance: number?,
}

local function opacityCensus(image: Codec.Image, limits: Thresholds): Census
	local width, height, pixels = image.width, image.height, image.pixels
	if image.channels < 4 then
		return {
			hasOpacityChannel = false,
			opaqueFraction = 1,
			transparentFraction = 0,
			semiTransparentFraction = 0,
			keyResidueFraction = 0,
			haloRatio = 1,
		}
	end
	local opaqueAlpha, transparentAlpha = limits.opaqueAlpha, limits.transparentAlpha
	local transparent, semi, residue = 0, 0, 0
	local boundarySum, boundaryCount, interiorSum, interiorCount = 0, 0, 0, 0
	local total, stride = width * height, width * 4
	for y = 0, height - 1 do
		local yEdge = y == 0 or y == height - 1
		for x = 0, width - 1 do
			local base = y * stride + x * 4
			local opacity = buffer.readu8(pixels, base + 3)
			if opacity >= opaqueAlpha then
				local value = lumaAt(pixels, base)
				if
					yEdge
					or x == 0
					or x == width - 1
					or buffer.readu8(pixels, base - 1) < opaqueAlpha
					or buffer.readu8(pixels, base + 7) < opaqueAlpha
					or buffer.readu8(pixels, base - stride + 3) < opaqueAlpha
					or buffer.readu8(pixels, base + stride + 3) < opaqueAlpha
				then
					boundarySum += value
					boundaryCount += 1
				else
					interiorSum += value
					interiorCount += 1
				end
			elseif opacity <= transparentAlpha then
				transparent += 1
				local r, g, b =
					buffer.readu8(pixels, base), buffer.readu8(pixels, base + 1), buffer.readu8(pixels, base + 2)
				if math.max(r, g, b) - math.min(r, g, b) >= limits.keyResidueSaturation then
					residue += 1
				end
			else
				semi += 1
			end
		end
	end
	local opaque = boundaryCount + interiorCount
	local boundary = if boundaryCount > 0 then boundarySum / boundaryCount else 0
	local interior = if interiorCount > 0 then interiorSum / interiorCount else 0
	return {
		hasOpacityChannel = opaque < total,
		opaqueFraction = rounded(opaque / total),
		transparentFraction = rounded(transparent / total),
		semiTransparentFraction = rounded(semi / total),
		keyResidueFraction = rounded(residue / total),
		keyResidueTexels = residue,
		boundaryLuminance = rounded(boundary),
		interiorLuminance = rounded(interior),
		haloRatio = rounded(if interior > 0 then boundary / interior else 1),
	}
end

local function bands(flat: { boolean }, limits: Thresholds): (number, number)
	local lines = #flat
	local first, last = 1, lines
	while flat[first] do
		first += 1
	end
	while flat[last] do
		last -= 1
	end
	local panels, run = 1, 0
	for line = first + 1, last do
		if flat[line] then
			run += 1
		else
			if run >= limits.minGutterBand then
				panels += 1
			end
			run = 0
		end
	end
	return panels, first - 1 + lines - last
end

local function layout(image: Codec.Image, limits: Thresholds): { [string]: number }
	local width, height, channels, pixels = image.width, image.height, image.channels, image.pixels
	local transparentAlpha, range = limits.transparentAlpha, limits.gutterLumaRange
	local lows, highs = table.create(width, math.huge), table.create(width, -math.huge)
	local flatRows, flatColumns = table.create(height, false), table.create(width, false)
	local base = 0
	for y = 1, height do
		local low, high = math.huge, -math.huge
		for x = 1, width do
			if channels ~= 4 or buffer.readu8(pixels, base + 3) > transparentAlpha then
				local value = lumaAt(pixels, base)
				low = math.min(low, value)
				high = math.max(high, value)
				lows[x], highs[x] = math.min(lows[x], value), math.max(highs[x], value)
			end
			base += channels
		end
		flatRows[y] = high - low <= range
	end
	for x = 1, width do
		flatColumns[x] = highs[x] - lows[x] <= range
	end
	local rowPanels, rowBorder = bands(flatRows, limits)
	local columnPanels, columnBorder = bands(flatColumns, limits)
	return {
		rowPanels = rowPanels,
		columnPanels = columnPanels,
		panelCount = rowPanels * columnPanels,
		borderBandRows = rowBorder,
		borderBandColumns = columnBorder,
	}
end

local LEFT, RIGHT, TOP, BOTTOM, CENTRE, RING = 1, 2, 3, 4, 5, 6

local function register(image: Codec.Image, limits: Thresholds): { [string]: number }
	local width, height, channels, pixels = image.width, image.height, image.channels, image.pixels
	local transparentAlpha = limits.transparentAlpha
	local histogram = table.create(256, 0)
	local sums, counts = table.create(6, 0), table.create(6, 0)
	local halfX, halfY, insetX, insetY = width // 2, height // 2, width // 4, height // 4
	for y = 0, height - 1 do
		local vertical = if y < halfY then TOP else BOTTOM
		local inside = y >= insetY and y < height - insetY
		for x = 0, width - 1 do
			local base = (y * width + x) * channels
			if channels == 4 and buffer.readu8(pixels, base + 3) <= transparentAlpha then continue end
			local value = lumaAt(pixels, base)
			histogram[math.floor(value) + 1] += 1
			local horizontal = if x < halfX then LEFT else RIGHT
			local zone = if inside and x >= insetX and x < width - insetX then CENTRE else RING
			sums[horizontal] += value
			counts[horizontal] += 1
			sums[vertical] += value
			counts[vertical] += 1
			sums[zone] += value
			counts[zone] += 1
		end
	end
	local counted = counts[LEFT] + counts[RIGHT]
	if counted == 0 then
		return { vignetteRatio = 1, lightingGradient = 0, lumaSpread = 0, luma5 = 0, luma50 = 0, luma95 = 0 }
	end
	local function percentile(fraction: number): number
		local target = math.max(1, math.floor(counted * fraction))
		local seen = 0
		for bucket, count in histogram do
			seen += count
			if seen >= target then return bucket - 1 end
		end
		return 255
	end
	local function gradient(first: number, second: number): number
		if counts[first] == 0 or counts[second] == 0 then return 0 end
		return math.abs(sums[first] / counts[first] - sums[second] / counts[second])
	end
	local low, high = percentile(0.05), percentile(0.95)
	return {
		vignetteRatio = rounded(
			if counts[CENTRE] > 0 and sums[RING] > 0
				then (sums[CENTRE] / counts[CENTRE]) / (sums[RING] / counts[RING])
				else 1
		),
		lightingGradient = rounded(math.max(gradient(LEFT, RIGHT), gradient(TOP, BOTTOM))),
		luma5 = low,
		luma50 = percentile(0.5),
		luma95 = high,
		lumaSpread = high - low,
	}
end

return { opacityCensus = opacityCensus, layout = layout, register = register, axesOf = axesOf }
