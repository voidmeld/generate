--!strict

local Codec = require "./codec"
local Deliver = require "./deliver"

export type Panel = { role: string, bytes: string? }

export type Config = {
	codec: Codec.Codec,
	digest: Codec.Digest,
	height: number?,
	gap: number?,
	background: Codec.Rgba?,
}

export type Placement = {
	role: string,
	x: number,
	y: number,
	width: number,
	height: number,
	empty: boolean,
	sourceWidth: number?,
	sourceHeight: number?,
	sha256: string?,
}

export type Success = {
	ok: true,
	bytes: string,
	sha256: string,
	width: number,
	height: number,
	panels: { Placement },
}

export type Result = Success | { ok: false, reason: string }

local DEFAULT_GAP = 8
local DEFAULT_BACKGROUND: Codec.Rgba = { r = 0, g = 0, b = 0, a = 255 }

type Loaded = { role: string, image: Codec.Image?, sha256: string? }

local function whole(value: unknown, minimum: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= minimum
end

local function channel(value: unknown): boolean
	return whole(value, 0) and type(value) == "number" and value <= 255
end

local function refusal(reason: string): Result
	return { ok = false, reason = reason }
end

local function blend(pixels: buffer, at: number, source: buffer, from: number)
	local alpha = buffer.readu8(source, from + 3)
	if alpha == 255 then
		buffer.writeu32(pixels, at, buffer.readu32(source, from))
		return
	end
	for offset = 0, 2 do
		local over = buffer.readu8(source, from + offset) * alpha
		local under = buffer.readu8(pixels, at + offset) * (255 - alpha)
		buffer.writeu8(pixels, at + offset, math.floor((over + under) / 255 + 0.5))
	end
	local below = buffer.readu8(pixels, at + 3)
	buffer.writeu8(pixels, at + 3, math.floor(alpha + below * (255 - alpha) / 255 + 0.5))
end

local function sheet(config: Config, panels: { Panel }): Result
	local height = config.height
	if height ~= nil and not whole(height, 1) then
		return refusal "the sheet height must be a whole positive number"
	end
	local gap = if config.gap == nil then DEFAULT_GAP else config.gap
	if not whole(gap, 0) then
		return refusal "the sheet gap must be a whole number of pixels"
	end
	local background = config.background or DEFAULT_BACKGROUND
	if
		type(background) ~= "table"
		or not channel(background.r)
		or not channel(background.g)
		or not channel(background.b)
		or not channel(background.a)
	then
		return refusal "the sheet background must hold r, g, b and a from 0 to 255"
	end
	if type(panels) ~= "table" or #panels == 0 then
		return refusal "the sheet needs at least one panel"
	end
	local loaded: { Loaded } = {}
	local roles: { [string]: boolean } = {}
	local tallest = 0
	for index, panel in panels do
		local role = panel.role
		if type(role) ~= "string" or role == "" then
			return refusal(("panel %d names no role"):format(index))
		end
		if roles[role] then
			return refusal(("panel role %q appears twice"):format(role))
		end
		roles[role] = true
		local bytes = panel.bytes
		if bytes == nil then
			table.insert(loaded, { role = role })
			continue
		end
		if type(bytes) ~= "string" or bytes == "" then
			return refusal(("panel %q carries no image bytes; omit bytes for an empty panel"):format(role))
		end
		local decoded = config.codec.decode(bytes)
		if not decoded.ok then
			return refusal(("panel %q: %s"):format(role, decoded.reason))
		end
		local image = decoded.image
		if image.channels ~= 3 and image.channels ~= 4 then
			return refusal(("panel %q is not an RGB or RGBA image"):format(role))
		end
		tallest = math.max(tallest, image.height)
		table.insert(loaded, { role = role, image = Codec.rgba(image), sha256 = config.digest(bytes) })
	end
	local rowHeight = height or tallest
	if rowHeight < 1 then
		return refusal "every panel is empty and the sheet declares no height"
	end

	local placements: { Placement } = {}
	local sources: { [number]: Codec.Image } = {}
	local x = 0
	for index, entry in loaded do
		if index > 1 then
			x += gap
		end
		local image = entry.image
		if image == nil then
			table.insert(
				placements,
				{ role = entry.role, x = x, y = 0, width = rowHeight, height = rowHeight, empty = true }
			)
			x += rowHeight
			continue
		end
		local placed = image
		if height ~= nil and image.height ~= height then
			local width = math.max(1, math.floor(image.width * height / image.height + 0.5))
			placed = Deliver.resize(image, width, height)
		end
		table.insert(placements, {
			role = entry.role,
			x = x,
			y = (rowHeight - placed.height) // 2,
			width = placed.width,
			height = placed.height,
			empty = false,
			sourceWidth = image.width,
			sourceHeight = image.height,
			sha256 = entry.sha256,
		})
		sources[index] = placed
		x += placed.width
	end

	local width = x
	local pixels = buffer.create(width * rowHeight * 4)
	for index = 0, width * rowHeight - 1 do
		local at = index * 4
		buffer.writeu8(pixels, at, background.r)
		buffer.writeu8(pixels, at + 1, background.g)
		buffer.writeu8(pixels, at + 2, background.b)
		buffer.writeu8(pixels, at + 3, background.a)
	end
	for index, placement in placements do
		local source = sources[index]
		if source == nil then
			continue
		end
		for row = 0, placement.height - 1 do
			for column = 0, placement.width - 1 do
				local at = ((placement.y + row) * width + placement.x + column) * 4
				blend(pixels, at, source.pixels, (row * placement.width + column) * 4)
			end
		end
	end
	local bytes = Codec.encode(config.codec, { width = width, height = rowHeight, channels = 4, pixels = pixels })
	return {
		ok = true,
		bytes = bytes,
		sha256 = config.digest(bytes),
		width = width,
		height = rowHeight,
		panels = placements,
	}
end

return {
	sheet = sheet,
}
