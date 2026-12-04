--!strict
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local Mounts = require "../src/roblox/project-mounts"

describe("project asset reachability", function()
	it("collects overlapping mounts once and reports absent directories", function()
		local project = {
			tree = {
				["$path"] = ".",
				A = { ["$path"] = "a" },
				B = { ["$path"] = "a/x" },
				C = { ["$path"] = "missing" },
			},
			globIgnorePaths = { "*", "!*/*" },
		}
		local paths, problems = Mounts.reachable(
			"project",
			project,
			{ ["a/x"] = "x", ["a/y"] = "y" },
			{},
			function(path)
				return path == "a/y"
			end
		)
		expect(paths):toEqual { "a/x", "project" }
		expect(problems):toEqual { "missing project mount: missing" }
	end)
end)
return nil
