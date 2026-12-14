--!strict

local Brief = require "./brief"
local Canonical = require "./canonical"
local Provenance = require "./provenance"
local Review = require "./review"
local Types = require "./types"

type Receipt = Types.Receipt
type ReceiptDraft = Types.ReceiptDraft

local SCHEMA_VERSION = 1

local STAGE_STATUS: { [string]: Types.ReceiptStatus } = {
	faulted = "failed",
	rejected = "rejected",
	unsupported = "unsupported",
	cancelled = "cancelled",
	not_run = "failed",
}

local function receiptFingerprint(receipt: Receipt): string
	return Canonical.fingerprint {
		schemaVersion = receipt.schemaVersion,
		id = receipt.id,
		briefId = receipt.briefId,
		briefFingerprint = receipt.briefFingerprint,
		planFingerprint = receipt.planFingerprint,
		reviewContract = receipt.reviewContract,
		provenanceContract = receipt.provenanceContract,
		host = receipt.host,
		environment = receipt.environment,
		status = receipt.status,
		startedMicros = receipt.startedMicros,
		durationMicros = receipt.durationMicros,
		stages = receipt.stages,
		compensations = receipt.compensations,
		artifacts = receipt.artifacts,
		reviewPackets = receipt.reviewPackets,
		decisions = receipt.decisions,
		reviews = receipt.reviews,
		derivations = receipt.derivations,
		limitations = receipt.limitations,
		costMicros = receipt.costMicros,
		checkpoint = receipt.checkpoint,
	}
end

local function deliverable(
	artifact: Types.Artifact,
	reviews: { Types.ResolvedReview },
	contract: Types.ProvenanceContract,
	derivations: { [string]: Types.Derivation }
): boolean
	local approved = false
	for _, review in reviews do
		if review.disposition == "approved" and Review.binds(review, artifact.id, artifact.digest) then
			approved = true
			break
		end
	end
	return approved and #Provenance.requirementFaults(derivations[artifact.id], contract, derivations, artifact.id) == 0
end

local function create(draft: ReceiptDraft): Receipt
	if type(draft) ~= "table" then
		error("Generate.receipt expects a draft", 2)
	end
	local brief, plan = draft.brief, draft.plan
	local briefFingerprint = Brief.fingerprint(brief)
	if plan.briefId ~= brief.id or plan.briefFingerprint ~= briefFingerprint then
		error("Generate.receipt requires the plan compiled from its brief", 2)
	end
	if #draft.stages ~= #plan.stages then
		error("Generate.receipt requires one record for each plan stage; record a stage that did not run as not_run", 2)
	end
	local artifacts: { Types.Artifact } = {}
	local packets: { Types.ReviewPacket } = {}
	local decisions: { Types.ReviewDecision } = {}
	local derivations: { Types.Derivation } = {}
	local derivationsById: { [string]: Types.Derivation } = {}
	local cost = 0
	local status: Types.ReceiptStatus? = nil
	for index, record in draft.stages do
		if record.id ~= plan.stages[index].id then
			error(("Generate.receipt expects stage %q at position %d"):format(plan.stages[index].id, index), 2)
		end
		for _, artifact in record.artifacts do
			table.insert(artifacts, artifact)
		end
		local packet = record.reviewPacket
		if packet ~= nil then
			if packet.planFingerprint ~= plan.fingerprint or packet.stageId ~= record.id then
				error(
					("Generate.receipt stage %q carries a review packet bound to another plan stage"):format(record.id),
					2
				)
			end
			table.insert(packets, packet)
		end
		for _, decision in record.decisions do
			table.insert(decisions, decision)
		end
		for _, derivation in record.derivations do
			table.insert(derivations, derivation)
			derivationsById[derivation.artifactId] = derivation
		end
		cost += record.costMicros
		if status == nil and record.status ~= "returned" then
			status = STAGE_STATUS[record.status]
		end
	end
	local reviews: { Types.ResolvedReview } = {}
	for _, packet in packets do
		local submitted: { Types.ReviewDecision } = {}
		for _, decision in decisions do
			if decision.packetId == packet.id then
				table.insert(submitted, decision)
			end
		end
		local review = Review.resolve(packet, brief.review, submitted)
		table.insert(reviews, review)
		if status == nil and review.disposition == "rejected" then
			status = "rejected"
		end
	end
	if status == nil then
		local delivered = 0
		local complete = true
		for _, artifact in artifacts do
			if artifact.semanticId ~= nil and artifact.semanticId ~= "" then
				if deliverable(artifact, reviews, brief.provenance, derivationsById) then
					delivered += 1
				else
					complete = false
				end
			end
		end
		status = if complete and delivered > 0 then "accepted" else "produced"
	end
	local receipt: Receipt = {
		schemaVersion = SCHEMA_VERSION,
		id = draft.id,
		fingerprint = "",
		briefId = brief.id,
		briefFingerprint = briefFingerprint,
		planFingerprint = plan.fingerprint,
		reviewContract = brief.review,
		provenanceContract = brief.provenance,
		host = draft.host,
		environment = table.clone(draft.environment),
		status = assert(status),
		startedMicros = draft.startedMicros,
		durationMicros = draft.durationMicros,
		stages = table.clone(draft.stages),
		compensations = if draft.compensations then table.clone(draft.compensations) else {},
		artifacts = artifacts,
		reviewPackets = packets,
		decisions = decisions,
		reviews = reviews,
		derivations = derivations,
		limitations = if draft.limitations then table.clone(draft.limitations) else {},
		costMicros = cost,
		checkpoint = nil,
	}
	receipt.fingerprint = receiptFingerprint(receipt)
	return receipt
end

return { fingerprint = receiptFingerprint, create = create }
