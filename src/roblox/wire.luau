--!strict
export type Response = { ok: boolean, status: number, body: string }
export type AuthorizedRequest = {
	method: "GET" | "POST" | "PATCH",
	url: string,
	headers: { [string]: string },
	body: string?,
}
export type SendAuthorized = (request: AuthorizedRequest) -> Response
export type Decode = (body: string) -> unknown
export type Encode = (value: unknown) -> string

local Wire = { MAX_SAFE_ID = 9007199254740992 }
function Wire.text(v: unknown): string? return if type(v) == "string" and v ~= "" then v else nil end
function Wire.unwrap(v: unknown): unknown return if type(v) == "userdata" then nil else v end
function Wire.positiveInt(v: unknown, max: number?): number?
	return if type(v) == "number" and v >= 1 and v % 1 == 0 and v < (max or math.huge) then v else nil
end
function Wire.numericId(v: unknown): string?
	if type(v) == "string" and v:match "^[1-9][0-9]*$" ~= nil then return v end
	local n = Wire.positiveInt(v)
	return if n then ("%.0f"):format(n) else nil
end
function Wire.safeId(v: unknown): string?
	local id = Wire.numericId(v)
	local n = if id then tonumber(id) else nil
	return if id and n and #id <= 16 and n < Wire.MAX_SAFE_ID and ("%.0f"):format(n) == id then id else nil
end
function Wire.hexDigest(v: unknown, len: number?, minOnly: boolean?): string?
	local n = len or 64
	return if type(v) == "string" and (if minOnly then #v >= n else #v == n) and v:match "^[a-f0-9]+$" then v else nil
end
function Wire.percentEncode(v: string, unsafe: string?): string
	return (v:gsub(unsafe or "[^%w%-%._~]", function(c: string): string return ("%%%02X"):format(c:byte()) end))
end
function Wire.percentDecode(v: string): string
	return (v:gsub("%%(%x%x)", function(h: string): string return string.char(tonumber(h, 16) or 0) end))
end
function Wire.field(v: unknown, name: string): unknown
	if type(v) ~= "table" then return nil end
	for k, item in v do
		if k == name then return item end
	end
	return nil
end
function Wire.sameIds(left: unknown, right: { string }): boolean
	if type(left) ~= "table" or #left ~= #right then return false end
	local count = 0
	for index, assetId in left do
		local idx = Wire.positiveInt(index, #right + 1)
		if idx == nil or right[idx] ~= assetId then return false end
		count += 1
	end
	return count == #right
end
function Wire.object(v: unknown): { [string]: unknown }?
	if type(v) ~= "table" then return nil end
	local out: { [string]: unknown } = {}
	for k, item in v do
		if type(k) == "string" then out[k] = item end
	end
	return out
end
function Wire.strings(v: unknown): { string }?
	if type(v) ~= "table" then return nil end
	local out: { string } = {}
	for i, item in v do
		if type(i) ~= "number" or type(item) ~= "string" then return nil end
		out[i] = item
	end
	return out
end
function Wire.textMap(v: unknown): { [string]: string }?
	if type(v) ~= "table" then return nil end
	local out: { [string]: string } = {}
	for k, item in v do
		if type(k) == "string" then
			if type(item) ~= "string" then return nil end
			out[k] = item
		end
	end
	return out
end
function Wire.authorizedGet(send: SendAuthorized, url: string): Response
	return send { method = "GET", url = url, headers = { Accept = "application/json" } }
end
function Wire.decodeJsonObject(decode: Decode, body: string?): { [string]: unknown }?
	if body == nil then return nil end
	local ok, value = pcall(decode, body)
	return if ok then Wire.object(value) else nil
end
function Wire.idSet(ids: { string }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, id in ids do
		out[id] = true
	end
	return out
end
function Wire.appendPrefixed(target: { string }, prefix: string, items: { string })
	for _, item in items do
		table.insert(target, prefix .. item)
	end
end
function Wire.hasFunctions(v: unknown, names: { string }): boolean
	if type(v) ~= "table" then return false end
	for _, name in names do
		if type(Wire.field(v, name)) ~= "function" then return false end
	end
	return true
end
function Wire.wordSet(words: string): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for word in words:gmatch "%S+" do
		out[word] = true
	end
	return out
end
return Wire
