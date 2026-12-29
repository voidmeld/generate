--!strict
local Snapshot = require "../src/roblox/project-snapshot"
local Closure = require "../src/roblox/asset-closure"
local Modules = require "../src/roblox/snapshot-modules"
local Mounts = require "../src/roblox/project-mounts"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

type Tree = { [string]: unknown }

local function at(path: unknown): Tree return { ["$path"] = path } end

local function maybe(path: string): Tree return at { optional = path } end

local function project(tree: Tree): unknown return { tree = tree } end

describe("frozen asset inputs", function()
	it("captures mounted files, empty directories and optional evidence once per root", function()
		local visits = 0
		local memo: Snapshot.Memo = { read = {}, mounted = {} }
		local host: Snapshot.Host = {
			read = function(path) return if path == "absent" then nil else path end,
			exists = function() return true end,
			list = function(path)
				visits += 1
				if not path:match "/data$" then return {} end
				return { { type = "file", name = "entry" }, { type = "dir", name = "empty" } }
			end,
			decode = function() return project { Data = at "data" } end,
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

	local function capture(files: { [string]: string }, trees: { [string]: Tree }, path: string?): Snapshot.Files
		local function under(folder: string): { [string]: "dir" | "file" }
			local names: { [string]: "dir" | "file" } = {}
			for file in files do
				if string.sub(file, 1, #folder + 1) == folder .. "/" then
					local rest = string.sub(file, #folder + 2)
					local name = string.match(rest, "^[^/]+") or rest
					names[name] = if name == rest then "file" else "dir"
				end
			end
			return names
		end
		return Snapshot.capture(path or "main", {}, nil, {
			read = function(file) return files[file] end,
			exists = function(file) return files[file] ~= nil or next(under(file)) ~= nil end,
			list = function(folder)
				if files[folder] ~= nil then error "not a directory" end
				local entries = {}
				for name, kind in under(folder) do
					table.insert(entries, { name = name, type = if name == "linked" then "symlink" else kind })
				end
				return entries
			end,
			decode = function(bytes)
				if trees[bytes] == nil then error("not JSON", 0) end
				return project(trees[bytes])
			end,
		})
	end

	it("names every mount, file and project that it did not read", function()
		local files = { main = "main", ["src/a.luau"] = "a", ["src/linked"] = "l" }
		local trees = { main = { A = at "src", B = at "gone", C = maybe "maybe" } }
		local captured = capture(files, trees)
		expect(captured.files):toEqual { main = "main", ["src/a.luau"] = "a" }
		expect(captured.diagnostics):toEqual {
			"missing project mount: gone",
			"src/linked is a symlink and was not read",
		}
		expect(capture(files, trees, "absent").diagnostics):toEqual { "the project is absent: absent" }
		local broken = capture({ main = "broken" }, {})
		expect(broken.diagnostics):toEqual { "the project main does not decode: not JSON" }
		local report = Closure.run(captured, {
			readback = {
				owner = { creatorType = "Group", creatorId = "1" },
				send = function() error "no asset was named" end,
				decode = function() return nil end,
			},
		})
		expect(report.closed):toBe(false)
		expect(report.open):toContain "scan diagnostic: snapshot: missing project mount: gone"
	end)

	it("follows the projects inside a mount to files the outer project does not name", function()
		local kit = "packages/kit/default.project.json"
		local captured = capture({
			main = "main",
			[kit] = "kit",
			["packages/kit/src/a.luau"] = "a",
			["shared/icons/b.luau"] = "b",
			["other/c.luau"] = "c",
		}, {
			main = { Kit = at "packages/kit", Late = maybe "a/late", Never = maybe "a/never" },
			kit = {
				["$path"] = "src",
				Icons = at "../../shared/icons",
				Out = at "../../../out",
				Gone = at "./gone",
				Late = at "../../a/late",
				Never = maybe "../../a/never",
			},
		})
		local paths: { string } = {}
		for path in captured.files do
			table.insert(paths, path)
		end
		table.sort(paths)
		expect(paths):toEqual { "main", kit, "packages/kit/src/a.luau", "shared/icons/b.luau" }
		expect(captured.diagnostics):toEqual {
			"missing project mount: a/late",
			"missing project mount: packages/kit/gone",
			"the project packages/kit/default.project.json mounts ../../../out outside the checkout",
		}
	end)

	it("follows every project file that a mounted folder mounts", function()
		local captured = capture({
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
			main = { Source = at "src", Kit = at "kit" },
			icons = at "../shared/a.luau",
			signs = at "../../shared/b.luau",
			kit = at "lib",
			tool = at "../../shared/c.luau",
			test = at "../absent",
		})
		for _, name in { "a", "b", "c" } do
			expect(captured.files["shared/" .. name .. ".luau"]):toBe(name)
		end
		expect(captured.diagnostics):toEqual { "the project src/broken.project.json does not decode: not JSON" }
	end)

	it("follows the projects of a folder that is mounted more than once", function()
		local captured = capture({
			main = "main",
			["src/icons.project.json"] = "icons",
			["kit/signs.project.json"] = "signs",
			["shared/a.luau"] = "a",
		}, {
			main = { One = at "src", Two = at "src" },
			icons = { One = at "../kit", Two = at "../kit" },
			signs = at "../shared/a.luau",
		})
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
		local paths = { "z", "identity", "project", "a" }
		expect(Mounts.productPaths(paths, "project", "identity")):toEqual { "a", "z" }
		expect(paths):toEqual { "z", "identity", "project", "a" }
		local tree = { A = at "identity", B = { Child = at "identity" }, note = "identity" }
		local _, absent = Mounts.replaceMount(tree, "missing", "binding")
		expect(absent):toEqual(0)
		local normalized, count = Mounts.replaceMount(tree, "identity", "binding")
		expect(count):toEqual(2)
		expect(normalized):toEqual { A = at "binding", B = { Child = at "binding" }, note = "identity" }
	end)
end)

describe("snapshot digests", function()
	it("binds sorted paths, empty directories and ordered consumer inputs", function()
		local calls = 0
		local function hash(bytes: string): string
			calls += 1
			return "[" .. bytes .. "]"
		end
		expect(Snapshot.digest({ b = "x", a = "x" }, { empty = true }, { "rules", "version" }, hash, {})):toEqual "[directory\0empty\nfile\0a\0[x]\nfile\0b\0[x]\nrules\nversion]"
		expect(calls):toEqual(2)
	end)
end)

return nil
