--!strict

local Generate = require "./core"

export type Digest = (bytes: string) -> string
export type Format = "wav" | "mp3" | "ogg"
export type Config = { digest: Digest }
export type Loudness = { peak: number, rms: number, peakDbfs: number, rmsDbfs: number, fullScaleSamples: number }
export type Measurement = {
	format: Format,
	mediaType: string,
	digest: string,
	byteCount: number,
	sampleRate: number,
	channels: number,
	frames: number,
	durationSeconds: number,
	bitDepth: number?,
	loudness: Loudness?,
	skippedBytes: number,
	unmeasured: { string },
}
export type Result = { ok: true, measurement: Measurement } | { ok: false, reason: string }

type Stream = {
	format: Format,
	sampleRate: number,
	channels: number,
	frames: number,
	bitDepth: number?,
	loudness: Loudness?,
	skippedBytes: number,
	lengthDeclared: boolean,
}

local MEDIA_TYPES: { [string]: string } = { wav = "audio/wav", mp3 = "audio/mpeg", ogg = "audio/ogg" }
local SILENCE_DBFS = -120
local WAVE_PCM = 1
local WAVE_FLOAT = 3
local SHORT_SCALE = 1 / 32768
local WAVE_EXTENSIBLE = 0xFFFE
local STREAMED_LENGTH = 0x7FFFF000

local function rounded(value: number): number return math.floor(value * 1000000 + 0.5) / 1000000 end

local function decibels(amplitude: number): number
	if amplitude <= 0 then return SILENCE_DBFS end
	return math.max(SILENCE_DBFS, math.floor(20 * math.log10(amplitude) * 100 + 0.5) / 100)
end

type Reader = (data: buffer, offset: number) -> number

local READERS: { [number]: { [number]: Reader } } = {
	[WAVE_PCM] = {
		[8] = function(data, offset) return (buffer.readu8(data, offset) - 128) / 128 end,
		[16] = function(data, offset) return buffer.readi16(data, offset) / 32768 end,
		[24] = function(data, offset)
			return (buffer.readu16(data, offset) + buffer.readi8(data, offset + 2) * 65536) / 8388608
		end,
		[32] = function(data, offset) return buffer.readi32(data, offset) / 2147483648 end,
	},
	[WAVE_FLOAT] = { [32] = buffer.readf32, [64] = buffer.readf64 },
}

type Layout = { formatTag: number, channels: number, sampleRate: number, blockAlign: number, bits: number }

local function wavLoudness(data: buffer, offset: number, count: number, layout: Layout): (Loudness?, string)
	local formatTag, bits = layout.formatTag, layout.bits
	local readers = READERS[formatTag]
	local read = if readers then readers[bits] else nil
	if read == nil then
		return nil, ("the WAVE sample format %d at %d bits is not PCM or IEEE float"):format(formatTag, bits)
	end
	local width = bits // 8
	local scale = 2 ^ (bits - 1)
	local limit = if formatTag == WAVE_PCM then (scale - 1) / scale else 1
	local short = formatTag == WAVE_PCM and bits == 16
	local peak, sum, fullScale = 0, 0, 0
	for at = offset, offset + (count - 1) * width, width do
		local value = math.abs(if short then buffer.readi16(data, at) * SHORT_SCALE else read(data, at))
		if value > peak then peak = value end
		if value >= limit then
			fullScale += 1
		end
		sum += value * value
	end
	if not (sum < math.huge) then
		for index = 0, count - 1 do
			local value = math.abs(read(data, offset + index * width))
			if not (value < math.huge) then
				return nil, ("the WAVE float sample %d is not a finite number"):format(index)
			end
		end
	end
	local rms = if count > 0 then math.sqrt(sum / count) else 0
	return {
		peak = rounded(peak),
		rms = rounded(rms),
		peakDbfs = decibels(peak),
		rmsDbfs = decibels(rms),
		fullScaleSamples = fullScale,
	},
		""
end

