--!strict
local Wire = require "./wire"

export type ReferenceKind = "uri" | "field" | "call" | "semantic" | "instance"
export type Reference = {
	path: string,
	line: number,
	kind: ReferenceKind,
	assetId: string?,
	semanticId: string?,
	text: string,
}
export type Rules = { field: Named?, call: Named? }

export type Syntax = "luau" | "data" | "plain" | "prose"
export type Span = { first: number, last: number }
export type Found = { at: number, pass: number, kind: ReferenceKind?, raw: string, text: string }
export type Add = (at: number, pass: number, kind: ReferenceKind?, raw: string?, text: string?) -> ()
type Take = (raw: string) -> ()
export type Named = (name: string) -> boolean
export type Cell = { at: number, value: string, quoted: boolean }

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
local ASSET_PREFIX, THUMB_PREFIX, PROVENANCE, CDATA = "rbxassetid://", "rbxthumb:" .. "//", "SourceAssetId", "<![CDATA["
local ADDRESSES = {
	{ pattern = ASSET_PREFIX, label = ASSET_PREFIX },
	{ pattern = "asset/?%?", label = "asset?id=" },
	{ pattern = THUMB_PREFIX, label = "thumbnail type=asset id=" },
}
local CALL_SUFFIXES = { "Asset", "AssetAsync", "AssetId" }
local ID_STEMS = { "asset", "mesh", "texture", "animation", "sound", "image", "model", "cage" }
local NOTHING = Wire.wordSet "nil null none ~ true false"
NOTHING[""] = true
local HANGING = Wire.wordSet "or and if then else elseif"

local function extOf(path: string): string return (path:match "%.([%w]+)$" or ""):lower() end
local function syntaxOf(path: string): Syntax? return SYNTAX[extOf(path)] end
local function trim(v: string): string return v:match "^%s*(.-)%s*$" or "" end

local function classify(raw: string): (string?, boolean)
	local unpadded = (raw:gsub("_", "")):gsub("^0+", "")
	if not raw:match "^[%d_]+$" or unpadded == "" then return nil, false end
	local value = tonumber(unpadded)
	if #unpadded > 16 or value == nil or value >= Wire.MAX_SAFE_ID then return nil, true end
	return ("%.0f"):format(value), false
end

