--!strict

local Codec = require "./codec"

local rounded = Codec.rounded
local EDGE_BAND = 32
local EDGE_MATCH_BAND = 8
local EDGE_MIRROR_BAND = 16
local SCREEN_PERIODS = { 2, 3, 4, 5, 6, 8, 10, 12, 16 }
local SEAM_FRACTIONS = { 0.25, 1 / 3, 0.5, 2 / 3, 0.75 }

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

export type HueBand = { fromDegrees: number, toDegrees: number, maxFraction: number }

type Axis = { lines: number, span: number, lineStep: number, step: number }

local function axesOf(image: Codec.Image): (Axis, Axis)
	local width, height = image.width, image.height
	return { lines = height, span = width, lineStep = width, step = 1 }, {
		lines = width,
		span = height,
		lineStep = 1,
		step = width,
	}
end

local function ratio(value: number, reference: number): number return value / math.max(reference, 0.0001) end

local function lumaAt(pixels: buffer, base: number): number
	local r, g, b = buffer.readu8(pixels, base), buffer.readu8(pixels, base + 1), buffer.readu8(pixels, base + 2)
	return (299 * r + 587 * g + 114 * b) / 1000
end

local function lumaGrid(image: Codec.Image): buffer
	local channels, pixels = image.channels, image.pixels
	local total = image.width * image.height
	local grid = buffer.create(total * 8)
	for index = 0, total - 1 do
		buffer.writef64(grid, index * 8, lumaAt(pixels, index * channels))
	end
	return grid
end

local function lineDelta(grid: buffer, sum: number, first: number, count: number, step: number, gap: number): number
	local at, far = first * 8, (first + gap) * 8
	for _ = 1, count do
		sum += math.abs(buffer.readf64(grid, at) - buffer.readf64(grid, far))
		at += step * 8
		far += step * 8
	end
	return sum
end

local function tileability(image: Codec.Image): { [string]: number }
	local width, height = image.width, image.height
	local grid = lumaGrid(image)
	local interiorX, interiorY = 0, 0
	for y = 0, height - 1 do
		interiorX = lineDelta(grid, interiorX, y * width, width - 1, 1, 1)
	end
	for y = 0, height - 2 do
		interiorY = lineDelta(grid, interiorY, y * width, width, 1, width)
	end
	local seamX = lineDelta(grid, 0, 0, height, width, width - 1) / height
	local seamY = lineDelta(grid, 0, 0, width, 1, (height - 1) * width) / width
	interiorX /= height * math.max(width - 1, 1)
	interiorY /= width * math.max(height - 1, 1)
	local ratioX, ratioY = ratio(seamX, interiorX), ratio(seamY, interiorY)
	return {
		wrapSeamDeltaX = rounded(seamX),
		wrapSeamDeltaY = rounded(seamY),
		interiorAdjacentDeltaX = rounded(interiorX),
		interiorAdjacentDeltaY = rounded(interiorY),
		wrapSeamRatioX = rounded(ratioX),
		wrapSeamRatioY = rounded(ratioY),
		wrapSeamRatio = rounded(math.max(ratioX, ratioY)),
	}
end

