--!strict

local process = require "@std/process"
local Checks = require "@verify/src/checks"
local Cli = require "./lib/check-cli"

local write = Cli.writeRequested(2)
local findings = table.clone(Checks.testManifest {
	path = "tools/test-manifest.luau",
	rules = { { root = "tests", pattern = "%.verify%.luau$" }, { root = "tools", pattern = "%.verify%.luau$" } },
	write = write,
	entries = if write then nil else require "./test-manifest",
	format = function(path)
		local result = process.run { "stylua", path }
		assert(result.ok, result.stderr)
	end,
})
if #findings > 0 then
	table.insert(
		findings,
		"Run `lute run tools/check-test-manifest.luau --write` to list the specifications that exist."
	)
end
Cli.finish("check-test-manifest", findings)
