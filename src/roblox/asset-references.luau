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

type Syntax = "luau" | "data" | "plain" | "prose"
type Span = { first: number, last: number }
type Found = { at: number, pass: number, kind: ReferenceKind?, raw: string, text: string }
type Add = (at: number, pass: number, kind: ReferenceKind?, raw: string?, text: string?) -> ()
type Take = (raw: string) -> ()
type Named = (name: string) -> boolean
type Cell = { at: number, value: string, quoted: boolean }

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
local ENTITIES: { [string]: string } = { quot = '"', apos = "'", lt = "<", gt = ">", amp = "&" }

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

local function fields(t: string, syn: Syntax, within: (number) -> boolean, rules: Rules?, add: Add, lower: string)
	local custom = if rules then rules.field else nil
	local isField = custom or contentField
	local function readVal(name: string, start: number, at: number, form: number, strict: boolean, outer: number?)
		local taken: { string } = {}
		local function take(raw: string) table.insert(taken, raw) end
		local unread = value(t, at, syn, isField, take)
		if unread and syn == "luau" and within(outer or at - 1) then
			table.clear(taken)
			strict, unread = false, value(t, at, "data", isField, take)
		end
		if unread and (strict or t:find("^%s*[\"'`]?%s*%-?%d", at)) then add(start, form) end
		for _, raw in taken do
			add(start, form, "field", raw, name .. " = " .. raw)
		end
	end
	local assigned: { [number]: boolean } = {}
	local function assignments(inside: number): boolean
		local first = wordBefore(t, inside, "[^\n]")
		local names, at = t:match("^[ \t]*([%w_%.,\t ]*,[%w_%.,\t ]*)=()", first)
		if type(names) ~= "string" or type(at) ~= "number" or t:sub(at, at) == "=" then return false end
		if assigned[first] then return true end
		assigned[first] = true
		local places: { number }, cur = {}, at
		while true do
			cur += #(t:match("^%s*", cur) or "")
			table.insert(places, cur)
			cur += #expression(t, cur) + 1
			if t:sub(cur - 1, cur - 1) ~= "," then break end
		end
		local idx = 0
		for path in names:gmatch "[^,]+" do
			idx += 1
			local name = path:match "([%w_]+)%s*$" or ""
			if isField(name) then readVal(name, first, places[math.min(idx, #places)], 4, true, at - 1) end
		end
		return true
	end
	for after, sep in fieldNames(lower, custom ~= nil) do
		if after == nil or sep == nil then break end
		local q = t:sub(after, after)
		local keyed = q == '"' or q == "'"
		local cls = if keyed then "[%w_%-%. ]" elseif syn == "plain" then "[%w_%-]" else "[%w_]"
		local start = wordBefore(t, after - 1, cls)
		if keyed then
			if t:sub(start - 1, start - 1) ~= q then continue end
		else
			start += #(t:sub(start, after - 1):match "^%d+" or "")
		end
		local name = t:sub(start, after - 1)
		if start >= after or not isField(name) then continue end
		local eq, brk = t:sub(sep, sep) == "=", t:sub(after, sep - 1):find("]", 1, true) ~= nil
		if (eq or not keyed) and t:find(if eq then "^==" else "^://", sep) then continue end
		if t:sub(sep - 1, sep - 1):find "[%.%+]" then
			if syn == "luau" and eq and not within(sep) then add(start, 4) end
			continue
		end
		if keyed and eq then
			if not brk and syn ~= "plain" then continue end
		elseif brk then
			continue
		end
		if eq and not keyed and syn == "luau" then
			local pre = t:sub(math.max(1, start - 80), start - 1)
			if pre:find "%f[%w_]type%s+$" then continue end
			if pre:find ",[%w_%.\t ]*$" and assignments(start) then continue end
		end
		if eq then
			readVal(name, start, sep + 1, if keyed then 6 else 4, syn == "luau" or syn == "plain")
		elseif keyed or syn == "plain" or syn == "prose" then
			readVal(name, start, sep + 1, 7, syn == "data" or syn == "plain")
		else
			local typed = boundary(t, sep + 1, true)
			if typed ~= nil then readVal(name, start, typed, 5, syn == "luau") end
		end
	end
	if syn == "luau" then
		for after in lower:gmatch "id_*s?_*%d*()[ \t]*,[%w_%.,\t ]*=" do
			if type(after) == "number" then assignments(after - 1) end
		end
		for start, name, at in t:gmatch "()SetAttribute%s*%(%s*[\"']([^\"'\n]+)[\"']%s*,()" do
			if type(start) == "number" and type(name) == "string" and type(at) == "number" and isField(name) then
				readVal(name, start, at, 6, true)
			end
		end
	end
end

local function sections(t: string, isField: Named, add: Add)
	local function hasName(path: string): boolean
		for part in path:gmatch "[^%.]+" do
			if isField(trim((part:gsub("[\"']", "")))) then return true end
		end
		return false
	end
	local owned, nested = false, false
	for at, line in t:gmatch "()([^\n]+)" do
		if type(at) ~= "number" or type(line) ~= "string" then continue end
		local c = uncommented(line, 1)
		local hdr, key = c:match "^%[%[?([^%[%],=]*%a[^%[%],=]*)%]%]?$", c:match "^([%w_%-%.\"' ]+)="
		if hdr then
			owned, nested = hasName(hdr), false
		elseif key then
			nested = owned or hasName(key:match "^(.*)%." or "")
		end
		local unread = nested
			and entries(c, isField, function(raw: string) add(at, 4, "field", raw, trim(key or "") .. " = " .. raw) end)
		if unread then add(at, 4) end
	end
end

local function row(t: string, from: number, delim: string): ({ Cell }, number)
	local bound, cells: { Cell }, size, at = "[" .. delim:gsub("%p", "%%%0") .. "\r\n]", {}, #t, from
	while true do
		local first, last: number? = at, nil
		if t:sub(at, at) == '"' then
			first = at + 1
			local cur = first
			while true do
				local cl = t:find('"', cur, true) or size + 1
				last, at = cl - 1, cl + 1
				if t:sub(at, at) ~= '"' then break end
				cur = at + 1
			end
		end
		local ending = t:find(bound, at) or size + 1
		table.insert(cells, { at = first, value = trim(t:sub(first, last or ending - 1)), quoted = last ~= nil })
		if t:sub(ending, ending) ~= delim then
			local _, fin = t:find("^\r?\n", ending)
			return cells, (fin or ending) + 1
		end
		at = ending + 1
	end
end

local function columns(t: string, delims: { string }, rules: Rules?, add: Add)
	local custom, size = if rules then rules.field else nil, #t
	local at, delim, wanted: { [number]: string } = if t:sub(1, 3) == "\239\187\191" then 4 else 1, delims[1], {}
	local function names(cell: Cell): boolean
		if custom ~= nil then return custom(cell.value) end
		for _, o in delims do
			if not cell.quoted and o ~= delim and cell.value:find(o, 1, true) then return false end
		end
		return not cell.value:find("://", 1, true) and contentField(((cell.value:gsub("%b()", "")):gsub(":.*$", "")))
	end
	while at <= size and next(wanted) == nil do
		local line = t:match("^[^\r\n]*", at) or ""
		local decl = line:match '^"?[sS][eE][pP]=(.)'
		if decl then delims = { decl } end
		for _, cand in delims do
			delim = cand
			for col, cell in (row(t, at, delim)) do
				if not decl and names(cell) then wanted[col] = cell.value end
			end
			if next(wanted) ~= nil then break end
		end
		if next(wanted) == nil and not (decl or line:find "^[%s,;|]*$" or line:find "^%s*[#/]") then break end
		local _, nxt = row(t, at, delim)
		at = nxt
	end
	local above: { [number]: number } = {}
	if next(wanted) == nil then
		delim = delims[1]
		for _, cand in delims do
			if (t:match("^[^\r\n]*", at) or ""):find(cand, 1, true) then
				delim = cand
				break
			end
		end
	end
	while at <= size do
		local cells, nxt = row(t, at, delim)
		local named: { [number]: number } = {}
		for col, cell in cells do
			local hdr = wanted[col]
			if hdr ~= nil then
				local d, ref = weigh(cell.value)
				if d then
					add(cell.at, 6, "field", d, hdr .. " = " .. d)
				elseif ref then
					add(cell.at, 6)
				end
			elseif cell.value:find "^'?%d" then
				local s = above[col] or named[col - 1]
				if s then add(s, 6) end
			elseif cell.value:find "[iI][dD]" and names(cell) then
				named[col] = cell.at
			end
		end
		above, at = named, nxt
	end
end

local function calls(t: string, code: string, rules: Rules?, add: Add)
	local isCall = if rules and rules.call then rules.call else assetCall
	for first, name, open in code:gmatch "()%f[%w_]([%w_]+)%s*()%(" do
		if not first or not name or not open or not isCall(name) then continue end
		local owner = wordBefore(code, wordBefore(code, first - 1, "[%w_%.:]") - 1, "%s")
		if owner < first and code:sub(math.max(1, owner - 9), owner - 1):find "%f[%w_]function$" then continue end
		local d = t:match("^%(%s*(%d[%d_]*)%s*%)", open) or t:match("^%(%s*[\"'`](%d+)[\"'`]%s*%)", open)
		if d ~= nil then
			add(first, 8, "call", d, name .. "(" .. d .. ")")
			continue
		end
		local args = (code:match("^%b()", open) or ""):sub(2, -2)
		for _, n in { "%b()", "%b{}", "%b[]", "%f[%w_]function%f[^%w_].*$" } do
			args = args:gsub(n, "")
		end
		for arg in args:gmatch "[^,]+" do
			if arg:find "^%s*%-?%.?%d[%w_%.%+%-]*%s*$" then
				add(first, 8)
				break
			end
		end
	end
end

local function semantics(t: string, syn: Syntax, add: Add)
	local bareT, from = syn == "plain" or syn == "prose", 1
	while true do
		local first, last = t:find("asset:", from, true)
		if not first or not last then break end
		from = last + 1
		local before = if first > 1 then t:sub(first - 1, first - 1) else ""
		local q = if before:find "[\"'`]"
			then before
			elseif syn == "data" and before == ">" then "<"
			elseif syn == "luau" and before == "[" then "]"
			else nil
		if q == nil and (not bareT or before:find "[^%s,;=:%[{%(|]") then continue end
		local id = t:match("^%w[%w%._%-:]*", from) or ""
		local follow = t:sub(from + #id, from + #id)
		local joined = syn == "luau" and t:find("^%s*%.%.", from + #id + 1) ~= nil
		local ended = if q then follow == q and not joined else follow == "" or follow:find "[%s,;%]}%)|]" ~= nil
		if ended and id ~= "" and id:sub(-1) ~= ":" then
			add(first, 9, "semantic", id, "asset:" .. id)
		elseif id ~= "" or not (follow == "" or follow:find "^%s" or (follow == q and not joined)) then
			add(first, 9)
		end
	end
end

local function read(path: string, source: string, rules: Rules?): ({ Reference }, { string }, { string })
	local refs: { Reference }, computed: { string }, diags: { string }, found: { Found } = {}, {}, {}, {}
	local ext, isField, lowered = extOf(path), (rules and rules.field) or contentField, source:lower()
	if not holdsAssetText(lowered, rules) then return refs, computed, diags end
	local function add(at: number, pass: number, kind: ReferenceKind?, raw: string?, text: string?)
		table.insert(found, { at = at, pass = pass, kind = kind, raw = raw or "", text = text or "" })
	end
	local function gather(raw: string, syn: Syntax, place: ((number) -> number)?)
		local text, lits: { Span }? = raw, nil
		local emit: Add = if place
			then function(at, pass, kind, digits, label) add(place(at), pass, kind, digits, label) end
			else add
		local function getLits(): { Span }
			if lits then return lits end
			local comments, held = spans(raw)
			text, lits = blank(raw, comments), held
			return held
		end
		local function within(at: number): boolean
			local held = getLits()
			local lo, hi = 1, #held
			while lo <= hi do
				local mid = (lo + hi) // 2
				if at >= held[mid].first and at <= held[mid].last then return true end
				if at < held[mid].first then
					hi = mid - 1
				else
					lo = mid + 1
				end
			end
			return false
		end
		if syn == "luau" then
			local open = if rules and rules.call then "%(" else "Asset%a*%s*%("
			local called = raw:find(open .. "[^%)]*%d") ~= nil
			if called or raw:find("--", 1, true) then
				local held = getLits()
				if called then calls(text, blank(text, held), rules, emit) end
			end
		end
		local lt = if text == source then lowered else text:lower()
		addresses(lt, syn, emit)
		fields(text, syn, within, rules, emit, lt)
		semantics(text, syn, emit)
	end
	local text, syn: Syntax = source, SYNTAX[ext] or "data"
	if DELIMITERS[ext] ~= nil then
		columns(source, DELIMITERS[ext], rules, add)
	elseif MARKUP[ext] then
		local bodies: { Span }, cur = {}, 1
		while true do
			local _, last, tag, name = source:find('<(%w+)%s+name="([^"]*)"%s*>', cur)
			if not last or type(tag) ~= "string" or type(name) ~= "string" then break end
			local marked = source:sub(last + 1, last + #CDATA) == CDATA
			local first = last + 1 + (if marked then #CDATA else 0)
			local cl = source:find(if marked then "]]>" else "</" .. tag .. ">", first, true)
			local fin = (cl or #source + 1) - 1
			local body = source:sub(first, fin)
			cur = fin + 1
			if name ~= PROVENANCE and (isField(name) or tag == "Content") then
				local addr = trim(((body:gsub("^%s*<ur[li]>", "")):gsub("</ur[li]>%s*$", "")))
				local d, unread = weigh(addr)
				if (d or unread) and not addr:find "^<null" then
					add(first, 4, if unread then nil else "field", d, name .. " = " .. (d or ""))
				end
			end
			if name == "Source" or body:find "&[qalg][upt]" then
				table.insert(bodies, { first = first, last = fin })
				local dec = if marked then body else body:gsub("&(%a+);", ENTITIES)
				gather(dec, if name == "Source" then "luau" else "data", function(at: number): number
					local _, n = dec:sub(1, at - 1):gsub("\n", "")
					local l = first
					for _ = 1, n do
						l = (source:find("\n", l, true) or l) + 1
					end
					return l
				end)
			end
		end
		text = blank(source, bodies)
	elseif syn == "data" then
		text = source:gsub('\\([/"])', "%1"):gsub(
			'"%s*/%*[^"]-%*/%s*:',
			function(b: string) return '"' .. b:sub(2, -2):gsub("[^\n]", " ") .. ":" end
		)
	end
	gather(text, syn)
	if ext == "toml" then sections(text, isField, add) end
	table.sort(found, function(a: Found, b: Found) return a.at < b.at end)
	local line, from, groups: { { line: number, found: { Found } } } = 1, 1, {}
	for _, e in found do
		while true do
			local nl = text:find("\n", from, true)
			if not nl or nl >= e.at then break end
			line, from = line + 1, nl + 1
		end
		if #groups == 0 or groups[#groups].line ~= line then
			local started: { Found } = {}
			table.insert(groups, { line = line, found = started })
		end
		table.insert(groups[#groups].found, e)
	end
	for _, g in groups do
		local place, seen: { [string]: boolean }, assembled = ("%s:%d"):format(path, g.line), {}, false
		table.sort(
			g.found,
			function(a: Found, b: Found) return if a.pass ~= b.pass then a.pass < b.pass else a.at < b.at end
		)
		for _, e in g.found do
			if e.kind == nil then
				assembled = true
				continue
			end
			local semanticId, assetId: string?, outOfRange = if e.kind == "semantic" then e.raw else nil, nil, false
			if semanticId == nil then
				assetId, outOfRange = classify(e.raw)
			end
			local key = if semanticId then e.text else assetId
			if outOfRange then
				table.insert(diags, ("%s: asset id out of range: %s"):format(place, e.raw))
			elseif key and not seen[key] then
				seen[key] = true
				local reference: Reference = { path = path, line = g.line, kind = e.kind, text = e.text }
				reference.assetId, reference.semanticId = assetId, semanticId
				table.insert(refs, reference)
			end
		end
		if assembled then table.insert(computed, place) end
	end
	return refs, computed, diags
end

local function addressId(address: string): string?
	local found, bad = uris(address)
	if #found == 1 and not bad then return (classify(found[1])) end
	return if address:match "^%d+$" then (classify(address)) else nil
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
