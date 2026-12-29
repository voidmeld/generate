--!strict

local Canonical = require "./canonical"
local Types = require "./types"
local Validation = require "./validation"
local fields = Validation.fields "revision"
local nonempty, omittable, positiveInteger = fields.nonempty, fields.omittable, fields.positiveInteger
local isSha256 = Validation.isSha256

local SCHEMA_VERSION = 1

export type RevisionOutcome = "open" | "approved" | "rejected" | "unresolved" | "stale"

export type RevisionEntryDraft = {
	revision: number,
	producer: string,
	outcome: RevisionOutcome,
	packetId: string?,
	candidateFingerprint: string?,
}

export type RevisionEntry = RevisionEntryDraft

export type RevisionLedger = {
	schemaVersion: number,
	candidateId: string,
	entries: { RevisionEntry },
	head: RevisionEntry,
	settled: boolean,
	nextRevision: number?,
	fingerprint: string,
}

export type RollDraft = { producer: string, artifacts: { Types.ArtifactRef }, supersede: boolean? }

local OUTCOMES: { [string]: boolean } =
	{ open = true, approved = true, rejected = true, unresolved = true, stale = true }

local REVIEW_OUTCOMES: { [string]: RevisionOutcome } = {
	approved = "approved",
	rejected = "rejected",
	unresolved = "unresolved",
	incomplete = "unresolved",
	stale = "stale",
}

local function outcomeFor(review: Types.ResolvedReview): RevisionOutcome
	if type(review) ~= "table" then error("Generate.revisionOutcome expects a resolved review", 2) end
	local mapped = REVIEW_OUTCOMES[review.disposition]
	if mapped == nil then
		error(("Generate revision cannot read review disposition %q"):format(tostring(review.disposition)), 2)
	end
	return mapped
end

local function entryFor(review: Types.ResolvedReview): RevisionEntryDraft
	return {
		revision = positiveInteger(review.candidateRevision, "entry revision", 3),
		producer = nonempty(review.producer, "entry producer", 3),
		outcome = outcomeFor(review),
		packetId = review.packetId,
		candidateFingerprint = review.candidateFingerprint,
	}
end

local function entry(draft: RevisionEntryDraft, ordinal: number): RevisionEntry
	if type(draft) ~= "table" then error(("Generate revision entry %d must be a table"):format(ordinal), 3) end
	if not OUTCOMES[draft.outcome] then
		error(
			("Generate revision entry %d outcome must be open, approved, rejected, unresolved, or stale"):format(
				ordinal
			),
			3
		)
	end
	return {
		revision = positiveInteger(draft.revision, ("entry %d revision"):format(ordinal), 4),
		producer = nonempty(draft.producer, ("entry %d producer"):format(ordinal), 4),
		outcome = draft.outcome,
		packetId = omittable(draft.packetId, ("entry %d packetId"):format(ordinal), 4),
		candidateFingerprint = omittable(
			draft.candidateFingerprint,
			("entry %d candidateFingerprint"):format(ordinal),
			4
		),
	}
end

local function ledger(candidateId: string, drafts: { RevisionEntryDraft }): RevisionLedger
	local id = nonempty(candidateId, "ledger candidateId", 3)
	if type(drafts) ~= "table" then
		error("Generate.revisionLedger expects a candidate id and its revision entries", 2)
	end
	local entries: { RevisionEntry } = {}
	local expected = 1
	for index, draft in drafts do
		local value = entry(draft, index)
		if value.revision ~= expected then
			error(
				("Generate revision ledger expects revision %d at position %d, not %d; revisions start at 1 and rise by one"):format(
					expected,
					index,
					value.revision
				),
				2
			)
		end
		expected += 1
		table.insert(entries, value)
	end
	if #entries == 0 then error("Generate revision ledger must carry at least the first revision", 2) end
	for index = 1, #entries - 1 do
		if entries[index].outcome == "open" then
			error(
				("Generate revision ledger leaves revision %d open behind a later revision; only the head may be open"):format(
					entries[index].revision
				),
				2
			)
		end
	end
	local head = entries[#entries]
	return Canonical.sealed {
		schemaVersion = SCHEMA_VERSION,
		candidateId = id,
		entries = entries,
		head = head,
		settled = head.outcome == "approved",
		nextRevision = if head.outcome == "open" then nil else head.revision + 1,
	}
end

local function roll(current: RevisionLedger, draft: RollDraft): Types.CandidateRevisionDraft
	if type(current) ~= "table" or current.schemaVersion ~= SCHEMA_VERSION then
		error("Generate.rollCandidate expects a revision ledger", 2)
	end
	if type(draft) ~= "table" then
		error("Generate.rollCandidate expects the next revision's producer and artifacts", 2)
	end
	local revision = current.nextRevision
	if revision == nil then
		error(
			("Generate revision ledger %s leaves revision %d open; a candidate rolls only after its review resolves"):format(
				current.candidateId,
				current.head.revision
			),
			2
		)
	end
	if current.settled and draft.supersede ~= true then
		error(
			("Generate revision ledger %s settled at approved revision %d; rolling past an approval must declare supersede"):format(
				current.candidateId,
				current.head.revision
			),
			2
		)
	end
	local artifacts: { Types.ArtifactRef } = {}
	local seen: { [string]: boolean } = {}
	for index, reference in draft.artifacts do
		if type(reference) ~= "table" then
			error(("Generate revision artifact %d must be an artifact reference"):format(index), 2)
		end
		local artifactId = nonempty(reference.id, ("artifact %d id"):format(index), 3)
		if
			reference.digestAlgorithm ~= "sha256"
			or type(reference.digest) ~= "string"
			or not isSha256(reference.digest)
		then
			error(("Generate revision artifact %d requires a lowercase SHA-256 digest"):format(index), 2)
		end
		Validation.once(seen, artifactId, "Generate revision artifacts repeat", 3)
		table.insert(
			artifacts,
			{ id = artifactId, digest = reference.digest, digestAlgorithm = reference.digestAlgorithm }
		)
	end
	if #artifacts == 0 then error("Generate revision roll must bind at least one candidate artifact digest", 2) end
	return {
		candidateId = current.candidateId,
		revision = revision,
		producer = nonempty(draft.producer, "roll producer", 3),
		artifacts = artifacts,
	}
end

return { ledger = ledger, entryFor = entryFor, outcomeFor = outcomeFor, roll = roll }
