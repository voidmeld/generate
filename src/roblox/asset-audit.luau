--!strict

export type Files = {
	read: (path: string) -> string,
	exists: (path: string) -> boolean,
}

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

local DEFAULT_REQUIRED_REFERENCE_FIELDS: { string } = {
	"committed_source_path",
	"source_sha256",
	"prompt_sha256",
	"lineage_path",
	"reviewer_verdict_receipt",
	"reviewer_verdict_anchor",
	"image_readback_receipt",
	"subject",
	"family",
	"group",
	"rights_basis",
	"disposition",
}

local DEFAULT_RECEIPT_FIELDS: { string } = {
	"lineage_path",
	"reviewer_verdict_receipt",
	"image_readback_receipt",
}

local function hiddenPath(path: string): boolean
	return string.sub(path, 1, 1) == "." or string.find(path, "/.", 1, true) ~= nil
end

local function nonEmptyStringList(value: unknown): boolean
	if type(value) ~= "table" or #value == 0 then
		return false
	end
	for _, item in value do
		if type(item) ~= "string" or item == "" then
			return false
		end
	end
	return true
end

local function positiveId(value: unknown): number?
	return if type(value) == "number" and value > 0 then value else nil
end

local function validInput(input: Input): boolean
	return type(input) == "table"
		and type(input.config) == "table"
		and type(input.config.referenceSection) == "string"
		and input.config.referenceSection ~= ""
		and type(input.config.modelSection) == "string"
		and input.config.modelSection ~= ""
		and type(input.config.terminalDisposition) == "string"
		and input.config.terminalDisposition ~= ""
		and type(input.config.ownedProvenance) == "string"
		and input.config.ownedProvenance ~= ""
		and type(input.config.eligibilityFields) == "table"
		and type(input.files) == "table"
		and type(input.files.read) == "function"
		and type(input.files.exists) == "function"
		and type(input.digest) == "function"
		and type(input.references) == "table"
		and type(input.models) == "table"
end

local function text(value: unknown): string?
	return if type(value) == "string" and value ~= "" then value else nil
end

