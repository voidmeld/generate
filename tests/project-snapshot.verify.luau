--!strict
local Test = require "./harness"
local Snapshot = require "../src/roblox/project-snapshot"
local Modules = require "../src/roblox/snapshot-modules"
local describe, it, expect = Test.describe, Test.it, Test.expect

describe("frozen asset inputs", function()
	it("captures mounted files, empty directories and optional evidence once per root", function()
		local visits = 0
		local memo: Snapshot.Memo = { read = {}, mounted = {} }
		local host: Snapshot.Host = {
			read = function(path)
				return if path == "absent" then nil else path
			end,
			exists = function()
				return true
			end,
			list = function(path)
				visits += 1
				if path:match "/data$" then
					return { { type = "file", name = "entry" }, { type = "dir", name = "empty" } }
				end
				return {}
			end,
			decode = function()
				return { tree = { Data = { ["$path"] = "data" } } }
			end,
		}
		local function capture(root: string)
			return Snapshot.capture("manifest", { "extra", "absent" }, root, host, memo)
		end
		local first = capture "one"
		expect(first.files):toEqual { manifest = "manifest", extra = "extra", ["data/entry"] = "data/entry" }
		expect(first.directories):toEqual { data = true, ["data/empty"] = true }
		first.files["data/entry"] = "changed"
		expect(capture("one").files["data/entry"]):toEqual "data/entry"
		expect(visits):toEqual(2)
		capture "two"
		expect(visits):toEqual(4)
	end)
	it("loads root, sibling and init-relative modules from the same snapshot", function()
		local files = {
			["p/dir/init.luau"] = "@self/detail",
			["p/dir/detail.luau"] = "@root/top",
			["p/top.luau"] = "./other",
			["p/other.luau"] = "done",
			["p/cycle.luau"] = "./cycle",
		}
		local calls = 0
		local load = Modules.loader(files, "p/", function(bytes, _, import)
			calls += 1
			return if bytes == "done" then bytes else import(bytes)
		end)
		expect(load "p/dir/init.luau"):toEqual "done"
		expect(load "p/top.luau"):toEqual "done"
		expect(calls):toEqual(4)
		files["root.luau"] = "./sibling"
		files["sibling.luau"] = "done"
		expect(load "root.luau"):toEqual "done"
		expect((pcall(load, "p/cycle.luau"))):toEqual(false)
		files["p/cycle.luau"] = "done"
		expect(load "p/cycle.luau"):toEqual "done"
	end)
end)

describe("project comparison", function()
	it("separates destination inputs and rewrites only matching mount nodes", function()
		local Mounts = require "../src/roblox/project-mounts"
		local paths = { "z", "identity", "project", "a" }
		expect(Mounts.productPaths(paths, "project", "identity")):toEqual { "a", "z" }
		expect(paths):toEqual { "z", "identity", "project", "a" }
		local tree = { A = { ["$path"] = "identity" }, B = { Child = { ["$path"] = "identity" } }, note = "identity" }
		local _, absent = Mounts.replaceMount(tree, "missing", "binding")
		expect(absent):toEqual(0)
		local normalized, count = Mounts.replaceMount(tree, "identity", "binding")
		expect(count):toEqual(2)
		expect(normalized):toEqual {
			A = { ["$path"] = "binding" },
			B = { Child = { ["$path"] = "binding" } },
			note = "identity",
		}
	end)
end)

describe("snapshot digests", function()
	it("binds sorted paths, empty directories and ordered consumer inputs", function()
		local hashes = {}
		local calls = 0
		local function hash(bytes: string): string
			calls += 1
			return "[" .. bytes .. "]"
		end
		expect(Snapshot.digest({ b = "x", a = "x" }, { empty = true }, { "rules", "version" }, hash, hashes)):toEqual "[directory\0empty\nfile\0a\0[x]\nfile\0b\0[x]\nrules\nversion]"
		expect(calls):toEqual(2)
	end)
	it("rechecks consumed input bytes and preserves the first observed value", function()
		local files: { [string]: string } = {}
		local inputs = Snapshot.track(function(path): string?
			return files[path]
		end)
		expect(inputs.read "receipt"):toEqual(nil)
		files.receipt = ""
		expect(inputs.read "receipt"):toEqual ""
		files.receipt = "changed"
		expect(inputs.read "receipt"):toEqual(nil)
		expect(inputs.changed()):toEqual "receipt"
		files.receipt = ""
		expect(inputs.changed()):toEqual(nil)
		files.receipt = nil
		expect(inputs.changed()):toEqual "receipt"
	end)
end)
return nil