local function wav(bytes: string): (Stream?, string)
	local size = #bytes
	if size < 12 or string.sub(bytes, 9, 12) ~= "WAVE" then return nil, "the RIFF file is not a WAVE file" end
	local data = buffer.fromstring(bytes)
	local layout: Layout? = nil
	local offset, length = 12, 0
	while true do
		if offset + 8 > size then return nil, "the WAVE file has no data chunk" end
		local id = string.sub(bytes, offset + 1, offset + 4)
		length = buffer.readu32(data, offset + 4)
		offset += 8
		if id == "data" then break end
		if id == "fmt " then
			if length < 16 or offset + 16 > size then return nil, "the WAVE format chunk is truncated" end
			local formatTag = buffer.readu16(data, offset)
			if formatTag == WAVE_EXTENSIBLE then
				if length < 40 or offset + 40 > size then
					return nil, "the WAVE extensible format chunk is truncated"
				end
				formatTag = buffer.readu16(data, offset + 24)
			end
			layout = {
				formatTag = formatTag,
				channels = buffer.readu16(data, offset + 2),
				sampleRate = buffer.readu32(data, offset + 4),
				blockAlign = buffer.readu16(data, offset + 12),
				bits = buffer.readu16(data, offset + 14),
			}
		end
		offset += length + length % 2
	end
	if layout == nil then return nil, "the WAVE file has no format chunk before its data" end
	local declared = length < STREAMED_LENGTH
	if declared and offset + length > size then
		return nil, ("the WAVE data chunk declares %d bytes and the file holds %d"):format(length, size - offset)
	end
	local held = if declared then length else size - offset
	local channels, blockAlign, bits = layout.channels, layout.blockAlign, layout.bits
	if channels < 1 or layout.sampleRate < 1 or bits < 8 or bits % 8 ~= 0 or blockAlign ~= channels * bits / 8 then
		return nil, "the WAVE format chunk describes no usable sample layout"
	end
	local frames = held // blockAlign
	local loudness, unreadable = wavLoudness(data, offset, frames * channels, layout)
	if loudness == nil then return nil, unreadable end
	return {
		format = "wav",
		sampleRate = layout.sampleRate,
		channels = channels,
		frames = frames,
		bitDepth = bits,
		loudness = loudness,
		skippedBytes = held % blockAlign,
		lengthDeclared = declared,
	},
		""
end

local MPEG_1_BITRATES: { { number } } = {
	{ 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448 },
	{ 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384 },
	{ 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 },
}
local MPEG_2_BITRATES: { { number } } = {
	{ 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256 },
	{ 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 },
}
local MPEG_RATES: { [number]: { number } } = {
	[3] = { 44100, 48000, 32000 },
	[2] = { 22050, 24000, 16000 },
	[0] = { 11025, 12000, 8000 },
}

type Frame = { length: number, samples: number, sampleRate: number, channels: number, sideInfo: number }

