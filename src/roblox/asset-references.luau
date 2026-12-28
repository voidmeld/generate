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

type Syntax = "luau" | "data" | "plain" | "prose"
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
	csv = "prose",
	tsv = "prose",
	txt = "prose",
}
local MARKUP: { [string]: boolean } = { rbxmx = true, rbxlx = true }
local DELIMITERS: { [string]: { string } } = { csv = { ",", ";", "\t", "|" }, tsv = { "\t", ",", ";", "|" } }
local ASSET_PREFIX = "rbxassetid://"
local THUMBNAIL_PREFIX = "rbxthumb:" .. "//"
local PROVENANCE = "SourceAssetId"
local CDATA = "<![CDATA["
local QUERY = "^[^\"'`%s<>\\]*"
local CALL_SUFFIXES: { string } = { "Asset", "AssetAsync", "AssetId" }
local ID_SUFFIXES: { string } =
	{ "assetid", "meshid", "textureid", "animationid", "soundid", "imageid", "modelid", "cageid" }
local ID_STEMS: { string } = { "asset", "mesh", "texture", "animation", "sound", "image", "model", "cage" }
local ID_FIELD = "^i_*d_*s?_*%d*()[\"']?%s*%]?%s*[%.%+]*()[=:]"
local ANY_FIELD = "()[%w_]()[\"']?%s*%]?%s*[%.%+]*()[=:]"
local NOTHING: { [string]: boolean } =
	{ [""] = true, ["nil"] = true, ["null"] = true, ["none"] = true, ["~"] = true, ["true"] = true, ["false"] = true }
local HANGING: { [string]: boolean } =
	{ ["or"] = true, ["and"] = true, ["if"] = true, ["then"] = true, ["else"] = true, ["elseif"] = true }
