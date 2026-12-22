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
		if fs.exists(root) then
			fs.removeDirectory(root, { recursive = true })
		end
		fs.createDirectory(root, { makeParents = true })
		local names = { "first", "second", "third" }
		local ended = 0
		local outputs: { [string]: string } = {}
		local failure: string? = nil
		for _, name in names do
			task.spawn(function()
				local result = process.run { "lute", "run", RACER, root, name, tostring(rounds) }
				ended += 1
				if result.ok then
					outputs[name] = result.stdout
				else
					failure = result.stderr
				end
			end)
		end
		local waited = 0
		for _, name in names do
			while ended == 0 and waited < 3000 and not fs.exists(("%s/%s.ready"):format(root, name)) do
				waited += 1
				task.wait(0.01)
			end
		end
		fs.writeStringToFile(root .. "/start", "")
		while ended < #names and waited < 6000 do
			waited += 1
			task.wait(0.01)
		end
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
