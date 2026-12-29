--!strict

local function sortedStrings(values: { string }): { string }
	local copy = table.clone(values)
	table.sort(copy)
	return copy
end

local function copy<T>(value: T): T
	local visiting: { [unknown]: boolean } = {}
	local function clone(current: unknown): unknown
		if type(current) ~= "table" then return current end
		if getmetatable(current) ~= nil then error("Generate canonical copies require plain tables", 3) end
		if visiting[current] then error("Generate canonical values may not contain cycles", 3) end
		visiting[current] = true
		local result: { [unknown]: unknown } = {}
		for key, nested in current do
			result[key] = clone(nested)
		end
		visiting[current] = nil
		return result
	end
	local source: unknown = value
	if type(source) ~= "table" then return value end
	if getmetatable(source) ~= nil then error("Generate canonical copies require plain tables", 3) end
	local result = table.clone(value)
	visiting[source] = true
	for key, nested in source do
		rawset(result, key, clone(nested))
	end
	return result
end

local function scalar(value: unknown, level: number): string
	if value == nil then
		return "null"
	elseif type(value) == "boolean" then
		return if value then "true" else "false"
	elseif type(value) == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			error("Generate canonical numbers must be finite", level + 1)
		end
		return if value == 0 then "0" else tostring(value)
	elseif type(value) == "string" then
		return string.format("%q", value)
	end
	error("Generate canonical values may contain only data, got " .. type(value), level + 1)
end

local function parts(value: unknown, level: number): ({ string }, number)
	local visiting: { [unknown]: boolean } = {}
	local out: { string } = {}
	local n = 0
	local function emit(current: unknown)
		n += 1
		if type(current) ~= "table" then
			out[n] = scalar(current, level)
			return
		end
		if visiting[current] then error("Generate canonical values may not contain cycles", level) end
		visiting[current] = true
		local count, last = 0, 0
		local keys: { string } = {}
		local children: { [string | number]: unknown } = {}
		for key, nested in current do
			count += 1
			if type(key) == "string" then
				table.insert(keys, key)
				children[key] = nested
			elseif type(key) == "number" and key % 1 == 0 and key >= 1 then
				last = math.max(last, key)
				children[key] = nested
			end
		end
		if #keys == 0 and last == count then
			out[n] = "["
			for index = 1, count do
				if index > 1 then
					n += 1
					out[n] = ","
				end
				emit(children[index])
			end
			n += 1
			out[n] = "]"
		elseif #keys == count then
			table.sort(keys)
			out[n] = "{"
			for index, key in keys do
				n += 1
				out[n] = string.format(if index > 1 then ",%q:" else "%q:", key)
				emit(children[key])
			end
			n += 1
			out[n] = "}"
		else
			error("Generate canonical objects require string keys", level)
		end
		visiting[current] = nil
	end
	emit(value)
	return out, n
end

local function stableValue(value: unknown): string return table.concat((parts(value, 4))) end

local function fingerprint(value: unknown): string
	local out, n = parts(value, 3)
	local first, second, third, fourth = 2166136261, 2246822519, 3266489917, 668265263
	for part = 1, n do
		local text = out[part]
		for index = 1, #text do
			local byte = string.byte(text, index)
			first = (first * 65599 + byte + 1) % 4294967296
			second = (second * 131071 + byte + 2) % 4294967296
			third = (third * 524287 + byte + 3) % 4294967296
			fourth = (fourth * 1048573 + byte + 4) % 4294967296
		end
	end
	return string.format("gen-fp2-%08x%08x%08x%08x", first, second, third, fourth)
end

local function sealed<T>(record: T): T & { fingerprint: string }
	local result = table.clone(record)
	rawset(result, "fingerprint", fingerprint(record))
	return result
end

return { encode = stableValue, copy = copy, fingerprint = fingerprint, sealed = sealed, sortedStrings = sortedStrings }
