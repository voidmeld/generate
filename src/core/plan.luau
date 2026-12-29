--!strict

local Brief = require "./brief"
local Canonical = require "./canonical"
local Secret = require "./secret"
local Types = require "./types"
local Validation = require "./validation"
local nonempty = Validation.fields("plan").nonempty

local SCHEMA_VERSION = 1

local function compile(brief: Types.Brief, drafts: { Types.StageDraft }): Types.Plan
	if #drafts == 0 then error("Generate plan requires at least one stage", 2) end
	local seen: { [string]: boolean } = {}
	local stages: { Types.Stage } = {}
	for _, draft in drafts do
		nonempty(draft.id, "stage id")
		if seen[draft.id] then error(("Generate plan stage id %q is duplicated"):format(draft.id), 2) end
		local dependencies = Validation.distinct(
			if draft.dependsOn == nil then {} else draft.dependsOn,
			("Generate plan stage %s dependencies"):format(draft.id),
			" requires non-empty strings",
			3
		)
		for _, dependency in dependencies do
			if not seen[dependency] then
				error(("Generate plan stage %q depends on unknown or later stage %q"):format(draft.id, dependency), 2)
			end
		end
		local mutation = draft.mutation == true
		if mutation and draft.rollback ~= "required" then
			error(("Generate mutation stage %q must declare rollback = required"):format(draft.id), 2)
		elseif not mutation and draft.rollback == "required" then
			error(("Generate non-mutation stage %q cannot declare rollback"):format(draft.id), 2)
		end
		if draft.operation == "publish" and not mutation then
			error(("Generate publish stage %q must be an explicit mutation"):format(draft.id), 2)
		end
		local estimatedCostMicros = draft.estimatedCostMicros or 0
		if estimatedCostMicros < 0 or estimatedCostMicros % 1 ~= 0 then
			error(("Generate plan stage %q estimatedCostMicros must be a non-negative integer"):format(draft.id), 2)
		end
		local parameters = draft.parameters or {}
		Secret.validate(parameters, ("Generate plan stage %s parameters"):format(draft.id))
		local requirements = Validation.distinct(
			if draft.requires == nil then {} else draft.requires,
			"Generate stage requirements",
			" requires non-empty strings",
			3
		)

		table.sort(requirements)
		seen[draft.id] = true
		local stage: Types.Stage = {
			id = draft.id,
			operation = draft.operation,
			dependsOn = dependencies,
			requires = requirements,
			mutation = mutation,
			rollback = draft.rollback or "none",
			parameters = table.clone(parameters),
			deterministic = draft.deterministic == true,
			estimatedCostMicros = estimatedCostMicros,
		}
		table.insert(stages, stage)
	end
	return Canonical.sealed {
		schemaVersion = SCHEMA_VERSION,
		id = brief.id .. "/production",
		briefId = brief.id,
		briefFingerprint = Brief.fingerprint(brief),
		stages = stages,
	}
end

return { compile = compile }
