--!strict
local Lex = require "./asset-syntax"
export type ReferenceKind = Lex.ReferenceKind
export type Reference = Lex.Reference
export type Rules = Lex.Rules
type Syntax = Lex.Syntax
type Span = Lex.Span
type Found = Lex.Found
type Add = Lex.Add
type Named = Lex.Named
type Cell = Lex.Cell
local SYNTAX = Lex.SYNTAX
local extOf = Lex.extOf
local syntaxOf = Lex.syntaxOf
local trim = Lex.trim
local classify = Lex.classify
local assetCall = Lex.assetCall
local contentField = Lex.contentField
local property = Lex.property
local fieldNames = Lex.fieldNames
local holdsAssetText = Lex.holdsAssetText
local spans = Lex.spans
local blank = Lex.blank
local wordBefore = Lex.wordBefore
local addresses = Lex.addresses
local uris = Lex.uris
local weigh = Lex.weigh
local boundary = Lex.boundary
local expression = Lex.expression
local entries = Lex.entries
local uncommented = Lex.uncommented
local value = Lex.value
local PROVENANCE = Lex.PROVENANCE
local CDATA = Lex.CDATA
local ENTITIES: { [string]: string } = { quot = '"', apos = "'", lt = "<", gt = ">", amp = "&" }
local MARKUP: { [string]: boolean } = { rbxmx = true, rbxlx = true }
local DELIMITERS: { [string]: { string } } = { csv = { ",", ";", "\t", "|" }, tsv = { "\t", ",", ";", "|" } }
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
