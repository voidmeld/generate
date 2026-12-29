--!strict

local SENSITIVE: { [string]: boolean } = {
	apikey = true,
	accesstoken = true,
	authtoken = true,
	authorization = true,
	clientsecret = true,
	cookie = true,
	credential = true,
	credentials = true,
	password = true,
	privatekey = true,
	refreshtoken = true,
	secret = true,
	token = true,
}

local function normalized(key: string): string return string.lower((string.gsub(key, "[^%w]", ""))) end

local function validate(value: unknown, label: string)
	local visiting: { [unknown]: boolean } = {}
	local function visit(current: unknown, path: string)
		if type(current) == "number" then
			if current ~= current or math.abs(current) == math.huge then
				error(("%s contains a non-finite number at %s"):format(label, path), 3)
			end
			return
		end
		if current == nil or type(current) == "boolean" or type(current) == "string" then return end
		if type(current) ~= "table" then
			error(("%s contains executable or host value at %s"):format(label, path), 3)
		end
		if visiting[current] then error(("%s contains a cycle at %s"):format(label, path), 3) end
		visiting[current] = true
		for key, child in current do
			if type(key) == "string" and SENSITIVE[normalized(key)] then
				error(("%s contains secret-shaped key %q at %s"):format(label, key, path), 3)
			end
			visit(child, path .. "." .. tostring(key))
		end
		visiting[current] = nil
	end
	visit(value, label)
end

return { validate = validate }
