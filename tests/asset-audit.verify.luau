--!strict

local Roblox = require "../src/roblox"
local Wire = require "../src/roblox/wire"
local Test = require "./harness"

local describe, it, expect = Test.describe, Test.it, Test.expect
local Audit = Roblox.assetAudit

type Fields = { [string]: unknown }

local function digest(bytes: string): string
	local sum = 0
	for index = 1, #bytes do
		sum = (sum * 31 + string.byte(bytes, index)) % 4294967296
	end
	return string.format("%08x", sum)
end

describe("Roblox.assetAudit", function()
	local CONFIG: Roblox.AssetAuditConfig = {
		referenceSection = "references",
		modelSection = "models",
		terminalDisposition = "accepted",
		ownedProvenance = "owned",
		eligibilityFields = { "eligible_primary", "eligible_secondary" },
	}
	local OWN_CONFIG: Roblox.AssetAuditConfig = {
		referenceSection = "images",
		modelSection = "meshes",
		terminalDisposition = "shipped",
		ownedProvenance = "ours",
		eligibilityFields = { "usable" },
	}

	local function files(change: { [string]: string }?): Roblox.AssetAuditFiles
		local tree = { ["assets/image.png"] = "image", ["assets/plate.txt"] = "prompt" }
		for _, name in { "generation", "safety", "readback", "ab" } do
			tree["ops/" .. name .. ".json"] = "{}"
		end
		for path, bytes in change or {} do
			tree[path] = bytes
		end
		return {
			read = function(path: string): string return tree[path] or error("absent: " .. path) end,
			exists = function(path: string): boolean return tree[path] ~= nil end,
		}
	end

	local function reference(change: Fields): Roblox.AssetAuditReference
		local row: Roblox.AssetAuditReference = {
			committed_source_path = "assets/image.png",
			source_sha256 = digest "image",
			prompt_path = "assets/plate.txt",
			prompt_sha256 = digest "prompt",
			lineage_path = "ops/generation.json",
			reviewer_verdict_ids = { "verdict-1" },
			reviewer_verdict_receipt = "ops/safety.json",
			reviewer_verdict_anchor = "anchor",
			image_readback_receipt = "ops/readback.json",
			image_asset_id = 77,
			subject = "subject",
			family = "family",
			group = "group",
			rights_basis = "owned",
			disposition = "accepted",
		}
		for key, value in change do
			row[key] = value
		end
		return row
	end

	local function model(imageAssetId: number, uuid: string): Roblox.AssetAuditModel
		return {
			reference_sha256 = digest "image",
			reference_image_asset_id = imageAssetId,
			model_prompt_sha256 = digest "model",
			comparison_verdict_receipt = "ops/ab.json",
			model_uuid = uuid,
		}
	end

	local MODELS = { second_row = model(77, "uuid-1") }

	local function audits(
		name: string,
		change: Fields,
		expected: { string },
		models: { [string]: Roblox.AssetAuditModel }?,
		tree: { [string]: string }?
	)
		it(name, function()
			local found = Audit.referenceViolations {
				config = CONFIG,
				files = files(tree),
				digest = digest,
				references = { first_row = reference(change) },
				models = models or MODELS,
			}
			expect(found):toEqual(expected)
		end)
	end

	audits("closes a reference and its conditioned model without a violation", {}, {})
	audits(
		"closes a reference whose prompt of record is inline with a matching sha256",
		{ prompt_path = "", prompt = "prompt", prompt_sha256 = digest "prompt" },
		{}
	)
	audits(
		"refuses an inline prompt of record whose sha256 does not match",
		{ prompt_path = "", prompt = "prompt", prompt_sha256 = digest "wrong" },
		{ 'references["first_row"] inline prompt hash drift' }
	)
	audits(
		"refuses a reference that carries neither prompt_path nor an inline prompt",
		{ prompt_path = "" },
		{ 'references["first_row"] missing prompt_path or prompt' }
	)
	audits(
		"names a gitignored receipt path under the section label the consumer declared",
		{ reviewer_verdict_receipt = ".ops/safety.json" },
		{ 'references["first_row"] reviewer_verdict_receipt is a hidden path at .ops/safety.json' },
		MODELS,
		{ [".ops/safety.json"] = "{}" }
	)
	audits(
		"refuses a tracked original whose bytes no longer digest to the recorded hash",
		{},
		{ 'references["first_row"] original hash drift' },
		MODELS,
		{ ["assets/image.png"] = "drifted" }
	)
	audits("refuses an accepted reference that no conditioned model links back to", {}, {
		'references["first_row"] missing conditioned-model reverse link by Image asset ID',
		'references["first_row"] missing conditioned-model reverse link by original SHA',
	}, {})
	audits("refuses a model whose reference pair resolves to no single reference", {}, {
		'models["other_model"] reference SHA/Image ID pair does not resolve to one reference image',
		'models["other_model"] reference_image_asset_id does not resolve to a reference image',
	}, { second_row = MODELS.second_row, other_model = model(78, "uuid-2") })
	audits(
		"refuses eligibility granted without accepted owned provenance",
		{ eligible_primary = true, rights_basis = "licensed" },
		{ 'references["first_row"] grants eligibility without the terminal disposition and owned rights' }
	)

	it("audits a manifest whose fields carry the consumer's own names", function()
		local config = table.clone(OWN_CONFIG)
		config.fields = {
			sourcePath = "originalPath",
			sourceDigest = "originalSha256",
			promptPath = "promptFile",
			prompt = "promptText",
			promptDigest = "promptSha256",
			verdictIds = "reviews",
			imageAssetId = "imageId",
			rightsBasis = "rights",
			disposition = "state",
			referenceDigest = "imageSha256",
			referenceImageAssetId = "imageId",
			modelPromptDigest = "promptSha256",
			comparisonReceipt = "comparison",
			modelUuid = "uuid",
			modelAssetId = "assetId",
		}
		local row: Roblox.AssetAuditReference = {
			originalPath = "assets/image.png",
			originalSha256 = digest "image",
			promptText = "prompt",
			promptSha256 = digest "prompt",
			reviews = { "review-1" },
			imageId = 77,
			rights = "ours",
			state = "shipped",
			usable = true,
		}
		local mesh: Roblox.AssetAuditModel = {
			imageSha256 = digest "image",
			imageId = 77,
			promptSha256 = digest "model",
			comparison = "ops/ab.json",
			assetId = 901,
		}
		local input: Roblox.AssetAuditInput = {
			config = config,
			files = files(),
			digest = digest,
			references = { crate = row },
			models = { crate = mesh },
		}
		expect(Audit.referenceViolations(input)):toEqual {}
		row.originalSha256 = digest "other"
		row.rights = nil
		row.readback = "ops/absent.json"
		config.receiptFields = { "readback" }
		expect(Audit.referenceViolations(input)):toEqual {
			'images["crate"] grants eligibility without the terminal disposition and owned rights',
			'images["crate"] missing conditioned-model reverse link by original SHA',
			'images["crate"] missing rights',
			'images["crate"] original hash drift',
			'images["crate"] readback missing at ops/absent.json',
			'meshes["crate"] imageSha256 does not resolve to a reference image',
			'meshes["crate"] reference SHA/Image ID pair does not resolve to one reference image',
		}
		expect(Audit.FIELDS.sourcePath):toBe "committed_source_path"
	end)

	local function accepts(config: Fields?, reader: Roblox.AssetAuditFiles?): boolean
		local input = { config = config, files = reader, digest = digest, references = {}, models = {} }
		return (Test.protectedCall(Audit.referenceViolations, input))
	end

	it("refuses a field map with an unknown role or two roles on one field", function()
		local function maps(fields: { [string]: string }): boolean
			local config = assert(Wire.object(OWN_CONFIG))
			config.fields = fields
			return accepts(config, files())
		end
		expect(maps { sourcePath = "originalPath" }):toBe(true)
		expect(maps { origin = "originalPath" }):toBe(false)
		expect(maps { sourcePath = "" }):toBe(false)
		expect(maps { sourcePath = "x", sourceDigest = "x" }):toBe(false)
	end)

	it("refuses an input that carries no file reader", function()
		local config = Wire.object(CONFIG)
		expect(accepts(config)):toBe(false)
	end)
end)

return nil
