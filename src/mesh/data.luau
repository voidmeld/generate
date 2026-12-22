--!strict

local Glb = require "./glb"

local function number(value: number): string
	local rounded = math.round(value * 10000) / 10000
	if rounded == 0 then
		return "0"
	end
	local text = string.format("%.4f", rounded)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	return text
end

local function row(values: { number }): string
	local parts: { string } = {}
	for _, value in values do
		table.insert(parts, number(value))
	end
	return table.concat(parts, ", ")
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
		if primitive.color then
			table.insert(lines, ("\t\tcolor = { %s },"):format(row(primitive.color)))
		end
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
