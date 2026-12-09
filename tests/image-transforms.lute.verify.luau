--!strict
local Fixture = require "./fixtures/image-codec"
local Image = require "../src/image"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local Codec = Image.png
local Deliver = Image.deliver
local TRANSFORM: Image.DeliverConfig = { codec = Codec, digest = Fixture.digest }
local function decoded(bytes: string): Image.Image
	local value = Codec.decode(bytes)
	expect(value.ok):toBe(true)
	assert(value.ok == true)
	return value.image
end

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
			local base = ((y // 2) * image.width + (x // 2)) * 4
			return {
				r = buffer.readu8(image.pixels, base),
				g = buffer.readu8(image.pixels, base + 1),
				b = buffer.readu8(image.pixels, base + 2),
				a = buffer.readu8(image.pixels, base + 3),
			}
		end)
	end

	it("is a no-op at the declared size: identity filters, unchanged bytes", function()
		local source = checkerboard(64)
		local result = Deliver.run(TRANSFORM, source, 64, 64)
		expect(result.ok):toBe(true)
		assert(result.ok == true)
		local complete = result
		expect(complete.resampled):toBe(false)
		expect(complete.parameters.filterWidth):toBe "identity"
		expect(complete.parameters.filterHeight):toBe "identity"
		expect(complete.sha256.pre):toBe(complete.sha256.post)
		expect(complete.bytes):toBe(source)
	end)

	it("inverts a 2x nearest-neighbour upsample of a checkerboard back to the original", function()
		local original = checkerboard(64)
		local upsampled = upsample2x(original)
		expect(decoded(upsampled).width):toBe(128)
		local result = Deliver.run(TRANSFORM, upsampled, 64, 64)
		expect(result.ok):toBe(true)
		assert(result.ok == true)
		local complete = result
		expect(complete.resampled):toBe(true)
		expect(complete.parameters.filterWidth):toBe "area"
		expect(complete.bytes):toBe(original)
		expect(complete.preFacts.width):toBe(128)
		expect(complete.postFacts.width):toBe(64)
		expect(type(complete.preFacts.hfScreenPatternPeakRatio)):toBe "number"
	end)

	it("upsamples a smaller source with a windowed sinc and lands on the declared size", function()
		local result = Deliver.run(TRANSFORM, checkerboard(32), 64, 64)
		expect(result.ok):toBe(true)
		assert(result.ok == true)
		local complete = result
		expect(complete.resampled):toBe(true)
		expect(complete.parameters.filterWidth):toBe "lanczos3"
		expect(decoded(complete.bytes).width):toBe(64)
	end)

	it("resamples a non-integer ratio onto the declared size", function()
		local result = Deliver.run(TRANSFORM, checkerboard(300), 256, 256)
		expect(result.ok):toBe(true)
		assert(result.ok == true)
		expect(result.parameters.filterWidth):toBe "area"
		expect(decoded(result.bytes).width):toBe(256)
	end)

	it("is byte-deterministic across repeated runs on the same input", function()
		local source = upsample2x(checkerboard(48))
		local once = Deliver.run(TRANSFORM, source, 48, 48)
		local twice = Deliver.run(TRANSFORM, source, 48, 48)
		expect(once.ok):toBe(true)
		assert(once.ok == true)
		assert(twice.ok)
		expect(once.bytes):toBe(twice.bytes)
	end)

	it("refuses a non-whole or non-positive declared size and undecodable bytes", function()
		local source = checkerboard(16)
		expect(Deliver.run(TRANSFORM, source, 0, 16).ok):toBe(false)
		expect(Deliver.run(TRANSFORM, source, 16.5, 16).ok):toBe(false)
		expect(Deliver.run(TRANSFORM, source, -4, 16).ok):toBe(false)
		expect(Deliver.run(TRANSFORM, "not a png", 16, 16).ok):toBe(false)
	end)
end)

