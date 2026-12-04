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
end)
return nil
