--!strict

local Rbxm = require "../../src/roblox/rbxm"

export type Class = { name: string, referents: { number } }

local KINDS = { text = "\1", integer = "\27", shared = "\28", content = "\34", float = "\4" }

local function u32(value: number): string return string.pack("<I4", value) end

local function text(value: string): string return u32(#value) .. value end

local function texts(values: { string }): string
	local out: { string } = {}
	for _, value in values do
		table.insert(out, text(value))
	end
	return table.concat(out)
end

local function interleaved(values: { number }): string
	local bytes = buffer.create(#values * 4)
	for plane = 0, 3 do
		for index, value in values do
			buffer.writeu8(bytes, plane * #values + index - 1, bit32.rshift(value, 24 - plane * 8))
		end
	end
	return buffer.tostring(bytes)
end

local function chunk(name: string, payload: string): string
	return name .. u32(0) .. u32(#payload) .. string.rep("\0", 4) .. payload
end

local FINISH = chunk("END\0", "</roblox>")

local function property(name: string, kind: string, payload: string, classId: number?): string
	return u32(classId or 0) .. text(name) .. kind .. payload
end

local function contents(origins: { number }, uris: { string }): string
	return interleaved(origins) .. u32(#uris) .. texts(uris)
end

local function header(classCount: number, instanceCount: number): string
	return Rbxm.MAGIC .. string.pack("<I2", 0) .. u32(classCount) .. u32(instanceCount) .. string.rep("\0", 8)
end

local function model(classes: { Class }, properties: { string }, shared: string?): string
	local chunks: { string } = {}
	if shared then table.insert(chunks, chunk("SSTR", u32(0) .. u32(1) .. string.rep("\0", 16) .. text(shared))) end
	local instances = 0
	for index, class in classes do
		instances += #class.referents
		local payload = u32(index - 1)
			.. text(class.name)
			.. "\0"
			.. u32(#class.referents)
			.. interleaved(class.referents)
		table.insert(chunks, chunk("INST", payload))
	end
	for _, payload in properties do
		table.insert(chunks, chunk("PROP", payload))
	end
	return header(#classes, instances) .. table.concat(chunks) .. FINISH
end

return {
	KINDS = KINDS,
	FINISH = FINISH,
	u32 = u32,
	texts = texts,
	interleaved = interleaved,
	contents = contents,
	chunk = chunk,
	header = header,
	property = property,
	model = model,
}
