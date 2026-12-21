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
}

local MEDIA_TYPES: { [string]: string } = { wav = "audio/wav", mp3 = "audio/mpeg", ogg = "audio/ogg" }
local SILENCE_DBFS = -120
local WAVE_PCM = 1
local WAVE_FLOAT = 3
local WAVE_EXTENSIBLE = 0xFFFE

local function rounded(value: number): number
	return math.floor(value * 1000000 + 0.5) / 1000000
end

local function decibels(amplitude: number): number
	if amplitude <= 0 then
		return SILENCE_DBFS
	end
	return math.max(SILENCE_DBFS, math.floor(20 * math.log10(amplitude) * 100 + 0.5) / 100)
end

local function sampleReader(data: buffer, formatTag: number, bits: number): ((offset: number) -> number)?
	if formatTag == WAVE_PCM then
		if bits == 8 then
			return function(offset: number): number
				return (buffer.readu8(data, offset) - 128) / 128
			end
		elseif bits == 16 then
			return function(offset: number): number
				return buffer.readi16(data, offset) / 32768
			end
		elseif bits == 24 then
			return function(offset: number): number
				local value = buffer.readu8(data, offset)
					+ buffer.readu8(data, offset + 1) * 256
					+ buffer.readi8(data, offset + 2) * 65536
				return value / 8388608
			end
		elseif bits == 32 then
			return function(offset: number): number
				return buffer.readi32(data, offset) / 2147483648
			end
		end
	elseif formatTag == WAVE_FLOAT then
		if bits == 32 then
			return function(offset: number): number
				return buffer.readf32(data, offset)
			end
		elseif bits == 64 then
			return function(offset: number): number
				return buffer.readf64(data, offset)
			end
		end
	end
	return nil
end

type Layout = { formatTag: number, channels: number, sampleRate: number, blockAlign: number, bits: number }
type Samples = { layout: Layout, offset: number, size: number }

local function wavSamples(bytes: string, data: buffer): (Samples?, string)
	local size = #bytes
	local layout: Layout? = nil
	local offset = 12
	while offset + 8 <= size do
		local id = string.sub(bytes, offset + 1, offset + 4)
		local length = buffer.readu32(data, offset + 4)
		local body = offset + 8
		if id == "fmt " then
			if length < 16 or body + 16 > size then
				return nil, "the WAVE format chunk is truncated"
			end
			local formatTag = buffer.readu16(data, body)
			if formatTag == WAVE_EXTENSIBLE then
				if length < 40 or body + 40 > size then
					return nil, "the WAVE extensible format chunk is truncated"
				end
				formatTag = buffer.readu16(data, body + 24)
			end
			layout = {
				formatTag = formatTag,
				channels = buffer.readu16(data, body + 2),
				sampleRate = buffer.readu32(data, body + 4),
				blockAlign = buffer.readu16(data, body + 12),
				bits = buffer.readu16(data, body + 14),
			}
		elseif id == "data" then
			if layout == nil then
				return nil, "the WAVE file has no format chunk before its data"
			end
			return { layout = layout, offset = body, size = math.min(length, size - body) }, ""
		end
		offset = body + length + length % 2
	end
	return nil, "the WAVE file has no data chunk"
end

local function wav(bytes: string): (Stream?, string)
	if #bytes < 12 or string.sub(bytes, 9, 12) ~= "WAVE" then
		return nil, "the RIFF file is not a WAVE file"
	end
	local data = buffer.fromstring(bytes)
	local samples, reason = wavSamples(bytes, data)
	if samples == nil then
		return nil, reason
	end
	local layout = samples.layout
	local formatTag, channels, sampleRate = layout.formatTag, layout.channels, layout.sampleRate
	local blockAlign, bits = layout.blockAlign, layout.bits
	local dataOffset, dataSize = samples.offset, samples.size
	if channels < 1 or sampleRate < 1 or bits < 8 or bits % 8 ~= 0 or blockAlign ~= channels * bits / 8 then
		return nil, "the WAVE format chunk describes no usable sample layout"
	end
	local read = sampleReader(data, formatTag, bits)
	if read == nil then
		return nil, ("the WAVE sample format %d at %d bits is not PCM or IEEE float"):format(formatTag, bits)
	end
	local frames = dataSize // blockAlign
	local width = bits // 8
	local scale = 2 ^ (bits - 1)
	local limit = if formatTag == WAVE_PCM then (scale - 1) / scale else 1
	local peak, sum, fullScale = 0, 0, 0
	for index = 0, frames * channels - 1 do
		local value = math.abs(read(dataOffset + index * width))
		if value ~= value or value == math.huge then
			return nil, ("the WAVE float sample %d is not a finite number"):format(index)
		end
		if value > peak then
			peak = value
		end
		if value >= limit then
			fullScale += 1
		end
		sum += value * value
	end
	local count = frames * channels
	local rms = if count > 0 then math.sqrt(sum / count) else 0
	return {
		format = "wav",
		sampleRate = sampleRate,
		channels = channels,
		frames = frames,
		bitDepth = bits,
		loudness = {
			peak = rounded(peak),
			rms = rounded(rms),
			peakDbfs = decibels(peak),
			rmsDbfs = decibels(rms),
			fullScaleSamples = fullScale,
		},
		skippedBytes = 0,
	},
		""
