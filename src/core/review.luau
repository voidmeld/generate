--!strict

local Canonical = require "./canonical"
local Secret = require "./secret"
local Types = require "./types"
local Validation = require "./validation"
local fields = Validation.fields "review"
local nonempty, omittable = fields.nonempty, fields.omittable

local SCHEMA_VERSION = 1

local CERTAINTY: { [string]: boolean } = { high = true, medium = true, low = true }
local VERDICT: { [string]: boolean } = { approved = true, rejected = true, abstained = true }
local CONTEXT: { [string]: boolean } = { independent = true, shared = true }

local function rubric(identity: Types.RubricIdentity, label: string, level: number): Types.RubricIdentity
	if type(identity) ~= "table" then
		error("Generate review " .. label .. " must be a rubric identity table", level)
	end
	return {
		id = nonempty(identity.id, label .. ".id", level + 1),
		fingerprint = nonempty(identity.fingerprint, label .. ".fingerprint", level + 1),
		version = omittable(identity.version, label .. ".version", level + 1),
	}
end

local function artifactRef(reference: Types.ArtifactRef, label: string, level: number): Types.ArtifactRef
	if type(reference) ~= "table" then
		error("Generate review " .. label .. " must be an artifact reference table", level)
	end
	local id = nonempty(reference.id, label .. ".id", level + 1)
	if reference.digestAlgorithm ~= "sha256" or not Validation.isSha256(reference.digest or "") then
		error("Generate review " .. label .. " requires a lowercase SHA-256 digest", level)
	end
	return { id = id, digest = reference.digest, digestAlgorithm = "sha256" }
end

local function texts(values: { string }, label: string): { string }
	local result: { string } = {}
	for index, value in values do
		table.insert(result, nonempty(value, label:format(index), 4))
	end
	return result
end

local function packet(draft: Types.ReviewPacketDraft, binding: Types.PacketBinding): Types.ReviewPacket
	if type(draft) ~= "table" or type(binding) ~= "table" then
		error("Generate.reviewPacket expects a draft and its plan binding", 2)
	end
	local candidateDraft = draft.candidate
	if type(candidateDraft) ~= "table" then error("Generate review packet requires an exact candidate revision", 2) end
	fields.positiveInteger(candidateDraft.revision, "packet candidate revision", 3)
	local artifacts: { Types.ArtifactRef } = {}
	local seenArtifact: { [string]: boolean } = {}
	for index, reference in candidateDraft.artifacts do
		local value = artifactRef(reference, ("packet candidate artifact %d"):format(index), 3)
		Validation.once(seenArtifact, value.id, "Generate review packet repeats candidate artifact", 3)
		table.insert(artifacts, value)
	end
	if #artifacts == 0 then error("Generate review packet must bind at least one candidate artifact digest", 2) end
	local evidence: { Types.EvidenceRef } = {}
	local seenEvidence: { [string]: boolean } = {}
	for index, reference in draft.evidence do
		local label = ("packet evidence %d"):format(index)
		local base = artifactRef(reference, label, 3)
		local view = nonempty(reference.view, label .. " view")
		local role = nonempty(reference.role, label .. " role")
		Validation.once(seenEvidence, base.id, "Generate review packet repeats evidence artifact", 3)
		local entry: Types.EvidenceRef =
			{ id = base.id, digest = base.digest, digestAlgorithm = "sha256", view = view, role = role }
		table.insert(evidence, entry)
	end
	if #evidence == 0 then error("Generate review packet must bind at least one evidence artifact digest", 2) end
	local views: { string } = {}
	local seenView: { [string]: boolean } = {}
	for index, view in draft.requestedViews do
		nonempty(view, ("packet requestedViews %d"):format(index))
		Validation.once(seenView, view, "Generate review packet repeats requested view", 3)
		table.insert(views, view)
	end
	if #views == 0 then error("Generate review packet must name the requested canonical views", 2) end
	local capture = table.clone(draft.captureEnvironment or {})
	Secret.validate(capture, "Generate review packet captureEnvironment")
	if next(capture) == nil then error("Generate review packet must record the capture environment it bound", 2) end
	local candidate: Types.CandidateRevision = Canonical.sealed {
		candidateId = nonempty(candidateDraft.candidateId, "packet candidate candidateId"),
		revision = candidateDraft.revision,
		producer = nonempty(candidateDraft.producer, "packet candidate producer"),
		artifacts = artifacts,
	}
	return Canonical.sealed {
		schemaVersion = SCHEMA_VERSION,
		id = nonempty(draft.id, "packet id"),
		briefId = nonempty(binding.briefId, "packet binding briefId"),
		briefFingerprint = nonempty(binding.briefFingerprint, "packet binding briefFingerprint"),
		planFingerprint = nonempty(binding.planFingerprint, "packet binding planFingerprint"),
		stageId = nonempty(binding.stageId, "packet binding stageId"),
		candidate = candidate,
		evidence = evidence,
		evidenceFingerprint = Canonical.fingerprint(evidence),
		rubric = rubric(draft.rubric, "packet rubric", 3),
		requestedViews = views,
		captureEnvironment = capture,
	}
