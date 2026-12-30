--!strict

local Codec = require "./codec"
local Qa = require "./qa-metrics"

local LANCZOS_WINDOW = 3

export type Config = { codec: Codec.Codec, digest: Codec.Digest }

export type Facts = { width: number, height: number, hfScreenPatternPeakRatio: number }

export type Parameters = { filterWidth: string, filterHeight: string, declaredWidth: number, declaredHeight: number }

export type Success = {
	ok: true,
	bytes: string,
	resampled: boolean,
	preFacts: Facts,
	postFacts: Facts,
	sha256: { pre: string, post: string },
	parameters: Parameters,
}

export type Result = Success | { ok: false, reason: string }

local function sinc(x: number): number
	if x == 0 then return 1 end
	local scaled = math.pi * x
	return math.sin(scaled) / scaled
end

local function lanczos(x: number): number
	if x <= -LANCZOS_WINDOW or x >= LANCZOS_WINDOW then return 0 end
	return sinc(x) * sinc(x / LANCZOS_WINDOW)
end

type Weights = { starts: { number }, indices: { number }, factors: { number }, filter: string }

local function axisWeights(srcSize: number, dstSize: number): Weights
	local starts, indices, factors = { 1 }, {}, {}
	local scale = srcSize / dstSize
	local averages = dstSize <= srcSize
	for index = 0, dstSize - 1 do
		local lo, hi = index * scale, (index + 1) * scale
		local center = (index + 0.5) * scale - 0.5
		local first = if averages then math.floor(lo) else math.floor(center - LANCZOS_WINDOW) + 1
		local last = if averages then math.min(srcSize - 1, math.ceil(hi) - 1) else math.floor(center + LANCZOS_WINDOW)
		local total = 0
		for source = first, last do
			local weight = if averages
				then math.min(hi, source + 1) - math.max(lo, source)
				else lanczos(source - center)
			if weight ~= 0 then
				table.insert(indices, math.clamp(source, 0, srcSize - 1))
				table.insert(factors, weight)
				total += weight
			end
		end
		for slot = starts[index + 1], #factors do
			factors[slot] /= total
		end
		starts[index + 2] = #factors + 1
	end
	local filter = if dstSize == srcSize then "identity" elseif averages then "area" else "lanczos3"
	return { starts = starts, indices = indices, factors = factors, filter = filter }
end

local function filterRow(source: buffer, rowBase: number, across: Weights, out: { number }, outBase: number)
	local starts, indices, factors = across.starts, across.indices, across.factors
	local to, slot = outBase, 1
	for column = 2, #starts do
		local stop = starts[column]
		local base, weight = rowBase + indices[slot] * 4, factors[slot]
		local r, g = buffer.readu8(source, base) * weight, buffer.readu8(source, base + 1) * weight
		local b, a = buffer.readu8(source, base + 2) * weight, buffer.readu8(source, base + 3) * weight
		for pair = slot + 1, stop - 2, 2 do
			local base1, weight1 = rowBase + indices[pair] * 4, factors[pair]
			local base2, weight2 = rowBase + indices[pair + 1] * 4, factors[pair + 1]
			r = r + buffer.readu8(source, base1) * weight1 + buffer.readu8(source, base2) * weight2
			g = g + buffer.readu8(source, base1 + 1) * weight1 + buffer.readu8(source, base2 + 1) * weight2
			b = b + buffer.readu8(source, base1 + 2) * weight1 + buffer.readu8(source, base2 + 2) * weight2
			a = a + buffer.readu8(source, base1 + 3) * weight1 + buffer.readu8(source, base2 + 3) * weight2
		end
		if (stop - slot) % 2 == 0 then
			base, weight = rowBase + indices[stop - 1] * 4, factors[stop - 1]
			r += buffer.readu8(source, base) * weight
			g += buffer.readu8(source, base + 1) * weight
			b += buffer.readu8(source, base + 2) * weight
			a += buffer.readu8(source, base + 3) * weight
		end
		out[to + 1], out[to + 2], out[to + 3], out[to + 4] = r, g, b, a
		to += 4
		slot = stop
	end
end

local function storeRow(
	pixels: buffer,
	base: number,
	filtered: { number },
	span: number,
	rows: { number },
	factors: { number },
	first: number,
	stop: number,
	sums: { number }
)
	local row1, weight1 = rows[first], factors[first]
	if first == stop then
		for at = 1, span do
			buffer.writeu8(pixels, base + at, math.clamp(filtered[row1 + at] * weight1 + 0.5, 0, 255))
		end
		return
	end
	local row2, weight2 = rows[first + 1], factors[first + 1]
	if stop == first + 1 then
		for at = 1, span do
			local value = filtered[row1 + at] * weight1 + filtered[row2 + at] * weight2
			buffer.writeu8(pixels, base + at, math.clamp(value + 0.5, 0, 255))
		end
		return
	end
	for at = 1, span do
		sums[at] = filtered[row1 + at] * weight1 + filtered[row2 + at] * weight2
	end
	local slot = first + 2
	while slot + 1 < stop do
		row1, weight1, row2, weight2 = rows[slot], factors[slot], rows[slot + 1], factors[slot + 1]
		for at = 1, span do
			sums[at] = sums[at] + filtered[row1 + at] * weight1 + filtered[row2 + at] * weight2
		end
		slot += 2
	end
	row1, weight1 = rows[slot], factors[slot]
	if slot == stop then
		for at = 1, span do
			buffer.writeu8(pixels, base + at, math.clamp(sums[at] + filtered[row1 + at] * weight1 + 0.5, 0, 255))
		end
		return
	end
	row2, weight2 = rows[stop], factors[stop]
	for at = 1, span do
		local value = sums[at] + filtered[row1 + at] * weight1 + filtered[row2 + at] * weight2
		buffer.writeu8(pixels, base + at, math.clamp(value + 0.5, 0, 255))
	end
