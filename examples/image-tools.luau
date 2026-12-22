--!strict

local Image = require "../src/image"

local measure: Image.MeasureConfig = {
	digest = function(bytes: string): string
		return string.format("%08x", #bytes)
	end,
	bounds = { minShortSide = 32, maxLongSide = 2048 },
}

local saved = Image.png.encodeRgba(64, 64, function(x: number, y: number): Image.Rgba
	return { r = x * 4, g = y * 4, b = 96, a = 255 }
end)
local measured = Image.measure.measure(measure, saved)
assert(measured.ok, "a 64 square PNG sits inside the declared envelope")
local artifact =
	Image.measure.artifact(measure, "example.wall.surface.original.v1", "art/wall.png", measured.measurement)
local cut = Image.measure.measure(measure, string.sub(saved, 1, 200))
assert(not cut.ok, "a file that was cut short is refused, even though its header still gives a size")
assert(artifact.metadata.minShortSide == "32", "the artifact records the envelope it was judged against")

local packet = Image.review.stage(Image.review.DEFAULT_CONFIG, {
	packetId = "example.wall-surface.v1/review",
	candidateId = "example.wall.surface",
	revision = 1,
	producer = "example-author",
	candidateArtifactId = artifact.id,
	evidence = { { artifactId = artifact.id, view = "artifact", role = "capture" } },
	rubric = { id = "example-surface", fingerprint = "example-surface-rubric-v1" },
	requestedViews = { "artifact" },
	captureEnvironment = { host = "example-image" },
}, { artifact })
assert(packet.ok, "the packet binds one candidate and the evidence staged beside it")

local unblinded = Image.review.stage(Image.review.DEFAULT_CONFIG, {
	packetId = "example.wall-surface.v1/review",
	candidateId = "example.wall.surface",
	revision = 1,
	producer = "example-author",
	candidateArtifactId = artifact.id,
	evidence = { { artifactId = artifact.id, view = "artifact", role = "capture" } },
	rubric = { id = "example-surface", fingerprint = "example-surface-rubric-v1" },
	requestedViews = { "artifact" },
	captureEnvironment = { host = "example-image", producer = "example-author" },
}, { artifact })
assert(not unblinded.ok, "a capture environment naming the producer unblinds the reviewer")

print "image tools example: measured one artifact and staged its blind review"
