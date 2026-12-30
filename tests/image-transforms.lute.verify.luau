--!strict
local Briefs = require "./fixtures/briefs"
local Fixture = require "./fixtures/image-codec"
local Image = require "../src/image"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local expectShape = Briefs.expectShape
local Codec = Image.png
local Deliver = Image.deliver
local TRANSFORM: Image.DeliverConfig = { codec = Codec, digest = Fixture.digest }
local decoded, pixel = Fixture.decoded, Fixture.pixel

describe("Image.deliver", function()
	local CELL = 4

	local function checkerboard(size: number): string
		return Codec.encodeRgba(size, size, function(x: number, y: number): Image.Rgba
			local value = if (x // CELL + y // CELL) % 2 == 0 then 20 else 235
			return { r = value, g = value, b = value, a = 255 }
		end)
	end

	local function upsample2x(bytes: string): string
		local image = decoded(bytes)
		return Codec.encodeRgba(image.width * 2, image.height * 2, function(x: number, y: number): Image.Rgba
			local source = pixel(image, x // 2, y // 2)
			return { r = source[1], g = source[2], b = source[3], a = source[4] }
		end)
	end

	local function delivered(source: string, size: number): Image.DeliverSuccess
		local result = Deliver.run(TRANSFORM, source, size, size)
		expect(result.ok):toBe(true)
		assert(result.ok == true)
		return result
	end

	it("is a no-op at the declared size: identity filters, unchanged bytes", function()
		local source = checkerboard(64)
		local result = delivered(source, 64)
		expectShape(result, { resampled = false, parameters = { filterWidth = "identity", filterHeight = "identity" } })
		expect(result.bytes == source):toBe(true)
		expect(result.sha256.pre):toBe(result.sha256.post)
	end)

	it("inverts a 2x nearest-neighbour upsample of a checkerboard back to the original", function()
		local original = checkerboard(64)
		local upsampled = upsample2x(original)
		expect(decoded(upsampled).width):toBe(128)
		local result = delivered(upsampled, 64)
		expectShape(result, { resampled = true, parameters = { filterWidth = "area" } })
		expect(result.bytes == original):toBe(true)
		expectShape(result, { preFacts = { width = 128 }, postFacts = { width = 64 } })
		expect(type(result.preFacts.hfScreenPatternPeakRatio)):toBe "number"
	end)

	it("upsamples a smaller source with a windowed sinc and lands on the declared size", function()
		local result = delivered(checkerboard(32), 64)
		expectShape(result, { resampled = true, parameters = { filterWidth = "lanczos3" } })
		expect(decoded(result.bytes).width):toBe(64)
	end)

	it("resamples a non-integer ratio onto the declared size", function()
		local source = checkerboard(300)
		expect(source:sub(34, -13) == Fixture.chunk("IDAT", source:sub(42, -21) .. "\8\5\1526")):toBe(true)
		local result = delivered(source, 256)
		expect({ result.parameters.filterWidth, decoded(result.bytes).width }):toEqual { "area", 256 }
	end)

	it("is byte-deterministic across repeated runs on the same input", function()
		local source = upsample2x(checkerboard(48))
		expect(delivered(source, 48).bytes):toBe(delivered(source, 48).bytes)
	end)

	it("refuses a non-whole or non-positive declared size and undecodable bytes", function()
		local source = checkerboard(16)
		for _, width in { 0, 16.5, -4 } do
			expect(Deliver.run(TRANSFORM, source, width, 16).ok):toBe(false)
		end
		expect(Deliver.run(TRANSFORM, "not a png", 16, 16).ok):toBe(false)
	end)
end)

describe("Image.sheet", function()
	local function sheet(height: number?, gap: number?, background: Image.Rgba?): Image.SheetConfig
		return { codec = Codec, digest = Fixture.digest, height = height, gap = gap, background = background }
	end

	local function solid(width: number, height: number, color: Image.Rgba): string
		return Codec.encodeRgba(width, height, function(): Image.Rgba return color end)
	end

	local RED: Image.Rgba = { r = 200, g = 10, b = 10, a = 255 }
	local BLUE: Image.Rgba = { r = 10, g = 10, b = 200, a = 255 }

	local function composed(config: Image.SheetConfig, panels: { Image.SheetPanel }): Image.SheetSuccess
		local result = Image.sheet(config, panels)
		if not result.ok then error(result.reason) end
		return result
	end

	local function pair(): { Image.SheetPanel }
		return {
			{ role = "candidate", bytes = solid(4, 4, RED) },
			{ role = "current" },
			{ role = "reference", bytes = solid(6, 3, BLUE) },
		}
	end

	it("lays candidate, an empty current panel and reference in one row and binds every digest", function()
		local result = composed(sheet(), pair())
		expectShape(result, { width = 30, height = 4, sha256 = Fixture.digest(result.bytes) })
		expect(result.panels[2].sha256):toBeNil()
		expectShape(result.panels, {
			{ sha256 = Fixture.digest(solid(4, 4, RED)) },
			{ empty = true, x = 12 },
			{ x = 24, sha256 = Fixture.digest(solid(6, 3, BLUE)) },
		})
		local image = decoded(result.bytes)
		expect(pixel(image, 0, 0)):toEqual { 200, 10, 10, 255 }
		expect({ pixel(image, 5, 0), pixel(image, 13, 2) }):toEqual { { 0, 0, 0, 255 }, { 0, 0, 0, 255 } }
		expect(pixel(image, 29, 1)):toEqual { 10, 10, 200, 255 }
		expect(pixel(image, 29, 3)):toEqual { 0, 0, 0, 255 }
		expect(composed(sheet(), pair()).bytes):toBe(result.bytes)
	end)

	it("scales every panel to a declared height and keeps each source size", function()
		local result = composed(sheet(8, 0), pair())
		expectShape(result, {
			width = 32,
			panels = {
				{ width = 8, sourceWidth = 4 },
				{ width = 8 },
				{ width = 16, height = 8, sourceHeight = 3 },
			},
		})
		expect(pixel(decoded(result.bytes), 31, 7)):toEqual { 10, 10, 200, 255 }
	end)

	it("composites translucent panel pixels over the background", function()
		local result = composed(sheet(nil, nil, { r = 255, g = 255, b = 255, a = 255 }), {
			{ role = "clear", bytes = solid(1, 1, { r = 0, g = 0, b = 0, a = 0 }) },
			{ role = "half", bytes = solid(1, 1, { r = 0, g = 0, b = 0, a = 128 }) },
		})
		local image = decoded(result.bytes)
		expect(pixel(image, 0, 0)):toEqual { 255, 255, 255, 255 }
		expect(pixel(image, 9, 0)):toEqual { 127, 127, 127, 255 }
	end)

	it("refuses a sheet it cannot lay out before encoding anything", function()
		local panel = solid(2, 2, RED)
		local function candidate(bytes: string): Image.SheetPanel return { role = "candidate", bytes = bytes } end
		local function refuses(says: string, config: Image.SheetConfig, panels: { Image.SheetPanel })
			local result = Image.sheet(config, panels)
			expect(if result.ok then "" else result.reason):toContain(says)
		end
		refuses("at least one panel", sheet(), {})
		refuses("names no role", sheet(), { { role = "", bytes = panel } })
		refuses("appears twice", sheet(), { candidate(panel), candidate(panel) })
		refuses("carries no image bytes", sheet(), { candidate "" })
		refuses("candidate", sheet(), { candidate "not a png" })
		refuses("declares no height", sheet(), { { role = "current" } })
		refuses("gap", sheet(nil, 1.5), { candidate(panel) })
		refuses("height", sheet(0), { candidate(panel) })
		local overbright: Image.Rgba = { r = 0, g = 0, b = 0, a = 300 }
		refuses("background", sheet(nil, nil, overbright), { candidate(panel) })
	end)
end)

return nil