describe("Image.sheet", function()
	local SHEET: Image.SheetConfig = { codec = Codec, digest = Fixture.digest }

	local function solid(width: number, height: number, color: Image.Rgba): string
		return Codec.encodeRgba(width, height, function(): Image.Rgba
			return color
		end)
	end

	local RED: Image.Rgba = { r = 200, g = 10, b = 10, a = 255 }
	local BLUE: Image.Rgba = { r = 10, g = 10, b = 200, a = 255 }

	local function pixel(image: Image.Image, x: number, y: number): { number }
		local base = (y * image.width + x) * 4
		return {
			buffer.readu8(image.pixels, base),
			buffer.readu8(image.pixels, base + 1),
			buffer.readu8(image.pixels, base + 2),
			buffer.readu8(image.pixels, base + 3),
		}
	end

	local function composed(result: Image.SheetResult): Image.SheetSuccess
		expect(result.ok):toBe(true)
		assert(result.ok == true)
		return result
	end

	it("lays candidate, an empty current panel and reference in one row and binds every digest", function()
		local candidate, reference = solid(4, 4, RED), solid(6, 3, BLUE)
		local result = composed(Image.sheet(SHEET, {
			{ role = "candidate", bytes = candidate },
			{ role = "current" },
			{ role = "reference", bytes = reference },
		}))
		expect(result.width):toBe(30)
		expect(result.height):toBe(4)
		expect(result.sha256):toBe(Fixture.digest(result.bytes))
		expect(result.panels[1].sha256):toBe(Fixture.digest(candidate))
		expect(result.panels[2].empty):toBe(true)
		expect(result.panels[2].sha256):toBeNil()
		expect(result.panels[2].x):toBe(12)
		expect(result.panels[3].x):toBe(24)
		expect(result.panels[3].sha256):toBe(Fixture.digest(reference))
		local image = decoded(result.bytes)
		expect(pixel(image, 0, 0)):toEqual { 200, 10, 10, 255 }
		expect(pixel(image, 5, 0)):toEqual { 0, 0, 0, 255 }
		expect(pixel(image, 13, 2)):toEqual { 0, 0, 0, 255 }
		expect(pixel(image, 29, 1)):toEqual { 10, 10, 200, 255 }
		expect(pixel(image, 29, 3)):toEqual { 0, 0, 0, 255 }
		local again = composed(Image.sheet(SHEET, {
			{ role = "candidate", bytes = candidate },
			{ role = "current" },
			{ role = "reference", bytes = reference },
		}))
		expect(again.bytes):toBe(result.bytes)
	end)

	it("scales every panel to a declared height and keeps each source size", function()
		local result = composed(Image.sheet({ codec = Codec, digest = Fixture.digest, height = 8, gap = 0 }, {
			{ role = "candidate", bytes = solid(4, 4, RED) },
			{ role = "current" },
			{ role = "reference", bytes = solid(6, 3, BLUE) },
		}))
		expect(result.width):toBe(32)
		expect(result.panels[1].width):toBe(8)
		expect(result.panels[1].sourceWidth):toBe(4)
		expect(result.panels[2].width):toBe(8)
		expect(result.panels[3].width):toBe(16)
		expect(result.panels[3].height):toBe(8)
		expect(result.panels[3].sourceHeight):toBe(3)
		expect(pixel(decoded(result.bytes), 31, 7)):toEqual { 10, 10, 200, 255 }
	end)

	it("composites translucent panel pixels over the background", function()
		local white: Image.SheetConfig =
			{ codec = Codec, digest = Fixture.digest, background = { r = 255, g = 255, b = 255, a = 255 } }
		local result = composed(Image.sheet(white, {
			{ role = "clear", bytes = solid(1, 1, { r = 0, g = 0, b = 0, a = 0 }) },
			{ role = "half", bytes = solid(1, 1, { r = 0, g = 0, b = 0, a = 128 }) },
		}))
		local image = decoded(result.bytes)
		expect(pixel(image, 0, 0)):toEqual { 255, 255, 255, 255 }
		expect(pixel(image, 9, 0)):toEqual { 127, 127, 127, 255 }
	end)

	it("refuses a sheet it cannot lay out before encoding anything", function()
		local panel = solid(2, 2, RED)
		local cases: { { config: Image.SheetConfig, panels: { Image.SheetPanel }, says: string } } = {
			{ config = SHEET, panels = {}, says = "at least one panel" },
			{ config = SHEET, panels = { { role = "", bytes = panel } }, says = "names no role" },
			{
				config = SHEET,
				panels = { { role = "candidate", bytes = panel }, { role = "candidate", bytes = panel } },
				says = "appears twice",
			},
			{ config = SHEET, panels = { { role = "candidate", bytes = "" } }, says = "carries no image bytes" },
			{ config = SHEET, panels = { { role = "candidate", bytes = "not a png" } }, says = "candidate" },
			{ config = SHEET, panels = { { role = "current" } }, says = "declares no height" },
			{
				config = { codec = Codec, digest = Fixture.digest, gap = 1.5 },
				panels = { { role = "candidate", bytes = panel } },
				says = "gap",
			},
			{
				config = { codec = Codec, digest = Fixture.digest, height = 0 },
				panels = { { role = "candidate", bytes = panel } },
				says = "height",
			},
			{
				config = { codec = Codec, digest = Fixture.digest, background = { r = 0, g = 0, b = 0, a = 300 } },
				panels = { { role = "candidate", bytes = panel } },
				says = "background",
			},
		}
		for _, case in cases do
			local result = Image.sheet(case.config, case.panels)
			expect(result.ok):toBe(false)
			assert(result.ok == false)
			expect(result.reason):toContain(case.says)
		end
	end)
end)

return nil
