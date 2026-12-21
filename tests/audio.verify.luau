--!strict
local Audio = require "../src/audio"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local CONFIG: Audio.Config = {
	digest = function(bytes: string): string
		return string.format("%064x", #bytes)
	end,
}

local function wave(formatTag: number, channels: number, rate: number, bits: number, samples: string): string
	local block = channels * bits // 8
	local format = string.pack("<I2I2I4I4I2I2", formatTag, channels, rate, rate * block, block, bits)
	local body = "WAVE"
		.. "LIST"
		.. string.pack("<I4", 3)
		.. "abc\0"
		.. "fmt "
		.. string.pack("<I4", #format)
		.. format
		.. "data"
		.. string.pack("<I4", #samples)
		.. samples
	return "RIFF" .. string.pack("<I4", #body) .. body
end

local function measured(bytes: string): Audio.Measurement
	local result = Audio.measure(CONFIG, bytes)
	if not result.ok then
		error(result.reason)
	end
	return result.measurement
end

local function refusal(bytes: string): string
	local result = Audio.measure(CONFIG, bytes)
	return if result.ok then "" else result.reason
end

local function mpegFrames(count: number): string
	local frame = "\255\251\144\0" .. string.rep("\0", 413)
	return string.rep(frame, count)
end

local function page(serial: number, granuleLow: number, granuleHigh: number, payload: string): string
	return "OggS\0\0"
		.. string.pack("<I4I4I4I4I4", granuleLow, granuleHigh, serial, 0, 0)
		.. string.char(1, #payload)
		.. payload
end

local function vorbis(channels: number, rate: number): string
	return "\1vorbis"
		.. string.pack("<I4", 0)
		.. string.char(channels)
		.. string.pack("<I4i4i4i4", rate, 0, 0, 0)
		.. "\184\1"
end

describe("Audio.measure", function()
	it("reads rate, channels, duration and loudness from 16-bit PCM", function()
		local samples = string.rep(string.pack("<i2i2", 16384, -16384), 22050)
		local measurement = measured(wave(1, 2, 44100, 16, samples))
		expect(measurement.format):toBe "wav"
		expect(measurement.mediaType):toBe "audio/wav"
		expect(measurement.sampleRate):toBe(44100)
		expect(measurement.channels):toBe(2)
		expect(measurement.frames):toBe(22050)
		expect(measurement.durationSeconds):toBe(0.5)
		expect(measurement.bitDepth):toBe(16)
		expect(measurement.unmeasured):toEqual {}
		local loudness = assert(measurement.loudness)
		expect(loudness.peak):toBe(0.5)
		expect(loudness.rms):toBe(0.5)
		expect(loudness.peakDbfs):toBe(-6.02)
		expect(loudness.rmsDbfs):toBe(-6.02)
		expect(loudness.fullScaleSamples):toBe(0)
		expect(measurement.byteCount):toBe(#wave(1, 2, 44100, 16, samples))
		expect(measurement.digest):toBe(CONFIG.digest(wave(1, 2, 44100, 16, samples)))
	end)

	it("reads 8-bit, 24-bit, float and extensible samples on one scale", function()
		expect(assert(measured(wave(1, 1, 8000, 8, string.char(128, 192, 64, 128))).loudness).peak):toBe(0.5)
		local deep = wave(1, 1, 48000, 24, "\0\0\64" .. "\0\0\192" .. "\0\0\0")
		expect(assert(measured(deep).loudness).peak):toBe(0.5)
		expect(measured(deep).frames):toBe(3)
		local float = measured(wave(3, 1, 48000, 32, string.pack("<ffff", 0.25, -1, 0, 0)))
		expect(assert(float.loudness).peak):toBe(1)
		expect(assert(float.loudness).fullScaleSamples):toBe(1)
		expect(assert(float.loudness).peakDbfs):toBe(0)
		local block = 2
		local extensible = string.pack("<I2I2I4I4I2I2I2I2I4I2", 0xFFFE, 1, 8000, 8000 * block, block, 16, 22, 16, 4, 1)
			.. string.rep("\0", 14)
		local samples = string.pack("<i2i2", 8192, 0)
		local body = "WAVEfmt "
			.. string.pack("<I4", #extensible)
			.. extensible
			.. "data"
			.. string.pack("<I4", #samples)
			.. samples
		expect(assert(measured("RIFF" .. string.pack("<I4", #body) .. body).loudness).peak):toBe(0.25)
	end)

	it("counts clipping at both rails and refuses a float sample that is not finite", function()
		local rails = measured(wave(1, 1, 8000, 16, string.pack("<i2i2i2i2", 32767, -32768, -32767, 32766)))
		expect(assert(rails.loudness).fullScaleSamples):toBe(3)
		expect(assert(measured(wave(1, 1, 8000, 8, string.char(255, 0, 1, 254))).loudness).fullScaleSamples):toBe(3)
		local deep = wave(1, 1, 8000, 24, "\255\255\127" .. "\0\0\128" .. "\254\255\127")
		expect(assert(measured(deep).loudness).fullScaleSamples):toBe(2)
		expect(refusal(wave(3, 1, 8000, 32, string.pack("<ff", 0.5, 0 / 0)))):toContain "not a finite number"
		expect(refusal(wave(3, 1, 8000, 64, string.pack("<d", math.huge)))):toContain "not a finite number"
	end)

	it("skips a VBRI header frame and an Xing frame behind a checksum", function()
		local vbri = "\255\251\144\0" .. string.rep("\0", 32) .. "VBRI" .. string.rep("\0", 377)
		expect(measured(vbri .. mpegFrames(3)).frames):toBe(3 * 1152)
		local protected = "\255\250\144\0" .. string.rep("\0", 34) .. "Xing" .. string.rep("\0", 375)
		expect(measured(protected .. mpegFrames(3)).frames):toBe(3 * 1152)
	end)

	it("floors silence and reports an empty file as zero seconds", function()
		local silent = measured(wave(1, 1, 8000, 16, string.rep("\0\0", 8)))
		expect(assert(silent.loudness).peakDbfs):toBe(Audio.SILENCE_DBFS)
		expect(assert(silent.loudness).rmsDbfs):toBe(-120)
		expect(measured(wave(1, 1, 8000, 16, "")).durationSeconds):toBe(0)
	end)

	it("counts MPEG frames past tags and leaves compressed loudness unmeasured", function()
		local info = "\255\251\144\0" .. string.rep("\0", 32) .. "Info" .. string.rep("\0", 377)
		local bytes = "ID3\4\0\0\0\0\0\10"
			.. string.rep("\0", 10)
			.. info
			.. mpegFrames(100)
			.. "TAG"
			.. string.rep(" ", 125)
		local measurement = measured(bytes)
		expect(measurement.format):toBe "mp3"
		expect(measurement.mediaType):toBe "audio/mpeg"
		expect(measurement.sampleRate):toBe(44100)
		expect(measurement.channels):toBe(2)
		expect(measurement.frames):toBe(115200)
		expect(measurement.durationSeconds):toBe(2.612245)
		expect(measurement.loudness):toBeNil()
		expect(measurement.bitDepth):toBeNil()
		expect(measurement.unmeasured):toEqual { "loudness" }
		expect(measurement.skippedBytes):toBe(0)
		local dirty = measured(mpegFrames(2) .. "junk!" .. mpegFrames(3))
		expect(dirty.frames):toBe(4 * 1152)
		expect(dirty.skippedBytes):toBe(417 + 5)
		local half = "\255\243\84\192" .. string.rep("\0", 116)
		local mono = measured(half .. half)
		expect(mono.sampleRate):toBe(24000)
		expect(mono.channels):toBe(1)
		expect(mono.frames):toBe(1152)
	end)

	it("reads a Vorbis stream's rate, channels and final granule position", function()
		local bytes = page(7, 0, 0, vorbis(2, 48000))
			.. page(7, 0xFFFFFFFF, 0xFFFFFFFF, "comment")
			.. page(7, 96000, 0, "audio")
		local measurement = measured(bytes)
		expect(measurement.format):toBe "ogg"
		expect(measurement.mediaType):toBe "audio/ogg"
		expect(measurement.sampleRate):toBe(48000)
		expect(measurement.channels):toBe(2)
		expect(measurement.frames):toBe(96000)
		expect(measurement.durationSeconds):toBe(2)
		expect(measurement.unmeasured):toEqual { "loudness" }
	end)

	it("refuses bytes it cannot measure with the reason", function()
		expect(refusal "short"):toContain "too short"
		expect(refusal(string.rep("x", 64))):toContain "does not open as"
		expect(refusal("RIFF" .. string.pack("<I4", 4) .. "AVI " .. string.rep("\0", 8))):toContain "not a WAVE"
		expect(refusal(wave(85, 2, 44100, 16, "\0\0\0\0"))):toContain "not PCM or IEEE float"
		expect(refusal(wave(1, 2, 44100, 12, "\0\0\0\0"))):toContain "no usable sample layout"
		expect(refusal("RIFF" .. string.pack("<I4", 4) .. "WAVE" .. "data" .. string.pack("<I4", 0))):toContain "no format chunk"
		expect(refusal("\255\251\0\0" .. string.rep("\0", 64))):toContain "no MPEG audio frame"
		expect(refusal(page(7, 0, 0, "OpusHead" .. string.rep("\0", 30)))):toContain "Vorbis"
		expect(refusal(page(7, 0, 0, vorbis(2, 48000)) .. page(8, 10, 0, "other"))):toContain "more than one stream"
		expect(refusal(page(7, 0, 0, vorbis(2, 48000)) .. string.sub(page(7, 10, 0, "audio"), 1, -3))):toContain "truncated"
		expect(refusal(page(7, 0, 0, vorbis(0, 48000)))):toContain "no sample rate or channel count"
	end)

	it("turns a measurement into an artifact that binds the bytes", function()
		local samples = string.rep(string.pack("<i2", 16384), 8000)
		local artifact =
			Audio.artifact("sample.bell.v1", "audio/bell.wav", measured(wave(1, 1, 8000, 16, samples)), "sample.bell")
		expect(artifact.mediaType):toBe "audio/wav"
		expect(artifact.digestAlgorithm):toBe "sha256"
		expect(artifact.semanticId):toBe "sample.bell"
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
