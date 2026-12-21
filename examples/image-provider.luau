--!strict

local crypto = require "@lute/crypto"
local Image = require "../src/image"

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

local calls = 0
local function fakeProvider(request: Image.ProviderRequest): Image.ProviderReply
	calls += 1
	return {
		bytes = Image.png.encodeRgba(request.width, request.height, function(x: number, y: number): Image.Rgba
			return { r = 40 + x * 6, g = 90 + y * 4, b = 60, a = 255 }
		end),
		mediaType = Image.provider.MEDIA_TYPE,
		provider = request.provider,
		model = request.model,
		seed = "7",
		costMicros = 900,
	}
end

local generated = Image.provider.run({
	generate = fakeProvider,
	digest = sha256,
	bounds = { minShortSide = 16, maxLongSide = 64 },
	tool = "example-image-adapter",
	toolVersion = "1.0.0",
}, {
	artifactId = "example.crate.original.v1",
	locator = "art/crate-original.png",
	semanticId = "example.crate",
	request = {
		provider = "example-images",
		model = "still",
		prompt = "a wooden crate on a stone floor",
		width = 32,
		height = 32,
	},
	rights = {
		source = { state = "known", value = "generated:example-image-adapter" },
		owner = { state = "known", value = "example-studio" },
	},
})
assert(generated.ok, "the provider run was refused")
assert(calls == 1, "the provider is called exactly once")
assert(generated.artifact.digest == sha256(generated.bytes), "the artifact binds the exact bytes")
assert(generated.derivation.rights.source.state == "known", "the stated rights reach the derivation")
assert(generated.derivation.rights.license.state == "unknown", "a right nobody stated stays unknown")

local config: Image.DeliverConfig = { codec = Image.png, digest = sha256 }
local delivered = Image.deliver.run(config, generated.bytes, 16, 16)
assert(delivered.ok, "the original did not decode")
assert(delivered.resampled and delivered.postFacts.width == 16, "the image ships at its declared size")
assert(delivered.parameters.filterWidth == "area", "a reduction uses the area filter")
assert(delivered.sha256.pre == generated.artifact.digest, "delivery records the digest it started from")
local again = Image.deliver.run(config, generated.bytes, 16, 16)
assert(again.ok and again.bytes == delivered.bytes, "the same input and size give the same bytes")

local sheet = Image.sheet({ codec = Image.png, digest = sha256, height = 16 }, {
	{ role = "candidate", bytes = delivered.bytes },
	{ role = "current" },
	{ role = "original", bytes = generated.bytes },
})
assert(sheet.ok, "the sheet was refused")
assert(#sheet.panels == 3 and sheet.panels[2].empty, "a role without bytes is an empty square")
assert(sheet.panels[1].sha256 == delivered.sha256.post, "each placement binds its source bytes")

local refused = Image.provider.run({
	generate = fakeProvider,
	digest = sha256,
	bounds = { minShortSide = 16, maxLongSide = 64 },
	tool = "example-image-adapter",
	toolVersion = "1.0.0",
}, {
	artifactId = "example.crate.original.v2",
	locator = "art/crate-original.png",
	request = {
		provider = "example-images",
		model = "still",
		prompt = "a wooden crate",
		width = 32,
		height = 32,
		parameters = { apiKey = "never-here" },
	},
})
assert(not refused.ok and refused.stage == "request", "a secret-shaped parameter is refused before the call")
assert(calls == 1, "a refused request never reaches the provider")

print "image provider example: one provider call, a deterministic delivery and a three-panel review sheet"