local function median(values: { number }): number
	table.sort(values)
	local count = #values
	if count == 0 then return 0 end
	if count % 2 == 1 then return values[(count + 1) // 2] end
	return (values[count // 2] + values[count // 2 + 1]) / 2
end

local function rgbToHueSaturation(r: number, g: number, b: number): (number, number)
	local high, low = math.max(r, g, b) / 255, math.min(r, g, b) / 255
	local delta = high - low
	if delta == 0 then return 0, 0 end
	local hue: number
	if high == r / 255 then
		hue = 60 * (((g - b) / 255 / delta) % 6)
	elseif high == g / 255 then
		hue = 60 * ((b - r) / 255 / delta + 2)
	else
		hue = 60 * ((r - g) / 255 / delta + 4)
	end
	return hue, delta / math.max(high, 0.0001)
end

local function brightMaxima(image: Codec.Image, limits: Thresholds): { [string]: number }
	local width, height = image.width, image.height
	local grid = lumaGrid(image)
	local threshold = limits.brightMaximaLuma
	local neighbors = { -width - 1, -width, -width + 1, -1, 1, width - 1, width, width + 1 }
	local count = 0
	for y = 1, height - 2 do
		for at = y * width + 1, y * width + width - 2 do
			local value = buffer.readf64(grid, at * 8)
			if not (value > threshold) then continue end
			local maximum, strict = true, false
			for _, offset in neighbors do
				local neighbor = buffer.readf64(grid, (at + offset) * 8)
				if neighbor > value then
					maximum = false
					break
				elseif neighbor < value then
					strict = true
				end
			end
			if maximum and strict then
				count += 1
			end
		end
	end
	return { brightMaximaTexels = count, brightMaximaFraction = rounded(count / math.max(width * height, 1)) }
end

local function inHueBand(hue: number, band: HueBand): boolean
	local above, below = hue >= band.fromDegrees, hue <= band.toDegrees
	return if band.fromDegrees <= band.toDegrees then above and below else above or below
end

local function chroma(image: Codec.Image, limits: Thresholds, band: HueBand?): { [string]: number }
	local width, height, channels = image.width, image.height, image.channels
	local pixels, transparentAlpha = image.pixels, limits.transparentAlpha
	local inside, counted, hueX, hueY, saturation = 0, 0, 0, 0, 0
	for index = 0, width * height - 1 do
		local base = index * channels
		if channels < 4 or buffer.readu8(pixels, base + 3) > transparentAlpha then
			local hue, sat = rgbToHueSaturation(
				buffer.readu8(pixels, base),
				buffer.readu8(pixels, base + 1),
				buffer.readu8(pixels, base + 2)
			)
			if sat > limits.chromaSaturationFloor then
				local angle = math.rad(hue)
				hueX += math.cos(angle) * sat
				hueY += math.sin(angle) * sat
				if band ~= nil and inHueBand(hue, band) then
					inside += 1
				end
			end
			saturation += sat
			counted += 1
		end
	end
	local meanHue = if hueX == 0 and hueY == 0 then 0 else (math.deg(math.atan2(hueY, hueX)) + 360) % 360
	local facts: { [string]: number } = {
		meanHue = rounded(meanHue),
		meanSaturation = rounded(saturation / math.max(counted, 1)),
	}
	if band ~= nil then facts.hueBandFraction = rounded(inside / math.max(counted, 1)) end
	return facts
end

local function edgeBlur(image: Codec.Image): { [string]: number }
	local width, height = image.width, image.height
	local band = math.min(EDGE_BAND, math.max(1, math.min(width, height) // 4))
	local outerSum, outerCount, interiorSum, interiorCount = 0, 0, 0, 0
	local grid = lumaGrid(image)
	for y = 0, height - 1 do
		local rows = { math.max(y - 1, 0) * width * 8, y * width * 8, math.min(y + 1, height - 1) * width * 8 }
		local yEdge = y < band or y >= height - band
		for x = 0, width - 1 do
			local centre = x * 8
			local left = if x > 0 then centre - 8 else centre
			local right = if x < width - 1 then centre + 8 else centre
			local sum, sumSquares = 0, 0
			for _, row in rows do
				local a = buffer.readf64(grid, row + left)
				local b = buffer.readf64(grid, row + centre)
				local c = buffer.readf64(grid, row + right)
				sum = sum + a + b + c
				sumSquares = sumSquares + a * a + b * b + c * c
			end
			local mean = sum / 9
			local deviation = math.sqrt(math.max(0, sumSquares / 9 - mean * mean))
			if yEdge or x < band or x >= width - band then
				outerSum += deviation
				outerCount += 1
			else
				interiorSum += deviation
				interiorCount += 1
			end
		end
	end
	local outer = outerSum / math.max(outerCount, 1)
	local interior = interiorSum / math.max(interiorCount, 1)
	return {
		edgeBlurBand = band,
		edgeLocalStd = rounded(outer),
		interiorLocalStd = rounded(interior),
		edgeBlurRatio = rounded(ratio(outer, interior)),
	}
end

local function edgeCopies(image: Codec.Image): { [string]: number }
	local channels, pixels = image.channels, image.pixels
	local band = math.min(EDGE_MATCH_BAND, math.max(1, math.min(image.width, image.height) // 2))
	local function repeats(axis: Axis, mirrored: boolean): number
		for depth = 0, band - 1 do
			local near, far = depth * axis.lineStep, (axis.lines - 1 - depth) * axis.lineStep
			for index = 0, axis.span - 1 do
				local a = (near + index * axis.step) * channels
				local b = (far + (if mirrored then axis.span - 1 - index else index) * axis.step) * channels
				for channel = 0, channels - 1 do
					if buffer.readu8(pixels, a + channel) ~= buffer.readu8(pixels, b + channel) then return 0 end
				end
			end
		end
		return 1
	end
	local rows, columns = axesOf(image)
	return {
		edgeMatchBand = band,
		duplicatedEdgeRows = repeats(rows, false),
		mirroredEdgeRows = repeats(rows, true),
		duplicatedEdgeColumns = repeats(columns, false),
		mirroredEdgeColumns = repeats(columns, true),
	}
end

local function edgeMirror(image: Codec.Image): { [string]: number }
	local channels, pixels = image.channels, image.pixels
	local band = math.min(EDGE_MIRROR_BAND, math.max(1, math.min(image.width, image.height) // 2))
	local function correlation(axis: Axis, mirrored: boolean): number
		local sumA, sumB, sumAA, sumBB, sumAB = 0, 0, 0, 0, 0
		for depth = 0, band - 1 do
			local near, far = depth * axis.lineStep, (axis.lines - 1 - depth) * axis.lineStep
			for index = 0, axis.span - 1 do
				local a = lumaAt(pixels, (near + index * axis.step) * channels)
				local opposite = if mirrored then axis.span - 1 - index else index
				local b = lumaAt(pixels, (far + opposite * axis.step) * channels)
				sumA += a
				sumB += b
				sumAA += a * a
				sumBB += b * b
				sumAB += a * b
			end
		end
		local count = band * axis.span
		local spread = (sumAA - sumA * sumA / count) * (sumBB - sumB * sumB / count)
		return ratio(sumAB - sumA * sumB / count, math.sqrt(spread))
	end
	local rows, columns = axesOf(image)
	local rowDirect, rowSpatial = correlation(rows, false), correlation(rows, true)
	local columnDirect, columnSpatial = correlation(columns, false), correlation(columns, true)
	return {
		edgeMirrorBand = band,
		edgeMirrorRowsCorrelation = rounded(rowDirect),
		edgeMirrorColumnsCorrelation = rounded(columnDirect),
		edgeMirrorRowsSpatialCorrelation = rounded(rowSpatial),
		edgeMirrorColumnsSpatialCorrelation = rounded(columnSpatial),
		edgeMirrorCorrelation = rounded(math.max(rowDirect, rowSpatial, columnDirect, columnSpatial)),
	}
end

local function highFrequencyScreen(image: Codec.Image): { [string]: number }
	local channels, pixels = image.channels, image.pixels
	local powers: { number } = {}
	local peak = 0
	local function scan(axis: Axis, line: number)
		local span = axis.span
		local function valueAt(index: number): number
			local at = line * axis.lineStep + math.clamp(index, 0, span - 1) * axis.step
			return lumaAt(pixels, at * channels)
		end
		local values = table.create(span, 0)
		for index = 0, span - 1 do
			values[index + 1] = valueAt(index) - (valueAt(index - 1) + valueAt(index + 1)) / 2
		end
		for _, period in SCREEN_PERIODS do
			local real, imaginary = 0, 0
			local step = 2 * math.pi / period
			for index, value in values do
				local phase = step * (index - 1)
				real += value * math.cos(phase)
				imaginary += value * math.sin(phase)
			end
			local power = (real * real + imaginary * imaginary) / math.max(span, 1)
			table.insert(powers, power)
			peak = math.max(peak, power)
		end
	end
	for _, axis in { axesOf(image) } do
		local samples = math.min(8, axis.lines)
		for sample = 0, samples - 1 do
			scan(axis, math.floor((sample + 0.5) * axis.lines / samples))
		end
	end
	local middle = median(powers)
	return {
		hfScreenPatternPeak = rounded(peak),
		hfScreenPatternMedian = rounded(middle),
		hfScreenPatternPeakRatio = rounded(ratio(peak, middle)),
	}
end

type Seams = { peak: number, peakAt: number, median: number, fractional: number, fractionalAt: number }

local function interiorSeams(image: Codec.Image): { [string]: number }
	local grid = lumaGrid(image)
	local function seams(axis: Axis): Seams
		local lines, span = axis.lines, axis.span
		local found: Seams = { peak = 0, peakAt = 0, median = 0, fractional = 0, fractionalAt = 0 }
		local values: { number } = {}
		for line = 1, lines - 1 do
			local delta = lineDelta(grid, 0, line * axis.lineStep, span, axis.step, -axis.lineStep) / span
			values[line] = delta
			if delta > found.peak then
				found.peak, found.peakAt = delta, line
			end
		end
		found.median = median(values)
		for _, fraction in SEAM_FRACTIONS do
			local target = math.floor(lines * fraction + 0.5)
			for line = math.max(1, target - 3), math.min(lines - 1, target + 3) do
				if values[line] > found.fractional then
					found.fractional, found.fractionalAt = values[line], line
				end
			end
		end
		return found
	end
	local rowAxis, columnAxis = axesOf(image)
	local columns, rows = seams(columnAxis), seams(rowAxis)
	return {
		maxInteriorColumnDelta = rounded(columns.peak),
		medianInteriorColumnDelta = rounded(columns.median),
		maxInteriorColumnRatio = rounded(ratio(columns.peak, columns.median)),
		maxInteriorColumnX = columns.peakAt,
		maxInteriorRowDelta = rounded(rows.peak),
		medianInteriorRowDelta = rounded(rows.median),
		maxInteriorRowRatio = rounded(ratio(rows.peak, rows.median)),
		maxInteriorRowY = rows.peakAt,
		fractionalColumnRatio = rounded(ratio(columns.fractional, columns.median)),
		fractionalColumnX = columns.fractionalAt,
		fractionalRowRatio = rounded(ratio(rows.fractional, rows.median)),
		fractionalRowY = rows.fractionalAt,
	}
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

local function layout(image: Codec.Image, limits: Thresholds): { [string]: number }
	local channels, pixels = image.channels, image.pixels
	local transparentAlpha = limits.transparentAlpha
	local function flatBands(axis: Axis): (number, number)
		local lines, step = axis.lines, axis.step * channels
		local flat: { boolean } = {}
		for line = 0, lines - 1 do
			local low, high = math.huge, -math.huge
			local start = line * axis.lineStep * channels
			for base = start, start + (axis.span - 1) * step, step do
				if channels ~= 4 or buffer.readu8(pixels, base + 3) > transparentAlpha then
					local value = lumaAt(pixels, base)
					low = math.min(low, value)
					high = math.max(high, value)
				end
			end
			flat[line] = high - low <= limits.gutterLumaRange
		end
		local first, last = 0, lines - 1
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
		return panels, first + lines - 1 - last
	end
	local rows, columns = axesOf(image)
	local rowPanels, rowBorder = flatBands(rows)
	local columnPanels, columnBorder = flatBands(columns)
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

return {
	tileability = tileability,
	interiorSeams = interiorSeams,
	opacityCensus = opacityCensus,
	layout = layout,
	register = register,
	brightMaxima = brightMaxima,
	chroma = chroma,
	edgeBlur = edgeBlur,
	edgeCopies = edgeCopies,
	edgeMirror = edgeMirror,
	highFrequencyScreen = highFrequencyScreen,
}