end

local MPEG_BITRATES: { [string]: { number } } = {
	v1l1 = { 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448 },
	v1l2 = { 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384 },
	v1l3 = { 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 },
	v2l1 = { 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256 },
	v2l23 = { 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 },
}
local MPEG_RATES: { [number]: { number } } = {
	[3] = { 44100, 48000, 32000 },
	[2] = { 22050, 24000, 16000 },
	[0] = { 11025, 12000, 8000 },
}

type MpegFrame = { length: number, samples: number, sampleRate: number, channels: number, sideInfo: number }

local function mpegFrame(data: buffer, offset: number, size: number): MpegFrame?
	if offset + 4 > size then
		return nil
	end
	local b1, b2, b3, b4 =
		buffer.readu8(data, offset),
		buffer.readu8(data, offset + 1),
		buffer.readu8(data, offset + 2),
		buffer.readu8(data, offset + 3)
	if b1 ~= 0xFF or bit32.band(b2, 0xE0) ~= 0xE0 then
		return nil
	end
	local version = bit32.band(bit32.rshift(b2, 3), 3)
	local layerBits = bit32.band(bit32.rshift(b2, 1), 3)
	local bitrateIndex = bit32.rshift(b3, 4)
	local rateIndex = bit32.band(bit32.rshift(b3, 2), 3)
	local padding = bit32.band(bit32.rshift(b3, 1), 1)
	local mono = bit32.rshift(b4, 6) == 3
	local rates = MPEG_RATES[version]
	if rates == nil or layerBits == 0 or bitrateIndex == 0 or bitrateIndex == 15 or rateIndex == 3 then
		return nil
	end
	local layer = 4 - layerBits
	local first = version == 3
	local bitrates = if first
		then (if layer == 1 then MPEG_BITRATES.v1l1 elseif layer == 2 then MPEG_BITRATES.v1l2 else MPEG_BITRATES.v1l3)
		else (if layer == 1 then MPEG_BITRATES.v2l1 else MPEG_BITRATES.v2l23)
	local bitrate = bitrates[bitrateIndex] * 1000
	local sampleRate = rates[rateIndex + 1]
	local samples = if layer == 1 then 384 elseif layer == 2 or first then 1152 else 576
	local length = if layer == 1
		then (12 * bitrate // sampleRate + padding) * 4
		else samples // 8 * bitrate // sampleRate + padding
	if length < 4 then
		return nil
	end
	local protected = bit32.band(b2, 1) == 0
	local sideInfo = (if layer ~= 3 then 0 elseif first then (if mono then 17 else 32) else (if mono then 9 else 17))
		+ (if protected then 2 else 0)
	return {
		length = length,
		samples = samples,
		sampleRate = sampleRate,
		channels = if mono then 1 else 2,
		sideInfo = sideInfo,
	}
end

local function mp3(bytes: string): (Stream?, string)
	local data = buffer.fromstring(bytes)
	local size = #bytes
	local offset = 0
	if string.sub(bytes, 1, 3) == "ID3" and size >= 10 then
		local tag = 0
		for index = 6, 9 do
			local part = buffer.readu8(data, index)
			if part >= 128 then
				return nil, "the ID3 tag size is malformed"
			end
			tag = tag * 128 + part
		end
		offset = 10 + tag + (if bit32.band(buffer.readu8(data, 5), 0x10) ~= 0 then 10 else 0)
	end
	if size >= 128 and string.sub(bytes, size - 127, size - 125) == "TAG" then
		size -= 128
	end
	local sampleRate, channels = 0, 0
	local frames, samples, skipped = 0, 0, 0
	while offset + 4 <= size do
		local frame = mpegFrame(data, offset, size)
		local accepted = false
		if frame and (sampleRate == 0 or frame.sampleRate == sampleRate) then
			local following = offset + frame.length
			accepted = following <= size and (following + 4 > size or mpegFrame(data, following, size) ~= nil)
		end
		if frame == nil or not accepted then
			offset += 1
			skipped += 1
			continue
		end
		local opening = sampleRate == 0
		sampleRate, channels = frame.sampleRate, frame.channels
		offset += frame.length
		if opening then
			local start = offset - frame.length
			local marker = start + 4 + frame.sideInfo
			local name = string.sub(bytes, marker + 1, marker + 4)
			if name == "Xing" or name == "Info" or string.sub(bytes, start + 37, start + 40) == "VBRI" then
				continue
			end
		end
		frames += 1
		samples += frame.samples
	end
	if sampleRate == 0 or frames == 0 then
		return nil, "the file holds no MPEG audio frame"
	end
	return {
		format = "mp3",
		sampleRate = sampleRate,
		channels = channels,
		frames = samples,
		skippedBytes = skipped + math.max(size - offset, 0),
	},
		""
end

local function ogg(bytes: string): (Stream?, string)
	local data = buffer.fromstring(bytes)
	local size = #bytes
	local offset = 0
	local serial: number? = nil
	local sampleRate, channels = 0, 0
	local granule = 0
	local pages = 0
	while offset + 27 <= size do
		if string.sub(bytes, offset + 1, offset + 4) ~= "OggS" or buffer.readu8(data, offset + 4) ~= 0 then
			return nil, ("the Ogg stream has no page at byte %d"):format(offset)
		end
		local low, high = buffer.readu32(data, offset + 6), buffer.readu32(data, offset + 10)
		local pageSerial = buffer.readu32(data, offset + 14)
		local segments = buffer.readu8(data, offset + 26)
		if offset + 27 + segments > size then
			return nil, "the last Ogg page is truncated"
		end
		local body = 0
		for index = 0, segments - 1 do
			body += buffer.readu8(data, offset + 27 + index)
		end
		local payload = offset + 27 + segments
		if payload + body > size then
			return nil, "the last Ogg page is truncated"
		end
		if pages == 0 then
			if body < 30 or string.sub(bytes, payload + 1, payload + 7) ~= "\1vorbis" then
				return nil, "the Ogg stream does not open with a Vorbis identification header"
			end
			serial = pageSerial
			channels = buffer.readu8(data, payload + 11)
			sampleRate = buffer.readu32(data, payload + 12)
		elseif pageSerial ~= serial then
			return nil, "the Ogg file holds more than one stream"
		end
		if not (low == 0xFFFFFFFF and high == 0xFFFFFFFF) then
			if high >= 0x200000 then
				return nil, "the Ogg granule position is out of range"
			end
			granule = high * 4294967296 + low
		end
		pages += 1
		offset = payload + body
	end
	if sampleRate < 1 or channels < 1 then
		return nil, "the Ogg stream names no sample rate or channel count"
	end
	return {
		format = "ogg",
		sampleRate = sampleRate,
		channels = channels,
		frames = granule,
		skippedBytes = size - offset,
	},
		""
end

local function measure(config: Config, bytes: string): Result
	if type(bytes) ~= "string" or #bytes < 12 then
		return { ok = false, reason = "the file is too short to be WAV, MP3 or Ogg audio" }
	end
	local stream: Stream?, reason: string = nil, ""
	local magic = string.sub(bytes, 1, 4)
	if magic == "RIFF" then
		stream, reason = wav(bytes)
	elseif magic == "OggS" then
		stream, reason = ogg(bytes)
	elseif string.sub(bytes, 1, 3) == "ID3" or (string.byte(bytes, 1) == 0xFF and string.byte(bytes, 2) >= 0xE0) then
		stream, reason = mp3(bytes)
	else
		return { ok = false, reason = "the file does not open as WAV, MP3 or Ogg audio" }
	end
	if stream == nil then
		return { ok = false, reason = reason }
	end
	local unmeasured: { string } = {}
	if stream.loudness == nil then
		table.insert(unmeasured, "loudness")
	end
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
	if measurement.bitDepth then
		metadata.bitDepth = tostring(measurement.bitDepth)
	end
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
