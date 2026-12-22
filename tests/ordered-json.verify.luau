--!strict
local Test = require "./harness"
local Json = require "../src/core/ordered-json"
local describe, it, expect = Test.describe, Test.it, Test.expect

describe("ordered JSON documents", function()
	it("keeps field order, nesting and control escapes stable", function()
		local text = Json.object({
			{ "z", Json.array({ Json.number(1.25), Json.number(3) }, 1) },
			{ "a", Json.strings { 'quote"', "tab\t", "\0", "\\" } },
		}, 0)
		expect(text):toEqual '{\n  "z": [\n    1.25,\n    3\n  ],\n  "a": ["quote\\"", "tab\\t", "\\u0000", "\\\\"]\n}'
		expect(Json.object({}, 0)):toEqual "{}"
		expect(Json.array({}, 1)):toEqual "[]"
		expect((pcall(Json.number, math.huge))):toEqual(false)
	end)
	it("renders plain data with sorted keys and refuses values that are not data", function()
		local text = Json.value { b = { 1, 2.5, "x" }, a = { nested = true, empty = {} } }
		expect(text):toEqual '{\n  "a": {\n    "empty": [],\n    "nested": true\n  },\n  "b": [\n    1,\n    2.5,\n    "x"\n  ]\n}'
		expect(Json.value { b = 1, a = 2 }):toEqual(Json.value { a = 2, b = 1 })
		expect(Json.value(nil)):toEqual "null"
		expect(Json.value({ "x" }, 1)):toEqual '[\n    "x"\n  ]'
		local cyclic: { [string]: unknown } = {}
		cyclic.self = cyclic
		for _, refused in
			{ cyclic, { 1, nil, 3 }, { 1, named = 2 }, { run = print }, { [true] = 1 }, { math.huge - math.huge } }
		do
			expect((pcall(Json.value, refused, nil))):toEqual(false)
		end
	end)
end)
return nil
