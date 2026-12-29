--!strict

local Canonical = require "./canonical"
local Destination = require "./destination"
local Secret = require "./secret"
local Types = require "./types"
local Validation = require "./validation"
local nonempty = Validation.fields("brief").nonempty

local SCHEMA_VERSION = 1

local KINDS: { [string]: boolean } = {
	image = true,
	video = true,
	texture = true,
	material = true,
	["rigid-mesh"] = true,
	["modular-mesh"] = true,
	["skinned-mesh"] = true,
	animation = true,
	audio = true,
	voice = true,
	music = true,
	["sound-effect"] = true,
	text = true,
	dialogue = true,
	quest = true,
	localization = true,
	["structured-content"] = true,
	font = true,
	dataset = true,
	other = true,
}

local RIGHTS_FACTS: { [string]: boolean } = { source = true, license = true, owner = true, consent = true }

local REVIEW_FIELDS: { [string]: boolean } = {
	rubric = true,
	rubricFingerprint = true,
	rubricVersion = true,
	views = true,
	blindness = true,
	independence = true,
}

local function create(draft: Types.BriefDraft): Types.Brief
	if type(draft) ~= "table" then error("Generate.brief expects a table", 2) end
	if draft.schemaVersion ~= nil and draft.schemaVersion ~= SCHEMA_VERSION then
		error(("Generate brief schemaVersion must be %d"):format(SCHEMA_VERSION), 2)
	end
	if not KINDS[draft.kind] then error("Generate brief kind is unsupported: " .. tostring(draft.kind), 2) end
	if type(draft.intent) ~= "table" or type(draft.review) ~= "table" or type(draft.delivery) ~= "table" then
		error("Generate brief requires intent, review, and delivery contracts", 2)
	end
	local constraints: unknown = if draft.constraints == nil then {} else draft.constraints
	if type(constraints) ~= "table" then error("Generate brief constraints must be a data table", 2) end
	Secret.validate(constraints, "Generate brief constraints")
	Secret.validate(draft.metadata or {}, "Generate brief metadata")
	local destination, hostVerification =
		Destination.normalize(draft.delivery.destination, draft.delivery.hostVerification)
	local views =
		Validation.distinct(draft.review.views, "Generate brief review.views", " must be a non-empty string", 2)
	if #views == 0 then error("Generate brief review.views must name at least one canonical view", 2) end
	local blindness: Types.ReviewRequirement = draft.review.blindness or "optional"
	if blindness ~= "required" and blindness ~= "optional" then
		error("Generate brief review.blindness must be required or optional", 2)
	end
	local independence: Types.ReviewRequirement = draft.review.independence or "required"
	if independence ~= "required" and independence ~= "optional" then
		error("Generate brief review.independence must be required or optional", 2)
	end
	Validation.onlyFields(draft.review, REVIEW_FIELDS, "Generate brief review", 3)
	if draft.provenance ~= nil and type(draft.provenance) ~= "table" then
		error("Generate brief provenance must be a contract table", 2)
	end
	local provenance: Types.ProvenanceContractDraft = draft.provenance or {}
	local requireParentLineage = provenance.requireParentLineage
	if requireParentLineage == nil then requireParentLineage = true end
	if type(requireParentLineage) ~= "boolean" then
		error("Generate brief provenance.requireParentLineage must be a boolean", 2)
	end
	local requiredFacts: { Types.RightsFactName } = {}
	local seenFact: { [string]: boolean } = {}
	for _, name in provenance.requiredRightsFacts or {} do
		if not RIGHTS_FACTS[name] then
			error(("Generate brief provenance.requiredRightsFacts names unknown fact %q"):format(tostring(name)), 2)
		end
		Validation.once(seenFact, name, "Generate brief provenance.requiredRightsFacts repeats", 3)
		table.insert(requiredFacts, name)
	end
	table.sort(requiredFacts)
	local data = Validation.named(constraints, "Generate brief constraints require string keys", 3)
	return {
		schemaVersion = SCHEMA_VERSION,
		id = nonempty(draft.id, "id"),
		kind = draft.kind,
		intent = {
			role = nonempty(draft.intent.role, "intent.role"),
			style = draft.intent.style,
			description = draft.intent.description,
		},
		constraints = data,
		review = {
			rubric = {
				id = nonempty(draft.review.rubric, "review.rubric"),
				fingerprint = nonempty(draft.review.rubricFingerprint, "review.rubricFingerprint"),
				version = draft.review.rubricVersion,
			},
			views = views,
			blindness = blindness,
			independence = independence,
		},
		provenance = { requireParentLineage = requireParentLineage, requiredRightsFacts = requiredFacts },
		delivery = {
			semanticId = nonempty(draft.delivery.semanticId, "delivery.semanticId"),
			target = nonempty(draft.delivery.target, "delivery.target"),
			destination = destination,
			hostVerification = hostVerification,
		},
		metadata = table.clone(draft.metadata or {}),
	}
end

local function fingerprint(brief: Types.Brief): string return Canonical.fingerprint(brief) end

return { create = create, fingerprint = fingerprint }
