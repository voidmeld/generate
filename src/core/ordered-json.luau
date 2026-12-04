--!strict
local function escapeJson(value: string): string
	local out = string.gsub(value, "\\", "\\\\")
	out = string.gsub(out, '"', '\\"')
	out = string.gsub(out, "\n", "\\n")
	out = string.gsub(out, "\r", "\\r")
	out = string.gsub(out, "\t", "\\t")
	out = string.gsub(out, "%c", function(character: string): string
		return string.format("\\u%04x", string.byte(character))
	end)
	return out
end

local function jstring(value: string): string
	return '"' .. escapeJson(value) .. '"'
end

local function jnumber(value: number): string
	assert(value == value and math.abs(value) ~= math.huge, "JSON numbers must be finite")
	if value == math.floor(value) and math.abs(value) < 2 ^ 53 then
		return string.format("%d", value)
	end
	return string.format("%.14g", value)
end

local function jsonBlock(items: { string }, depth: number, open: string, close: string): string
	if #items == 0 then
		return open .. close
	end
	local indent = string.rep("  ", depth)
	local separator = "\n" .. indent .. "  "
	return open .. separator .. table.concat(items, "," .. separator) .. "\n" .. indent .. close
end

local function jarray(items: { string }, depth: number): string
	return jsonBlock(items, depth, "[", "]")
end

local function jobject(entries: { { string } }, depth: number): string
	local items = {}
	for index, entry in entries do
		items[index] = jstring(entry[1]) .. ": " .. entry[2]
	end
	return jsonBlock(items, depth, "{", "}")
end

local function jinline(values: { string }): string
	local rendered: { string } = {}
	for _, value in values do
		table.insert(rendered, jstring(value))
	end
	return "[" .. table.concat(rendered, ", ") .. "]"
end

return { string = jstring, number = jnumber, object = jobject, array = jarray, strings = jinline }