end

local function decision(draft: Types.ReviewDecisionDraft): Types.ReviewDecision
	if type(draft) ~= "table" then error("Generate.reviewDecision expects a table", 2) end
	if not CERTAINTY[draft.certainty] then
		error("Generate review decision certainty must be high, medium, or low", 2)
	end
	if not VERDICT[draft.verdict] then
		error("Generate review decision verdict must be approved, rejected, or abstained", 2)
	end
	if not CONTEXT[draft.context] then error("Generate review decision context must be independent or shared", 2) end
	if type(draft.blind) ~= "boolean" then
		error("Generate review decision must state whether the reviewer was blind", 2)
	end
	local reasons = texts(draft.reasons, "decision reason %d")
	if draft.verdict ~= "approved" and #reasons == 0 then
		error("Generate review decision must give at least one reason when it does not approve", 2)
	end
	local modelFamily = omittable(draft.modelFamily, "decision modelFamily", 3)
	local providerFamily = omittable(draft.providerFamily, "decision providerFamily", 3)
	if draft.score ~= nil and (type(draft.score) ~= "number" or draft.score < 0 or draft.score > 10) then
		error("Generate review decision score must be omitted or a number between 0 and 10", 2)
	end
	local refusals = if draft.refusals ~= nil then texts(draft.refusals, "decision refusal %d") else nil
	return Canonical.sealed {
		schemaVersion = SCHEMA_VERSION,
		packetId = nonempty(draft.packetId, "decision packetId"),
		packetFingerprint = nonempty(draft.packetFingerprint, "decision packetFingerprint"),
		candidateFingerprint = nonempty(draft.candidateFingerprint, "decision candidateFingerprint"),
		evidenceFingerprint = nonempty(draft.evidenceFingerprint, "decision evidenceFingerprint"),
		rubric = rubric(draft.rubric, "decision rubric", 3),
		actor = nonempty(draft.actor, "decision actor"),
		role = nonempty(draft.role, "decision role"),
		context = draft.context,
		blind = draft.blind,
		modelFamily = modelFamily,
		providerFamily = providerFamily,
		certainty = draft.certainty,
		verdict = draft.verdict,
		reasons = reasons,
		score = draft.score,
		refusals = refusals,
	}
end

local function ineligibility(
	value: Types.ReviewDecision,
	target: Types.ReviewPacket,
	contract: Types.ReviewContract,
	seenActor: { [string]: boolean }
): (Types.ExclusionReason?, string)
	if value.packetId ~= target.id then
		local detail = ("decision names packet %q, review resolves %q"):format(value.packetId, target.id)
		return "unknown-packet", detail
	end
	local judged, bound = value.rubric, target.rubric
	if judged.fingerprint ~= bound.fingerprint or judged.id ~= bound.id then
		return "rubric-drift",
			("reviewer judged rubric %q/%s, packet bound %q/%s"):format(
				judged.id,
				judged.fingerprint,
				bound.id,
				bound.fingerprint
			)
	end
	if value.evidenceFingerprint ~= target.evidenceFingerprint then
		return "evidence-drift", "reviewer judged evidence that is not the evidence bound by this packet"
	end
	if value.candidateFingerprint ~= target.candidate.fingerprint then
		return "candidate-drift", "reviewer judged a candidate revision other than the one this packet binds"
	end
	if value.packetFingerprint ~= target.fingerprint then
		return "packet-drift", "decision does not bind this exact review packet"
	end
	local actor, independent = value.actor, contract.independence == "required"
	if independent and actor == target.candidate.producer then
		return "producer-self-review", ("actor %q produced the candidate it reviewed"):format(actor)
	end
	if seenActor[actor] then
		return "duplicate-actor", ("actor %q already submitted a decision for this packet"):format(actor)
	end
	if contract.blindness == "required" and not value.blind then
		return "blindness-required", ("reviewer %q reported without blindness the contract requires"):format(actor)
	end
	if independent and value.context ~= "independent" then
		return "independence-required", ("reviewer %q reported from a shared review context"):format(actor)
	end
	return nil, ""
