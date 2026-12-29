--!strict

local Wire = require "./wire"
local text = Wire.text

export type Files = { read: (path: string) -> string, exists: (path: string) -> boolean }

export type Reference = {
	committed_source_path: string?,
	source_sha256: string?,
	prompt_path: string?,
	prompt: string?,
	prompt_sha256: string?,
	lineage_path: string?,
	reviewer_verdict_ids: { string }?,
	reviewer_verdict_receipt: string?,
	reviewer_verdict_anchor: string?,
	image_readback_receipt: string?,
	image_asset_id: number?,
	subject: string?,
	family: string?,
	group: string?,
	rights_basis: string?,
	disposition: string?,
	[string]: unknown,
}

export type Model = {
	reference_sha256: string?,
	reference_image_asset_id: number?,
	model_prompt_sha256: string?,
	comparison_verdict_receipt: string?,
	model_uuid: string?,
	durable_model_asset_id: number?,
	[string]: unknown,
}

export type Fields = {
	sourcePath: string?,
	sourceDigest: string?,
	promptPath: string?,
	prompt: string?,
	promptDigest: string?,
	verdictIds: string?,
	imageAssetId: string?,
	rightsBasis: string?,
	disposition: string?,
	referenceDigest: string?,
	referenceImageAssetId: string?,
	modelPromptDigest: string?,
	comparisonReceipt: string?,
	modelUuid: string?,
	modelAssetId: string?,
}

export type Config = {
	referenceSection: string,
	modelSection: string,
	terminalDisposition: string,
	ownedProvenance: string,
	eligibilityFields: { string },
	requiredReferenceFields: { string }?,
	receiptFields: { string }?,
	fields: Fields?,
}

export type Input = {
	config: Config,
	files: Files,
	digest: (bytes: string) -> string,
	references: { [string]: Reference },
	models: { [string]: Model },
}

local FIELDS: { [string]: string } = {
	sourcePath = "committed_source_path",
	sourceDigest = "source_sha256",
	promptPath = "prompt_path",
	prompt = "prompt",
	promptDigest = "prompt_sha256",
	verdictIds = "reviewer_verdict_ids",
	imageAssetId = "image_asset_id",
	rightsBasis = "rights_basis",
	disposition = "disposition",
	referenceDigest = "reference_sha256",
	referenceImageAssetId = "reference_image_asset_id",
	modelPromptDigest = "model_prompt_sha256",
	comparisonReceipt = "comparison_verdict_receipt",
	modelUuid = "model_uuid",
	modelAssetId = "durable_model_asset_id",
}

local MODEL_ROLES =
	Wire.wordSet "referenceDigest referenceImageAssetId modelPromptDigest comparisonReceipt modelUuid modelAssetId"

local DEFAULT_RECEIPT_FIELDS: { string } = { "lineage_path", "reviewer_verdict_receipt", "image_readback_receipt" }
local DEFAULT_REQUIRED_REFERENCE_FIELDS = string.split(
	"committed_source_path source_sha256 prompt_sha256 lineage_path reviewer_verdict_receipt reviewer_verdict_anchor"
		.. " image_readback_receipt subject family group rights_basis disposition",
	" "
)

local function hiddenPath(path: string): boolean
	return string.sub(path, 1, 1) == "." or string.find(path, "/.", 1, true) ~= nil
end

local function nonEmptyStringList(value: unknown): boolean
	if type(value) ~= "table" or #value == 0 then return false end
	for _, item in value do
		if type(item) ~= "string" or item == "" then return false end
	end
	return true
end

local function positiveId(value: unknown): number? return if type(value) == "number" and value > 0 then value else nil end

local function validInput(input: Input): boolean
	if type(input) ~= "table" or type(input.config) ~= "table" or type(input.files) ~= "table" then return false end
	local config, files = input.config, input.files
	return text(config.referenceSection) ~= nil
		and text(config.modelSection) ~= nil
		and text(config.terminalDisposition) ~= nil
		and text(config.ownedProvenance) ~= nil
		and type(config.eligibilityFields) == "table"
		and type(files.read) == "function"
		and type(files.exists) == "function"
		and type(input.digest) == "function"
		and type(input.references) == "table"
		and type(input.models) == "table"
end

local function fieldNames(fields: unknown): { [string]: string }
	local names: { [string]: string } = table.clone(FIELDS)
	if fields == nil then return names end
	if type(fields) ~= "table" then error("Generate asset audit fields must map a role to a manifest field name", 3) end
	for role, name in fields do
		if type(role) ~= "string" or FIELDS[role] == nil or type(name) ~= "string" or name == "" then
			error(("Generate asset audit fields names unknown role or empty field %q"):format(tostring(role)), 3)
		end
		names[role] = name
	end
	local taken: { [string]: string } = {}
	for role, name in names do
		local key = (if MODEL_ROLES[role] then "model:" else "reference:") .. name
		if taken[key] ~= nil then
			error(("Generate asset audit fields map %s and %s to the same field %q"):format(taken[key], role, name), 3)
		end
		taken[key] = role
	end
	return names
end