local function assetCall(name: string): boolean
	for _, s in CALL_SUFFIXES do
		if name:sub(-#s) == s then return true end
	end
	return false
end

local function contentField(name: string): boolean
	local l = ((name:lower():gsub("[^%w]", "")):gsub("%d+$", "")):gsub("ids$", "id")
	for _, stem in ID_STEMS do
		local s = stem .. "id"
		if l:sub(-#s) == s then return true end
	end
	return false
end

local function property(name: string): boolean return name ~= PROVENANCE and contentField(name) end

local function fieldNames(lower: string, any: boolean): () -> (number?, number?)
	if any then return lower:gmatch "[%w_]()[\"']?%s*%]?%s*[%.%+]*()[=:]" end
	local from, joined, split = 1, 0, 0
	return function(): (number?, number?)
		while true do
			if joined < from then joined = lower:find("id", from, true) or math.huge end
			if split < from then split = lower:find("i_", from, true) or math.huge end
			local at = math.min(joined, split)
			if at == math.huge then return nil, nil end
			from = at + 1
			local after, sep = lower:match("^i_*d_*s?_*%d*()[\"']?%s*%]?%s*[%.%+]*()[=:]", at)
			if type(after) == "number" and type(sep) == "number" then return after, sep end
		end
	end
end

local function holdsAssetText(lower: string, rules: Rules?): boolean
	if rules ~= nil and (rules.field ~= nil or rules.call ~= nil) then return true end
	for _, stem in ID_STEMS do
		if lower:find(stem, 1, true) then return true end
	end
	return false
end

local function quoted(src: string, index: number, quote: string): number
	local stop, cur = "[\\\n" .. quote .. "]", index + 1
	while true do
		local at = src:find(stop, cur)
		if at == nil then return #src end
		if src:sub(at, at) ~= "\\" then return at end
		local esc = src:match("^z%s*()", at + 1) or src:match("^\r\n()", at + 1)
		cur = if type(esc) == "number" then esc else at + 2
	end
end

local function closing(src: string, first: number, close: string): (number, number, number)
	local stop, last = src:find(close, first, true)
	return first, stop or #src + 1, last or #src
end

local function longBracket(src: string, at: number): (number?, number, number)
	local level = src:match("^%[(=*)%[", at)
	if level == nil then return nil, at, at end
	return closing(src, at + 2 + #level, "]" .. level .. "]")
end

local function spans(src: string): ({ Span }, { Span })
	local comments: { Span }, literals: { Span }, size = {}, {}, #src
	local code: (number, boolean) -> number
	local function mark(target: { Span }, first: number, last: number): number
		table.insert(target, { first = first, last = last })
		return last + 1
	end
	local function interpolated(first: number): number
		local cur = first + 1
		while true do
			local at = src:find("[\\`{]", cur) or size + 1
			local ch = src:sub(at, at)
			if ch == "\\" then
				local _, escaped = src:find("^\\u{%x*}", at)
				cur = (escaped or at + 1) + 1
				continue
			end
			local after = mark(literals, first, math.min(at, size))
			if ch ~= "{" then return after end
			first = code(after, true)
			cur = first + 1
		end
	end
	code = function(index: number, nested: boolean): number
		local pat, depth = if nested then "[%-\"'`%[{}]" else "[%-\"'`%[]", 0
		while true do
			local at = src:find(pat, index)
			if at == nil then return size end
			local ch = src:sub(at, at)
			index = at + 1
			if ch == "-" and src:sub(index, index) == "-" then
				local long, _, last = longBracket(src, at + 2)
				index = mark(comments, at, if long then last else (src:find("\n", at, true) or size + 1) - 1)
			elseif ch == "[" then
				local long, _, last = longBracket(src, at)
				if long then index = mark(literals, at, last) end
			elseif ch == "{" then
				depth += 1
			elseif ch == "}" then
				if depth == 0 then return at end
				depth -= 1
			elseif ch == "`" then
				index = interpolated(at)
			elseif ch ~= "-" then
				index = mark(literals, at, quoted(src, at, ch))
			end
		end
	end
	code(1, false)
	return comments, literals
end

local function blank(src: string, ranges: { Span }): string
	if #ranges == 0 then return src end
	local out: { string }, from = {}, 1
	for _, r in ranges do
		table.insert(out, src:sub(from, r.first - 1))
		table.insert(out, (src:sub(r.first, r.last):gsub("[^\n]", " ")))
		from = r.last + 1
	end
	table.insert(out, src:sub(from))
	return table.concat(out)
end

local function wordBefore(t: string, last: number, cls: string): number
	local first = last + 1
	while first > 1 and t:sub(first - 1, first - 1):find(cls) ~= nil do
		first -= 1
	end
	return first
end

local function addresses(lower: string, syntax: Syntax, add: Add)
	for pass, address in ADDRESSES do
		local from = 1
		while true do
			local first, last = lower:find(address.pattern, from)
			if not first or not last then break end
			from = last + 1
			local base: number? = from
			if pass > 1 then
				local _, stop = lower:find("^[^\"'`%s<>\\]*", from)
				local fin = stop or last
				if pass == 3 then
					fin = math.min(fin, (lower:find(THUMB_PREFIX, from, true) or math.huge) - 1)
					if not ("&" .. lower:sub(from, fin) .. "&"):find "[?&;]type=asset&" then continue end
				end
				local at = ("?" .. lower:sub(from, fin)):find "[%?&;]id="
				base = if at then last + at + 3 else nil
			end
			if base == nil then
				if pass == 3 then add(first, pass) end
				continue
			end
			local digits = lower:match("^%d+", base) or ""
			from = base + #digits
			local glued = lower:find("^%.?[%w_{]", from)
				and not lower:find("^" .. ASSET_PREFIX, from)
				and not lower:find("^" .. THUMB_PREFIX, from)
				and not lower:find("^https?:", from)
			local joined = syntax == "luau"
				and lower:find("^[\"'`]%s*%.%.", from)
				and not lower:find("^[\"'`]%s*%.%.%s*[\"'][^%d]", from)
			if digits == "" or glued or joined then
				add(first, pass)
				continue
			end
			add(first, pass, "uri", digits, address.label .. digits)
			local literal = syntax == "luau" or syntax == "data"
			if literal and lower:find("^%s*[,;|]%s*%d+%s*[\"'`,;|]", from) then add(first, pass) end
		end
	end
end

local function uris(text: string): ({ string }, boolean)
	local ids: { string }, bad = {}, false
	addresses(text:lower(), "data", function(_, _, _, raw)
		if raw then
			table.insert(ids, raw)
		else
			bad = true
		end
	end)
	return ids, bad
end

local function weigh(val: string): (string?, boolean)
	if val:find "^%d+$" then return val, false end
	local l = val:lower()
	local thumb = l:match("^" .. THUMB_PREFIX .. ".-type=(%a+)")
	if
		NOTHING[trim(l)]
		or (val:find "^[%a_]+$" and contentField(val))
		or l:find "^rbxasset://"
		or (thumb and thumb ~= "asset")
	then
		return nil, false
	end
	local ids, bad = uris(val)
	if #ids == 0 and not bad and not val:find "^asset:%S" then return nil, true end
	return nil, ("," .. val .. ","):find "[,;|%s]%d+[,;|%s]" ~= nil
end

local function boundary(text: string, from: number, annotation: boolean): number?
	if annotation and not text:find("^%s*[%a_{%(\"'%[]", from) then return nil end
	local pat, depth, cur = if annotation then "[%(%){}%[%]<>,;=\n\"'`]" else "[%(%){}%[%],;\n\"'`]", 0, from
	while true do
		local at = text:find(pat, cur)
		if at == nil then return nil end
		local ch, prev = text:sub(at, at), text:sub(at - 1, at - 1)
		local stop = if annotation then nil else at - 1
		cur = at + 1
		if ch:find "[\"'`]" then
			cur = quoted(text, at, ch) + 1
		elseif ch:find "[%({%[<]" then
			if ch == "<" and not prev:find "[%w_]" then return nil end
			depth += 1
		elseif ch == ">" and prev == "-" then
			continue
		elseif depth > 0 then
			if ch:find "[%)}%]>]" then
				depth -= 1
			end
		elseif ch == "=" then
			return if text:sub(cur, cur) == "=" or prev == "~" then nil else cur
		elseif ch ~= "\n" then
			return stop
		elseif annotation then
			local before = text:sub(math.max(from, at - 8), at - 1)
			local hangs = text:find("^%s*[|&=]", at) or before:find "[|&:]%s*$"
			if not hangs and text:sub(from, at - 1):find "%S" then return stop end
		else
			local before = text:sub(math.max(from, at - 16), at - 1)
			local hangs = HANGING[text:match("^%s*(%a+)", at) or ""] or HANGING[before:match "(%a+)%s*$" or ""]
			if not hangs and not text:find("^%s*%.%.", at) and not before:find "%.%.%s*$" then return stop end
		end
	end
end

local function expression(t: string, from: number): string return t:sub(from, boundary(t, from, false) or #t) end

local function holdsOperand(text: string): boolean
	for at, tok in text:gmatch "()%f[%w_%.](%d[%w_%.]*)" do
		if type(at) ~= "number" or type(tok) ~= "string" or tok:find "^[0_%.]+$" then continue end
		local before = text:sub(math.max(1, at - 16), at - 1):match "([%a%.%(]*)%s*[\"'`]?$" or ""
		if before:sub(-1) == "(" then
			if text:find("^[\"'`]?%s*%)", at + #tok) then return true end
		elseif before:sub(-2) == ".." or HANGING[before:match "%a+$" or ""] then
			return true
		end
	end
	for word, inner in text:gmatch "(%a+)%s*(%b{})" do
		if HANGING[word or ""] and (inner or ""):find "%f[%w_%.]%d*[1-9]" then return true end
	end
	return false
end

local function entries(whole: string, isField: Named, take: Take): boolean
	local unread = false
	for addr in whole:gmatch "%a+://[^%s\"'`<>]*" do
		if addr:find "%d" then
			local _, ref = weigh((addr:gsub("[%]%)},;]+$", "")))
			unread = unread or ref
		end
	end
	local inner = whole:gsub("%a+://[^%s\"'`<>]*", "")
	for first, tok, last in inner:gmatch "()%f[%w_%.](%d[%w_%.]*)()" do
		if not first or not tok or not last then continue end
		local before = inner:sub(math.max(1, first - 64), first - 1)
		local key = before:match "([%w_][%w_%-%. ]*)[\"']?%s*%]?%s*[=:]%s*[\"'`]?$"
		local idx = before:sub(-1) == "[" and inner:find("^%]%s*=", last) ~= nil
		if idx or tok:find "^[0_%.]+$" or (key ~= nil and isField(key)) then continue end
		if
			key == nil
			and before:find "[{%[,;]%s*[\"'`]?$"
			and tok:find "^%d+$"
			and inner:find("^[\"'`]?%s*[,;}%]]", last)
		then
			take(tok)
		else
			unread = true
		end
	end
	return unread
end

local function list(text: string, at: number, isField: Named, take: Take): boolean
	local whole = text:match(if text:sub(at, at) == "{" then "^%b{}" else "^%b[]", at)
	return whole == nil or entries(whole, isField, take)
end

local function weighed(content: string, take: Take): boolean
	local digits, unread = weigh(content)
	if digits then take(digits) end
	return unread
end

local function bare(scalar: string, take: Take): boolean
	return weighed(if scalar:find "^%d[%d_]*$" then (scalar:gsub("_", "")) else scalar, take)
end

local function uncommented(t: string, at: number): string
	return trim(((t:match("^[^\r\n]*", at) or ""):gsub("%s*#.*$", "")))
end

local function plainValue(t: string, at: number, isField: Named, take: Take): boolean
	local rest = uncommented(t, at)
	if rest ~= "" then
		local head, tail = rest:match "^([^,}%]]*)(.*)$"
		return bare(trim(head or ""), take) or (tail or ""):find "^,%s*%d" ~= nil
	end
	local margin, unread, nl =
		#(t:match("^[ \t%-]*", wordBefore(t, at - 1, "[^\n]")) or ""), false, t:find("\n", at, true)
	while nl ~= nil do
		local indent = #(t:match("^[ \t]*", nl + 1) or "")
		local first = nl + 1 + indent
		local sc = uncommented(t, first)
		nl = t:find("\n", first, true)
		if sc == "" then continue end
		local item = sc:find "^%-%s" ~= nil or sc == "-"
		if indent < margin or (indent == margin and not item) then break end
		if sc:find "^[%[{]" then return list(t, first, isField, take) or unread end
		while item and sc:find "^%-%s" do
			sc = trim(sc:sub(2))
		end
		if (sc .. " "):find "^[\"']?[%w_][%w_%-%. ]*[\"']?%s*:%s" then
			unread = entries(sc, isField, take) or unread
		elseif sc ~= "-" then
			local _, c = sc:match "^([\"'])(.*)%1$"
			unread = bare(c or sc, take) or unread
		end
	end
	return unread
end

local function value(t: string, from: number, syn: Syntax, isField: Named, take: Take): boolean
	local at = from + #(t:match(if syn == "luau" or syn == "data" then "^%s*" else "^[ \t]*", from) or "")
	if syn == "luau" then
		local n = t:match("^[%(%s]*(){", at) or t:match("^[%w_%.]*[fF]reeze[%(%s]*(){", at)
		at = if type(n) == "number" then n else at
	end
	while syn == "data" do
		local after = t:match("^/%*.-%*/%s*()", at) or t:match("^//[^\n]*%s*()", at)
		if type(after) ~= "number" then break end
		at = after
	end
	local open = t:sub(at, at)
	local first: number?, stop: number, last: number = nil, at, at
	if open == '"' or open == "'" or (open == "`" and syn == "luau") then
		local triple = string.rep(open, 3)
		if syn == "plain" and t:sub(at, at + 2) == triple then
			first, stop, last = closing(t, at + 3, triple)
		else
			first = at + 1
			last = quoted(t, at, open)
			stop = if last > at and t:sub(last, last) == open then last else last + 1
		end
	elseif syn == "luau" then
		first, stop, last = longBracket(t, at)
	end
	if first then
		if syn == "luau" and t:find("^%s*%.%.", last + 1) then return true end
		return weighed(t:sub(first, stop - 1), take) or (syn == "luau" and holdsOperand(expression(t, last + 1)))
	end
	if open == "{" or (open == "[" and syn ~= "luau") then return list(t, at, isField, take) end
	if syn == "plain" then return plainValue(t, at, isField, take) end
	if syn == "data" then return bare(t:match("^[%w_%.%+%-]*", at) or "", take) end
	if syn == "prose" then return bare(((t:match("^[%w_%.%+%-:/]*", at) or ""):gsub("[%.:]$", "")), take) end
	local digits = t:match("^%d[%d_]*", at)
	if digits == nil then return t:find("^[%-%.]%s*%d", at) ~= nil or holdsOperand(expression(t, at)) end
	local fin = at + #digits
	if t:find("^[%w_%.]", fin) or t:find("^%s*[%+%-%*/%%%^%.<>~]", fin) then return true end
	take(digits)
	return holdsOperand(expression(t, fin))
end

return table.freeze {
	SYNTAX = SYNTAX,
	extOf = extOf,
	syntaxOf = syntaxOf,
	trim = trim,
	classify = classify,
	assetCall = assetCall,
	contentField = contentField,
	property = property,
	fieldNames = fieldNames,
	holdsAssetText = holdsAssetText,
	spans = spans,
	blank = blank,
	wordBefore = wordBefore,
	addresses = addresses,
	uris = uris,
	weigh = weigh,
	boundary = boundary,
	expression = expression,
	entries = entries,
	uncommented = uncommented,
	value = value,
	PROVENANCE = PROVENANCE,
	CDATA = CDATA,
}
