--!strict

local function sortedStrings(values: { string }): { string }
	local copy = table.clone(values)
	table.sort(copy)
	return copy
end

local function copy<T>(value: T): T
	local visiting: { [unknown]: boolean } = {}
	local function clone(current: unknown): unknown
		if type(current) ~= "table" then
			return current
		end
		if getmetatable(current) ~= nil then
			error("Generate canonical copies require plain tables", 3)
		end
		if visiting[current] then
			error("Generate canonical values may not contain cycles", 3)
		end
		visiting[current] = true
		local result: { [unknown]: unknown } = {}
		for key, nested in current do
			result[key] = clone(nested)
		end
		visiting[current] = nil
		return result
	end
	local source: unknown = value
	if type(source) ~= "table" then
		return value
	end
	if getmetatable(source) ~= nil then
		error("Generate canonical copies require plain tables", 3)
	end
	local result = table.clone(value)
	visiting[source] = true
	for key, nested in source do
		rawset(result, key, clone(nested))
	end
	return result
end

local function parts(value: unknown, level: number): ({ string }, number)
	local visiting: { [unknown]: boolean } = {}
	local out: { string } = {}
	local n = 0
	local function emit(current: unknown)
		if current == nil then
			n += 1
			out[n] = "null"
			return
		elseif type(current) == "boolean" then
			n += 1
			out[n] = if current then "true" else "false"
			return
		elseif type(current) == "number" then
			if current ~= current or current == math.huge or current == -math.huge then
				error("Generate canonical numbers must be finite", level)
			end
			n += 1
			out[n] = if current == 0 then "0" else tostring(current)
			return
		elseif type(current) == "string" then
			n += 1
			out[n] = string.format("%q", current)
			return
		elseif type(current) ~= "table" then
			error("Generate canonical values may contain only data, got " .. type(current), level)
		end

		if visiting[current] then
			error("Generate canonical values may not contain cycles", level)
		end
		visiting[current] = true
		local array = true
		local count = 0
		local k = 0
		local keys: { string }? = nil
		local named: { [string]: unknown }? = nil
		local indexed: { [number]: unknown }? = nil
		for key, nested in current do
			count += 1
			if type(key) == "string" then
				array = false
				if keys == nil then
					k = 1
					keys = { key }
					named = { [key] = nested }
				else
					k += 1
					keys[k] = key
					if named ~= nil then
						named[key] = nested
					end
				end
			elseif array and type(key) == "number" and key % 1 == 0 and key >= 1 then
				if indexed == nil then
					indexed = { [key] = nested }
				else
					indexed[key] = nested
				end
			else
				array = false
			end
		end
		if array then
			if count == 0 then
				n += 1
				out[n] = "[]"
				visiting[current] = nil
				return
			end
			if indexed ~= nil then
				for index = 1, count do
					if indexed[index] == nil then
						array = false
						break
					end
				end
			end
		end
		if array and indexed ~= nil then
			n += 1
			out[n] = "["
			for index = 1, count do
				if index > 1 then
					n += 1
					out[n] = ","
				end
				emit(indexed[index])
			end
			n += 1
			out[n] = "]"
			visiting[current] = nil
			return
		end

		if keys == nil then
			error("Generate canonical objects require string keys", level)
		end
		if named == nil or k ~= count then
			error("Generate canonical objects require string keys", level)
		end
		if k > 1 then
			table.sort(keys)
		end
		n += 1
		out[n] = "{"
		for index = 1, k do
			local key = keys[index]
			n += 1
			out[n] = string.format(if index > 1 then ",%q:" else "%q:", key)
			emit(named[key])
		end
		n += 1
		out[n] = "}"
		visiting[current] = nil
	end
	emit(value)
	return out, n
end

local function stableValue(value: unknown): string
	return table.concat((parts(value, 4)))
end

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

return {
	encode = stableValue,
	copy = copy,
	fingerprint = fingerprint,
	sortedStrings = sortedStrings,
}