end

local EVEN_BYTES = 0x00FF00FF

local function powerOfTwo(value: number): boolean
	return value >= 1 and value % 1 == 0 and bit32.countrz(value) + bit32.countlz(value) == 31
end

local function averageBlocks(
	image: Codec.Image,
	pixels: buffer,
	width: number,
	height: number,
	columns: number,
	lines: number
)
	local source, stride = image.pixels, image.width * 4
	if columns * lines == 1 then
		buffer.copy(pixels, 0, source, 0, height * stride)
		return
	end
	local shift = bit32.countrz(columns * lines)
	local half = columns * lines // 2 * 0x00010001
	local out = 0
	for y = 0, height - 1 do
		local top = y * lines * stride
		for x = 0, width - 1 do
			local left = top + x * columns * 4
			local words, evens = 0, 0
			for row = left, left + (lines - 1) * stride, stride do
				for at = row, row + columns * 4 - 4, 4 do
					local word = buffer.readu32(source, at)
					words += word
					evens += bit32.band(word, EVEN_BYTES)
				end
			end
			local odds = bit32.rshift((words - evens) / 256 + half, shift)
			evens = bit32.rshift(evens + half, shift)
			local color = bit32.band(evens, EVEN_BYTES) + bit32.band(odds, EVEN_BYTES) * 256
			buffer.writeu32(pixels, out, color)
			out += 4
		end
	end
end

local function resize(image: Codec.Image, dstWidth: number, dstHeight: number): (Codec.Image, string, string)
	local srcWidth, srcHeight = image.width, image.height
	local across, down = axisWeights(srcWidth, dstWidth), axisWeights(srcHeight, dstHeight)
	local rowStarts, rows, rowFactors = down.starts, down.indices, down.factors
	local span = dstWidth * 4
	local pixels = buffer.create(span * dstHeight)
	local resized = { width = dstWidth, height = dstHeight, channels = 4, pixels = pixels }
	local columns, lines = srcWidth / dstWidth, srcHeight / dstHeight
	if powerOfTwo(columns) and powerOfTwo(lines) and columns * lines <= 256 then
		averageBlocks(image, pixels, dstWidth, dstHeight, columns, lines)
		return resized, across.filter, down.filter
	end
	local capacity = 1
	for y = 1, dstHeight do
		capacity = math.max(capacity, rows[rowStarts[y + 1] - 1] - rows[rowStarts[y]] + 1)
	end
	local filtered = table.create(span * capacity, 0)
	local loaded = table.create(capacity, -1)
	local sums = table.create(span, 0)
	for outY = 0, dstHeight - 1 do
		local first, stop = rowStarts[outY + 1], rowStarts[outY + 2] - 1
		for slot = first, stop do
			local y = rows[slot]
			local line = y % capacity
			if loaded[line + 1] ~= y then
				loaded[line + 1] = y
				filterRow(image.pixels, y * srcWidth * 4, across, filtered, line * span)
			end
			rows[slot] = line * span
		end
		storeRow(pixels, outY * span - 1, filtered, span, rows, rowFactors, first, stop, sums)
	end
	return resized, across.filter, down.filter
end

local function whole(value: unknown, minimum: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= minimum
end

local function facts(image: Codec.Image): Facts
	local screen = Qa.highFrequencyScreen(image)
	return { width = image.width, height = image.height, hfScreenPatternPeakRatio = screen.hfScreenPatternPeakRatio }
end

local function run(config: Config, bytes: string, declaredWidth: number, declaredHeight: number): Result
	if not whole(declaredWidth, 1) or not whole(declaredHeight, 1) then
		return { ok = false, reason = "deliver requires whole positive declared width and height" }
	end
	local decoded = config.codec.decode(bytes)
	if not decoded.ok then return { ok = false, reason = decoded.reason } end
	local image = decoded.image
	if image.channels ~= 3 and image.channels ~= 4 then
		return { ok = false, reason = "deliver requires an RGB or RGBA PNG" }
	end
	local source = Codec.rgba(image)
	local resampled, widthFilter, heightFilter = resize(source, declaredWidth, declaredHeight)
	local output = Codec.encode(config.codec, resampled)
	local post = config.codec.decode(output)
	if not post.ok then return { ok = false, reason = "deliver could not decode its own output" } end
	return {
		ok = true,
		bytes = output,
		resampled = source.width ~= declaredWidth or source.height ~= declaredHeight,
		preFacts = facts(source),
		postFacts = facts(post.image),
		sha256 = { pre = config.digest(bytes), post = config.digest(output) },
		parameters = {
			filterWidth = widthFilter,
			filterHeight = heightFilter,
			declaredWidth = declaredWidth,
			declaredHeight = declaredHeight,
		},
	}
end

return { run = run, resize = resize, whole = whole }
