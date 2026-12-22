--!strict

export type ReferenceKind = "uri" | "field" | "call" | "semantic" | "instance"
export type Reference = {
	path: string,
	line: number,
	kind: ReferenceKind,
	assetId: string?,
	semanticId: string?,
	text: string,
}
export type Rules = {
	field: ((name: string) -> boolean)?,
	call: ((name: string) -> boolean)?,
}

type Syntax = "luau" | "data" | "plain"
type Span = { first: number, last: number }
type Found = {
	at: number,
	pass: number,
	kind: "uri" | "field" | "call" | "semantic" | "computed",
	raw: string,
	text: string,
}

local MAX_SAFE_ID = 9007199254740992
local SYNTAX: { [string]: Syntax } = {
	luau = "luau",
	lua = "luau",
	json = "data",
	jsonc = "data",
	rbxmx = "data",
	rbxlx = "data",
	toml = "plain",
	yaml = "plain",
	yml = "plain",
	csv = "plain",
	tsv = "plain",
	txt = "plain",
}
local DELIMITERS: { [string]: string } = { csv = ",", tsv = "\t" }
local ASSET_PREFIX = "rbxassetid://"
local THUMBNAIL_PREFIX = "rbxthumb:" .. "//"
local QUERY = "^[^\"'`%s<>\\]*"
local CALL_SUFFIXES: { string } = { "Asset", "AssetAsync", "AssetId" }
local ID_SUFFIXES: { string } =
	{ "assetid", "meshid", "textureid", "animationid", "soundid", "imageid", "modelid", "cageid" }
local ID_FIELD = "^i_*d_*()[\"']?%s*%]?%s*()[=:]"
local ANY_FIELD = "()[%w_]()[\"']?%s*%]?%s*()[=:]"
local TYPE_THEN_VALUE = "^%s*[%a_][%w_%.]*%??%s*=%s*()"
local WHOLE_ARGUMENT = "()%(%s*(%d[%d_]*)%s*%)"
local OPERATOR = "^%s*[%+%-%*/%%%^%.<>~]"

local function extensionOf(path: string): string
	return string.lower(string.match(path, "%.([%w]+)$") or "")
end

local function syntaxOf(path: string): Syntax?
	return SYNTAX[extensionOf(path)]
end

local function classify(raw: string): (string?, boolean)
	local unpadded = string.gsub(string.gsub(raw, "_", ""), "^0+", "")
	if string.match(raw, "^[%d_]+$") == nil or unpadded == "" then
		return nil, false
	end
	local value = tonumber(unpadded)
	if #unpadded > 16 or value == nil or value >= MAX_SAFE_ID then
		return nil, true
	end
	return string.format("%.0f", value), false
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

local function fieldNames(lower: string, any: boolean): () -> (number?, number?)
	local from = 1
	local joined, split = 0, 0
	return function(): (number?, number?)
		while any do
			local first, _, _, after, separator = string.find(lower, ANY_FIELD, from)
			if first == nil or type(after) ~= "number" or type(separator) ~= "number" then
				return nil, nil
			end
			from = after
			return after, separator
		end
		while true do
			if joined < from then
				joined = string.find(lower, "id", from, true) or math.huge
			end
			if split < from then
				split = string.find(lower, "i_", from, true) or math.huge
			end
			local at = math.min(joined, split)
			if at == math.huge then
				return nil, nil
			end
			from = at + 1
			local after, separator = string.match(lower, ID_FIELD, at)
			if type(after) == "number" and type(separator) == "number" then
				return after, separator
			end
		end
	end
end

local function holdsAssetText(lower: string, rules: Rules?): boolean
	if string.find(lower, "asset", 1, true) ~= nil then
		return true
	end
	if rules ~= nil and rules.call ~= nil and string.find(lower, "(", 1, true) ~= nil then
		return true
	end
	return (fieldNames(lower, rules ~= nil and rules.field ~= nil)()) ~= nil
end

