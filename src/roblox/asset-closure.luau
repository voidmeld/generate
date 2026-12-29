--!strict

local AssetReadback = require "./asset-readback"
local Holds = require "./permission-holds"
local Needs = require "../core/needs"
local Rbxm = require "./rbxm"
local References = require "./asset-references"
local Wire = require "./wire"

export type ReferenceKind = References.ReferenceKind
export type Reference = References.Reference
export type ScanOptions = References.Rules & { include: ((path: string, bytes: string) -> boolean)? }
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
local function numericOrder(left: string, right: string): boolean
	if #left ~= #right then return #left < #right end
	return left < right
end

local function collector(ids: { string }): (id: string?) -> ()
	local seen = Wire.idSet(ids)
	return function(id: string?)
		if id == nil or seen[id] then return end
		seen[id] = true
		table.insert(ids, id)
	end
end

local function scan(files: { [string]: string }, options: ScanOptions?): Scan
	if type(files) ~= "table" then error("Generate asset closure requires a map of path to file bytes", 2) end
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
	local addAsset, addSemantic = collector(result.assetIds), collector(result.semanticIds)
	local function record(reference: Reference)
		table.insert(result.references, reference)
		addAsset(reference.assetId)
		addSemantic(reference.semanticId)
	end
	local function readText(path: string, source: string)
		local found, computed, diagnostics = References.read(path, source, options)
		for _, reference in found do
			record(reference)
		end
		Wire.appendPrefixed(result.computed, "", computed)
		Wire.appendPrefixed(result.diagnostics, "", diagnostics)
	end
	local include = if options then options.include else nil
	for _, path in paths do
		local bytes = files[path]
		local extension = string.lower(string.match(path, "%.([%w]+)$") or "")
		local binary = extension == "rbxm" or extension == "rbxl"
		if (include ~= nil and not include(path, bytes)) or not (binary or References.syntaxOf(path)) then
			table.insert(result.skipped, path)
			continue
		end
		table.insert(result.scanned, path)
		if not binary then
			readText(path, bytes)
			continue
		end
		local document = Rbxm.read(bytes)
		Wire.appendPrefixed(result.diagnostics, path .. ": ", document.diagnostics)
		Wire.appendPrefixed(result.computed, path .. ": ", document.unread)
		local scriptClass: { [string]: boolean } = {}
		for _, script in document.scripts do
			scriptClass[script.className] = true
			readText(("%s/%s.luau"):format(path, (string.gsub(script.name, "[%c/]", "_"))), script.source)
		end
		for _, reference in document.semantics do
			local place = reference.className .. "." .. reference.property
			record { path = path, line = 0, kind = "semantic", semanticId = reference.semanticId, text = place }
		end
		for _, reference in document.references do
			if reference.property == "Source" and scriptClass[reference.className] then continue end
			local place = reference.className .. "." .. reference.property
			local assetId, outOfRange = References.classify(("%.0f"):format(reference.assetId))
			if outOfRange then
				table.insert(result.diagnostics, ("%s: asset id out of range: %s"):format(path, place))
			elseif assetId ~= nil then
				record { path = path, line = 0, kind = "instance", assetId = assetId, text = place }
			end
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
	local addAsset = collector(ids)
	local unverifiable: { string } = {}
	for _, semanticId in scanned.semanticIds do
		local address = resolved[semanticId]
		if address == nil then continue end
		local assetId = References.addressId(address)
		if assetId == nil then table.insert(unverifiable, semanticId .. ": " .. address) end
		addAsset(assetId)
	end
	table.sort(ids, numericOrder)

	local open: { string } = {}
	Wire.appendPrefixed(open, "scan diagnostic: ", scanned.diagnostics)
	if #scanned.scanned == 0 then table.insert(open, "no file was scanned") end
	Wire.appendPrefixed(open, "computed asset address at ", scanned.computed)
	Wire.appendPrefixed(open, "unresolved semantic id: ", coverage.missing)
	Wire.appendPrefixed(open, "address without an asset id: ", unverifiable)
	table.sort(open)
	return { scan = scanned, assetIds = ids, open = open, coverage = coverage, unverifiable = unverifiable }
end

local function scenario(files: { [string]: string }, options: Scenario): Selection
	local pending = table.clone(options.entries)
	local selected: { [string]: string } = {}
	local missing: { string } = {}
	local addMissing = collector(missing)
	while #pending > 0 do
		local path = assert(table.remove(pending))
		if selected[path] ~= nil then continue end
		if files[path] == nil then
			addMissing(path)
			continue
		end
		selected[path] = files[path]
		for _, dependency in options.dependencies[path] or {} do
			table.insert(pending, dependency)
		end
	end
	local scanned = scan(selected, options.scan)
	Wire.appendPrefixed(scanned.diagnostics, "missing scenario input: ", missing)
	Wire.appendPrefixed(scanned.diagnostics, "unscanned scenario input: ", scanned.skipped)
	table.sort(scanned.diagnostics)
	return resolve(scanned, options.resolved or {})
end

local function check(options: CheckOptions, scanned: Scan): Report
	if type(options) ~= "table" or type(options.readback) ~= "table" then
		error("Generate asset closure requires readback options", 2)
	end
	local universeId = Holds.universe(options.universeId)
	if options.universeId ~= nil and universeId == nil then
		error("Generate asset closure requires a positive numeric universe id", 2)
	end
	if options.holds ~= nil then
		local unreadable = Holds.problem(options.holds)
		if unreadable then error("Generate asset closure: " .. unreadable, 2) end
		if universeId == nil then
			error("Generate asset closure requires a positive numeric universe id with a permission reader", 2)
		end
	end
	local selection = resolve(scanned, options.resolved or {})
	local ids, open = selection.assetIds, selection.open
	local census: AssetReadback.Census? = nil
	local permissions: Holds.Report? = nil
	if #ids > 0 then
		local read = AssetReadback.census(options.readback, ids[1], table.move(ids, 2, #ids, 1, {}))
		census = read
		Wire.appendPrefixed(open, "foreign owner: ", read.foreignOwned)
		Wire.appendPrefixed(open, "moderation not approved: ", read.moderationNotApproved)
		Wire.appendPrefixed(open, "asset not active: ", read.inactive)
		Wire.appendPrefixed(open, "unresolved asset: ", read.unresolved)
		if options.holds ~= nil then
			local held = Holds.verify(options.holds, assert(universeId), ids)
			permissions = held
			Wire.appendPrefixed(open, "universe permission absent: ", held.absent)
			Wire.appendPrefixed(open, "universe permission unknown: ", held.unknown)
			Wire.appendPrefixed(open, "permission read: ", held.diagnostics)
		else
			table.insert(open, "universe permission not checked: no permission reader was supplied")
		end
	end
	table.sort(open)
	return {
		contract = CONTRACT,
		assetIds = ids,
		scan = scanned,
		coverage = selection.coverage,
		unverifiable = selection.unverifiable,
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
