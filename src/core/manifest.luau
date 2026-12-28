--!strict

local Canonical = require "./canonical"
local ReceiptModel = require "./receipt"
local Provenance = require "./provenance"
local Review = require "./review"
local Types = require "./types"

type DeliveryEntry = Types.DeliveryEntry
type DeliveryManifest = Types.DeliveryManifest
type Receipt = Types.Receipt

local SCHEMA_VERSION = 1

local function create(receipt: Receipt, artifactIds: { string }): DeliveryManifest
	if receipt.status ~= "accepted" then
		error("Generate manifest requires an accepted receipt", 2)
	end
	if receipt.fingerprint ~= ReceiptModel.fingerprint(receipt) then
		error("Generate manifest refuses a receipt changed after execution", 2)
	end
	if #artifactIds == 0 then
		error("Generate manifest requires at least one explicit deliverable artifact", 2)
	end
	local artifactsById: { [string]: Types.Artifact } = {}
	for _, artifact in receipt.artifacts do
		artifactsById[artifact.id] = artifact
	end
	local derivationsById: { [string]: Types.Derivation } = {}
	for _, derivation in receipt.derivations do
		derivationsById[derivation.artifactId] = derivation
	end
	local seenArtifacts: { [string]: boolean } = {}
	local seenSemantic: { [string]: boolean } = {}
	local entries: { DeliveryEntry } = {}
	for _, artifactId in artifactIds do
		local artifact = artifactsById[artifactId]
		if artifact == nil then
			error(("Generate manifest artifact %q is absent from receipt %q"):format(artifactId, receipt.id), 2)
		end
		if seenArtifacts[artifactId] then
			error(("Generate manifest repeats artifact %q"):format(artifactId), 2)
		end
		if artifact.semanticId == nil or artifact.semanticId == "" then
			error(("Generate manifest artifact %q has no semantic delivery identity"):format(artifactId), 2)
		end
		if seenSemantic[artifact.semanticId] then
			error(("Generate manifest repeats semantic identity %q"):format(artifact.semanticId), 2)
		end

		local bound: Types.ResolvedReview? = nil
		for _, review in receipt.reviews do
			if review.disposition == "approved" and Review.binds(review, artifact.id, artifact.digest) then
				bound = review
				break
			end
		end
		if bound == nil then
			error(
				("Generate manifest artifact %q carries no resolved approval bound to its exact digest"):format(
					artifactId
				),
				2
			)
		end
		local review = bound
		local faults = Provenance.requirementFaults(
			derivationsById[artifact.id],
			receipt.provenanceContract,
			derivationsById,
			artifact.id
		)
		if #faults > 0 then
			error(("Generate manifest refuses unknown required history: %s"):format(faults[1]), 2)
		end
		local derivation = derivationsById[artifact.id]
		seenArtifacts[artifactId] = true
		seenSemantic[artifact.semanticId] = true
		table.insert(entries, {
			semanticId = artifact.semanticId,
			artifactId = artifact.id,
			digest = artifact.digest,
			digestAlgorithm = artifact.digestAlgorithm,
			mediaType = artifact.mediaType,
			byteCount = artifact.byteCount,
			locator = artifact.locator,
			reviewId = review.id,
			reviewFingerprint = review.fingerprint,
			candidateFingerprint = review.candidateFingerprint,
			derivationFingerprint = if derivation ~= nil then derivation.fingerprint else nil,
			metadata = table.clone(artifact.metadata),
		})
	end
	table.sort(entries, function(a: DeliveryEntry, b: DeliveryEntry)
		return a.semanticId < b.semanticId
	end)
	local partial = {
		schemaVersion = SCHEMA_VERSION,
		id = receipt.briefId .. "/delivery",
		receiptId = receipt.id,
		receiptFingerprint = receipt.fingerprint,
		entries = entries,
	}
	local result = table.clone(partial)
	result.fingerprint = Canonical.fingerprint(partial)
	return result
end

export type ManifestSections = { [string]: { [string]: number | string } }

local function keys<T>(map: { [string]: T }): { string }
	local names: { string } = {}
	for name in map do
		assert(string.find(name, "%S") and not string.find(name, "%c"), "invalid manifest key")
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

local function bake(sections: ManifestSections): string
	local lines = { "--!strict", "", "return table.freeze {" }
	for _, section in keys(sections) do
		table.insert(lines, ("\t[%q] = table.freeze {"):format(section))
		local entries = sections[section]
		for _, id in keys(entries) do
			local value = entries[id]
			local literal: string
			if type(value) == "number" then
				assert(math.abs(value) < 9007199254740992, "manifest number outside finite safe range")
				literal = string.format("%.17g", value)
			else
				assert(type(value) == "string" and not string.find(value, "%c"), "invalid manifest string")
				literal = string.format("%q", value)
			end
			table.insert(lines, ("\t\t[%q] = %s,"):format(id, literal))
		end
		table.insert(lines, "\t},")
	end
	table.insert(lines, "}")
	return table.concat(lines, "\n") .. "\n"
end

return {
	bake = bake,
	create = create,
}
