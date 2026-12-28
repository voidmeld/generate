--!strict

local AssetReadback = require "./asset-readback"
local Holds = require "./permission-holds"
local Needs = require "../core/needs"
local Rbxm = require "./rbxm"
local References = require "./asset-references"
local Wire = require "./wire"

export type ReferenceKind = References.ReferenceKind
export type Reference = References.Reference
export type ScanOptions = {
	include: ((path: string, bytes: string) -> boolean)?,
	field: ((name: string) -> boolean)?,
	call: ((name: string) -> boolean)?,
}
export type Scan = {
	assetIds: { string },
	semanticIds: { string },
	references: { Reference },
	computed: { string },
	diagnostics: { string },
	scanned: { string },
	skipped: { string },
}
export type CheckOptions = {
	readback: AssetReadback.Options,
	resolved: { [string]: string }?,
	holds: Holds.Options?,
	universeId: Holds.Universe?,
	scan: ScanOptions?,
}
export type Report = {
	contract: string,
	assetIds: { string },
	scan: Scan,
	coverage: Needs.Coverage,
	unverifiable: { string },
	census: AssetReadback.Census?,
	permissions: Holds.Report?,
	open: { string },
	closed: boolean,
}

local CONTRACT = "generate.roblox.asset-closure.v1"
local BINARY_KINDS: { [string]: boolean } = { rbxm = true, rbxl = true }

local function numericOrder(left: string, right: string): boolean
	if #left ~= #right then
		return #left < #right
	end
	return left < right
end

local function scan(files: { [string]: string }, options: ScanOptions?): Scan
	if type(files) ~= "table" then
		error("Generate asset closure requires a map of path to file bytes", 2)
	end
	local paths: { string } = {}
	for path in files do
		table.insert(paths, path)
	end
	table.sort(paths)
	local result: Scan = {
		assetIds = {},
		semanticIds = {},
		references = {},
		computed = {},
		diagnostics = {},
		scanned = {},
		skipped = {},
	}
	local assetSeen: { [string]: boolean } = {}
	local semanticSeen: { [string]: boolean } = {}
	local function record(reference: Reference)
		table.insert(result.references, reference)
		local assetId, semanticId = reference.assetId, reference.semanticId
		if assetId ~= nil and not assetSeen[assetId] then
			assetSeen[assetId] = true
			table.insert(result.assetIds, assetId)
		end
		if semanticId ~= nil and not semanticSeen[semanticId] then
			semanticSeen[semanticId] = true
			table.insert(result.semanticIds, semanticId)
		end
	end
	local function readText(path: string, source: string)
		local found, computed, diagnostics = References.read(path, source, options)
		for _, reference in found do
			record(reference)
		end
		for _, place in computed do
			table.insert(result.computed, place)
		end
		for _, diagnostic in diagnostics do
			table.insert(result.diagnostics, diagnostic)
		end
	end
	local include = if options then options.include else nil
	for _, path in paths do
		local bytes = files[path]
		local extension = string.lower(string.match(path, "%.([%w]+)$") or "")
		if include ~= nil and not include(path, bytes) then
			table.insert(result.skipped, path)
		elseif BINARY_KINDS[extension] then
			table.insert(result.scanned, path)
			local document = Rbxm.read(bytes)
			local scriptClass: { [string]: boolean } = {}
			for _, script in document.scripts do
				scriptClass[script.className] = true
			end
			for _, diagnostic in document.diagnostics do
				table.insert(result.diagnostics, path .. ": " .. diagnostic)
			end
			for _, place in document.unread do
				table.insert(result.computed, path .. ": " .. place)
			end
			for _, script in document.scripts do
				local name = string.gsub(script.name, "[%c/]", "_")
				readText(("%s/%s.luau"):format(path, name), script.source)
			end
			for _, reference in document.semantics do
				record {
					path = path,
					line = 0,
					kind = "semantic",
					semanticId = reference.semanticId,
					text = reference.className .. "." .. reference.property,
				}
			end
			for _, reference in document.references do
				if reference.property == "Source" and scriptClass[reference.className] then
					continue
				end
				local raw = string.format("%.0f", reference.assetId)
				local assetId, outOfRange = References.classify(raw)
				if outOfRange then
					table.insert(
						result.diagnostics,
						("%s: asset id out of range: %s.%s"):format(path, reference.className, reference.property)
					)
				elseif assetId ~= nil then
					record {
						path = path,
						line = 0,
						kind = "instance",
						assetId = assetId,
						text = reference.className .. "." .. reference.property,
					}
				end
			end
		elseif References.syntaxOf(path) ~= nil then
			table.insert(result.scanned, path)
			readText(path, bytes)
		else
			table.insert(result.skipped, path)
		end
	end
	table.sort(result.assetIds, numericOrder)
	table.sort(result.semanticIds)
	table.sort(result.diagnostics)
	return result
end

export type Scenario = {
	entries: { string },
	dependencies: { [string]: { string } },
	resolved: { [string]: string }?,
	scan: ScanOptions?,
}
export type Selection = {
	scan: Scan,
	assetIds: { string },
	open: { string },
	coverage: Needs.Coverage,
	unverifiable: { string },
}