local function mpegFrame(data: buffer, offset: number, size: number): Frame?
	if offset + 4 > size or buffer.readu8(data, offset) ~= 0xFF then return nil end
	local b2, b3 = buffer.readu8(data, offset + 1), buffer.readu8(data, offset + 2)
	local version, layer = bit32.extract(b2, 3, 2), 4 - bit32.extract(b2, 1, 2)
	local bitrateIndex, rateIndex = bit32.rshift(b3, 4), bit32.extract(b3, 2, 2)
	local rates = MPEG_RATES[version]
	if b2 < 0xE0 or rates == nil or layer == 4 or bitrateIndex == 0 or bitrateIndex == 15 or rateIndex == 3 then
		return nil
	end
	local first = version == 3
	local padding = bit32.extract(b3, 1)
	local mono = bit32.rshift(buffer.readu8(data, offset + 3), 6) == 3
	local bitrate = 1000 * (if first then MPEG_1_BITRATES[layer] else MPEG_2_BITRATES[math.min(layer, 2)])[bitrateIndex]
	local sampleRate = rates[rateIndex + 1]
	local samples = if layer == 1 then 384 elseif layer == 2 or first then 1152 else 576
	local length = if layer == 1
		then (12 * bitrate // sampleRate + padding) * 4
		else samples // 8 * bitrate // sampleRate + padding
	local checksum = if bit32.btest(b2, 1) then 0 else 2
	local sideInfo = if layer ~= 3 then 0 elseif first then (if mono then 17 else 32) else (if mono then 9 else 17)
	return {
		length = length,
		samples = samples,
		sampleRate = sampleRate,
		channels = if mono then 1 else 2,
		sideInfo = sideInfo + checksum,
	}
end

local function declaredFrames(bytes: string, data: buffer, start: number, sideInfo: number): (boolean, number?)
	local marker = start + 4 + sideInfo
	local name = string.sub(bytes, marker + 1, marker + 4)
	local at, counted = start + 50, start + 54 <= #bytes
	if name == "Xing" or name == "Info" then
		at = marker + 8
		counted = marker + 12 <= #bytes and bit32.btest(buffer.readu8(data, marker + 7), 1)
	elseif string.sub(bytes, start + 37, start + 40) ~= "VBRI" then
		return false, nil
	end
	return true, if counted then bit32.byteswap(buffer.readu32(data, at)) else nil
end

local function mp3(bytes: string): (Stream?, string)
	local data = buffer.fromstring(bytes)
	local size = #bytes
	local offset = 0
	if string.sub(bytes, 1, 3) == "ID3" and size >= 10 then
		local tag = 0
		for index = 6, 9 do
			local part = buffer.readu8(data, index)
			if part >= 128 then return nil, "the ID3 tag size is malformed" end
			tag = tag * 128 + part
		end
		offset = 10 + tag + (if bit32.btest(buffer.readu8(data, 5), 0x10) then 10 else 0)
	end
	if size >= 128 and string.sub(bytes, size - 127, size - 125) == "TAG" then
		size -= 128
	end
	local sampleRate, channels = 0, 0
	local frames, samples, skipped = 0, 0, 0
	local declared: number? = nil
	while offset + 4 <= size do
		local frame = mpegFrame(data, offset, size)
		local following = if frame then offset + frame.length else 0
		if
			frame == nil
			or (sampleRate ~= 0 and frame.sampleRate ~= sampleRate)
			or following > size
			or (following + 4 <= size and mpegFrame(data, following, size) == nil)
		then
			offset += 1
			skipped += 1
			continue
		end
		local isHeader = false
		if sampleRate == 0 then
			isHeader, declared = declaredFrames(bytes, data, offset, frame.sideInfo)
		end
		if not isHeader then
			frames += 1
			samples += frame.samples
		end
		sampleRate, channels = frame.sampleRate, frame.channels
		offset = following
	end
	if sampleRate == 0 or frames == 0 then return nil, "the file holds no MPEG audio frame" end
	if declared ~= nil and declared > frames + 1 then
		return nil, ("the MPEG header frame declares %d frames and the file holds %d"):format(declared, frames)
	end
	return {
		format = "mp3",
		sampleRate = sampleRate,
		channels = channels,
		frames = samples,
		skippedBytes = skipped + math.max(size - offset, 0),
		lengthDeclared = declared ~= nil,
	},
		""
end

local OGG_CRC: { number } = table.create(256, 0)
for value = 0, 255 do
	local remainder = bit32.lshift(value, 24)
	for _ = 1, 8 do
		local shifted = bit32.lshift(remainder, 1)
		remainder = if bit32.btest(remainder, 0x80000000) then bit32.bxor(shifted, 0x04C11DB7) else shifted
	end
	OGG_CRC[value + 1] = remainder
end

local O1, O2, O3 = table.create(256, 0), table.create(256, 0), table.create(256, 0)
for index = 1, 256 do
	O1[index] = bit32.bxor(bit32.lshift(OGG_CRC[index], 8), OGG_CRC[bit32.rshift(OGG_CRC[index], 24) + 1])
	O2[index] = bit32.bxor(bit32.lshift(O1[index], 8), OGG_CRC[bit32.rshift(O1[index], 24) + 1])
	O3[index] = bit32.bxor(bit32.lshift(O2[index], 8), OGG_CRC[bit32.rshift(O2[index], 24) + 1])
end

local function oggWord(remainder: number): number
	return bit32.bxor(
		O3[bit32.rshift(remainder, 24) + 1],
		O2[bit32.band(bit32.rshift(remainder, 16), 0xFF) + 1],
		O1[bit32.band(bit32.rshift(remainder, 8), 0xFF) + 1],
		OGG_CRC[bit32.band(remainder, 0xFF) + 1]
	)
end

local function oggSpan(data: buffer, remainder: number, first: number, stop: number): number
	local offset = first
	while offset + 4 <= stop do
		remainder = oggWord(bit32.bxor(remainder, bit32.byteswap(buffer.readu32(data, offset))))
		offset += 4
	end
	for tail = offset, stop - 1 do
		local byte = buffer.readu8(data, tail)
		remainder = bit32.bxor(bit32.lshift(remainder, 8), OGG_CRC[bit32.bxor(bit32.rshift(remainder, 24), byte) + 1])
	end
	return remainder
end

local function oggChecksum(data: buffer, first: number, last: number): number
	return oggSpan(data, oggWord(oggSpan(data, 0, first, first + 22)), first + 26, last + 1)
end

local function ogg(bytes: string): (Stream?, string)
	local data = buffer.fromstring(bytes)
	local size = #bytes
	local offset = 0
	local serial: number? = nil
	local sampleRate, channels = 0, 0
	local granule = 0
	local sequence = 0
	local ended = false
	while offset + 27 <= size do
		if string.sub(bytes, offset + 1, offset + 4) ~= "OggS" or buffer.readu8(data, offset + 4) ~= 0 then
			return nil, ("the Ogg stream has no page at byte %d"):format(offset)
		end
		local low, high = buffer.readu32(data, offset + 6), buffer.readu32(data, offset + 10)
		local pageSerial = buffer.readu32(data, offset + 14)
		local segments = buffer.readu8(data, offset + 26)
		if offset + 27 + segments > size then return nil, "the last Ogg page is truncated" end
		local body = 0
		for index = 0, segments - 1 do
			body += buffer.readu8(data, offset + 27 + index)
		end
		local payload = offset + 27 + segments
		if payload + body > size then return nil, "the last Ogg page is truncated" end
		if oggChecksum(data, offset, payload + body - 1) ~= buffer.readu32(data, offset + 22) then
			return nil, ("the Ogg page at byte %d does not match its checksum"):format(offset)
		end
		local pageSequence = buffer.readu32(data, offset + 18)
		if serial == nil then
			if body < 30 or string.sub(bytes, payload + 1, payload + 7) ~= "\1vorbis" then
				return nil, "the Ogg stream does not open with a Vorbis identification header"
			end
			serial = pageSerial
			channels = buffer.readu8(data, payload + 11)
			sampleRate = buffer.readu32(data, payload + 12)
		elseif pageSerial ~= serial then
			return nil, "the Ogg file holds more than one stream"
		elseif ended then
			return nil, ("the Ogg stream continues at byte %d after its end"):format(offset)
		elseif pageSequence ~= sequence + 1 then
			return nil, ("the Ogg stream goes from page %d to page %d"):format(sequence, pageSequence)
		end
		sequence = pageSequence
		ended = bit32.btest(buffer.readu8(data, offset + 5), 4)
		if not (low == 0xFFFFFFFF and high == 0xFFFFFFFF) then
			if high >= 0x200000 then return nil, "the Ogg granule position is out of range" end
			granule = high * 4294967296 + low
		end
		offset = payload + body
	end
	if sampleRate < 1 or channels < 1 then return nil, "the Ogg stream names no sample rate or channel count" end
	if not ended then return nil, "the Ogg stream stops before its last page" end
	return {
		format = "ogg",
		sampleRate = sampleRate,
		channels = channels,
		frames = granule,
		skippedBytes = size - offset,
		lengthDeclared = true,
	},
		""
end

local function measure(config: Config, bytes: string): Result
	if type(bytes) ~= "string" or #bytes < 12 then
		return { ok = false, reason = "the file is too short to be WAV, MP3 or Ogg audio" }
	end
	local magic = string.sub(bytes, 1, 4)
	local tagged = string.sub(bytes, 1, 3) == "ID3"
	local synced = string.byte(bytes, 1) == 0xFF and string.byte(bytes, 2) >= 0xE0
	local parse = if magic == "RIFF" then wav elseif magic == "OggS" then ogg elseif tagged or synced then mp3 else nil
	if parse == nil then return { ok = false, reason = "the file does not open as WAV, MP3 or Ogg audio" } end
	local stream, reason = parse(bytes)
	if stream == nil then return { ok = false, reason = reason } end
	local unmeasured: { string } = {}
	if stream.loudness == nil then table.insert(unmeasured, "loudness") end
	if not stream.lengthDeclared then table.insert(unmeasured, "length") end
	return {
		ok = true,
		measurement = {
			format = stream.format,
			mediaType = MEDIA_TYPES[stream.format],
			digest = config.digest(bytes),
			byteCount = #bytes,
			sampleRate = stream.sampleRate,
			channels = stream.channels,
			frames = stream.frames,
			durationSeconds = rounded(stream.frames / stream.sampleRate),
			bitDepth = stream.bitDepth,
			loudness = stream.loudness,
			skippedBytes = stream.skippedBytes,
			unmeasured = unmeasured,
		},
	}
end

local function artifact(id: string, locator: string, measurement: Measurement, semanticId: string?): Generate.Artifact
	local metadata: { [string]: string } = {
		format = measurement.format,
		sampleRate = tostring(measurement.sampleRate),
		channels = tostring(measurement.channels),
		frames = tostring(measurement.frames),
		durationSeconds = string.format("%.6f", measurement.durationSeconds),
	}
	if measurement.bitDepth then metadata.bitDepth = tostring(measurement.bitDepth) end
	local loudness = measurement.loudness
	if loudness then
		metadata.peakDbfs = string.format("%.2f", loudness.peakDbfs)
		metadata.rmsDbfs = string.format("%.2f", loudness.rmsDbfs)
		metadata.fullScaleSamples = tostring(loudness.fullScaleSamples)
	end
	return {
		id = id,
		digest = measurement.digest,
		digestAlgorithm = "sha256",
		mediaType = measurement.mediaType,
		byteCount = measurement.byteCount,
		locator = locator,
		semanticId = semanticId,
		metadata = metadata,
	}
end

return table.freeze {
	MEDIA_TYPES = table.freeze(table.clone(MEDIA_TYPES)),
	SILENCE_DBFS = SILENCE_DBFS,
	measure = measure,
	artifact = artifact,
}
