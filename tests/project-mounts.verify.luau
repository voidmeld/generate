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

	it("follows an optional mount and accepts its absence", function()
		local project = {
			tree = {
				A = { ["$path"] = { optional = "a" } },
				B = { ["$path"] = { optional = "absent" } },
			},
		}
		local mounts: { string } = {}
		Mounts.mounts(project, mounts)
		table.sort(mounts)
		expect(mounts):toEqual { "a", "absent" }
		local paths, problems = Mounts.reachable("project", project, { ["a/x"] = "x" }, {}, function()
			return false
		end)
		expect(paths):toEqual { "a/x", "project" }
		expect(problems):toEqual {}
		local required = { tree = { A = { ["$path"] = { optional = "absent" } }, B = { ["$path"] = "absent" } } }
		local _, missing = Mounts.reachable("project", required, {}, {}, function()
			return false
		end)
		expect(missing):toEqual { "missing project mount: absent" }
		local rewritten, count = Mounts.replaceMount(project.tree, "a", "b")
		expect(count):toBe(1)
		expect(rewritten):toEqual {
			A = { ["$path"] = { optional = "b" } },
			B = { ["$path"] = { optional = "absent" } },
		}
	end)
end)
return nil
