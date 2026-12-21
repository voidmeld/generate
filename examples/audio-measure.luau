--!strict

local crypto = require "@lute/crypto"
local Audio = require "../src/audio"

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

local RATE = 8000
local samples: { string } = {}
for index = 0, RATE - 1 do
	local value = math.floor(0.5 * 32767 * math.sin(2 * math.pi * 440 * index / RATE) + 0.5)
	table.insert(samples, string.pack("<i2", value))
end
local data = table.concat(samples)
local format = string.pack("<I2I2I4I4I2I2", 1, 1, RATE, RATE * 2, 2, 16)
local body = "WAVEfmt " .. string.pack("<I4", #format) .. format .. "data" .. string.pack("<I4", #data) .. data
local tone = "RIFF" .. string.pack("<I4", #body) .. body

local result = Audio.measure({ digest = sha256 }, tone)
assert(result.ok, "the tone did not measure")
local measurement = result.measurement
assert(measurement.sampleRate == RATE and measurement.channels == 1, "the header gives the rate and channels")
assert(measurement.durationSeconds == 1, "the sample count gives the duration")
local loudness = assert(measurement.loudness, "PCM samples give a loudness")
assert(loudness.peakDbfs < -5.9 and loudness.peakDbfs > -6.1, "a half-scale tone peaks near -6 dBFS")
assert(loudness.rmsDbfs < -8.9 and loudness.rmsDbfs > -9.2, "its RMS is near -9 dBFS")

local consumerMaxSeconds, consumerMaxPeakDbfs = 6, -1
assert(measurement.durationSeconds <= consumerMaxSeconds, "the consumer sets the length limit")
assert(loudness.peakDbfs <= consumerMaxPeakDbfs, "the consumer sets the headroom limit")

local artifact = Audio.artifact("example.tone.v1", "audio/tone.wav", measurement, "example.tone")
assert(artifact.digest == sha256(tone) and artifact.mediaType == "audio/wav", "the artifact binds the exact bytes")

local refused = Audio.measure({ digest = sha256 }, "this is not an audio file")
assert(not refused.ok and refused.reason ~= "", "bytes that are not audio are refused with a reason")

print(
	("audio measure example: %.1f s, %d Hz, peak %.2f dBFS, rms %.2f dBFS"):format(
		measurement.durationSeconds,
		measurement.sampleRate,
		loudness.peakDbfs,
		loudness.rmsDbfs
	)
)
