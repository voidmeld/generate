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

export type Success = { ok: true, bytes: string, sha256: string, width: number, height: number, panels: { Placement } }

export type Result = Success | { ok: false, reason: string }

local DEFAULT_GAP = 8
local DEFAULT_BACKGROUND: Codec.Rgba = { r = 0, g = 0, b = 0, a = 255 }

type Loaded = { role: string, image: Codec.Image?, sha256: string? }

local function channel(value: unknown): boolean
	return Deliver.whole(value, 0) and type(value) == "number" and value <= 255
end

local function refusal(reason: string): Result return { ok = false, reason = reason } end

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
	if height ~= nil and not Deliver.whole(height, 1) then
		return refusal "the sheet height must be a whole positive number"
	end
	local gap = if config.gap == nil then DEFAULT_GAP else config.gap
	if not Deliver.whole(gap, 0) then return refusal "the sheet gap must be a whole number of pixels" end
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
	if type(panels) ~= "table" or #panels == 0 then return refusal "the sheet needs at least one panel" end
	local loaded: { Loaded } = {}
	local roles: { [string]: boolean } = {}
	local tallest = 0
	for index, panel in panels do
		local role = panel.role
		if type(role) ~= "string" or role == "" then return refusal(("panel %d names no role"):format(index)) end
		if roles[role] then return refusal(("panel role %q appears twice"):format(role)) end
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
		if not decoded.ok then return refusal(("panel %q: %s"):format(role, decoded.reason)) end
		local image = decoded.image
		if image.channels ~= 3 and image.channels ~= 4 then
			return refusal(("panel %q is not an RGB or RGBA image"):format(role))
		end
		tallest = math.max(tallest, image.height)
		table.insert(loaded, { role = role, image = Codec.rgba(image), sha256 = config.digest(bytes) })
	end
	local rowHeight = height or tallest
	if rowHeight < 1 then return refusal "every panel is empty and the sheet declares no height" end

	local placements: { Placement } = {}
	local sources: { [number]: Codec.Image } = {}
	local width = 0
	for index, entry in loaded do
		if index > 1 then
			width += gap
		end
		local image = entry.image
		local placed = image
		if image and height and image.height ~= height then
			placed = Deliver.resize(image, math.max(1, math.floor(image.width * height / image.height + 0.5)), height)
		end
		local placement: Placement = {
			role = entry.role,
			x = width,
			y = if placed then (rowHeight - placed.height) // 2 else 0,
			width = if placed then placed.width else rowHeight,
			height = if placed then placed.height else rowHeight,
			empty = placed == nil,
			sourceWidth = if image then image.width else nil,
			sourceHeight = if image then image.height else nil,
			sha256 = entry.sha256,
		}
		placements[index], sources[index] = placement, placed
		width += placement.width
	end

	local pixels = buffer.create(width * rowHeight * 4)
	local fill = background.r + background.g * 0x100 + background.b * 0x10000 + background.a * 0x1000000
	for index = 0, width * rowHeight - 1 do
		buffer.writeu32(pixels, index * 4, fill)
	end
	for index, source in sources do
		local placement = placements[index]
		for row = 0, source.height - 1 do
			for column = 0, source.width - 1 do
				local at = ((placement.y + row) * width + placement.x + column) * 4
				blend(pixels, at, source.pixels, (row * source.width + column) * 4)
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

return { sheet = sheet }
