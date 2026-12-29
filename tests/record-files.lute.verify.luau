--!strict

local fs = require "@std/fs"
local process = require "@std/process"
local task = require "@std/task"
local Test = require "./harness"

local describe, it, expect = Test.describe, Test.it, Test.expect

local RACER = "tests/fixtures/record-racer.luau"

describe("record files", function()
	it("creates each file once when processes race for it", function()
		local root, rounds = "build/record-files-spec", 150
		if fs.exists(root) then fs.removeDirectory(root, { recursive = true }) end
		fs.createDirectory(root, { makeParents = true })
		local names = { "first", "second", "third" }
		local ended, waited = 0, 0
		local outputs: { [string]: string } = {}
		local failure: string? = nil
		for _, name in names do
			task.spawn(function()
				local result = process.run { "lute", "run", RACER, root, name, tostring(rounds) }
				ended += 1
				if not result.ok then failure = result.stderr end
				outputs[name] = result.stdout
			end)
		end
		local function waitWhile(limit: number, unfinished: () -> boolean)
			while waited < limit and unfinished() do
				waited += 1
				task.wait(0.01)
			end
		end
		for _, name in names do
			waitWhile(3000, function() return ended == 0 and not fs.exists(("%s/%s.ready"):format(root, name)) end)
		end
		fs.writeStringToFile(root .. "/start", "")
		waitWhile(6000, function() return ended < #names end)
		expect(failure):toBeNil()
		local wins = 0
		for _, name in names do
			for round in string.gmatch(assert(outputs[name], name .. " did not end"), "%d+") do
				wins += 1
				expect(fs.readFileToString(("%s/%s.json"):format(root, round))):toBe(name)
			end
		end
		expect(wins):toBe(rounds)
		for _, entry in fs.listDirectory(root) do
			expect(string.find(entry.name, "%.tmp$")):toBeNil()
		end
		fs.removeDirectory(root, { recursive = true })
	end)
end)

return nil