local function spans(source: string): ({ Span }, { Span })
	local comments: { Span } = {}
	local literals: { Span } = {}
	local size = #source
	local code: (index: number, nested: boolean) -> number

	local function closeLong(from: number, level: number): number
		local _, finish = string.find(source, "]" .. string.rep("=", level) .. "]", from, true)
		return finish or size
	end
	local function quoted(index: number, quote: string): number
		local stop = "[\\\n" .. quote .. "]"
		local cursor = index + 1
		while true do
			local at = string.find(source, stop, cursor)
			if at == nil then
				return size
			end
			if string.sub(source, at, at) ~= "\\" then
				return at
			end
			cursor = at + 2
		end
	end
	local function interpolated(index: number): number
		local first, cursor = index, index + 1
		while true do
			local at = string.find(source, "[\\`{]", cursor)
			if at == nil then
				table.insert(literals, { first = first, last = size })
				return size
			end
			local character = string.sub(source, at, at)
			if character == "\\" then
				local _, unicode = string.find(source, "^\\u{%x*}", at)
				cursor = (unicode or at + 1) + 1
			elseif character == "`" then
				table.insert(literals, { first = first, last = at })
				return at
			else
				table.insert(literals, { first = first, last = at })
				first = code(at + 1, true)
				cursor = first + 1
			end
		end
	end

	code = function(index: number, nested: boolean): number
		local special = if nested then "[%-\"'`%[{}]" else "[%-\"'`%[]"
		local depth = 0
		while true do
			local at = string.find(source, special, index)
			if at == nil then
				return size
			end
			local character = string.sub(source, at, at)
			index = at + 1
			if character == "-" then
				if string.sub(source, index, index) == "-" then
					local level = string.match(source, "^%[(=*)%[", at + 2)
					local finish = if level
						then closeLong(at + 4 + #level, #level)
						else (string.find(source, "\n", at, true) or size + 1) - 1
					table.insert(comments, { first = at, last = finish })
					index = finish + 1
				end
			elseif character == "[" then
				local level = string.match(source, "^%[(=*)%[", at)
				if level then
					local finish = closeLong(at + 2 + #level, #level)
					table.insert(literals, { first = at, last = finish })
					index = finish + 1
				end
			elseif character == "{" then
				depth += 1
			elseif character == "}" then
				if depth == 0 then
					return at
				end
				depth -= 1
			elseif character == "`" then
				index = interpolated(at) + 1
			else
				local finish = quoted(at, character)
				table.insert(literals, { first = at, last = finish })
				index = finish + 1
			end
		end
	end
	code(1, false)
	return comments, literals
end

local function blank(source: string, ranges: { Span }): string
	if #ranges == 0 then
		return source
	end
	local out: { string } = {}
	local from = 1
	for _, range in ranges do
		table.insert(out, string.sub(source, from, range.first - 1))
		table.insert(out, (string.gsub(string.sub(source, range.first, range.last), "[^\n]", " ")))
		from = range.last + 1
	end
	table.insert(out, string.sub(source, from))
	return table.concat(out)
end

local function wordBefore(text: string, last: number, class: string): number
	local first = last + 1
	while first > 1 and string.find(string.sub(text, first - 1, first - 1), class) ~= nil do
		first -= 1
	end
	return first
end

local function addresses(text: string, add: (Found) -> ())
	local lower = string.lower(text)
	local from = 1
	while true do
		local first, last = string.find(lower, ASSET_PREFIX, from, true)
		if first == nil or last == nil then
			break
		end
		local digits = string.match(lower, "^%d+", last + 1)
		local following = last + 1 + #(digits or "")
		if
			digits
			and (
				string.find(lower, "^%.?[%w_{]", following) == nil
				or string.sub(lower, following, following + #ASSET_PREFIX - 1) == ASSET_PREFIX
			)
		then
			add { at = first, pass = 1, kind = "uri", raw = digits, text = ASSET_PREFIX .. digits }
		else
			add { at = first, pass = 1, kind = "computed", raw = "", text = "" }
		end
		from = last + 1
	end
	local function query(first: number, pass: number, address: string, label: string)
		local at = string.find(address, "[%?&;]id=")
		if at == nil then
			return
		end
		local digits, following = string.match(address, "^[%?&;]id=(%d*)(%.?[%w_{]?)", at)
		if digits and digits ~= "" and (following == "" or following == ".") then
			add { at = first, pass = pass, kind = "uri", raw = digits, text = label .. digits }
		else
			add { at = first, pass = pass, kind = "computed", raw = "", text = "" }
		end
	end
	for first, address in string.gmatch(lower, "()asset/?(%?[^\"'`%s<>\\]*)") do
		if type(first) == "number" and type(address) == "string" then
			query(first, 2, address, "asset?id=")
		end
	end
	from = 1
	while true do
		local first, last = string.find(lower, THUMBNAIL_PREFIX, from, true)
		if first == nil or last == nil then
			break
		end
		local address = "&" .. (string.match(lower, QUERY, last + 1) or "")
		if string.match(address .. "&", "[?&;/]type=asset&") ~= nil then
			query(first, 3, address, "thumbnail type=asset id=")
		end
		from = last + 1
	end
end

local function uris(text: string): ({ string }, boolean)
	local ids: { string } = {}
	local malformed = false
	addresses(text, function(entry: Found)
		if entry.kind == "computed" then
			malformed = true
		else
			table.insert(ids, entry.raw)
		end
	end)
	return ids, malformed
end

local function fields(text: string, syntax: Syntax, rules: Rules?, add: (Found) -> ())
	local custom = if rules then rules.field else nil
	local isField = custom or contentField
	for after, separator in fieldNames(string.lower(text), custom ~= nil) do
		if after == nil or separator == nil then
			break
		end
		local start = wordBefore(text, after - 1, "[%w_]")
		start += #(string.match(string.sub(text, start, after - 1), "^%d+") or "")
		if start >= after then
			continue
		end
		local name = string.sub(text, start, after - 1)
		if not isField(name) then
			continue
		end
		local assigned = string.sub(text, separator, separator) == "="
		local quote = string.sub(text, after, after)
		local form: number? = nil
		local value = separator + 1
		if quote == '"' or quote == "'" then
			local opened = string.sub(text, start - 1, start - 1) == quote
			local bracketed = string.find(string.sub(text, after + 1, separator - 1), "]", 1, true) ~= nil
			if opened and assigned and (bracketed or syntax == "plain") then
				form = 6
			elseif opened and not assigned and not bracketed and quote == '"' then
				form = 7
			end
		elseif string.find(string.sub(text, after, separator - 1), "]", 1, true) == nil then
			if assigned then
				form = 4
			elseif syntax == "plain" then
				form = 7
			else
				local typed = string.match(text, TYPE_THEN_VALUE, value)
				if type(typed) == "number" then
					form, value = 5, typed
				end
			end
		end
		if form == nil then
			continue
		end
		local opening, digits, finish = string.match(text, "^%s*([\"']?)(%d[%d_]*)()", value)
		if type(opening) ~= "string" or type(digits) ~= "string" or type(finish) ~= "number" then
			continue
		end
		if opening ~= "" then
			if string.sub(text, finish, finish) ~= opening or string.find(digits, "_", 1, true) ~= nil then
				continue
			end
		elseif string.find(text, "^[%w_%.]", finish) ~= nil then
			continue
		elseif syntax == "luau" and string.find(text, OPERATOR, finish) ~= nil then
			add { at = start, pass = form, kind = "computed", raw = "", text = "" }
			continue
		elseif syntax == "plain" and string.find(text, "^[%-:/]", finish) ~= nil then
			continue
		end
		add { at = start, pass = form, kind = "field", raw = digits, text = name .. " = " .. digits }
	end
end

local function columns(text: string, usual: string, rules: Rules?, add: (Found) -> ())
	local custom = if rules then rules.field else nil
	local heading = string.match(text, "^[^\r\n]*") or ""
	local delimiter = if string.find(heading, usual, 1, true) == nil
			and string.find(heading, ";", 1, true) ~= nil
		then ";"
		else usual
	local boundary = "[" .. delimiter .. "\r\n]"
	local wanted: { [number]: string } = {}
	local size = #text
	local at = if string.sub(text, 1, 3) == "\239\187\191" then 4 else 1
	local column, header = 1, true
	while at <= size do
		local first, last = at, 0
		if string.sub(text, at, at) == '"' then
			first = at + 1
			local from = first
			while true do
				local closing = string.find(text, '"', from, true) or size + 1
				last = closing - 1
				at = closing + 1
				if string.sub(text, at, at) ~= '"' then
					break
				end
				from = at + 1
			end
		end
		local ending = string.find(text, boundary, at) or size + 1
		if last == 0 then
			last = ending - 1
		end
		local value = string.match(string.sub(text, first, last), "^%s*(.-)%s*$") or ""
		if header then
			local named = if custom then custom(value) else contentField((string.gsub(value, "[%s%-]", "_")))
			wanted[column] = if named then value else nil
		elseif wanted[column] ~= nil and string.match(value, "^%d+$") ~= nil then
			add { at = first, pass = 6, kind = "field", raw = value, text = wanted[column] .. " = " .. value }
		end
		at = ending + 1
		if string.sub(text, ending, ending) == delimiter then
			column += 1
		else
			if header and next(wanted) == nil then
				return
			end
			column, header = 1, false
			at = string.match(text, "^\r?\n()", ending) or at
		end
	end
end

local function calls(code: string, rules: Rules?, add: (Found) -> ())
	local isCall = if rules and rules.call then rules.call else assetCall
	for opening, digits in string.gmatch(code, WHOLE_ARGUMENT) do
		if type(opening) ~= "number" or type(digits) ~= "string" then
			continue
		end
		local last = wordBefore(code, opening - 1, "%s") - 1
		local first = wordBefore(code, last, "[%w_]")
		first += #(string.match(string.sub(code, first, last), "^%d+") or "")
		local name = string.sub(code, first, last)
		if name == "" or not isCall(name) then
			continue
		end
		local owner = wordBefore(code, wordBefore(code, first - 1, "[%w_%.:]") - 1, "%s")
		if
			owner < first
			and string.find(string.sub(code, math.max(1, owner - 9), owner - 1), "%f[%w_]function$") ~= nil
		then
			continue
		end
		add { at = first, pass = 8, kind = "call", raw = digits, text = name .. "(" .. digits .. ")" }
	end
end

local function semantics(text: string, syntax: Syntax, add: (Found) -> ())
	local from = 1
	while true do
		local first, last = string.find(text, "asset:", from, true)
		if first == nil or last == nil then
			break
		end
		from = last + 1
		local before = string.sub(text, first - 1, first - 1)
		local quote = if first > 1 and string.find(before, "[\"'`]") ~= nil then before else nil
		if quote == nil and (syntax ~= "plain" or (first > 1 and string.find(before, "[%s,;=:%[]") == nil)) then
			continue
		end
		local id = string.match(text, "^%w[%w%._%-:]*", from) or ""
		local following = string.sub(text, from + #id, from + #id)
		local ended = if quote then following == quote else following == "" or string.find(following, "[%s,;%]]") ~= nil
		if ended and id ~= "" and string.sub(id, -1) ~= ":" then
			add { at = first, pass = 9, kind = "semantic", raw = id, text = "asset:" .. id }
		elseif quote == nil or (id == "" and string.find(following, "^%s") ~= nil) then
			continue
		elseif id ~= "" or following ~= quote or string.find(text, "^%s*%.%.", from + 1) ~= nil then
			add { at = first, pass = 9, kind = "computed", raw = "", text = "" }
		end
	end
end

local function read(path: string, source: string, rules: Rules?): ({ Reference }, { string }, { string })
	local references: { Reference } = {}
	local computed: { string } = {}
	local diagnostics: { string } = {}
	local syntax: Syntax = syntaxOf(path) or "data"
	local found: { Found } = {}
	local function add(entry: Found)
		table.insert(found, entry)
	end
	local delimiter = DELIMITERS[extensionOf(path)]
	if delimiter ~= nil then
		columns(source, delimiter, rules, add)
	end
	if #found == 0 and not holdsAssetText(string.lower(source), rules) then
		return references, computed, diagnostics
	end
	local text = source
	if syntax == "luau" then
		local named = (rules ~= nil and rules.call ~= nil) or string.find(source, "Asset", 1, true) ~= nil
		local called = named and string.find(source, "%(%s*[%d%-]") ~= nil
		if called or string.find(source, "--", 1, true) ~= nil then
			local comments, literals = spans(source)
			text = blank(source, comments)
			if called then
				calls(blank(text, literals), rules, add)
			end
		end
	elseif syntax == "data" then
		text = string.gsub(source, "\\/", "/")
	end
	addresses(text, add)
	fields(text, syntax, rules, add)
	semantics(text, syntax, add)
	table.sort(found, function(left: Found, right: Found): boolean
		return left.at < right.at
	end)

	local line, from = 1, 1
	local lines: { { Found } } = {}
	local numbers: { number } = {}
	for _, entry in found do
		while true do
			local newline = string.find(text, "\n", from, true)
			if newline == nil or newline >= entry.at then
				break
			end
			line += 1
			from = newline + 1
		end
		if numbers[#numbers] ~= line then
			local started: { Found } = {}
			table.insert(numbers, line)
			table.insert(lines, started)
		end
		table.insert(lines[#lines], entry)
	end
	for index, entries in lines do
		local number = numbers[index]
		local place = ("%s:%d"):format(path, number)
		table.sort(entries, function(left: Found, right: Found): boolean
			return if left.pass ~= right.pass then left.pass < right.pass else left.at < right.at
		end)
		local seen: { [string]: boolean } = {}
		local assembled = false
		for _, entry in entries do
			local kind = entry.kind
			if kind == "computed" then
				assembled = true
			elseif kind == "semantic" then
				if not seen[entry.text] then
					seen[entry.text] = true
					table.insert(
						references,
						{ path = path, line = number, kind = kind, semanticId = entry.raw, text = entry.text }
					)
				end
			else
				local assetId, outOfRange = classify(entry.raw)
				if outOfRange then
					table.insert(diagnostics, ("%s: asset id out of range: %s"):format(place, entry.raw))
				elseif assetId ~= nil and not seen[assetId] then
					seen[assetId] = true
					table.insert(
						references,
						{ path = path, line = number, kind = kind, assetId = assetId, text = entry.text }
					)
				end
			end
		end
		if assembled then
			table.insert(computed, place)
		end
	end
	return references, computed, diagnostics
end

return table.freeze {
	classify = classify,
	syntaxOf = syntaxOf,
	uris = uris,
	read = read,
}
