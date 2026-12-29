--!strict

local Canonical = require "./canonical"
local Secret = require "./secret"
local Types = require "./types"
local Validation = require "./validation"
local nonempty = Validation.fields("derivation").nonempty
local isSha256 = Validation.isSha256

local SCHEMA_VERSION = 1

local FACT_NAMES: { Types.RightsFactName } = { "consent", "license", "owner", "source" }
local PARENT_FIELDS = { "artifactId", "artifactDigest", "receiptId", "receiptFingerprint", "jobId", "briefFingerprint" }
local ORIGINS: { [string]: boolean } = { original = true, derived = true, imported = true }
local DISPOSITIONS: { [string]: boolean } = {
	active = true,
	rejected = true,
	parked = true,
	superseded = true,
	approved = true,
}

local function fact(value: Types.RightsFact?, name: string): Types.RightsFact
	if value == nil then return { state = "unknown" } end
	if type(value) ~= "table" then error(("Generate rights fact %q must be a table"):format(name), 3) end
	if value.state == "unknown" then
		if value.value ~= nil then
			error(("Generate rights fact %q is unknown and may not carry a value"):format(name), 3)
		end
		return { state = "unknown" }
	end
	if value.state ~= "known" then error(("Generate rights fact %q state must be known or unknown"):format(name), 3) end
	if type(value.value) ~= "string" or value.value == "" then
		error(("Generate rights fact %q claims knowledge without a recorded fact"):format(name), 3)
	end
	return { state = "known", value = value.value }
end

local function byName(facts: Types.RightsFacts): { [Types.RightsFactName]: Types.RightsFact }
	return { source = facts.source, license = facts.license, owner = facts.owner, consent = facts.consent }
end

local function rights(draft: Types.RightsFactsDraft?): Types.RightsFacts
	local source: Types.RightsFactsDraft = draft or {}
	Secret.validate(source, "Generate rights facts")
	local facts: Types.RightsFacts = {
		state = "unknown",
		source = fact(source.source, "source"),
		license = fact(source.license, "license"),
		owner = fact(source.owner, "owner"),
		consent = fact(source.consent, "consent"),
		notes = table.clone(source.notes or {}),
	}
	local known = 0
	for _, claim in byName(facts) do
		if claim.state == "known" then
			known += 1
		end
	end
	facts.state = if known == #FACT_NAMES then "known" elseif known == 0 then "unknown" else "partial"
	return facts
end

local function parent(reference: Types.ParentRef, index: number): Types.ParentRef
	if type(reference) ~= "table" then error(("Generate derivation parent %d must be a table"):format(index), 3) end
	local result: Types.ParentRef = {
		artifactId = reference.artifactId,
		artifactDigest = reference.artifactDigest,
		receiptId = reference.receiptId,
		receiptFingerprint = reference.receiptFingerprint,
		jobId = reference.jobId,
		briefFingerprint = reference.briefFingerprint,
	}
	local values = Validation.named(result, "", 0)
	if next(values) == nil then
		error(("Generate derivation parent %d names no parent artifact, receipt, or job identity"):format(index), 3)
	end
	for _, field in PARENT_FIELDS do
		if values[field] ~= nil then nonempty(values[field], ("parent %d field %s"):format(index, field), 4) end
	end
	if reference.artifactDigest ~= nil and not isSha256(reference.artifactDigest) then
		error(("Generate derivation parent %d artifactDigest must be a lowercase SHA-256"):format(index), 3)
	end
	return result
end

local function digests(values: { string }?, label: string): { string }
	local result: { string } = {}
	for _, value in values or {} do
		if type(value) ~= "string" or not isSha256(value) then
			error(("Generate derivation %s requires lowercase SHA-256 digests"):format(label), 3)
		end
		if not table.find(result, value) then table.insert(result, value) end
	end
	table.sort(result)
	return result
end

