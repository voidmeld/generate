--!strict

local AssetReadback = require "./asset-readback"
local Holds = require "./permission-holds"
local Needs = require "../core/needs"
local Rbxm = require "./rbxm"

export type ReferenceKind = "uri" | "field" | "call" | "semantic" | "instance"
export type Reference = {
	path: string,
	line: number,
	kind: ReferenceKind,
	assetId: string?,
	semanticId: string?,
	text: string,
}
export type ScanOptions = {
	include: ((path: string) -> boolean)?,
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
local MAX_SAFE_ID = 9007199254740992
local TEXT_KINDS: { [string]: "luau" | "data" } = {
	luau = "luau",
	lua = "luau",
	json = "data",
	rbxmx = "data",
	rbxlx = "data",
}
local BINARY_KINDS: { [string]: boolean } = { rbxm = true, rbxl = true }
local THUMBNAIL_PATTERN = "rbxthumb:" .. "//([^\"'`%s]+)"
local CALL_SUFFIXES: { string } = { "Asset", "AssetAsync", "AssetId" }
local ID_SUFFIXES: { string } =
	{ "assetid", "meshid", "textureid", "animationid", "soundid", "imageid", "modelid", "cageid" }

local function classify(raw: string): (string?, boolean)
	local unpadded = string.gsub(string.gsub(raw, "_", ""), "^0+", "")
	if string.match(raw, "^[%d_]+$") == nil or unpadded == "" then
		return nil, false
	end
	local digits = unpadded
	local value = tonumber(digits)
	if #digits > 16 or value == nil or value >= MAX_SAFE_ID then
		return nil, true
	end
	if value < 1 then
		return nil, false
	end
	return string.format("%.0f", value), false
end

local function canonicalId(raw: string): string?
	return (classify(raw))
end

local function assetCall(name: string): boolean
	for _, suffix in CALL_SUFFIXES do
		if string.sub(name, -#suffix) == suffix then
			return true
		end
	end
	return false
end

local function contentField(name: string): boolean
	local lower = string.gsub(string.lower(name), "_", "")
	for _, suffix in ID_SUFFIXES do
		if string.sub(lower, -#suffix) == suffix then
			return true
		end
	end
	return false
end

local function longBracket(source: string, at: number): number?
	local level = string.match(source, "^%[(=*)%[", at)
	return if level then #level else nil
end

local function stripComments(source: string, strings: boolean): string
	local out: { string } = {}
	local index, size = 1, #source
	local function keep(first: number, last: number)
		table.insert(out, string.sub(source, first, last))
	end
	local function blank(first: number, last: number)
		table.insert(out, (string.gsub(string.sub(source, first, last), "[^\n]", " ")))
	end
	local function closeLong(from: number, level: number): number
		local _, finish = string.find(source, "]" .. string.rep("=", level) .. "]", from, true)
		return finish or size
	end
	while index <= size do
		local special = string.find(source, "[%-\"'`%[]", index)
		if special == nil then
			keep(index, size)
			break
		end
		if special > index then
			keep(index, special - 1)
			index = special
		end
		local character = string.sub(source, index, index)
		if character == "-" and string.sub(source, index, index + 1) == "--" then
			local level = longBracket(source, index + 2)
			local finish: number
			if level then
				finish = closeLong(index + 4 + level, level)
			else
				finish = (string.find(source, "\n", index, true) or size + 1) - 1
			end
			blank(index, finish)
			index = finish + 1
		elseif character == '"' or character == "'" or character == "`" then
			local cursor = index + 1
			while cursor <= size do
				local current = string.sub(source, cursor, cursor)
				if current == "\\" then
					cursor += 1
				elseif current == character or (current == "\n" and character ~= "`") then
					break
				end
				cursor += 1
			end
			if strings then
				blank(index, math.min(cursor, size))
			else
				keep(index, math.min(cursor, size))
			end
			index = cursor + 1
		elseif character == "[" and longBracket(source, index) ~= nil then
			local level = assert(longBracket(source, index))
			local finish = closeLong(index + 2 + level, level)
			if strings then
				blank(index, finish)
			else
				keep(index, finish)
			end
			index = finish + 1
		else
			keep(index, index)
			index += 1
		end
	end
	return table.concat(out)
end

local function references(path: string, source: string, options: ScanOptions?): ({ Reference }, { string }, { string })
	local extension = string.lower(string.match(path, "%.([%w]+)$") or "")
	local luau = TEXT_KINDS[extension] == "luau"
	local text = if luau then stripComments(source, false) else source
	local code: { string } = {}
	if luau then
		for content in string.gmatch(stripComments(source, true) .. "\n", "([^\n]*)\n") do
			table.insert(code, content)
		end
	end
	local isField = if options and options.field then options.field else contentField
	local isCall = if options and options.call then options.call else assetCall
	local found: { Reference } = {}
	local computed: { string } = {}
	local diagnostics: { string } = {}
	local line = 0
	for content in string.gmatch(text .. "\n", "([^\n]*)\n") do
		line += 1
		local seen: { [string]: boolean } = {}
		local function add(kind: ReferenceKind, raw: string, matched: string)
			local assetId, outOfRange = classify(raw)
			if outOfRange then
				table.insert(diagnostics, ("%s:%d: asset id out of range: %s"):format(path, line, raw))
			elseif assetId ~= nil and not seen[assetId] then
				seen[assetId] = true
				table.insert(found, { path = path, line = line, kind = kind, assetId = assetId, text = matched })
			end
		end
		local lower = string.lower(content)
		local from = 1
		while true do
			local first, last = string.find(lower, "rbxassetid://", from, true)
			if first == nil or last == nil then
				break
			end
			local digits = string.match(lower, "^%d+", last + 1)
			if digits then
				add("uri", digits, "rbxassetid://" .. digits)
			else
				table.insert(computed, ("%s:%d"):format(path, line))
			end
			from = last + 1
		end
		for digits in string.gmatch(lower, "asset/?%?id=(%d+)") do
			add("uri", digits, "asset?id=" .. digits)
		end
		for query in string.gmatch(lower, THUMBNAIL_PATTERN) do
			local digits = string.match("&" .. query, "[?&]id=(%d+)")
			if digits and string.match("&" .. query .. "&", "[?&/]type=asset&") ~= nil then
				add("uri", digits, "thumbnail type=asset id=" .. digits)
			end
		end
		for _, pattern in
			{
				"([%a_][%w_]*)%s*=%s*[\"']?(%d[%d_]*)([%w%.]?)",
				"([%a_][%w_]*)%s*:%s*[%a_][%w_%.]*%??%s*=%s*[\"']?(%d[%d_]*)([%w%.]?)",
				"%[%s*[\"']([%a_][%w_]*)[\"']%s*%]%s*=%s*[\"']?(%d[%d_]*)([%w%.]?)",
				'"([%a_][%w_]*)"%s*:%s*"?(%d+)([%w%.]?)',
			}
		do
			for name, digits, following in string.gmatch(content, pattern) do
				if following == "" and isField(name) then
					add("field", digits, name .. " = " .. digits)
				end
			end
		end
		local statement = code[line]
		local cursor = 1
		while statement ~= nil do
			local first, last, name, digits = string.find(statement, "([%a_][%w_]*)%s*%(%s*(%d[%d_]*)%s*%)", cursor)
			if first == nil or last == nil then
				break
			end
			local declared = string.match(string.sub(statement, 1, first - 1), "function%s+[%w_%.:]*$") ~= nil
			if type(name) == "string" and type(digits) == "string" and not declared and isCall(name) then
				add("call", digits, name .. "(" .. digits .. ")")
			end
			cursor = last + 1
		end
		local named: { [string]: boolean } = {}
		for semanticId in string.gmatch(content, "[\"'`]asset:([%w][%w%._%-]*)[\"'`]") do
			if not named[semanticId] then
				named[semanticId] = true
				local reference: Reference = {
					path = path,
					line = line,
					kind = "semantic",
					semanticId = semanticId,
					text = "asset:" .. semanticId,
				}
				table.insert(found, reference)
			end
		end
	end
	return found, computed, diagnostics
end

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
	local include = if options then options.include else nil
	for _, path in paths do
		local bytes = files[path]
		local extension = string.lower(string.match(path, "%.([%w]+)$") or "")
		if include ~= nil and not include(path) then
			table.insert(result.skipped, path)
		elseif BINARY_KINDS[extension] then
			table.insert(result.scanned, path)
			local document = Rbxm.read(bytes)
			for _, diagnostic in document.diagnostics do
				table.insert(result.diagnostics, path .. ": " .. diagnostic)
			end
			for _, reference in document.references do
				local assetId = canonicalId(string.format("%.0f", reference.assetId))
				if assetId ~= nil then
					record {
						path = path,
						line = 0,
						kind = "instance",
						assetId = assetId,
						text = reference.className .. "." .. reference.property,
					}
				end
			end
		elseif TEXT_KINDS[extension] ~= nil then
			table.insert(result.scanned, path)
			local found, computed, diagnostics = references(path, bytes, options)
			for _, reference in found do
				record(reference)
			end
			for _, place in computed do
				table.insert(result.computed, place)
			end
			for _, diagnostic in diagnostics do
				table.insert(result.diagnostics, diagnostic)
			end
		else
			table.insert(result.skipped, path)
		end
	end
	table.sort(result.assetIds, numericOrder)
	table.sort(result.semanticIds)
	table.sort(result.diagnostics)
	return result
end

local function addressId(address: string): string?
	local lower = string.lower(address)
	local digits = string.match(lower, "^rbxassetid://(%d+)$")
		or string.match(lower, "asset/?%?id=(%d+)")
		or string.match(lower, "^(%d+)$")
	return if digits then canonicalId(digits) else nil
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
	local resolved = options.resolved or {}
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
			local assetId = addressId(address)
			if assetId == nil then
				table.insert(unverifiable, semanticId .. ": " .. address)
			elseif not seen[assetId] then
				seen[assetId] = true
				table.insert(ids, assetId)
			end
		end
	end
	table.sort(ids, numericOrder)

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

	local open: { string } = {}
	for _, diagnostic in scanned.diagnostics do
		table.insert(open, "scan diagnostic: " .. diagnostic)
	end
	if #scanned.scanned == 0 then
		table.insert(open, "no file was scanned")
	end
	if #ids > 0 and permissions == nil then
		table.insert(open, "universe permission not checked: no permission reader was supplied")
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
	if census ~= nil then
		for _, entry in census.foreignOwned do
			table.insert(open, "foreign owner: " .. entry)
		end
		for _, entry in census.moderationNotApproved do
			table.insert(open, "moderation not approved: " .. entry)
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
	return check(options, scan(snapshot.files, options.scan))
end

return table.freeze {
	CONTRACT = CONTRACT,
	references = references,
	scan = scan,
	check = check,
	run = run,
}