local function violations(input: Input): { string }
	if not validInput(input) then
		error("Generate asset audit requires a config, file reader, digest, and both row tables", 2)
	end
	local config, files, digest = input.config, input.files, input.digest
	local referenceLabel, modelLabel = config.referenceSection, config.modelSection
	local F = fieldNames(config.fields)
	local requiredFields: { string } = { F.sourcePath, F.sourceDigest, F.promptDigest, F.rightsBasis, F.disposition }
	local receiptFields: { string } = {}
	if config.fields == nil then
		requiredFields, receiptFields = DEFAULT_REQUIRED_REFERENCE_FIELDS, DEFAULT_RECEIPT_FIELDS
	end

	local found: { string } = {}
	local originals: { [string]: string }, images: { [number]: string } = {}, {}
	local knownReferencePairs: { [string]: boolean } = {}
	local linkedOriginalHashes: { [string]: boolean }, linkedImageIds: { [number]: boolean } = {}, {}

	local function report(label: string, name: string, tail: string)
		table.insert(found, ('%s["%s"] %s'):format(label, name, tail))
	end
	local function claim<K>(held: { [K]: string }, key: K, label: string, name: string, what: string)
		local first = held[key]
		if first == nil then
			held[key] = name
		else
			report(label, name, ('duplicates %s identity of %s["%s"]'):format(what, label, first))
		end
	end

	for name, reference in input.references do
		local function violation(tail: string) report(referenceLabel, name, tail) end
		local function checkFile(what: string, path: string, expected: string)
			if not files.exists(path) then
				violation(("%s missing at %s"):format(what, path))
			elseif digest(files.read(path)) ~= expected then
				violation(what .. " hash drift")
			end
		end
		local imageId = positiveId(reference[F.imageAssetId])
		local sourcePath, sourceDigest = reference[F.sourcePath], reference[F.sourceDigest]
		local promptPath, prompt, promptDigest =
			text(reference[F.promptPath]), text(reference[F.prompt]), reference[F.promptDigest]
		for _, field in config.requiredReferenceFields or requiredFields do
			if text(reference[field]) == nil then violation("missing " .. field) end
		end
		if not imageId then violation("missing " .. F.imageAssetId) end
		if not nonEmptyStringList(reference[F.verdictIds]) then violation("missing " .. F.verdictIds) end
		for _, field in config.receiptFields or receiptFields do
			local receipt = text(reference[field])
			if receipt == nil then continue end
			if hiddenPath(receipt) then violation(("%s is a hidden path at %s"):format(field, receipt)) end
			if not files.exists(receipt) then violation(("%s missing at %s"):format(field, receipt)) end
		end
		if type(sourcePath) == "string" and type(sourceDigest) == "string" then
			checkFile("original", sourcePath, sourceDigest)
			claim(originals, sourceDigest, referenceLabel, name, "original")
		end
		if promptPath == nil and prompt == nil then violation(("missing %s or %s"):format(F.promptPath, F.prompt)) end
		if type(promptDigest) == "string" then
			if promptPath ~= nil then checkFile("prompt", promptPath, promptDigest) end
			if prompt ~= nil and digest(prompt) ~= promptDigest then violation "inline prompt hash drift" end
		end
		if imageId then claim(images, imageId, referenceLabel, name, "image") end
		if type(sourceDigest) == "string" and imageId then
			knownReferencePairs[sourceDigest .. "|" .. tostring(imageId)] = true
		end
		local owned = reference[F.disposition] == config.terminalDisposition
			and reference[F.rightsBasis] == config.ownedProvenance
		for _, field in config.eligibilityFields do
			if reference[field] == true and not owned then
				violation "grants eligibility without the terminal disposition and owned rights"
				break
			end
		end
	end

	local seenModels: { [string]: string } = {}
	for name, model in input.models do
		local function violation(tail: string) report(modelLabel, name, tail) end
		local imageId, linkedDigest = positiveId(model[F.referenceImageAssetId]), model[F.referenceDigest]
		local referenceDigest = text(linkedDigest)
		if referenceDigest == nil then
			violation(("missing %s reverse link"):format(F.referenceDigest))
		else
			linkedOriginalHashes[referenceDigest] = true
			if originals[referenceDigest] == nil then
				violation(F.referenceDigest .. " does not resolve to a reference image")
			end
		end
		if not imageId then
			violation(("missing %s reverse link"):format(F.referenceImageAssetId))
		else
			linkedImageIds[imageId] = true
			if images[imageId] == nil then
				violation(F.referenceImageAssetId .. " does not resolve to a reference image")
			end
			if type(linkedDigest) == "string" and not knownReferencePairs[linkedDigest .. "|" .. tostring(imageId)] then
				violation "reference SHA/Image ID pair does not resolve to one reference image"
			end
		end
		if text(model[F.modelPromptDigest]) == nil then violation("missing " .. F.modelPromptDigest) end
		local comparison = text(model[F.comparisonReceipt])
		if comparison == nil then
			violation("missing " .. F.comparisonReceipt)
		elseif not files.exists(comparison) then
			violation(("%s missing at %s"):format(F.comparisonReceipt, comparison))
		end
		local uuid, durableId = text(model[F.modelUuid]), positiveId(model[F.modelAssetId])
		if uuid == nil and not durableId then violation(("missing %s/%s"):format(F.modelUuid, F.modelAssetId)) end
		if uuid ~= nil then claim(seenModels, uuid, modelLabel, name, "model") end
		if durableId then claim(seenModels, tostring(durableId), modelLabel, name, "model") end
	end

	for name, reference in input.references do
		if reference[F.disposition] ~= config.terminalDisposition then continue end
		local imageId, sourceDigest = positiveId(reference[F.imageAssetId]), reference[F.sourceDigest]
		if type(sourceDigest) ~= "string" or not linkedOriginalHashes[sourceDigest] then
			report(referenceLabel, name, "missing conditioned-model reverse link by original SHA")
		end
		if not imageId or not linkedImageIds[imageId] then
			report(referenceLabel, name, "missing conditioned-model reverse link by Image asset ID")
		end
	end

	table.sort(found)
	return found
end

return { FIELDS = table.freeze(table.clone(FIELDS)), referenceViolations = violations }