end

local function resolve(
	target: Types.ReviewPacket,
	contract: Types.ReviewContract,
	decisions: { Types.ReviewDecision },
	staleness: Types.ReviewStaleness?
): Types.ResolvedReview
	if type(target) ~= "table" or type(contract) ~= "table" then
		error("Generate.resolveReview expects a review packet and its review contract", 2)
	end
	if contract.independence ~= "required" and contract.independence ~= "optional" then
		error("Generate.resolveReview requires a declared independence", 2)
	end
	local stale: Types.ReviewStaleness = staleness or { stale = false }
	local counted: { Types.ReviewDecision } = {}
	local excluded: { Types.ExcludedDecision } = {}
	local seenActor: { [string]: boolean } = {}
	local submitted = 0
	for _, value in decisions do
		if value.packetId == target.id then
			submitted += 1
		end
		local reason, detail = ineligibility(value, target, contract, seenActor)
		if reason ~= nil then
			local exclusion: Types.ExcludedDecision =
				{ packetId = value.packetId, actor = value.actor, reason = reason, detail = detail }
			table.insert(excluded, exclusion)
		else
			seenActor[value.actor] = true
			table.insert(counted, value)
		end
	end
	local verdict = if #counted > 0 then counted[1].verdict else nil
	local disposition: Types.ReviewDisposition
	local reasons: { string }
	if stale.stale then
		disposition = "stale"
		reasons = { stale.reason or "the reviewed candidate revision no longer describes the current artifact" }
	elseif #counted == 0 then
		disposition = "incomplete"
		reasons = { "review requires one eligible decision under the declared independence contract" }
	elseif submitted ~= 1 then
		disposition = "unresolved"
		reasons = { "review requires exactly one submitted decision from an eligible reviewer" }
	elseif verdict == "approved" or verdict == "rejected" then
		disposition = verdict
		reasons = Canonical.sortedStrings(counted[1].reasons)
	else
		disposition = "unresolved"
		reasons = { "the reviewer abstained" }
	end

	return Canonical.sealed {
		schemaVersion = SCHEMA_VERSION,
		id = target.id .. "/review",
		packetId = target.id,
		packetFingerprint = target.fingerprint,
		candidateId = target.candidate.candidateId,
		candidateRevision = target.candidate.revision,
		candidateFingerprint = target.candidate.fingerprint,
		candidateArtifacts = target.candidate.artifacts,
		producer = target.candidate.producer,
		rubric = target.rubric,
		decisions = counted,
		excluded = excluded,
		stale = stale.stale,
		disposition = disposition,
		resolution = ("submitted=%d eligible=%d excluded=%d"):format(submitted, #counted, #excluded),
		reasons = reasons,
	}
end

local function binds(review: Types.ResolvedReview, artifactId: string, digest: string): boolean
	for _, reference in review.candidateArtifacts do
		if reference.id == artifactId and reference.digest == digest then return true end
	end
	return false
end

local function approval(reviews: { Types.ResolvedReview }, artifact: Types.Artifact): Types.ResolvedReview?
	for _, review in reviews do
		if review.disposition == "approved" and binds(review, artifact.id, artifact.digest) then return review end
	end
	return nil
end

return { packet = packet, decision = decision, resolve = resolve, binds = binds, approval = approval }
