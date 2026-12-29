--!strict

local Closure = require "./asset-closure"
local Batch = require "./permission-batch"
local Grant = require "./permission-grant"
local Holds = require "./permission-holds"
local Journal = require "./permission-journal"
local Store = require "./permission-store"
local Wire = require "./wire"

export type Status = "complete" | "unproven" | "hold" | "refused"

export type Config = {
	universeId: Holds.Universe,
	groupId: string,
	credential: Grant.Credential,
	send: Wire.SendAuthorized,
	decode: Wire.Decode,
	encode: Wire.Encode,
	sha256: (bytes: string) -> string,
	store: Store.Store,
	scope: Journal.Scope,
	retained: { string }?,
	contract: string?,
	chunkSize: number?,
	holds: Holds.Options?,
	check: (() -> string?)?,
	reconciled: ((path: string, bytes: string) -> boolean)?,
	confirmed: ((path: string, bytes: string) -> { string })?,
	progress: ((text: string) -> ())?,
	baseUrl: string?,
	allowedVisibilities: { string }?,
}

export type Resolution = { attempt: number, index: number, path: string, sha256: string, grantedAssetIds: { string } }

export type Result = {
	status: Status,
	reason: string,
	contract: string,
	universeId: string,
	assetIds: { string },
	grantSetSha256: string,
	chunks: { Grant.ChunkOutcome },
	reconciled: { Resolution },
	attempt: number,
	sent: number,
	authority: Grant.AuthorityReceipt?,
	terminalPath: string?,
	terminalSha256: string?,
	proof: Holds.Report?,
}

local field = Wire.field
local function grantSet(sha256: (bytes: string) -> string, assetIds: { string }): string
	return sha256(table.concat(assetIds, "\n"))
end

local function invalid(config: Config): string?
	if type(config) ~= "table" then return "the configuration must be a table" end
	if Holds.universe(config.universeId) == nil then return "the universe id must be a positive whole number" end
	local unreadable = if config.holds ~= nil then Holds.problem(config.holds) else nil
	if unreadable then return unreadable end
	if Wire.numericId(config.groupId) ~= config.groupId then return "the group id must be a positive numeric string" end
	for _, name in { "send", "decode", "encode", "sha256" } do
		if type(field(config, name)) ~= "function" then return name .. " is required" end
	end
	local store, scope = config.store, config.scope
	if
		type(store) ~= "table"
		or type(store.list) ~= "function"
		or type(store.read) ~= "function"
		or type(store.create) ~= "function"
	then
		return "a journal store with list, read and create is required"
	end
	if
		type(scope) ~= "table"
		or Wire.text(scope.root) == nil
		or Wire.text(scope.source) == nil
		or Wire.hexDigest(scope.closure, 16, true) == nil
	then
		return "the journal scope needs a root, a source and a lowercase hex closure digest"
	end
	if string.match(scope.source, "^[%w_%-]+$") == nil then
		return "the journal source may hold only letters, digits, underscores and hyphens; "
			.. "a dot would let one source read the files of another"
	end
	return nil
end

export type Channel = { config: Config, places: { Closure.Selection } }
export type ChannelPlan = {
	name: string,
	universeId: string,
	assetIds: { string },
	chunks: { { string } },
	grantSetSha256: string,
	journal: string,
}

local function plan(channels: { [string]: Channel }): { ChannelPlan }
	local plans: { ChannelPlan } = {}
	local journals: { [string]: boolean }, universes: { [string]: boolean } = {}, {}
	for name, channel in channels do
		local config = channel.config
		local problem = invalid(config)
		if problem then error(name .. ": " .. problem, 2) end
		local universe = assert(Holds.universe(config.universeId))
		local journal = Journal.namespace(config.scope)
		assert(
			Wire.text(name) and not journals[journal] and not universes[universe],
			"channels require distinct names, universes and journal namespaces"
		)
		journals[journal], universes[universe] = true, true
		local ids: { string }, seen: { [string]: boolean } = {}, {}
		for _, place in channel.places do
			assert(#place.open == 0, name .. ": " .. table.concat(place.open, ", "))
			for _, id in place.assetIds do
				if not seen[id] then
					seen[id] = true
					table.insert(ids, id)
				end
			end
		end
		local chunks, ordered = Batch.plan(ids, config.chunkSize)
		local digest = grantSet(config.sha256, ordered)
		assert(Wire.hexDigest(digest), "invalid grant digest")
		table.insert(plans, {
			name = name,
			universeId = universe,
			assetIds = ordered,
			chunks = chunks,
			grantSetSha256 = digest,
			journal = journal,
		})
	end
	assert(#plans > 0, "expected at least one channel")
	table.sort(plans, function(a: ChannelPlan, b: ChannelPlan) return a.name < b.name end)
	return plans
end

return table.freeze { plan = plan, grantSet = grantSet, invalid = invalid }
