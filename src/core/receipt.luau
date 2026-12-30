--!strict

local Brief = require "./brief"
local Canonical = require "./canonical"
local Provenance = require "./provenance"
local Review = require "./review"
local Types = require "./types"
local Validation = require "./validation"

local SCHEMA_VERSION = 1

local STAGE_STATUS: { [string]: Types.ReceiptStatus } = {
	faulted = "failed",
	rejected = "rejected",
	unsupported = "unsupported",
	cancelled = "cancelled",
	not_run = "failed",
}

local SEALED = Validation.words(
	"schemaVersion id briefId briefFingerprint planFingerprint reviewContract provenanceContract host environment"
		.. " status startedMicros durationMicros stages compensations artifacts reviewPackets decisions reviews"
		.. " derivations limitations costMicros checkpoint"
)

local function receiptFingerprint(receipt: Types.Receipt): string
	local fields: { [string]: unknown } = {}
	for name, value in Validation.object(receipt) or {} do
		if SEALED[name] then fields[name] = value end
	end
	return Canonical.fingerprint(fields)
end

local function create(draft: Types.ReceiptDraft): Types.Receipt
	if type(draft) ~= "table" then error("Generate.receipt expects a draft", 2) end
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
		table.move(record.artifacts, 1, #record.artifacts, #artifacts + 1, artifacts)
		local packet = record.reviewPacket
		if packet ~= nil then
			if packet.planFingerprint ~= plan.fingerprint or packet.stageId ~= record.id then
				local message = "Generate.receipt stage %q carries a review packet bound to another plan stage"
				error(message:format(record.id), 2)
			end
			table.insert(packets, packet)
		end
		table.move(record.decisions, 1, #record.decisions, #decisions + 1, decisions)
		for _, derivation in record.derivations do
			table.insert(derivations, derivation)
			derivationsById[derivation.artifactId] = derivation
		end
		cost += record.costMicros
		if status == nil and record.status ~= "returned" then status = STAGE_STATUS[record.status] end
	end
	local reviews: { Types.ResolvedReview } = {}
	for _, packet in packets do
		local submitted: { Types.ReviewDecision } = {}
		for _, decision in decisions do
			if decision.packetId == packet.id then table.insert(submitted, decision) end
		end
		local review = Review.resolve(packet, brief.review, submitted)
		table.insert(reviews, review)
		if status == nil and review.disposition == "rejected" then status = "rejected" end
	end
	if status == nil then
		local delivered, complete = false, true
		for _, artifact in artifacts do
			if artifact.semanticId ~= nil and artifact.semanticId ~= "" then
				local derivation = derivationsById[artifact.id]
				local faults = Provenance.requirementFaults(derivation, brief.provenance, derivationsById, artifact.id)
				local passed = Review.approval(reviews, artifact) ~= nil and #faults == 0
				delivered = delivered or passed
				complete = complete and passed
			end
		end
		status = if complete and delivered then "accepted" else "produced"
	end
	local receipt: Types.Receipt = {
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
	}
	receipt.fingerprint = receiptFingerprint(receipt)
	return receipt
end

return { fingerprint = receiptFingerprint, create = create }
