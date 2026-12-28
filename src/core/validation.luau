--!strict

local function nonempty(record: string)
	local prefix = "Generate " .. record .. " "
	return function(value: unknown, label: string, level: number?): string
		if type(value) ~= "string" or value == "" then
			error(prefix .. label .. " must be a non-empty string", level or 3)
		end
		return value
	end
end

local function isSha256(value: string): boolean return #value == 64 and string.match(value, "^[0-9a-f]+$") ~= nil end

return { nonempty = nonempty, isSha256 = isSha256 }
