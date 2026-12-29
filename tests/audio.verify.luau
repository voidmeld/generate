--!strict
local Audio = require "../src/audio"
local Briefs = require "./fixtures/briefs"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local expectShape = Briefs.expectShape

local CONFIG: Audio.Config = { digest = function(bytes) return string.format("%064x", #bytes) end }

local MPEG = "\255\251\144\0"
local GAP = string.rep("\0", 32)
local LAST = 4

local function chunk(id: string, payload: string): string return id .. string.pack("<I4", #payload) .. payload end

local function wave(formatTag: number, channels: number, rate: number, bits: number, samples: string): string
	local block = channels * bits // 8
	local format = string.pack("<I2I2I4I4I2I2", formatTag, channels, rate, rate * block, block, bits)
	return chunk("RIFF", "WAVE" .. chunk("LIST", "abc") .. "\0" .. chunk("fmt ", format) .. chunk("data", samples))
end

local function measured(bytes: string): Audio.Measurement
	local result = Audio.measure(CONFIG, bytes)
	if not result.ok then error(result.reason) end
	return result.measurement
end

local function loudness(bytes: string): Audio.Loudness return assert(measured(bytes).loudness) end

local function summary(of: Audio.Measurement): { string | number }
	return { of.format, of.mediaType, of.sampleRate, of.channels, of.frames, of.durationSeconds }
end

local function refusal(bytes: string): string
	local result = Audio.measure(CONFIG, bytes)
	return if result.ok then "" else result.reason
end

local function refuses(cases: { [string]: string })
	for says, bytes in cases do
		expect(refusal(bytes)):toContain(says)
	end
end

local function padded(opening: string, size: number?): string
	return opening .. string.rep("\0", (size or 417) - #opening)
end

local function mpegFrames(count: number): string return string.rep(padded(MPEG), count) end

local function oggChecksum(bytes: string): number
	local remainder = 0
	for index = 1, #bytes do
		remainder = bit32.bxor(remainder, bit32.lshift(string.byte(bytes, index), 24))
		for _ = 1, 8 do
			local carry = bit32.btest(remainder, 0x80000000)
			remainder = bit32.lshift(remainder, 1)
			if carry then remainder = bit32.bxor(remainder, 0x04C11DB7) end
		end
	end
	return remainder
end

local function page(serial: number, low: number, high: number, payload: string, sequence: number?, flags: number?)
	local opening = "OggS\0" .. string.char(flags or 0) .. string.pack("<I4I4I4I4", low, high, serial, sequence or 0)
	local closing = string.char(1, #payload) .. payload
	return opening .. string.pack("<I4", oggChecksum(opening .. "\0\0\0\0" .. closing)) .. closing
end

local function vorbis(channels: number, rate: number): string
	return "\1vorbis" .. string.pack("<I4Bi4i4i4i4", 0, channels, rate, 0, 0, 0) .. "\184\1"
end

describe("Audio.measure", function()
	it("reads rate, channels, duration and loudness from 16-bit PCM", function()
		local samples = string.rep(string.pack("<i2i2", 16384, -16384), 22050)
		local bytes = wave(1, 2, 44100, 16, samples)
		local measurement = measured(bytes)
		expect(summary(measurement)):toEqual { "wav", "audio/wav", 44100, 2, 22050, 0.5 }
		expectShape(measurement, { bitDepth = 16, unmeasured = {}, byteCount = #bytes, digest = CONFIG.digest(bytes) })
		local level: Audio.Loudness = { peak = 0.5, rms = 0.5, peakDbfs = -6.02, rmsDbfs = -6.02, fullScaleSamples = 0 }
		expect(measurement.loudness):toEqual(level)
	end)

	it("reads 8-bit, 24-bit, float and extensible samples on one scale", function()
		expect(loudness(wave(1, 1, 8000, 8, string.char(128, 192, 64, 128))).peak):toBe(0.5)
		local deep = wave(1, 1, 48000, 24, "\0\0\64" .. "\0\0\192" .. "\0\0\0")
		expect({ loudness(deep).peak, measured(deep).frames }):toEqual { 0.5, 3 }
		local float = loudness(wave(3, 1, 48000, 32, string.pack("<ffff", 0.25, -1, 0, 0)))
		expectShape(float, { peak = 1, fullScaleSamples = 1, peakDbfs = 0 })
		local extensible = string.pack("<I2I2I4I4I2I2I2I2I4I2", 0xFFFE, 1, 8000, 16000, 2, 16, 22, 16, 4, 1)
			.. string.rep("\0", 14)
		local samples = string.pack("<i2i2", 8192, 0)
		local bytes = chunk("RIFF", "WAVE" .. chunk("fmt ", extensible) .. chunk("data", samples))
		expect(loudness(bytes).peak):toBe(0.25)
	end)

	it("counts clipping at both rails and refuses a float sample that is not finite", function()
		local rails = string.pack("<i2i2i2i2", 32767, -32768, -32767, 32766)
		expect(loudness(wave(1, 1, 8000, 16, rails)).fullScaleSamples):toBe(3)
		expect(loudness(wave(1, 1, 8000, 8, string.char(255, 0, 1, 254))).fullScaleSamples):toBe(3)
		local deep = wave(1, 1, 8000, 24, "\255\255\127" .. "\0\0\128" .. "\254\255\127")
		expect(loudness(deep).fullScaleSamples):toBe(2)
		expect(refusal(wave(3, 1, 8000, 32, string.pack("<ff", 0.5, math.huge - math.huge)))):toContain "not a finite number"
		expect(refusal(wave(3, 1, 8000, 64, string.pack("<d", math.huge)))):toContain "not a finite number"
	end)

	it("skips a VBRI header frame and an Xing frame behind a checksum", function()
		local vbri = padded(MPEG .. GAP .. "VBRI")
		expect(measured(vbri .. mpegFrames(3)).frames):toBe(3 * 1152)
		local protected = padded("\255\250\144\0" .. string.rep("\0", 34) .. "Xing")
		expect(measured(protected .. mpegFrames(3)).frames):toBe(3 * 1152)
	end)

	it("floors silence and reports an empty file as zero seconds", function()
		local silent = loudness(wave(1, 1, 8000, 16, string.rep("\0\0", 8)))
		expect({ silent.peakDbfs, silent.rmsDbfs }):toEqual { Audio.SILENCE_DBFS, -120 }
		expect(measured(wave(1, 1, 8000, 16, "")).durationSeconds):toBe(0)
	end)

	it("counts MPEG frames past tags and leaves compressed loudness unmeasured", function()
		local tag = "ID3\4\0\0\0\0\0\10" .. string.rep("\0", 10)
		local info = padded(MPEG .. GAP .. "Info")
		local measurement = measured(tag .. info .. mpegFrames(100) .. "TAG" .. string.rep(" ", 125))
		expect(summary(measurement)):toEqual { "mp3", "audio/mpeg", 44100, 2, 115200, 2.612245 }
		expect(measurement.loudness):toBeNil()
		expect(measurement.bitDepth):toBeNil()
		expect(measurement.unmeasured):toEqual { "loudness", "length" }
		expect(measurement.skippedBytes):toBe(0)
		local dirty = measured(mpegFrames(2) .. "junk!" .. mpegFrames(3))
		expectShape(dirty, { frames = 4 * 1152, skippedBytes = 417 + 5 })
		local mono = measured(string.rep(padded("\255\243\84\192", 120), 2))
		expectShape(mono, { sampleRate = 24000, channels = 1, frames = 1152 })
	end)

	it("reads a Vorbis stream's rate, channels and final granule position", function()
		local bytes = page(7, 0, 0, vorbis(2, 48000))
			.. page(7, 0xFFFFFFFF, 0xFFFFFFFF, "comment", 1)
			.. page(7, 96000, 0, "audio", 2, LAST)
		local measurement = measured(bytes)
		expect(summary(measurement)):toEqual { "ogg", "audio/ogg", 48000, 2, 96000, 2 }
		expect(measurement.unmeasured):toEqual { "loudness" }
	end)

	it("refuses bytes it cannot measure with the reason", function()
		local riff, head = "RIFF" .. string.pack("<I4", 4), page(7, 0, 0, vorbis(2, 48000))
		refuses {
			["too short"] = "short",
			["does not open as"] = string.rep("x", 64),
			["not a WAVE"] = riff .. "AVI " .. string.rep("\0", 8),
			["not PCM or IEEE float"] = wave(85, 2, 44100, 16, "\0\0\0\0"),
			["no usable sample layout"] = wave(1, 2, 44100, 12, "\0\0\0\0"),
			["no format chunk"] = riff .. "WAVE" .. chunk("data", ""),
			["no MPEG audio frame"] = "\255\251\0\0" .. string.rep("\0", 64),
			["Vorbis"] = page(7, 0, 0, "OpusHead" .. string.rep("\0", 30)),
			["more than one stream"] = head .. page(8, 10, 0, "other", 1),
			["truncated"] = head .. string.sub(page(7, 10, 0, "audio", 1, LAST), 1, -3),
			["no sample rate or channel count"] = page(7, 0, 0, vorbis(0, 48000)),
		}
	end)

	it("refuses an Ogg stream that lost or changed a byte, a page or its end", function()
		local head = page(7, 0, 0, vorbis(2, 48000))
		local middle, last = page(7, 4800, 0, "audio", 1), page(7, 9600, 0, "audio", 2, LAST)
		local whole = head .. middle .. last
		expect(measured(whole).frames):toBe(9600)
		for _, at in { 7, 15, 20, 24, 40, #head + 30, #whole } do
			local changed = string.char((string.byte(whole, at) + 1) % 256)
			expect(refusal(string.sub(whole, 1, at - 1) .. changed .. string.sub(whole, at + 1))):toContain "does not match its checksum"
		end
		expect(refusal(head .. middle .. string.gsub(last, "audio", "music"))):toBe(
			("the Ogg page at byte %d does not match its checksum"):format(#head + #middle)
		)
		expect(refusal(head .. last)):toBe "the Ogg stream goes from page 0 to page 2"
		expect(refusal(head .. middle)):toBe "the Ogg stream stops before its last page"
		expect(refusal(whole .. page(7, 9700, 0, "more", 3, LAST))):toContain "after its end"
	end)

	it("accepts the checksum of a page that a Vorbis encoder wrote", function()
		local encoded = string.gsub(
			"4f676753000200000000000000000390d4fa00000000fae2d5da011e0176"
				.. "6f72626973000000000244ac0000000000000000000000000000bb01",
			"%x%x",
			function(digits: string): string return string.char(tonumber(digits, 16) or 0) end
		)
		expect(refusal(encoded)):toBe "the Ogg stream stops before its last page"
		expect(refusal((string.gsub(encoded, "vorbis\0", "vorbis\1")))):toContain "checksum"
	end)

	it("refuses a WAVE or MPEG file that holds less than it declares", function()
		local whole = wave(1, 1, 8000, 16, string.rep("\0\0", 800))
		expect(refusal(string.sub(whole, 1, -101))):toBe "the WAVE data chunk declares 1600 bytes and the file holds 1500"
		local function counted(name: string, frames: number): string
			return padded(MPEG .. GAP .. name .. string.pack(">I4I4", 1, frames))
		end
		expect(measured(counted("Info", 40) .. mpegFrames(40)).unmeasured):toEqual { "loudness" }
		expect(refusal(counted("Xing", 40) .. mpegFrames(30))):toBe "the MPEG header frame declares 40 frames and the file holds 30"
		local vbri = padded(MPEG .. GAP .. "VBRI" .. string.pack(">I2I2I2I4I4", 1, 0, 0, 0, 40))
		expect(measured(vbri .. mpegFrames(40)).frames):toBe(40 * 1152)
		expect(refusal(vbri .. mpegFrames(30))):toContain "declares 40 frames"
	end)

	it("names the length as unmeasured when the file does not declare one", function()
		local whole = wave(1, 1, 8000, 16, string.rep("\0\0", 800))
		for _, placeholder in { 0xFFFFFFFF, 0x7FFFF000, 0x7FFFFFFF } do
			local measurement = measured((string.gsub(whole, "data....", "data" .. string.pack("<I4", placeholder))))
			expect({ measurement.frames, measurement.unmeasured }):toEqual { 800, { "length" } }
		end
		expect(measured(mpegFrames(3)).unmeasured):toEqual { "loudness", "length" }
		local uneven = measured(wave(1, 2, 8000, 16, "\0\0\0\0\0\0"))
		expect({ uneven.frames, uneven.skippedBytes }):toEqual { 1, 2 }
	end)

	it("turns a measurement into an artifact that binds the bytes", function()
		local samples = string.rep(string.pack("<i2", 16384), 8000)
		local artifact =
			Audio.artifact("sample.bell.v1", "audio/bell.wav", measured(wave(1, 1, 8000, 16, samples)), "sample.bell")
		expectShape(artifact, { mediaType = "audio/wav", digestAlgorithm = "sha256", semanticId = "sample.bell" })
		expect(artifact.metadata):toEqual {
			format = "wav",
			sampleRate = "8000",
			channels = "1",
			frames = "8000",
			durationSeconds = "1.000000",
			bitDepth = "16",
			peakDbfs = "-6.02",
			rmsDbfs = "-6.02",
			fullScaleSamples = "0",
		}
		local compressed = Audio.artifact("sample.bell.v2", "audio/bell.mp3", measured(mpegFrames(4)))
		expect(compressed.metadata.peakDbfs):toBeNil()
		expect(compressed.metadata.durationSeconds):toBe "0.104490"
	end)
end)

return nil
