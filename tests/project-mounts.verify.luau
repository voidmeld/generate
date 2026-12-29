--!strict
local Mounts = require "../src/roblox/project-mounts"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

describe("project asset reachability", function()
	local function at(path: unknown): { [string]: unknown } return { ["$path"] = path } end

	local function maybe(path: string): { [string]: unknown } return at { optional = path } end

	local function never(): boolean return false end

	it("collects overlapping mounts once and reports absent directories", function()
		local project = {
			tree = { ["$path"] = ".", A = at "a", B = at "a/x", C = at "missing" },
			globIgnorePaths = { "*", "!*/*" },
		}
		local files = { ["a/x"] = "x", ["a/y"] = "y" }
		local paths, problems = Mounts.reachable("project", project, files, {}, function(path) return path == "a/y" end)
		expect({ paths, problems }):toEqual { { "a/x", "project" }, { "missing project mount: missing" } }
	end)

	it("follows an optional mount and accepts its absence", function()
		local project = { tree = { A = maybe "a", B = maybe "absent" } }
		local mounts: { string } = {}
		Mounts.mounts(project, mounts)
		table.sort(mounts)
		expect(mounts):toEqual { "a", "absent" }
		local paths, problems = Mounts.reachable("project", project, { ["a/x"] = "x" }, {}, never)
		expect({ paths, problems }):toEqual { { "a/x", "project" }, {} }
		local required = { tree = { A = maybe "absent", B = at "absent" } }
		local _, missing = Mounts.reachable("project", required, {}, {}, never)
		expect(missing):toEqual { "missing project mount: absent" }
		local rewritten, count = Mounts.replaceMount(project.tree, "a", "b")
		expect(count):toBe(1)
		expect(rewritten):toEqual { A = maybe "b", B = maybe "absent" }
	end)
end)

return nil
