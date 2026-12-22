--!strict
local Closure = require "../src/roblox/asset-closure"
local History = require "./fixtures/closure-history"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local function found(path: string, source: string): string
	local scanned = Closure.scan { [path] = source }
	if #scanned.skipped > 0 then
		return "skipped"
	end
	local out: { string } = {}
	for _, reference in scanned.references do
		table.insert(out, assert(reference.assetId or reference.semanticId))
	end
	table.sort(out)
	if #scanned.computed > 0 then
		table.insert(out, "?")
	end
	if #scanned.diagnostics > 0 then
		table.insert(out, "!")
	end
	return if #out == 0 then "-" else table.concat(out, "+")
end

describe("asset closure scan compared with " .. History.release, function()
	it("finds what that release found, apart from the changes that are named", function()
		local kept, changed = 0, 0
		for _, case in History.cases() do
			local actual = found(case.path, case.source)
			expect(case.source .. " -> " .. actual):toBe(case.source .. " -> " .. case.now)
			if case.now == case.before then
				kept += 1
			else
				changed += 1
				expect(case.change):toContain " "
			end
		end
		expect(kept > 100 and changed > 100):toBe(true)
	end)

	it("never drops an ID that release found without a report", function()
		for _, case in History.cases() do
			for id in string.gmatch(case.before, "%f[%d]%d+") do
				local kept = string.find("+" .. case.now .. "+", "+" .. id .. "+", 1, true) ~= nil
				local reported = string.find(case.now, "?", 1, true) ~= nil
				local comment = string.find(case.source, "-- MeshId = " .. id, 1, true) ~= nil
				expect({ case.source, kept or reported or comment }):toEqual { case.source, true }
			end
		end
	end)
end)

return nil
