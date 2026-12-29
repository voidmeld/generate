--!strict

local Generate = require "../../src/core"
local Types = require "../../src/core/types"
local Test = require "../harness"

local expect = Test.expect

export type DecisionChange = (Types.ReviewDecisionDraft) -> ()

local function rubric(id: string, fingerprint: string): Generate.RubricIdentity
	return { id = id, fingerprint = fingerprint }
end

local function draft(
	id: string,
	kind: Types.AssetKind,
	role: string,
	identity: Types.RubricIdentity,
	views: { string },
	semanticId: string,
	constraints: unknown?
): Generate.BriefDraft
	return {
		id = id,
		kind = kind,
		intent = { role = role },
		constraints = constraints,
		review = {
			rubric = identity.id,
			rubricFingerprint = identity.fingerprint,
			rubricVersion = identity.version,
			views = views,
		},
		delivery = { semanticId = semanticId, target = "local" },
	}
end

local function artifact(id: string, digest: string): Types.ArtifactRef
	return { id = id, digest = digest, digestAlgorithm = "sha256" }
end

local function evidence(id: string, digest: string, view: string, role: string): Types.EvidenceRef
	return { id = id, digest = digest, digestAlgorithm = "sha256", view = view, role = role }
end

local function packet(
	brief: Generate.Brief,
	plan: Generate.Plan,
	stageId: string,
	value: Generate.ReviewPacketDraft
)
	return Generate.reviewPacket(value, {
		briefId = brief.id,
		briefFingerprint = plan.briefFingerprint,
		planFingerprint = plan.fingerprint,
		stageId = stageId,
	})
end

local function decision(
	value: Generate.ReviewPacket,
	actor: string,
	verdict: Generate.Verdict?,
	change: DecisionChange?
)
	local made: Types.ReviewDecisionDraft = {
		packetId = value.id,
		packetFingerprint = value.fingerprint,
		candidateFingerprint = value.candidate.fingerprint,
		evidenceFingerprint = value.evidenceFingerprint,
		rubric = value.rubric,
		actor = actor,
		role = "art",
		context = "independent",
		blind = true,
		certainty = "high",
		verdict = verdict or "approved",
		reasons = { "it matches the brief" },
	}
	if change then change(made) end
	return Generate.reviewDecision(made)
end

local function packetDraft(
	brief: Generate.Brief,
	revision: number,
	candidate: Types.ArtifactRef
): Generate.ReviewPacketDraft
	local id, views = brief.delivery.semanticId, brief.review.views
	return {
		id = id .. "/review",
		candidate = { candidateId = id, revision = revision, producer = "producer", artifacts = { candidate } },
		evidence = { evidence(candidate.id, candidate.digest, views[1], "capture") },
		rubric = brief.review.rubric,
		requestedViews = views,
		captureEnvironment = { renderer = "fixture" },
	}
end

local function reviewedStage(
	brief: Generate.Brief,
	plan: Generate.Plan,
	made: Generate.Artifact,
	derivation: Generate.Derivation,
	verdict: Generate.Verdict
): Generate.StageRecord
	local id, stageId = brief.delivery.semanticId, plan.stages[1].id
	local value = packet(brief, plan, stageId, packetDraft(brief, 1, artifact(made.id, made.digest)))
	return {
		id = stageId,
		operation = "generate",
		status = "returned",
		startedMicros = 0,
		durationMicros = 1,
		inputArtifacts = {},
		artifacts = { made },
		invocations = {},
		reviewPacket = value,
		decisions = { decision(value, "reviewer", verdict) },
		derivations = { derivation },
		idempotencyKey = id .. ".candidate",
		costMicros = 0,
		metadata = {},
	}
end

local function receipt(brief: Generate.Brief, plan: Generate.Plan, stages: { Generate.StageRecord })
	return Generate.receipt {
		id = brief.delivery.semanticId .. ".run",
		brief = brief,
		plan = plan,
		host = "fixture",
		environment = { tool = "1" },
		startedMicros = 0,
		durationMicros = 1,
		stages = stages,
	}
end

local function wall(requirement: Types.ReviewRequirement?): Generate.Brief
	local identity: Generate.RubricIdentity = { id = "module", fingerprint = "rubric-module-v1", version = "1" }
	local views, budget = { "front", "corner" }, { triangleBudget = 1000 }
	local made = draft("fixture.wall.v1", "modular-mesh", "fixture wall", identity, views, "fixture.wall", budget)
	made.intent.style = "fixture"
	made.review.blindness = requirement
	made.review.independence = requirement
	made.provenance = {}
	made.delivery.target = "fixture-host"
	return Generate.brief(made)
end

local function wallPacketDraft(revision: number): Generate.ReviewPacketDraft
	return packetDraft(wall(), revision, artifact("candidate", string.rep("a", 64)))
end

local function expectFields(actual: unknown, expected: { [string]: unknown })
	assert(type(actual) == "table", "expected a table with fields")
	local found: { [string]: unknown } = {}
	for key, value in actual do
		if type(key) == "string" and expected[key] ~= nil then found[key] = value end
	end
	expect(found):toEqual(expected)
end

local function selected(actual: unknown, shape: unknown): unknown
	if type(actual) ~= "table" or type(shape) ~= "table" or next(shape) == nil then return actual end
	local wanted: { [unknown]: unknown } = setmetatable({}, { __index = shape })
	local found: { [unknown]: unknown } = {}
	for key, value in actual do
		if wanted[key] ~= nil then found[key] = selected(value, wanted[key]) end
	end
	return found
end

local function expectShape(actual: unknown, shape: unknown) expect(selected(actual, shape)):toEqual(shape) end

local function refuses(says: string, call: unknown, ...: unknown)
	local ok, why = Test.protectedCall(call, ...)
	expect(ok):toBe(false)
	expect(tostring(why)):toContain(says)
end

return {
	rubric = rubric,
	wall = wall,
	wallPacketDraft = wallPacketDraft,
	draft = draft,
	artifact = artifact,
	evidence = evidence,
	packet = packet,
	decision = decision,
	reviewedStage = reviewedStage,
	receipt = receipt,
	expectFields = expectFields,
	expectShape = expectShape,
	refuses = refuses,
}
