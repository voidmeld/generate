--!strict

local Generate = require "../src/core"
local Studio = require "../src/studio"

local brief = Generate.brief {
	id = "example.house.v1",
	kind = "rigid-mesh",
	intent = { role = "A timber house with a thatched roof", style = "painted low-poly" },
	constraints = { size = { 16, 8, 12 }, triangles = 2000 },
	review = { rubric = "mesh", rubricFingerprint = "mesh-rubric-v1", views = { "three-quarter" } },
	delivery = { semanticId = "example.house", target = "local" },
}
local plan = Generate.plan(brief, { { id = "studio", operation = "generate" } })

local call = assert((Studio.call(brief)))
assert(call.tool == "generate_mesh" and call.arguments.maxTriangles == 2000, "the brief decides the tool call")

local readbackScript = Studio.readback "generation-tag-1"
assert(string.find(readbackScript, "generation-tag-1", 1, true) ~= nil, "the readback finds the result by its tag")

local content = { mesh = "asset://mesh/example-house", texture = "asset://texture/example-house" }
local facts: Studio.Facts = {
	studioVersion = "0.750.0.7502041",
	path = "Workspace.House",
	className = "Model",
	size = { 9.94, 8, 8.76 },
	triangles = 1840,
	parts = {
		{ name = "house", className = "MeshPart", size = { 9.94, 8, 8.76 }, content = content },
	},
}
local job: Studio.Job = {
	artifactId = "example.house.v1.studio",
	semanticId = "example.house",
	digest = function(text: string): string return string.rep(string.format("%02x", #text % 256), 32) end,
	rights = { source = { state = "known", value = "generated:roblox-studio" } },
}

local accepted = Studio.accept(brief, call, facts, job)
assert(accepted.ok, "the readback was refused")
local artifact = accepted.artifact
assert(artifact.mediaType == Studio.MEDIA_TYPE, "the artifact is a Studio instance")

local tampered = table.clone(call)
tampered.arguments = table.clone(call.arguments)
tampered.arguments.maxTriangles = 9000
local changed = Studio.accept(brief, tampered, facts, job)
assert(not changed.ok and changed.stage == "call", "a call the brief did not make is refused")

local heavy = table.clone(facts)
heavy.triangles = 5000
local over = Studio.accept(brief, call, heavy, job)
assert(not over.ok and over.stage == "budget", "a result over the triangle budget is refused")

local reference: Generate.ArtifactRef = { id = artifact.id, digest = artifact.digest, digestAlgorithm = "sha256" }
local packet = Generate.reviewPacket({
	id = "example.house.v1/review",
	candidate = {
		candidateId = "example.house",
		revision = 1,
		producer = "example-author",
		artifacts = { reference },
	},
	evidence = {
		{
			id = artifact.id,
			digest = artifact.digest,
			digestAlgorithm = "sha256",
			view = "three-quarter",
			role = "capture",
		},
	},
	rubric = brief.review.rubric,
	requestedViews = { "three-quarter" },
	captureEnvironment = { studio = "0.750" },
}, {
	briefId = brief.id,
	briefFingerprint = Generate.briefFingerprint(brief),
	planFingerprint = plan.fingerprint,
	stageId = "studio",
})
local decision = Generate.reviewDecision {
	packetId = packet.id,
	packetFingerprint = packet.fingerprint,
	candidateFingerprint = packet.candidate.fingerprint,
	evidenceFingerprint = packet.evidenceFingerprint,
	rubric = packet.rubric,
	actor = "example-reviewer",
	role = "art-director",
	context = "independent",
	blind = true,
	certainty = "high",
	verdict = "approved",
	reasons = { "the house matches the brief" },
}

local receipt = Generate.receipt {
	id = "example.house.v1.run",
	brief = brief,
	plan = plan,
	host = "roblox-studio",
	environment = { studio = "0.750" },
	startedMicros = 0,
	durationMicros = 1,
	stages = {
		{
			id = "studio",
			operation = "generate",
			status = "returned",
			startedMicros = 0,
			durationMicros = 1,
			inputArtifacts = {},
			artifacts = { artifact },
			invocations = { assert(accepted.derivation.invocation) },
			reviewPacket = packet,
			decisions = { decision },
			derivations = { accepted.derivation },
			idempotencyKey = "example.house.v1.studio",
			costMicros = 0,
			metadata = {},
		},
	},
}
assert(receipt.status == "accepted", "an approved review bound to the artifact accepts the run")

local manifest = Generate.manifest(receipt, { artifact.id })
local resolved = Generate.needs.lookup(manifest, function(entry: Generate.DeliveryEntry): string?
	local mesh = entry.metadata["content.house.mesh"]
	return if type(mesh) == "string" then mesh else nil
end)
assert(resolved["example.house"] == "asset://mesh/example-house", "the manifest resolves the semantic ID")

print "studio generation example: call, readback, acceptance and an accepted receipt for one mesh"
