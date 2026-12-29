--!strict

local function fields(record: string)
	local prefix = "Generate " .. record .. " "

	local function nonempty(value: unknown, label: string, level: number?): string
		if type(value) ~= "string" or value == "" then
			error(prefix .. label .. " must be a non-empty string", level or 3)
		end
		return value
	end

	local function omittable(value: string?, label: string, level: number): string?
		if value == "" then error(prefix .. label .. " must be omitted or non-empty", level) end
		return value
	end

	local function positiveInteger(value: unknown, label: string, level: number): number
		if type(value) ~= "number" or value < 1 or value % 1 ~= 0 then
			error(prefix .. label .. " must be a positive integer", level)
		end
		return value
	end

	return { nonempty = nonempty, omittable = omittable, positiveInteger = positiveInteger }
end

local function isSha256(value: string): boolean return #value == 64 and string.match(value, "^[0-9a-f]+$") ~= nil end

local function once(seen: { [string]: boolean }, value: string, repeated: string, level: number)
	if seen[value] then error(("%s %q"):format(repeated, value), level) end
	seen[value] = true
end

local function distinct(values: { string }, label: string, invalid: string, level: number): { string }
	local seen: { [string]: boolean } = {}
	local result: { string } = {}
	for _, value in values do
		if type(value) ~= "string" or value == "" then error(label .. invalid, level) end
		if seen[value] then error(("%s contains duplicate %q"):format(label, value), 3) end
		seen[value] = true
		table.insert(result, value)
	end
	return result
end

local function named(value: unknown, invalid: string, level: number): { [string]: unknown }
	assert(type(value) == "table")
	local result: { [string]: unknown } = {}
	for key, item in value do
		if type(key) ~= "string" then error(invalid, level) end
		result[key] = item
	end
	return result
end

local function onlyFields(value: unknown, allowed: { [string]: boolean }, label: string, level: number)
	assert(type(value) == "table")
	for key in value do
		if type(key) ~= "string" or not allowed[key] then
			error(("%s carries unknown field %s"):format(label, tostring(key)), level)
		end
	end
end

return {
	fields = fields,
	isSha256 = isSha256,
	once = once,
	distinct = distinct,
	named = named,
	onlyFields = onlyFields,
}