local function resolve(scanned: Scan, resolved: { [string]: string }): Selection
	local needs: { Needs.Need } = {}
	for _, semanticId in scanned.semanticIds do
		table.insert(needs, { id = semanticId, kind = "asset" })
	end
	local coverage = Needs.coverage(needs, resolved)

	local ids = table.clone(scanned.assetIds)
	local seen: { [string]: boolean } = {}
	for _, assetId in ids do
		seen[assetId] = true
	end
	local unverifiable: { string } = {}
	for _, semanticId in scanned.semanticIds do
		local address = resolved[semanticId]
		if address ~= nil then
			local assetId = References.addressId(address)
			if assetId == nil then
				table.insert(unverifiable, semanticId .. ": " .. address)
			elseif not seen[assetId] then
				seen[assetId] = true
				table.insert(ids, assetId)
			end
		end
	end
	table.sort(ids, numericOrder)

	local open: { string } = {}
	for _, diagnostic in scanned.diagnostics do
		table.insert(open, "scan diagnostic: " .. diagnostic)
	end
	if #scanned.scanned == 0 then
		table.insert(open, "no file was scanned")
	end
	for _, place in scanned.computed do
		table.insert(open, "computed asset address at " .. place)
	end
	for _, semanticId in coverage.missing do
		table.insert(open, "unresolved semantic id: " .. semanticId)
	end
	for _, entry in unverifiable do
		table.insert(open, "address without an asset id: " .. entry)
	end

	table.sort(open)
	return { scan = scanned, assetIds = ids, open = open, coverage = coverage, unverifiable = unverifiable }
end

local function scenario(files: { [string]: string }, options: Scenario): Selection
	local pending = table.clone(options.entries)
	local selected: { [string]: string } = {}
	local missing: { [string]: boolean } = {}
	while #pending > 0 do
		local path = assert(table.remove(pending))
		if selected[path] ~= nil then
			continue
		end
		if files[path] == nil then
			missing[path] = true
			continue
		end
		selected[path] = files[path]
		for _, dependency in options.dependencies[path] or {} do
			table.insert(pending, dependency)
		end
	end
	local scanned = scan(selected, options.scan)
	for path in missing do
		table.insert(scanned.diagnostics, "missing scenario input: " .. path)
	end
	for _, path in scanned.skipped do
		table.insert(scanned.diagnostics, "unscanned scenario input: " .. path)
	end
	table.sort(scanned.diagnostics)
	return resolve(scanned, options.resolved or {})
end

local function check(options: CheckOptions, scanned: Scan): Report
	if type(options) ~= "table" or type(options.readback) ~= "table" then
		error("Generate asset closure requires readback options", 2)
	end
	local universeId = ""
	if options.universeId ~= nil and Holds.universe(options.universeId) == nil then
		error("Generate asset closure requires a positive numeric universe id", 2)
	end
	if options.holds ~= nil then
		local unreadable = Holds.problem(options.holds)
		if unreadable then
			error("Generate asset closure: " .. unreadable, 2)
		end
		local normalized = Holds.universe(options.universeId)
		if normalized == nil then
			error("Generate asset closure requires a positive numeric universe id with a permission reader", 2)
		end
		universeId = normalized
	end
	local selection = resolve(scanned, options.resolved or {})
	local ids, coverage, unverifiable, open =
		selection.assetIds, selection.coverage, selection.unverifiable, selection.open
	local census: AssetReadback.Census? = nil
	local permissions: Holds.Report? = nil
	if #ids > 0 then
		local dependencies = table.clone(ids)
		local root = table.remove(dependencies, 1)
		census = AssetReadback.census(options.readback, assert(root), dependencies)
		local holds = options.holds
		if holds ~= nil then
			permissions = Holds.verify(holds, universeId, ids)
		end
	end

	if #ids > 0 and permissions == nil then
		table.insert(open, "universe permission not checked: no permission reader was supplied")
	end
	if census ~= nil then
		for _, entry in census.foreignOwned do
			table.insert(open, "foreign owner: " .. entry)
		end
		for _, entry in census.moderationNotApproved do
			table.insert(open, "moderation not approved: " .. entry)
		end
		for _, entry in census.inactive do
			table.insert(open, "asset not active: " .. entry)
		end
		for _, entry in census.unresolved do
			table.insert(open, "unresolved asset: " .. entry)
		end
	end
	if permissions ~= nil then
		for _, assetId in permissions.absent do
			table.insert(open, "universe permission absent: " .. assetId)
		end
		for _, assetId in permissions.unknown do
			table.insert(open, "universe permission unknown: " .. assetId)
		end
		for _, diagnostic in permissions.diagnostics do
			table.insert(open, "permission read: " .. diagnostic)
		end
	end
	table.sort(open)
	return {
		contract = CONTRACT,
		assetIds = ids,
		scan = scanned,
		coverage = coverage,
		unverifiable = unverifiable,
		census = census,
		permissions = permissions,
		open = open,
		closed = #open == 0,
	}
end

local function run(snapshot: { files: { [string]: string } }, options: CheckOptions): Report
	if type(snapshot) ~= "table" or type(snapshot.files) ~= "table" then
		error("Generate asset closure requires a snapshot with files", 2)
	end
	local scanned = scan(snapshot.files, options.scan)
	local unread = Wire.field(snapshot, "diagnostics")
	if type(unread) == "table" then
		for _, diagnostic in unread do
			table.insert(scanned.diagnostics, "snapshot: " .. tostring(diagnostic))
		end
	end
	table.sort(scanned.diagnostics)
	return check(options, scanned)
end

return table.freeze {
	CONTRACT = CONTRACT,
	references = References.read,
	scan = scan,
	scenario = scenario,
	check = check,
	run = run,
}