local function derivation(draft: Types.DerivationDraft): Types.Derivation
	if type(draft) ~= "table" then error("Generate.derivation expects a table", 2) end
	local artifactId = nonempty(draft.artifactId, "artifactId")
	if type(draft.artifactDigest) ~= "string" or not isSha256(draft.artifactDigest) then
		error("Generate derivation artifactDigest must be a lowercase SHA-256", 2)
	end
	if not ORIGINS[draft.origin] then error("Generate derivation origin must be original, derived, or imported", 2) end
	local parents: { Types.ParentRef } = {}
	for index, reference in draft.parents or {} do
		table.insert(parents, parent(reference, index))
	end
	if draft.origin == "derived" and #parents == 0 then
		error("Generate derived artifact must name its parent lineage", 2)
	end
	local attempt = draft.attempt or 1
	if type(attempt) ~= "number" or attempt < 1 or attempt % 1 ~= 0 then
		error("Generate derivation attempt must be a positive integer ordinal", 2)
	end
	local disposition: Types.CandidateDisposition = draft.disposition or "active"
	if not DISPOSITIONS[disposition] then
		error("Generate derivation disposition must be active, rejected, parked, superseded, or approved", 2)
	end
	local environment = table.clone(draft.environment or {})
	Secret.validate(environment, "Generate derivation environment")
	local invocation = draft.invocation
	if invocation ~= nil then
		if invocation.tool == "" or invocation.toolVersion == "" or invocation.parametersFingerprint == "" then
			error("Generate derivation invocation requires exact tool, version, and parameter identity", 2)
		end
	end
	return Canonical.sealed {
		schemaVersion = SCHEMA_VERSION,
		artifactId = artifactId,
		artifactDigest = draft.artifactDigest,
		origin = draft.origin,
		parents = parents,
		inputDigests = digests(draft.inputDigests, "inputDigests"),
		referenceDigests = digests(draft.referenceDigests, "referenceDigests"),
		invocation = draft.invocation,
		environment = environment,
		attempt = attempt,
		disposition = disposition,
		rights = rights(draft.rights),
	}
end

local function requirementFaults(
	value: Types.Derivation?,
	contract: Types.ProvenanceContract,
	byArtifactId: { [string]: Types.Derivation },
	artifactId: string
): { string }
	local faults: { string } = {}
	if value == nil then
		if contract.requireParentLineage or #contract.requiredRightsFacts > 0 then
			table.insert(faults, ("artifact %q carries no derivation record"):format(artifactId))
		end
		return faults
	end
	if contract.requireParentLineage and value.origin ~= "original" and #value.parents == 0 then
		table.insert(faults, ("artifact %q declares %s origin without parent lineage"):format(artifactId, value.origin))
	end
	for _, name in contract.requiredRightsFacts do
		local claim = if table.find(FACT_NAMES, name) then byName(value.rights)[name] else nil
		if claim == nil or claim.state ~= "known" then
			table.insert(faults, ("artifact %q has unknown-history rights fact %q"):format(artifactId, name))
			continue
		end
		for _, reference in value.parents do
			local parentId = reference.artifactId
			local ancestor = if parentId == nil then nil else byArtifactId[parentId]
			if parentId == nil or ancestor == nil then continue end
			local inherited = byName(ancestor.rights)[name]
			local fault = if inherited == nil or inherited.state ~= "known"
				then "artifact %q claims rights fact %q that its parent %q does not carry"
				elseif inherited.value ~= claim.value then "artifact %q rights fact %q contradicts its parent %q"
				else nil
			if fault then table.insert(faults, fault:format(artifactId, name, parentId)) end
		end
	end
	return faults
end

export type RightsRecord = {
	schema: string,
	id: string,
	basis: string,
	policy: string,
	statement: string,
	ownership: { [string]: unknown },
	evidenceField: string,
	covers: { [string]: string },
	coverPaths: { [string]: string },
}

local function object(value: unknown): { [string]: unknown }
	assert(type(value) == "table", "expected a rights object")
	return Validation.named(value, "expected named rights fields", 2)
end

local function required(row: { [string]: unknown }, key: string): string
	local value = row[key]
	assert(type(value) == "string" and string.find(value, "%S"), "missing rights field " .. key)
	return value
end

local function parseRightsRecord(
	value: unknown,
	schema: string,
	acceptOwner: ({ [string]: unknown }) -> boolean
): RightsRecord
	Secret.validate(value, "Generate rights record")
	local row = object(value)
	assert(required(row, "schema") == schema, "unexpected rights schema")
	local ownership = object(row.ownership)
	assert(next(ownership) ~= nil and acceptOwner(ownership) == true, "rights ownership refused")
	local covers: { [string]: string } = {}
	local paths: { [string]: string } = {}
	local entries = row.covers
	assert(type(entries) == "table", "missing rights coverage")
	local count = 0
	for index, item in entries do
		assert(
			type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #entries,
			"invalid rights coverage index"
		)
		local entry = object(item)
		local id = required(entry, "semanticId")
		assert(not covers[id], "duplicate rights coverage for " .. id)
		covers[id] = required(entry, "evidence")
		paths[id] = required(entry, "evidencePath")
		count += 1
	end
	assert(count > 0 and count == #entries, "expected dense rights coverage")
	return {
		schema = schema,
		id = required(row, "id"),
		basis = required(row, "basis"),
		policy = required(row, "policy"),
		statement = required(row, "statement"),
		ownership = ownership,
		evidenceField = required(row, "evidenceField"),
		covers = covers,
		coverPaths = paths,
	}
end

return {
	parseRightsRecord = parseRightsRecord,
	FACT_NAMES = FACT_NAMES,
	derivation = derivation,
	rights = rights,
	requirementFaults = requirementFaults,
}
