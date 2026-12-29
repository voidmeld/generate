--!strict

local Glb = require "./glb"

local function number(value: number): string
	local rounded = math.round(value * 10000) / 10000
	if rounded == 0 then return "0" end
	local text = string.format("%.4f", rounded)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	return text
end

local function row(values: { number }): string
	local parts: { string } = table.create(#values, "")
	local index = 0
	local cache: { [number]: string } = {}
	local size = 0
	for _, value in values do
		index += 1
		if value >= 0 and value <= 4294967295 and value % 1 == 0 then
			parts[index] = if value == 0 then "0" else tostring(value)
		else
			local text = cache[value]
			if not text then
				text = number(value)
				if size < 512 and value == value then
					cache[value] = text
					size += 1
				end
			end
			parts[index] = text
		end
	end
	return table.concat(parts, ", ", 1, index)
end

local function emit(primitives: { Glb.Geometry }): string
	local lines = {
		"--!strict",
		"export type Primitive = { color: { number }?, positions: { number }, indices: { number } }",
		"",
		"local primitives: { Primitive } = {",
	}
	for _, primitive in primitives do
		table.insert(lines, "\t{")
		if primitive.color then table.insert(lines, ("\t\tcolor = { %s },"):format(row(primitive.color))) end
		table.insert(lines, ("\t\tpositions = { %s },"):format(row(primitive.positions)))
		table.insert(lines, ("\t\tindices = { %s },"):format(row(primitive.indices)))
		table.insert(lines, "\t},")
	end
	table.insert(lines, "}")
	table.insert(lines, "")
	table.insert(lines, "return primitives")
	return table.concat(lines, "\n") .. "\n"
end

return table.freeze { emit = emit }