local function fieldNames(fields: unknown): { [string]: string }
	local names: { [string]: string } = table.clone(FIELDS)
	if fields == nil then
		return names
	end
	if type(fields) ~= "table" then
		error("Generate asset audit fields must map a role to a manifest field name", 3)
	end
	for role, name in fields do
		if type(role) ~= "string" or FIELDS[role] == nil or type(name) ~= "string" or name == "" then
			error(("Generate asset audit fields names unknown role or empty field %q"):format(tostring(role)), 3)
		end
		names[role] = name
	end
	local taken: { [string]: string } = {}
	for role, name in names do
		local model = role == "referenceDigest"
			or role == "referenceImageAssetId"
			or role == "modelPromptDigest"
			or role == "comparisonReceipt"
			or role == "modelUuid"
			or role == "modelAssetId"
		local key = (if model then "model:" else "reference:") .. name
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
	local config = input.config
	local files = input.files
	local digest = input.digest
	local referenceLabel = config.referenceSection
	local modelLabel = config.modelSection
	local F = fieldNames(config.fields)
	local mappedFields: { string } = { F.sourcePath, F.sourceDigest, F.promptDigest, F.rightsBasis, F.disposition }
	local noFields: { string } = {}
	local requiredFields: { string } = config.requiredReferenceFields
		or (if config.fields == nil then DEFAULT_REQUIRED_REFERENCE_FIELDS else mappedFields)
	local receiptFields: { string } = config.receiptFields
		or (if config.fields == nil then DEFAULT_RECEIPT_FIELDS else noFields)

	local found: { string } = {}
	local seenOriginalHashes: { [string]: string } = {}
	local seenImageIds: { [number]: string } = {}
	local knownOriginalHashes: { [string]: true } = {}
	local knownImageIds: { [number]: true } = {}
	local knownReferencePairs: { [string]: string } = {}
	local linkedOriginalHashes: { [string]: true } = {}
	local linkedImageIds: { [number]: true } = {}

	local function referenceViolation(name: string, tail: string)
		table.insert(found, ('%s["%s"] %s'):format(referenceLabel, name, tail))
	end

	local function modelViolation(name: string, tail: string)
		table.insert(found, ('%s["%s"] %s'):format(modelLabel, name, tail))
	end

	for name, reference in input.references do
		local imageId = positiveId(reference[F.imageAssetId])
		local sourcePath, sourceDigest = reference[F.sourcePath], reference[F.sourceDigest]
		local promptPath, prompt, promptDigest =
			text(reference[F.promptPath]), text(reference[F.prompt]), reference[F.promptDigest]
		for _, field in requiredFields do
			if text(reference[field]) == nil then
				referenceViolation(name, "missing " .. field)
			end
		end
		if not imageId then
			referenceViolation(name, "missing " .. F.imageAssetId)
		end
		if not nonEmptyStringList(reference[F.verdictIds]) then
			referenceViolation(name, "missing " .. F.verdictIds)
		end
		for _, receiptField in receiptFields do
			local receipt = text(reference[receiptField])
			if receipt ~= nil then
				if hiddenPath(receipt) then
					referenceViolation(name, ("%s is a hidden path at %s"):format(receiptField, receipt))
				end
				if not files.exists(receipt) then
					referenceViolation(name, ("%s missing at %s"):format(receiptField, receipt))
				end
			end
		end
		if type(sourcePath) == "string" and type(sourceDigest) == "string" then
			if not files.exists(sourcePath) then
				referenceViolation(name, "original missing at " .. sourcePath)
			elseif digest(files.read(sourcePath)) ~= sourceDigest then
				referenceViolation(name, "original hash drift")
			end
			local first = seenOriginalHashes[sourceDigest]
			if first ~= nil then
				referenceViolation(name, ('duplicates original identity of %s["%s"]'):format(referenceLabel, first))
			else
				seenOriginalHashes[sourceDigest] = name
			end
			knownOriginalHashes[sourceDigest] = true
		end
		if promptPath == nil and prompt == nil then
			referenceViolation(name, ("missing %s or %s"):format(F.promptPath, F.prompt))
		end
		if promptPath ~= nil and type(promptDigest) == "string" then
			if not files.exists(promptPath) then
				referenceViolation(name, "prompt missing at " .. promptPath)
			elseif digest(files.read(promptPath)) ~= promptDigest then
				referenceViolation(name, "prompt hash drift")
			end
		end
		if prompt ~= nil and type(promptDigest) == "string" then
			if digest(prompt) ~= promptDigest then
				referenceViolation(name, "inline prompt hash drift")
			end
		end
		if imageId then
			local first = seenImageIds[imageId]
			if first ~= nil then
				referenceViolation(name, ('duplicates image identity of %s["%s"]'):format(referenceLabel, first))
			else
				seenImageIds[imageId] = name
			end
			knownImageIds[imageId] = true
		end
		if type(sourceDigest) == "string" and imageId then
			knownReferencePairs[sourceDigest .. "|" .. tostring(imageId)] = name
		end
		local eligible = false
		for _, field in config.eligibilityFields do
			if reference[field] == true then
				eligible = true
			end
		end
		if
			eligible
			and (
				reference[F.disposition] ~= config.terminalDisposition
				or reference[F.rightsBasis] ~= config.ownedProvenance
			)
		then
			referenceViolation(name, "grants eligibility without the terminal disposition and owned rights")
		end
	end

	local seenModels: { [string]: string } = {}
	for name, model in input.models do
		local imageId = positiveId(model[F.referenceImageAssetId])
		local referenceDigest = text(model[F.referenceDigest])
		if referenceDigest == nil then
			modelViolation(name, ("missing %s reverse link"):format(F.referenceDigest))
		else
			linkedOriginalHashes[referenceDigest] = true
			if not knownOriginalHashes[referenceDigest] then
				modelViolation(name, F.referenceDigest .. " does not resolve to a reference image")
			end
		end
		if not imageId then
			modelViolation(name, ("missing %s reverse link"):format(F.referenceImageAssetId))
		else
			linkedImageIds[imageId] = true
			if not knownImageIds[imageId] then
				modelViolation(name, F.referenceImageAssetId .. " does not resolve to a reference image")
			end
		end
		local linkedDigest = model[F.referenceDigest]
		if type(linkedDigest) == "string" and imageId then
			if knownReferencePairs[linkedDigest .. "|" .. tostring(imageId)] == nil then
				modelViolation(name, "reference SHA/Image ID pair does not resolve to one reference image")
			end
		end
		if text(model[F.modelPromptDigest]) == nil then
			modelViolation(name, "missing " .. F.modelPromptDigest)
		end
		local comparison = text(model[F.comparisonReceipt])
		if comparison == nil then
			modelViolation(name, "missing " .. F.comparisonReceipt)
		elseif not files.exists(comparison) then
			modelViolation(name, ("%s missing at %s"):format(F.comparisonReceipt, comparison))
		end
		local uuid = text(model[F.modelUuid])
		local durableId = positiveId(model[F.modelAssetId])
		if uuid == nil and not durableId then
			modelViolation(name, ("missing %s/%s"):format(F.modelUuid, F.modelAssetId))
		else
			local identities: { string } = {}
			if uuid ~= nil then
				table.insert(identities, uuid)
			end
			if durableId then
				table.insert(identities, tostring(durableId))
			end
			for _, identity in identities do
				local first = seenModels[identity]
				if first ~= nil then
					modelViolation(name, ('duplicates model identity of %s["%s"]'):format(modelLabel, first))
				else
					seenModels[identity] = name
				end
			end
		end
	end

	for name, reference in input.references do
		local imageId = positiveId(reference[F.imageAssetId])
		local sourceDigest = reference[F.sourceDigest]
		if reference[F.disposition] == config.terminalDisposition then
			if type(sourceDigest) ~= "string" or not linkedOriginalHashes[sourceDigest] then
				referenceViolation(name, "missing conditioned-model reverse link by original SHA")
			end
			if not imageId or not linkedImageIds[imageId] then
				referenceViolation(name, "missing conditioned-model reverse link by Image asset ID")
			end
		end
	end

	table.sort(found)
	return found
end

return {
	FIELDS = table.freeze(table.clone(FIELDS)),
	referenceViolations = violations,
}
