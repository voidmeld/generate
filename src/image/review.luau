--!strict

local Generate = require "../core"

local DEFAULT_ADAPTER = "generate.image.review-staging.v1"

local DEFAULT_UNBLINDING_KEYS: { string } =
	{ "producer", "prompt", "promptPath", "brief", "briefId", "verdict", "reviewer" }

export type Config = { adapter: string, unblindingKeys: { string } }

local DEFAULT_CONFIG: Config = { adapter = DEFAULT_ADAPTER, unblindingKeys = DEFAULT_UNBLINDING_KEYS }

export type Request = {
	packetId: string,
	candidateId: string,
	revision: number,
	producer: string,
	candidateArtifactId: string,
	evidence: { { artifactId: string, view: string, role: string } },
	rubric: Generate.RubricIdentity,
	requestedViews: { string },
	captureEnvironment: { [string]: string },
}

export type Outcome = { ok: true, draft: Generate.ReviewPacketDraft } | { ok: false, diagnostic: string }

local function stage(config: Config, request: Request, artifacts: { Generate.Artifact }): Outcome
	local function refuse(problem: string): Outcome
		return { ok = false, diagnostic = ("packet %s %s"):format(request.packetId, problem) }
	end
	local byId: { [string]: Generate.Artifact } = {}
	for _, artifact in artifacts do
		byId[artifact.id] = artifact
	end
	local candidate = byId[request.candidateArtifactId]
	if candidate == nil then return refuse(`names missing candidate {request.candidateArtifactId}`) end
	if #request.evidence == 0 then return refuse "stages no evidence for a reviewer to read" end
	if #request.requestedViews == 0 then return refuse "requests no view" end
	if request.rubric.fingerprint == "" then return refuse "pins no rubric fingerprint" end
	for key in request.captureEnvironment do
		if table.find(config.unblindingKeys, key) then
			return refuse(("carries %q in its capture environment, which unblinds the reviewer"):format(key))
		end
	end

	local covered: { [string]: boolean } = {}
	local evidence: { Generate.EvidenceRef } = {}
	for _, entry in request.evidence do
		local artifact, view = byId[entry.artifactId], entry.view
		if artifact == nil then return refuse(`names missing evidence {entry.artifactId}`) end
		if not table.find(request.requestedViews, view) then
			return refuse(("binds evidence %s for view %q, which it never requested"):format(artifact.id, view))
		end
		covered[view] = true
		local reference: Generate.EvidenceRef =
			{ id = artifact.id, digest = artifact.digest, digestAlgorithm = "sha256", view = view, role = entry.role }
		table.insert(evidence, reference)
	end
	for _, view in request.requestedViews do
		if not covered[view] then return refuse(("requests view %q with no evidence bound to it"):format(view)) end
	end
	local environment = table.clone(request.captureEnvironment)
	environment.adapter = environment.adapter or config.adapter

	return {
		ok = true,
		draft = {
			id = request.packetId,
			candidate = {
				candidateId = request.candidateId,
				revision = request.revision,
				producer = request.producer,
				artifacts = { { id = candidate.id, digest = candidate.digest, digestAlgorithm = "sha256" } },
			},
			evidence = evidence,
			rubric = request.rubric,
			requestedViews = table.clone(request.requestedViews),
			captureEnvironment = environment,
		},
	}
end

local function runStage(config: Config, request: Request, artifacts: { Generate.Artifact }): Generate.StageOutcome
	local outcome = stage(config, request, artifacts)
	if not outcome.ok then return { status = "rejected", detail = outcome.diagnostic } end
	return { status = "returned", output = { reviewPacket = outcome.draft, decisions = {} } }
end

return { DEFAULT_ADAPTER = DEFAULT_ADAPTER, DEFAULT_CONFIG = DEFAULT_CONFIG, stage = stage, runStage = runStage }
