--!strict
local ESCAPES: { [string]: string } = {
	["\\"] = "\\\\",
	['"'] = '\\"',
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

local function escapeJson(value: string): string
	if string.find(value, '^[^%c"\\]*$') ~= nil then
		return value
	end
	return (
		string.gsub(value, '[%c"\\]', function(character: string): string
			return ESCAPES[character] or string.format("\\u%04x", string.byte(character))
		end)
	)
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

local function jvalue(value: unknown, depth: number?): string
	local visiting: { [unknown]: boolean } = {}
	local function render(current: unknown, level: number): string
		if current == nil then
			return "null"
		elseif type(current) == "boolean" then
			return tostring(current)
		elseif type(current) == "number" then
			return jnumber(current)
		elseif type(current) == "string" then
			return jstring(current)
		elseif type(current) ~= "table" then
			error("ordered JSON values may contain only data, got " .. type(current), 0)
		end
		if visiting[current] then
			error("ordered JSON values may not contain cycles", 0)
		end
		visiting[current] = true
		local count = 0
		local keys: { string } = {}
		local named: { [string]: unknown } = {}
		local indexed: { [number]: unknown } = {}
		for key, child in current do
			count += 1
			if type(key) == "string" then
				table.insert(keys, key)
				named[key] = child
			elseif type(key) == "number" and key >= 1 and key % 1 == 0 then
				indexed[key] = child
			else
				error("ordered JSON objects require string keys", 0)
			end
		end
		local out: string
		if #keys == 0 then
			local items: { string } = {}
			for index = 1, count do
				local child = indexed[index]
				if child == nil then
					error("ordered JSON arrays must be dense", 0)
				end
				items[index] = render(child, level + 1)
			end
			out = jarray(items, level)
		else
			if #keys ~= count then
				error("ordered JSON values may not mix array items and named fields", 0)
			end
			table.sort(keys)
			local items: { string } = {}
			for index, name in keys do
				items[index] = jstring(name) .. ": " .. render(named[name], level + 1)
			end
			out = jsonBlock(items, level, "{", "}")
		end
		visiting[current] = nil
		return out
	end
	return render(value, depth or 0)
end

return { string = jstring, number = jnumber, object = jobject, array = jarray, strings = jinline, value = jvalue }