local ENTITIES: { [string]: string } = { quot = '"', apos = "'", lt = "<", gt = ">", amp = "&" }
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
	local lower = string.gsub(string.lower(name), "[^%w]", "")
	lower = string.gsub(string.gsub(lower, "%d+$", ""), "ids$", "id")
	for _, suffix in ID_SUFFIXES do
		if string.sub(lower, -#suffix) == suffix then
			return true
		end
	end
	return false
end

local function property(name: string): boolean
	return name ~= PROVENANCE and contentField(name)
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
	if rules ~= nil and (rules.field ~= nil or rules.call ~= nil) then
		return true
	end
	for _, stem in ID_STEMS do
		if string.find(lower, stem, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function trim(value: string): string
	return string.match(value, "^%s*(.-)%s*$") or ""
end

local function quoted(source: string, index: number, quote: string): number
	local stop = "[\\\n" .. quote .. "]"
	local cursor = index + 1
	while true do
		local at = string.find(source, stop, cursor)
		if at == nil then
			return #source
		end
		if string.sub(source, at, at) ~= "\\" then
			return at
		end
		local escaped = string.match(source, "^z%s*()", at + 1) or string.match(source, "^\r\n()", at + 1)
		cursor = if type(escaped) == "number" then escaped else at + 2
	end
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
				local finish = quoted(source, at, character)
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

local function addresses(text: string, syntax: Syntax, add: (Found) -> (), preLower: string?)
	local lower = preLower or string.lower(text)
	local literal = syntax == "luau" or syntax == "data"
	local function record(first: number, pass: number, digits: string, following: number, label: string)
		local partial = digits == ""
			or (string.find(lower, "^%.?[%w_{]", following) ~= nil and string.sub(
				lower,
				following,
				following + #ASSET_PREFIX - 1
			) ~= ASSET_PREFIX and string.sub(lower, following, following + #THUMBNAIL_PREFIX - 1) ~= THUMBNAIL_PREFIX and string.find(
				lower,
				"^https?:",
				following
			) == nil)
			or (
				syntax == "luau"
				and string.find(lower, "^[\"'`]%s*%.%.", following) ~= nil
				and string.find(lower, "^[\"'`]%s*%.%.%s*[\"'][^%d]", following) == nil
			)
		if partial then
			add { at = first, pass = pass, kind = "computed", raw = "", text = "" }
			return
		end
		add { at = first, pass = pass, kind = "uri", raw = digits, text = label .. digits }
		if literal and string.find(lower, "^%s*[,;|]%s*%d+%s*[\"'`,;|]", following) ~= nil then
			add { at = first, pass = pass, kind = "computed", raw = "", text = "" }
		end
	end
	local from = 1
	while true do
		local first, last = string.find(lower, ASSET_PREFIX, from, true)
		if first == nil or last == nil then
			break
		end
		local digits = string.match(lower, "^%d+", last + 1) or ""
		record(first, 1, digits, last + 1 + #digits, ASSET_PREFIX)
		from = last + 1
	end
	local function query(first: number, start: number, finish: number, pass: number, label: string): number?
		local at = string.find(string.sub(lower, start, finish), "[%?&;]id=")
		if at == nil then
			return nil
		end
		local digits = string.match(lower, "^%d+", start + at + 3) or ""
		local following = start + at + 3 + #digits
		record(first, pass, digits, following, label)
		return following
	end
	from = 1
	while true do
		local first, last = string.find(lower, "asset/?%?", from)
		if first == nil or last == nil then
			break
		end
		local _, finish = string.find(lower, QUERY, last)
		from = query(first, last, finish or last, 2, "asset?id=") or last + 1
	end
	from = 1
	while true do
		local first, last = string.find(lower, THUMBNAIL_PREFIX, from, true)
		if first == nil or last == nil then
			break
		end
		local _, finish = string.find(lower, QUERY, last + 1)
		local again = string.find(lower, THUMBNAIL_PREFIX, last + 1, true)
		finish = math.min(finish or last, (again or math.huge) - 1)
		local address = "&" .. string.sub(lower, last + 1, finish) .. "&"
		if string.find(address, "[?&;]type=asset&") ~= nil then
			if string.find(lower, "^id=", last + 1) ~= nil then
				local digits = string.match(lower, "^%d+", last + 4) or ""
				record(first, 3, digits, last + 4 + #digits, "thumbnail type=asset id=")
			elseif query(first, last + 1, finish, 3, "thumbnail type=asset id=") == nil then
				add { at = first, pass = 3, kind = "computed", raw = "", text = "" }
			end
		end
		from = last + 1
	end
end

local function uris(text: string): ({ string }, boolean)
	local ids: { string } = {}
	local malformed = false
	addresses(text, "data", function(entry: Found)
		if entry.kind == "computed" then
			malformed = true
		else
			table.insert(ids, entry.raw)
		end
	end)
	return ids, malformed
end

local function weigh(value: string): (string?, boolean)
	if string.find(value, "^%d+$") ~= nil then
		return value, false
	end
	local lower = string.lower(value)
	local thumbnail = string.match(lower, "^" .. THUMBNAIL_PREFIX .. ".-type=(%a+)")
	if
		NOTHING[trim(lower)]
		or (string.find(value, "^[%a_]+$") ~= nil and contentField(value))
		or string.find(lower, "^rbxasset://") ~= nil
		or (thumbnail ~= nil and thumbnail ~= "asset")
	then
		return nil, false
	end
	local ids, malformed = uris(value)
	if #ids == 0 and not malformed and string.find(value, "^asset:%S") == nil then
		return nil, true
	end
	return nil, string.find("," .. value .. ",", "[,;|%s]%d+[,;|%s]") ~= nil
end

local function expression(text: string, from: number): string
	local depth, cursor = 0, from
	while true do
		local at = string.find(text, "[%(%){}%[%],;\n\"'`]", cursor)
		if at == nil then
			return string.sub(text, from)
		end
		local character = string.sub(text, at, at)
		cursor = at + 1
		if string.find(character, "[\"'`]") ~= nil then
			cursor = quoted(text, at, character) + 1
		elseif string.find(character, "[%({%[]") ~= nil then
			depth += 1
		elseif depth > 0 then
			if string.find(character, "[%)}%]]") ~= nil then
				depth -= 1
			end
		elseif character ~= "\n" then
			return string.sub(text, from, at - 1)
		else
			local before = string.sub(text, math.max(from, at - 16), at - 1)
			local hanging = HANGING[string.match(text, "^%s*(%a+)", at) or ""]
				or HANGING[string.match(before, "(%a+)%s*$") or ""]
				or string.find(text, "^%s*%.%.", at) ~= nil
				or string.find(before, "%.%.%s*$") ~= nil
			if not hanging then
				return string.sub(text, from, at - 1)
			end
		end
	end
end

local function holdsOperand(text: string): boolean
	for at, token in string.gmatch(text, "()%f[%w_%.](%d[%w_%.]*)") do
		if type(at) ~= "number" or type(token) ~= "string" or string.find(token, "^[0_%.]+$") ~= nil then
			continue
		end
		local before = string.match(string.sub(text, math.max(1, at - 16), at - 1), "([%a%.%(]*)%s*[\"'`]?$") or ""
		if string.sub(before, -1) == "(" then
			if string.find(text, "^[\"'`]?%s*%)", at + #token) ~= nil then
				return true
			end
		elseif string.sub(before, -2) == ".." or HANGING[string.match(before, "%a+$") or ""] then
			return true
		end
	end
	for word, inner in string.gmatch(text, "(%a+)%s*(%b{})") do
		if HANGING[word or ""] and string.find(inner or "", "%f[%w_%.]%d*[1-9]") ~= nil then
			return true
		end
	end
	return false
end

local function entries(whole: string, isField: (string) -> boolean, take: (string) -> ()): boolean
	local unread = false
	for address in string.gmatch(whole, "%a+://[^%s\"'`<>]*") do
		if string.find(address, "%d") == nil then
			continue
		end
		local _, refused = weigh((string.gsub(address, "[%]%)},;]+$", "")))
		unread = unread or refused
	end
	local inner = string.gsub(whole, "%a+://[^%s\"'`<>]*", "")
	for first, token, last in string.gmatch(inner, "()%f[%w_%.](%d[%w_%.]*)()") do
		if type(first) ~= "number" or type(token) ~= "string" or type(last) ~= "number" then
			continue
		end
		local before = string.sub(inner, math.max(1, first - 64), first - 1)
		local key = string.match(before, "([%w_][%w_%-%. ]*)[\"']?%s*%]?%s*[=:]%s*[\"'`]?$")
		local index = string.sub(before, -1) == "[" and string.find(inner, "^%]%s*=", last) ~= nil
		if index or string.find(token, "^[0_%.]+$") ~= nil or (key ~= nil and isField(key)) then
			continue
		end
		if
			key == nil
			and string.find(before, "[{%[,;]%s*[\"'`]?$") ~= nil
			and string.find(token, "^%d+$") ~= nil
			and string.find(inner, "^[\"'`]?%s*[,;}%]]", last) ~= nil
		then
			take(token)
		else
			unread = true
		end
	end
	return unread
end

local function list(text: string, at: number, isField: (string) -> boolean, take: (string) -> ()): boolean
	local whole = string.match(text, if string.sub(text, at, at) == "{" then "^%b{}" else "^%b[]", at)
	return whole == nil or entries(whole, isField, take)
end

local function bare(scalar: string, take: (string) -> ()): boolean
	local plain = if string.find(scalar, "^%d[%d_]*$") ~= nil then string.gsub(scalar, "_", "") else scalar
	local digits, unread = weigh(plain)
	if digits ~= nil then
		take(digits)
	end
	return unread
end

local function uncommented(text: string, at: number): string
	return trim((string.gsub(string.match(text, "^[^\r\n]*", at) or "", "%s*#.*$", "")))
end

local function plainValue(text: string, at: number, isField: (string) -> boolean, take: (string) -> ()): boolean
	local rest = uncommented(text, at)
	if rest ~= "" then
		local head, tail = string.match(rest, "^([^,}%]]*)(.*)$")
		return bare(trim(head or ""), take) or string.find(tail or "", "^,%s*%d") ~= nil
	end
	local margin = #(string.match(text, "^[ \t%-]*", wordBefore(text, at - 1, "[^\n]")) or "")
	local unread = false
	local newline = string.find(text, "\n", at, true)
	while newline ~= nil do
		local indent = #(string.match(text, "^[ \t]*", newline + 1) or "")
		local first = newline + 1 + indent
		local scalar = uncommented(text, first)
		newline = string.find(text, "\n", first, true)
		if scalar == "" then
			continue
		end
		local item = string.find(scalar, "^%-%s") ~= nil or scalar == "-"
		if indent < margin or (indent == margin and not item) then
			break
		elseif string.find(scalar, "^[%[{]") ~= nil then
			return list(text, first, isField, take) or unread
		end
		while item and string.find(scalar, "^%-%s") ~= nil do
			scalar = trim(string.sub(scalar, 2))
		end
		if string.find(scalar .. " ", "^[\"']?[%w_][%w_%-%. ]*[\"']?%s*:%s") ~= nil then
			unread = entries(scalar, isField, take) or unread
		elseif scalar ~= "-" then
			local _, content = string.match(scalar, "^([\"'])(.*)%1$")
			unread = bare(content or scalar, take) or unread
		end
	end
	return unread
end

local function value(
	text: string,
	from: number,
	syntax: Syntax,
	isField: (string) -> boolean,
	take: (string) -> ()
): boolean
	local literal = syntax == "luau" or syntax == "data"
	local at = from + #(string.match(text, if literal then "^%s*" else "^[ \t]*", from) or "")
	if syntax == "luau" then
		local nested = string.match(text, "^[%(%s]*(){", at) or string.match(text, "^[%w_%.]*[fF]reeze[%(%s]*(){", at)
		at = if type(nested) == "number" then nested else at
	end
	while syntax == "data" do
		local after = string.match(text, "^/%*.-%*/%s*()", at) or string.match(text, "^//[^\n]*%s*()", at)
		if type(after) ~= "number" then
			break
		end
		at = after
	end
	local opening = string.sub(text, at, at)
	local content: string? = nil
	local following = at
	if opening == '"' or opening == "'" or (opening == "`" and syntax == "luau") then
		local triple = string.rep(opening, 3)
		if syntax == "plain" and string.sub(text, at, at + 2) == triple then
			local first, last = string.find(text, triple, at + 3, true)
			content = string.sub(text, at + 3, (first or #text + 1) - 1)
			following = (last or #text) + 1
		else
			local finish = quoted(text, at, opening)
			local closed = finish > at and string.sub(text, finish, finish) == opening
			content = string.sub(text, at + 1, if closed then finish - 1 else finish)
			following = finish + 1
		end
	elseif syntax == "luau" then
		local level = string.match(text, "^%[(=*)%[", at)
		if level ~= nil then
			local first, last = string.find(text, "]" .. level .. "]", at, true)
			content = string.sub(text, at + 2 + #level, (first or #text + 1) - 1)
			following = (last or #text) + 1
		end
	end
	if content ~= nil then
		if syntax == "luau" and string.find(text, "^%s*%.%.", following) ~= nil then
			return true
		end
		local digits, unread = weigh(content)
		if digits ~= nil then
			take(digits)
		end
		return unread or (syntax == "luau" and holdsOperand(expression(text, following)))
	end
	if opening == "{" or (opening == "[" and syntax ~= "luau") then
		return list(text, at, isField, take)
	end
	if syntax == "plain" then
		return plainValue(text, at, isField, take)
	elseif syntax == "data" then
		return bare(string.match(text, "^[%w_%.%+%-]*", at) or "", take)
	elseif syntax == "prose" then
		local scalar = string.match(text, "^[%w_%.%+%-:/]*", at) or ""
		return bare((string.gsub(scalar, "[%.:]$", "")), take)
	end
	local digits = string.match(text, "^%d[%d_]*", at)
	if digits == nil then
		return string.find(text, "^[%-%.]%s*%d", at) ~= nil or holdsOperand(expression(text, at))
	end
	local finish = at + #digits
	if string.find(text, "^[%w_%.]", finish) ~= nil or string.find(text, OPERATOR, finish) ~= nil then
		return true
	end
	take(digits)
	return holdsOperand(expression(text, finish))
end

local function annotation(text: string, from: number): number?
	if string.find(text, "^%s*[%a_{%(\"'%[]", from) == nil then
		return nil
	end
	local depth, cursor = 0, from
	while true do
		local at = string.find(text, "[%(%){}%[%]<>,;=\n\"'`]", cursor)
		if at == nil then
			return nil
		end
		local character = string.sub(text, at, at)
		local before = string.sub(text, at - 1, at - 1)
		cursor = at + 1
		if string.find(character, "[\"'`]") ~= nil then
			cursor = quoted(text, at, character) + 1
		elseif string.find(character, "[%({%[]") ~= nil then
			depth += 1
		elseif character == "<" then
			if string.find(before, "[%w_]") == nil then
				return nil
			end
			depth += 1
		elseif character == ">" and before == "-" then
			continue
		elseif depth > 0 then
			if string.find(character, "[%)}%]>]") ~= nil then
				depth -= 1
			end
		elseif character == "=" then
			local compared = string.sub(text, at + 1, at + 1) == "=" or before == "~"
			return if compared then nil else at + 1
		elseif character ~= "\n" then
			return nil
		elseif
			string.find(text, "^%s*[|&=]", at) == nil
			and string.find(string.sub(text, math.max(from, at - 8), at - 1), "[|&:]%s*$") == nil
			and string.find(string.sub(text, from, at - 1), "%S") ~= nil
		then
			return nil
		end
	end
end

local function fields(
	text: string,
	syntax: Syntax,
	within: (number) -> boolean,
	rules: Rules?,
	add: (Found) -> (),
	preLower: string?
)
	local custom = if rules then rules.field else nil
	local isField = custom or contentField
	local lower = preLower or string.lower(text)

	local function read(name: string, start: number, at: number, form: number, strict: boolean, outer: number?)
		local taken: { string } = {}
		local function take(raw: string)
			table.insert(taken, raw)
		end
		local unread = value(text, at, syntax, isField, take)
		if unread and syntax == "luau" and within(outer or at - 1) then
			table.clear(taken)
			strict = false
			unread = value(text, at, "data", isField, take)
		end
		if unread and (strict or string.find(text, "^%s*[\"'`]?%s*%-?%d", at) ~= nil) then
			add { at = start, pass = form, kind = "computed", raw = "", text = "" }
		end
		for _, raw in taken do
			add { at = start, pass = form, kind = "field", raw = raw, text = name .. " = " .. raw }
		end
	end

	local assigned: { [number]: boolean } = {}
	local function assignments(inside: number): boolean
		local first = wordBefore(text, inside, "[^\n]")
		local names, at = string.match(text, "^[ \t]*([%w_%.,\t ]*,[%w_%.,\t ]*)=()", first)
		if type(names) ~= "string" or type(at) ~= "number" or string.sub(text, at, at) == "=" then
			return false
		end
		if assigned[first] then
			return true
		end
		assigned[first] = true
		local places: { number } = {}
		local cursor = at
		while true do
			cursor += #(string.match(text, "^%s*", cursor) or "")
			table.insert(places, cursor)
			cursor += #expression(text, cursor) + 1
			if string.sub(text, cursor - 1, cursor - 1) ~= "," then
				break
			end
		end
		local index = 0
		for path in string.gmatch(names, "[^,]+") do
			index += 1
			local name = string.match(path, "([%w_]+)%s*$") or ""
			if isField(name) then
				read(name, first, places[math.min(index, #places)], 4, true, at - 1)
			end
		end
		return true
	end

	for after, separator in fieldNames(lower, custom ~= nil) do
		if after == nil or separator == nil then
			break
		end
		local quote = string.sub(text, after, after)
		local keyed = quote == '"' or quote == "'"
		local class = if keyed then "[%w_%-%. ]" elseif syntax == "plain" then "[%w_%-]" else "[%w_]"
		local start = wordBefore(text, after - 1, class)
		if keyed then
			if string.sub(text, start - 1, start - 1) ~= quote then
				continue
			end
		else
			start += #(string.match(string.sub(text, start, after - 1), "^%d+") or "")
		end
		if start >= after or not isField(string.sub(text, start, after - 1)) then
			continue
		end
		local name = string.sub(text, start, after - 1)
		local equals = string.sub(text, separator, separator) == "="
		local bracketed = string.find(string.sub(text, after, separator - 1), "]", 1, true) ~= nil
		if (equals or not keyed) and string.find(text, if equals then "^==" else "^://", separator) ~= nil then
			continue
		elseif string.find(string.sub(text, separator - 1, separator - 1), "[%.%+]") ~= nil then
			if syntax == "luau" and equals and not within(separator) then
				add { at = start, pass = 4, kind = "computed", raw = "", text = "" }
			end
		elseif keyed then
			if equals and (bracketed or syntax == "plain") then
				read(name, start, separator + 1, 6, syntax == "luau" or syntax == "plain")
			elseif not equals and not bracketed then
				read(name, start, separator + 1, 7, syntax == "data" or syntax == "plain")
			end
		elseif bracketed then
			continue
		elseif equals then
			local preceding = string.sub(text, math.max(1, start - 80), start - 1)
			if syntax ~= "luau" then
				read(name, start, separator + 1, 4, syntax == "plain")
			elseif string.find(preceding, "%f[%w_]type%s+$") ~= nil then
				continue
			elseif string.find(preceding, ",[%w_%.\t ]*$") == nil or not assignments(start) then
				read(name, start, separator + 1, 4, true)
			end
		elseif syntax == "plain" or syntax == "prose" then
			read(name, start, separator + 1, 7, syntax == "plain")
		else
			local typed = annotation(text, separator + 1)
			if typed ~= nil then
				read(name, start, typed, 5, syntax == "luau")
			end
		end
	end
	if syntax == "luau" then
		for after in string.gmatch(lower, "id_*s?_*%d*()[ \t]*,[%w_%.,\t ]*=") do
			if type(after) == "number" then
				assignments(after - 1)
			end
		end
		for start, name, at in string.gmatch(text, "()SetAttribute%s*%(%s*[\"']([^\"'\n]+)[\"']%s*,()") do
			if type(start) == "number" and type(name) == "string" and type(at) == "number" and isField(name) then
				read(name, start, at, 6, true)
			end
		end
	end
end

local function sections(text: string, isField: (string) -> boolean, add: (Found) -> ())
	local function names(path: string): boolean
		for part in string.gmatch(path, "[^%.]+") do
			if isField(trim((string.gsub(part, "[\"']", "")))) then
				return true
			end
		end
		return false
	end
	local owned, nested = false, false
	for at, line in string.gmatch(text, "()([^\n]+)") do
		if type(at) ~= "number" or type(line) ~= "string" then
			continue
		end
		local content = uncommented(line, 1)
		local header = string.match(content, "^%[%[?([^%[%],=]*%a[^%[%],=]*)%]%]?$")
		local key = string.match(content, "^([%w_%-%.\"' ]+)=")
		if header ~= nil then
			owned, nested = names(header), false
		elseif key ~= nil then
			nested = owned or names(string.match(key, "^(.*)%.") or "")
		end
		local unread = nested
			and entries(content, isField, function(raw: string)
				add { at = at, pass = 4, kind = "field", raw = raw, text = trim(key or "") .. " = " .. raw }
			end)
		if unread then
			add { at = at, pass = 4, kind = "computed", raw = "", text = "" }
		end
	end
end

type Cell = { at: number, value: string, quoted: boolean }

local function row(text: string, from: number, delimiter: string): ({ Cell }, number)
	local boundary = "[" .. string.gsub(delimiter, "%p", "%%%0") .. "\r\n]"
	local cells: { Cell } = {}
	local size = #text
	local at = from
	while true do
		local first = at
		local last: number? = nil
		if string.sub(text, at, at) == '"' then
			first = at + 1
			local cursor = first
			while true do
				local closing = string.find(text, '"', cursor, true) or size + 1
				last = closing - 1
				at = closing + 1
				if string.sub(text, at, at) ~= '"' then
					break
				end
				cursor = at + 1
			end
		end
		local ending = string.find(text, boundary, at) or size + 1
		local content = trim(string.sub(text, first, last or ending - 1))
		table.insert(cells, { at = first, value = content, quoted = last ~= nil })
		if string.sub(text, ending, ending) ~= delimiter then
			local _, final = string.find(text, "^\r?\n", ending)
			return cells, (final or ending) + 1
		end
		at = ending + 1
	end
end

local function columns(text: string, delimiters: { string }, rules: Rules?, add: (Found) -> ())
	local custom = if rules then rules.field else nil
	local size = #text
	local at = if string.sub(text, 1, 3) == "\239\187\191" then 4 else 1
	local delimiter = delimiters[1]
	local wanted: { [number]: string } = {}

	local function names(cell: Cell): boolean
		if custom ~= nil then
			return custom(cell.value)
		end
		for _, other in delimiters do
			if not cell.quoted and other ~= delimiter and string.find(cell.value, other, 1, true) ~= nil then
				return false
			end
		end
		return string.find(cell.value, "://", 1, true) == nil
			and contentField((string.gsub(string.gsub(cell.value, "%b()", ""), ":.*$", "")))
	end
	local function unread(place: number)
		add { at = place, pass = 6, kind = "computed", raw = "", text = "" }
	end

	while at <= size and next(wanted) == nil do
		local line = string.match(text, "^[^\r\n]*", at) or ""
		local declared = string.match(line, '^"?[sS][eE][pP]=(.)')
		if declared ~= nil then
			delimiters = { declared }
		end
		for _, candidate in delimiters do
			delimiter = candidate
			for column, cell in (row(text, at, delimiter)) do
				if declared == nil and names(cell) then
					wanted[column] = cell.value
				end
			end
			if next(wanted) ~= nil then
				break
			end
		end
		local passed = declared ~= nil or string.find(line, "^[%s,;|]*$") ~= nil or string.find(line, "^%s*[#/]") ~= nil
		if next(wanted) == nil and not passed then
			break
		end
		local _, following = row(text, at, delimiter)
		at = following
	end

	local above: { [number]: number } = {}
	if next(wanted) == nil then
		delimiter = delimiters[1]
		for _, candidate in delimiters do
			if string.find(string.match(text, "^[^\r\n]*", at) or "", candidate, 1, true) ~= nil then
				delimiter = candidate
				break
			end
		end
	end
	while at <= size do
		local cells, following = row(text, at, delimiter)
		local named: { [number]: number } = {}
		for column, cell in cells do
			local heading = wanted[column]
			if heading ~= nil then
				local digits, refused = weigh(cell.value)
				if digits ~= nil then
					local label = heading .. " = " .. digits
					add { at = cell.at, pass = 6, kind = "field", raw = digits, text = label }
				elseif refused then
					unread(cell.at)
				end
			elseif string.find(cell.value, "^'?%d") ~= nil then
				local source = above[column] or named[column - 1]
				if source ~= nil then
					unread(source)
				end
			elseif string.find(cell.value, "[iI][dD]") ~= nil and names(cell) then
				named[column] = cell.at
			end
		end
		above = named
		at = following
	end
end

local function calls(text: string, code: string, rules: Rules?, add: (Found) -> ())
	local isCall = if rules and rules.call then rules.call else assetCall
	for first, name, opening in string.gmatch(code, "()%f[%w_]([%w_]+)%s*()%(") do
		if type(first) ~= "number" or type(name) ~= "string" or type(opening) ~= "number" or not isCall(name) then
			continue
		end
		local owner = wordBefore(code, wordBefore(code, first - 1, "[%w_%.:]") - 1, "%s")
		if
			owner < first
			and string.find(string.sub(code, math.max(1, owner - 9), owner - 1), "%f[%w_]function$") ~= nil
		then
			continue
		end
		local digits = string.match(text, "^%(%s*(%d[%d_]*)%s*%)", opening)
			or string.match(text, "^%(%s*[\"'`](%d+)[\"'`]%s*%)", opening)
		if digits ~= nil then
			add { at = first, pass = 8, kind = "call", raw = digits, text = name .. "(" .. digits .. ")" }
			continue
		end
		local arguments = string.sub(string.match(code, "^%b()", opening) or "", 2, -2)
		for _, nested in { "%b()", "%b{}", "%b[]", "%f[%w_]function%f[^%w_].*$" } do
			arguments = string.gsub(arguments, nested, "")
		end
		for argument in string.gmatch(arguments, "[^,]+") do
			if string.find(argument, "^%s*%-?%.?%d[%w_%.%+%-]*%s*$") ~= nil then
				add { at = first, pass = 8, kind = "computed", raw = "", text = "" }
				break
			end
		end
	end
end

local function semantics(text: string, syntax: Syntax, add: (Found) -> ())
	local bareText = syntax == "plain" or syntax == "prose"
	local from = 1
	while true do
		local first, last = string.find(text, "asset:", from, true)
		if first == nil or last == nil then
			break
		end
		from = last + 1
		local before = if first > 1 then string.sub(text, first - 1, first - 1) else ""
		local quote = if string.find(before, "[\"'`]") ~= nil then before else nil
		if syntax == "data" and before == ">" then
			quote = "<"
		elseif syntax == "luau" and before == "[" then
			quote = "]"
		end
		if quote == nil and (not bareText or string.find(before, "[^%s,;=:%[{%(|]") ~= nil) then
			continue
		end
		local id = string.match(text, "^%w[%w%._%-:]*", from) or ""
		local following = string.sub(text, from + #id, from + #id)
		local joined = syntax == "luau" and string.find(text, "^%s*%.%.", from + #id + 1) ~= nil
		local ended = if quote
			then following == quote and not joined
			else following == "" or string.find(following, "[%s,;%]}%)|]") ~= nil
		if ended and id ~= "" and string.sub(id, -1) ~= ":" then
			add { at = first, pass = 9, kind = "semantic", raw = id, text = "asset:" .. id }
		elseif
			id == ""
			and (following == "" or string.find(following, "^%s") ~= nil or (following == quote and not joined))
		then
			continue
		else
			add { at = first, pass = 9, kind = "computed", raw = "", text = "" }
		end
	end
end

local function read(path: string, source: string, rules: Rules?): ({ Reference }, { string }, { string })
	local references: { Reference } = {}
	local computed: { string } = {}
	local diagnostics: { string } = {}
	local extension = extensionOf(path)
	local isField = if rules ~= nil and rules.field ~= nil then rules.field else contentField
	local found: { Found } = {}
	local lowered = string.lower(source)
	if not holdsAssetText(lowered, rules) then
		return references, computed, diagnostics
	end

	local function gather(raw: string, syntax: Syntax, place: ((number) -> number)?)
		local function add(entry: Found)
			if place ~= nil then
				entry.at = place(entry.at)
			end
			table.insert(found, entry)
		end
		local text = raw
		local literals: { Span }? = nil
		local function strings(): { Span }
			local known = literals
			if known == nil then
				local comments, held = spans(raw)
				text = blank(raw, comments)
				literals = held
				return held
			end
			return known
		end
		local function within(at: number): boolean
			local held = strings()
			local low, high = 1, #held
			while low <= high do
				local middle = (low + high) // 2
				local span = held[middle]
				if at < span.first then
					high = middle - 1
				elseif at > span.last then
					low = middle + 1
				else
					return true
				end
			end
			return false
		end
		if syntax == "luau" then
			local opening = if rules ~= nil and rules.call ~= nil then "%(" else "Asset%a*%s*%("
			local called = string.find(raw, opening .. "[^%)]*%d") ~= nil
			if called or string.find(raw, "--", 1, true) ~= nil then
				local held = strings()
				if called then
					calls(text, blank(text, held), rules, add)
				end
			end
		end
		local lowerText = if text == source then lowered else string.lower(text)
		addresses(text, syntax, add, lowerText)
		fields(text, syntax, within, rules, add, lowerText)
		semantics(text, syntax, add)
	end

	local text = source
	local syntax: Syntax = SYNTAX[extension] or "data"
	if DELIMITERS[extension] ~= nil then
		columns(source, DELIMITERS[extension], rules, function(entry: Found)
			table.insert(found, entry)
		end)
	elseif MARKUP[extension] then
		local bodies: { Span } = {}
		local cursor = 1
		while true do
			local _, last, tag, name = string.find(source, '<(%w+)%s+name="([^"]*)"%s*>', cursor)
			if last == nil or type(tag) ~= "string" or type(name) ~= "string" then
				break
			end
			local marked = string.sub(source, last + 1, last + #CDATA) == CDATA
			local first = last + 1 + (if marked then #CDATA else 0)
			local closing = string.find(source, if marked then "]]>" else "</" .. tag .. ">", first, true)
			local finish = (closing or #source + 1) - 1
			local body = string.sub(source, first, finish)
			cursor = finish + 1
			if name ~= PROVENANCE and (isField(name) or tag == "Content") then
				local address = trim((string.gsub(string.gsub(body, "^%s*<ur[li]>", ""), "</ur[li]>%s*$", "")))
				local digits, unread = weigh(address)
				local kind: "computed" | "field" = if unread then "computed" else "field"
				if (digits ~= nil or unread) and string.find(address, "^<null") == nil then
					table.insert(found, {
						at = first,
						pass = 4,
						kind = kind,
						raw = digits or "",
						text = name .. " = " .. (digits or ""),
					})
				end
			end
			if name == "Source" or string.find(body, "&[qalg][upt]") ~= nil then
				table.insert(bodies, { first = first, last = finish })
				local decoded = if marked
					then body
					else string.gsub(body, "&(%a+);", function(entity: string): string
						return ENTITIES[entity] or "&" .. entity .. ";"
					end)
				gather(decoded, if name == "Source" then "luau" else "data", function(at: number): number
					local _, lines = string.gsub(string.sub(decoded, 1, at - 1), "\n", "")
					local line = first
					for _ = 1, lines do
						line = (string.find(source, "\n", line, true) or line) + 1
					end
					return line
				end)
			end
		end
		text = blank(source, bodies)
	elseif syntax == "data" then
		text = string.gsub(source, '\\([/"])', "%1")
		text = string.gsub(text, '"%s*/%*[^"]-%*/%s*:', function(between: string): string
			return '"' .. string.gsub(string.sub(between, 2, -2), "[^\n]", " ") .. ":"
		end)
	end
	gather(text, syntax)
	if extension == "toml" then
		sections(text, isField, function(entry: Found)
			table.insert(found, entry)
		end)
	end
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

local function addressId(address: string): string?
	local found, malformed = uris(address)
	if #found == 1 and not malformed then
		return (classify(found[1]))
	end
	return if string.match(address, "^%d+$") ~= nil then (classify(address)) else nil
end

return table.freeze {
	addressId = addressId,
	classify = classify,
	property = property,
	weigh = weigh,
	syntaxOf = syntaxOf,
	uris = uris,
	read = read,
}
