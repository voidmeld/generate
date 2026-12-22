--!strict
local Test = require "./harness"
local Snapshot = require "../src/roblox/project-snapshot"
local Closure = require "../src/roblox/asset-closure"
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
	local function tree(files: { [string]: string }, projects: { [string]: unknown }): Snapshot.Host
		local function under(path: string): { [string]: "dir" | "file" }
			local names: { [string]: "dir" | "file" } = {}
			for file in files do
				if string.sub(file, 1, #path + 1) == path .. "/" then
					local rest = string.sub(file, #path + 2)
					local name = string.match(rest, "^[^/]+") or rest
					names[name] = if name == rest then "file" else "dir"
				end
			end
			return names
		end
		return {
			read = function(path)
				return files[path]
			end,
			exists = function(path)
				return files[path] ~= nil or next(under(path)) ~= nil
			end,
			list = function(path)
				if files[path] ~= nil then
					error "not a directory"
				end
				local entries = {}
				for name, kind in under(path) do
					table.insert(entries, { name = name, type = if name == "linked" then "symlink" else kind })
				end
				return entries
			end,
			decode = function(bytes)
				return projects[bytes] or error("not JSON", 0)
			end,
		}
	end

	it("names every mount, file and project that it did not read", function()
		local host = tree({ main = "main", ["src/a.luau"] = "a", ["src/linked"] = "l" }, {
			main = {
				tree = {
					A = { ["$path"] = "src" },
					B = { ["$path"] = "gone" },
					C = { ["$path"] = { optional = "maybe" } },
				},
			},
		})
		local captured = Snapshot.capture("main", {}, nil, host)
		expect(captured.files):toEqual { main = "main", ["src/a.luau"] = "a" }
		expect(captured.diagnostics):toEqual {
			"missing project mount: gone",
			"src/linked is a symlink and was not read",
		}
		expect(Snapshot.capture("absent", {}, nil, host).diagnostics):toEqual { "the project is absent: absent" }
		local broken = tree({ main = "broken" }, {})
		expect(Snapshot.capture("main", {}, nil, broken).diagnostics):toEqual {
			"the project main does not decode: not JSON",
		}
		local report = Closure.run(captured, {
			readback = {
				owner = { creatorType = "Group", creatorId = "1" },
				send = function()
					error "no asset was named"
				end,
				decode = function()
					return nil
				end,
			},
		})
		expect(report.closed):toBe(false)
		expect(report.open):toContain "scan diagnostic: snapshot: missing project mount: gone"
	end)

	it("follows the projects inside a mount to files the outer project does not name", function()
		local host = tree({
			main = "main",
			["packages/kit/default.project.json"] = "kit",
			["packages/kit/src/a.luau"] = "a",
			["shared/icons/b.luau"] = "b",
			["other/c.luau"] = "c",
		}, {
			main = {
				tree = {
					Kit = { ["$path"] = "packages/kit" },
					Late = { ["$path"] = { optional = "a/late" } },
					Never = { ["$path"] = { optional = "a/never" } },
				},
			},
			kit = {
				tree = {
					["$path"] = "src",
					Icons = { ["$path"] = "../../shared/icons" },
					Out = { ["$path"] = "../../../out" },
					Gone = { ["$path"] = "./gone" },
					Late = { ["$path"] = "../../a/late" },
					Never = { ["$path"] = { optional = "../../a/never" } },
				},
			},
		})
		local captured = Snapshot.capture("main", {}, nil, host)
		local paths: { string } = {}
		for path in captured.files do
			table.insert(paths, path)
		end
		table.sort(paths)
		expect(paths):toEqual {
			"main",
			"packages/kit/default.project.json",
			"packages/kit/src/a.luau",
			"shared/icons/b.luau",
		}
		expect(captured.diagnostics):toEqual {
			"missing project mount: a/late",
			"missing project mount: packages/kit/gone",
			"the project packages/kit/default.project.json mounts ../../../out outside the checkout",
		}
	end)

	it("follows every project file that a mounted folder mounts", function()
		local host = tree({
			main = "main",
			["src/icons.project.json"] = "icons",
			["src/deep/signs.project.jsonc"] = "signs",
			["src/broken.project.json"] = "broken",
			["kit/default.project.json"] = "kit",
			["kit/lib/tool.project.json"] = "tool",
			["kit/test.project.json"] = "test",
			["shared/a.luau"] = "a",
			["shared/b.luau"] = "b",
			["shared/c.luau"] = "c",
		}, {
			main = { tree = { Source = { ["$path"] = "src" }, Kit = { ["$path"] = "kit" } } },
			icons = { tree = { ["$path"] = "../shared/a.luau" } },
			signs = { tree = { ["$path"] = "../../shared/b.luau" } },
			kit = { tree = { ["$path"] = "lib" } },
			tool = { tree = { ["$path"] = "../../shared/c.luau" } },
			test = { tree = { ["$path"] = "../absent" } },
		})
		local captured = Snapshot.capture("main", {}, nil, host)
		expect(captured.files["shared/a.luau"]):toBe "a"
		expect(captured.files["shared/b.luau"]):toBe "b"
		expect(captured.files["shared/c.luau"]):toBe "c"
		expect(captured.diagnostics):toEqual { "the project src/broken.project.json does not decode: not JSON" }
	end)

	it("follows the projects of a folder that is mounted more than once", function()
		local host = tree({
			main = "main",
			["src/icons.project.json"] = "icons",
			["kit/signs.project.json"] = "signs",
			["shared/a.luau"] = "a",
		}, {
			main = { tree = { One = { ["$path"] = "src" }, Two = { ["$path"] = "src" } } },
			icons = { tree = { One = { ["$path"] = "../kit" }, Two = { ["$path"] = "../kit" } } },
			signs = { tree = { ["$path"] = "../shared/a.luau" } },
		})
		local captured = Snapshot.capture("main", {}, nil, host)
		expect(captured.files["shared/a.luau"]):toBe "a"
		expect(captured.diagnostics):toEqual {}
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
end)
return nil
