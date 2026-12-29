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

local function resize(image: Codec.Image, dstWidth: number, dstHeight: number): (Codec.Image, string, string)
	local srcWidth, srcHeight = image.width, image.height
	local across, down = axisWeights(srcWidth, dstWidth), axisWeights(srcHeight, dstHeight)
	local columnStarts, columns, columnFactors = across.starts, across.indices, across.factors
	local rowStarts, rows, rowFactors = down.starts, down.indices, down.factors
	local source = image.pixels
	local capacity = 1
	for y = 1, dstHeight do
		local first, stop = rowStarts[y], rowStarts[y + 1] - 1
		if stop >= first then capacity = math.max(capacity, rows[stop] - rows[first] + 1) end
	end
	local horizontal = table.create(dstWidth * capacity * 4, 0)
	local loaded = table.create(capacity, -1)
	local function filterRow(y: number): number
		local slotIndex = y % capacity
		local offset = slotIndex * dstWidth
		if loaded[slotIndex + 1] == y then return offset end
		loaded[slotIndex + 1] = y
		local rowBase = y * srcWidth
		for outX = 0, dstWidth - 1 do
			local r, g, b, a = 0, 0, 0, 0
			for slot = columnStarts[outX + 1], columnStarts[outX + 2] - 1 do
				local base = (rowBase + columns[slot]) * 4
				local weight = columnFactors[slot]
				r += buffer.readu8(source, base) * weight
				g += buffer.readu8(source, base + 1) * weight
				b += buffer.readu8(source, base + 2) * weight
				a += buffer.readu8(source, base + 3) * weight
			end
			local out = (offset + outX) * 4
			horizontal[out + 1] = r
			horizontal[out + 2] = g
			horizontal[out + 3] = b
			horizontal[out + 4] = a
		end
		return offset
	end
	local pixels = buffer.create(dstWidth * dstHeight * 4)
	for outY = 0, dstHeight - 1 do
		local first, stop = rowStarts[outY + 1], rowStarts[outY + 2] - 1
		for slot = first, stop do
			rows[slot] = filterRow(rows[slot])
		end
		for outX = 0, dstWidth - 1 do
			local r, g, b, a = 0, 0, 0, 0
			for slot = first, stop do
				local base = (rows[slot] + outX) * 4
				local weight = rowFactors[slot]
				r += horizontal[base + 1] * weight
				g += horizontal[base + 2] * weight
				b += horizontal[base + 3] * weight
				a += horizontal[base + 4] * weight
			end
			local out = (outY * dstWidth + outX) * 4
			buffer.writeu8(pixels, out, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(pixels, out + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(pixels, out + 2, math.clamp(math.floor(b + 0.5), 0, 255))
			buffer.writeu8(pixels, out + 3, math.clamp(math.floor(a + 0.5), 0, 255))
		end
	end
	return { width = dstWidth, height = dstHeight, channels = 4, pixels = pixels }, across.filter, down.filter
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
