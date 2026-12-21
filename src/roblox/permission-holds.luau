--!strict

local Wire = require "./wire"

export type Universe = number | string
export type Read = (universeId: string, assetIds: { string }) -> unknown
export type Options = { read: Read, source: string }
export type Report = {
	contract: string,
	universeId: string,
	source: string,
	assetIds: { string },
	held: { string },
	absent: { string },
	unknown: { string },
	diagnostics: { string },
	closed: boolean,
	boundary: { string },
}

local CONTRACT = "generate.roblox.permission-holds.v1"
local MAX_SAFE_ID = 9007199254740992
local HELD = "held"
local ABSENT = "absent"
local BOUNDARY: { string } = {
	"the observation comes from the consumer's reader; this module sends nothing and grants nothing",
	"an asset the reader does not name, or names with any other state, is unknown and never held",
	"a report describes the moment of the read and authorizes no change",
}

local function problem(options: unknown): string?
	if
		type(options) ~= "table"
		or type(Wire.field(options, "read")) ~= "function"
		or Wire.text(Wire.field(options, "source")) == nil
	then
		return "a permission check requires a reader and the name of its source"
	end
	return nil
end

local function universe(value: unknown): string?
	if type(value) == "string" and Wire.numericId(value) ~= value then
		return nil
	end
	local id = Wire.numericId(value)
	local numeric = if id then tonumber(id) else nil
	if id == nil or numeric == nil or #id > 16 or numeric >= MAX_SAFE_ID or string.format("%.0f", numeric) ~= id then
		return nil
	end
	return id
end

local function verify(options: Options, universeValue: Universe, assetIds: { string }): Report
	local invalid = problem(options)
	if invalid then
		error("Generate " .. invalid, 2)
	end
	local universeId = universe(universeValue)
	if universeId == nil then
		error("Generate permission check requires a positive numeric universe id", 2)
	end
	if type(assetIds) ~= "table" or #assetIds == 0 then
		error("Generate permission check requires a nonempty array of asset ids", 2)
	end
	local ordered: { string } = {}
	local wanted: { [string]: boolean } = {}
	for _, assetId in assetIds do
		if Wire.numericId(assetId) ~= assetId then
			error("Generate permission check requires positive numeric asset ids", 2)
		end
		if wanted[assetId] then
			error("Generate permission check refuses a duplicate asset id " .. assetId, 2)
		end
		wanted[assetId] = true
		table.insert(ordered, assetId)
	end
	table.sort(ordered)

	local diagnostics: { string } = {}
	local ok, observed = pcall(options.read, universeId, table.clone(ordered))
	local states: { [string]: unknown } = {}
	if not ok then
		table.insert(diagnostics, "the permission read failed: " .. string.sub(tostring(observed), 1, 500))
	elseif type(observed) ~= "table" then
		table.insert(diagnostics, "the permission read returned no map of asset id to state")
	else
		for key, state in observed do
			if type(key) ~= "string" or not wanted[key] then
				table.insert(diagnostics, "the permission read named an asset outside the request: " .. tostring(key))
			else
				states[key] = state
			end
		end
	end

	local held: { string } = {}
	local absent: { string } = {}
	local unknown: { string } = {}
	for _, assetId in ordered do
		local state = states[assetId]
		if state == HELD then
			table.insert(held, assetId)
		elseif state == ABSENT then
			table.insert(absent, assetId)
		else
			table.insert(unknown, assetId)
		end
	end
	table.sort(diagnostics)
	return {
		contract = CONTRACT,
		universeId = universeId,
		source = options.source,
		assetIds = ordered,
		held = held,
		absent = absent,
		unknown = unknown,
		diagnostics = diagnostics,
		closed = #held == #ordered and #diagnostics == 0,
		boundary = BOUNDARY,
	}
end

return table.freeze {
	STATES = table.freeze { held = HELD, absent = ABSENT },
	problem = problem,
	universe = universe,
	verify = verify,
}
