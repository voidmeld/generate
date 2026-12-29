--!strict
local Fixture = require "./fixtures/image-codec"
local Briefs = require "./fixtures/briefs"
local Generate = require "../src/core"
local Image = require "../src/image"
local Measure = require "../src/image/measure"
local Review = require "../src/image/review"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local expectShape = Briefs.expectShape
local MEASURE: Image.MeasureConfig = { digest = Fixture.digest, bounds = { minShortSide = 896, maxLongSide = 2048 } }
local chunk = Fixture.chunk

local function header(width: number, height: number): string
	return "\137PNG\r\n\26\n" .. chunk("IHDR", string.pack(">I4I4BBBBB", width, height, 8, 6, 0, 0, 0))
end

local function png(width: number, height: number, fill: string): string
	return header(width, height) .. chunk("IDAT", fill) .. chunk("IEND", "")
end

describe("Image.measure", function()
	local RAW = "art/reference/fixture/raw-atlas.png"
	local SILHOUETTE = "art/reference/fixture/silhouette.png"

	local function harness(files: { [string]: string }): { exists: (string) -> boolean, read: (string) -> string }
		return {
			exists = function(path) return files[path] ~= nil end,
			read = function(path) return assert(files[path], "read of a missing path") end,
		}
	end

	local function surface(id: string, path: string): Image.MeasureEvidence
		return { id = id, view = id, role = "capture", path = path }
	end

	it(
		"reads the saved PNG dimensions from the IHDR chunk",
		function() expect({ Measure.pngDimensions(png(1254, 1080, "x")) }):toEqual { 1254, 1080, "" } end
	)

	it("names bytes without a PNG signature or an IHDR chunk rather than measuring them", function()
		local _, _, noSignature = Measure.pngDimensions(string.rep("q", 64))
		expect(noSignature):toContain "PNG signature"
		local wrongChunk = "\137PNG\r\n\26\n" .. string.pack(">I4", 13) .. "IDAT" .. string.rep("\0", 8)
		local _, _, noHeader = Measure.pngDimensions(wrongChunk)
		expect(noHeader):toContain "IHDR"
	end)

	it("holds a PNG outside the consumer's declared band on either side", function()
		local wide: Image.MeasureConfig =
			{ digest = Fixture.digest, bounds = { minShortSide = 64, maxLongSide = 4096 } }
		local function fits(config: Image.MeasureConfig, width: number, height: number): boolean
			return Measure.measure(config, png(width, height, "x")).ok
		end
		expect({ fits(MEASURE, 895, 1254), fits(MEASURE, 1254, 2049) }):toEqual { false, false }
		expect({ fits(MEASURE, 896, 2048), fits(wide, 895, 1254) }):toEqual { true, true }
	end)

	it("refuses a PNG that was cut or changed after it was written", function()
		local whole = png(1024, 1024, "pixels")
		expect(Measure.measure(MEASURE, whole).ok):toBe(true)
		local cases = {
			{ string.sub(whole, 1, 24), "chunk IHDR declares 13 bytes the file does not carry" },
			{ string.sub(whole, 1, -13), "stops before its IEND chunk" },
			{ string.sub(whole, 1, -18), "bytes the file does not carry" },
			{ (string.gsub(whole, "pixels", "pixelz")), "chunk IDAT at byte 33 does not match" },
			{ (string.gsub(whole, "\8\6\0", "\8\2\0")), "chunk IHDR at byte 8 does not match" },
			{ header(1024, 1024) .. chunk("IEND", ""), "no IDAT chunk" },
		}
		for _, case in cases do
			local outcome = Measure.measure(MEASURE, case[1])
			expect(if outcome.ok then "" else outcome.diagnostic):toContain(case[2])
		end
	end)

	it("carries every measured number and the declared envelope onto the artifact it emits", function()
		local outcome = Measure.measure(MEASURE, png(1024, 1536, "fill"))
		assert(outcome.ok == true, "the PNG was not measured")
		local measurement = outcome.measurement
		local artifact = Measure.artifact(MEASURE, "raw-atlas", RAW, measurement)
		expectShape(artifact, {
			digest = measurement.digest,
			digestAlgorithm = "sha256",
			mediaType = Measure.MEDIA_TYPE,
			locator = RAW,
			metadata = { width = "1024", height = "1536", minShortSide = "896", maxLongSide = "2048" },
		})
	end)

	it("emits one evidence artifact per declared surface", function()
		local deps = harness { [RAW] = png(1254, 1254, "raw"), [SILHOUETTE] = png(1254, 1254, "sil") }
		local surfaces = { surface("raw-atlas", RAW), surface("silhouette", SILHOUETTE) }
		local outcome = Measure.runStage(MEASURE, deps, surfaces)
		assert(outcome.status == "returned", "the stage was rejected")
		local artifacts = assert(outcome.output.artifacts)
		expect(#artifacts):toBe(2)
		expect(artifacts[1].id):toBe "raw-atlas"
		expect(artifacts[1].digest).never:toBe(artifacts[2].digest)
	end)

	it("rejects a missing or unmeasurable surface rather than thinning the evidence set", function()
		local function rejects(says: string, files: { [string]: string }, ...: Image.MeasureEvidence)
			local outcome = Measure.runStage(MEASURE, harness(files), { ... })
			assert(outcome.status == "rejected", "the stage was not rejected")
			expect(outcome.detail):toContain(says)
		end
		rejects("does not exist", {}, surface("raw-atlas", RAW))
		rejects("short side must be at least 896", { [RAW] = png(320, 320, "tiny") }, surface("raw-atlas", RAW))
		rejects("no evidence surface", {})
	end)
end)

describe("Image.review", function()
	local function artifact(id: string, digest: string): Generate.Artifact
		return { id = id, digest = digest, digestAlgorithm = "sha256", mediaType = "image/png", metadata = {} }
	end

	local CANDIDATE = artifact("candidate", string.rep("0e6b72cf", 8))
	local RAW = artifact("raw-atlas", string.rep("2b8d1a60", 8))
	local SILHOUETTE = artifact("silhouette", string.rep("91cc37de", 8))
	local ARTIFACTS = { CANDIDATE, RAW, SILHOUETTE }

	local function staging(change: ((Image.ReviewRequest) -> ())?): Image.ReviewRequest
		local request: Image.ReviewRequest = {
			packetId = "spec.surface.v1/packet",
			candidateId = "spec.surface.reference",
			revision = 18,
			producer = "producer-worker",
			candidateArtifactId = CANDIDATE.id,
			evidence = {
				{ artifactId = RAW.id, view = "raw-atlas", role = "capture" },
				{ artifactId = SILHOUETTE.id, view = "silhouette", role = "capture" },
			},
			rubric = { id = "docs/review.md", fingerprint = string.rep("d6ee7295", 8) },
			requestedViews = { "raw-atlas", "silhouette" },
			captureEnvironment = { host = "spec-image", runtime = "lute" },
		}
		if change then change(request) end
		return request
	end

	local function refuses(says: string, change: (Image.ReviewRequest) -> ())
		local outcome = Review.stage(Review.DEFAULT_CONFIG, staging(change), ARTIFACTS)
		expect(if outcome.ok then "" else outcome.diagnostic):toContain(says)
	end

	it("stages a packet binding the exact candidate revision and its evidence", function()
		local outcome = Review.stage(Review.DEFAULT_CONFIG, staging(), ARTIFACTS)
		assert(outcome.ok == true, "the packet was not staged")
		local draft = outcome.draft
		expect({ #draft.candidate.artifacts, #draft.evidence }):toEqual { 1, 2 }
		expectShape(draft, {
			candidate = { revision = 18, producer = "producer-worker", artifacts = { { digest = CANDIDATE.digest } } },
			evidence = { { digest = RAW.digest } },
			captureEnvironment = { adapter = Review.DEFAULT_ADAPTER },
		})
	end)

	it("refuses a capture environment that names the producer, the prompt, or a prior verdict", function()
		for _, key in { "producer", "prompt", "briefId", "verdict", "reviewer" } do
			refuses("unblinds the reviewer", function(request) request.captureEnvironment[key] = "leaked" end)
		end
	end)

	it("refuses a requested view with no evidence and evidence for a view never requested", function()
		refuses("with no evidence bound to it", function(request) table.insert(request.requestedViews, "coverage") end)
		refuses("never requested", function(request) request.requestedViews = { "raw-atlas" } end)
	end)

	it("refuses a packet with no candidate, no evidence, no view, or no rubric fingerprint", function()
		refuses("names missing candidate missing", function(request) request.candidateArtifactId = "missing" end)
		refuses("stages no evidence", function(request)
			request.evidence = {}
			request.requestedViews = { "raw-atlas" }
		end)
		refuses("requests no view", function(request) request.requestedViews = {} end)
		refuses("pins no rubric fingerprint", function(request) request.rubric.fingerprint = "" end)
	end)

	it("stages zero decisions so review continuation owns the later reviewer act", function()
		local outcome = Review.runStage(Review.DEFAULT_CONFIG, staging(), ARTIFACTS)
		assert(outcome.status == "returned", "the review was rejected")
		expect(#assert(outcome.output.decisions)):toBe(0)
		local bare = staging(function(request) request.evidence = {} end)
		expect(Review.runStage(Review.DEFAULT_CONFIG, bare, ARTIFACTS).status):toBe "rejected"
	end)
end)

return nil
