--!strict

local fs = require "@std/fs"
local process = require "@lute/process"

local Lock = require "../pkg.lock"
local VERIFY_ROOT = ".lpm/" .. Lock.devDependencies.verify
if not fs.exists(VERIFY_ROOT) then
	local installed = process.run { "lute", "pkg", "install", "--vendor", "--locked" }
	assert(installed.ok, "gate: lute pkg install --vendor --locked failed:\n" .. installed.stdout .. installed.stderr)
end

local Gate = require "@verify/src/gate"
local Lute = require "@verify/src/lute"

local USAGE =
	"usage: lute run tools/gate.luau [--benchmark] [--only producer]... [--tier name]... [--case id]... [--file spec]... [--name text] [--rerun] [--explain id] [--list]"
local DIRECTORY = ".lute/tmp/generate-gate"
local SOURCES = { "lint.config.luau", "src", "tests", "tools", "bench", "examples", "pkg.luau", ".config.luau" }

local benchmark = false
local flags: { string } = {}
for index = 2, #process.args do
	if process.args[index] == "--benchmark" then
		benchmark = true
	else
		table.insert(flags, process.args[index])
	end
end

if #flags == 0 then
	local status = process.run { "git", "status", "--porcelain" }
	if not status.ok or string.match(status.stdout, "%S") ~= nil then
		print "gate: full candidate requires a clean committed HEAD; use focused checks while editing, then commit before the full gate"
		process.exit(1)
	end
end

local specs = require "./test-manifest"
assert(#specs > 0, "the test manifest names no specification")
local examples =
	Lute.corpus.discover { listDir = fs.listDirectory, rules = { { root = "examples", pattern = "%.luau$" } } }
assert(#examples > 0, "corpus is empty: examples")

local function command(id: string, argv: { string }): Gate.ProducerDraft
	return { id = id, kind = "command", argv = argv, tier = "fast" }
end
local function script(id: string, path: string, ...: string): Gate.ProducerDraft
	return command(id, { "lute", "run", path, ... })
end

local ANALYZE = { "--platform=standard", "--ignore=**/.lute/**", "--ignore=**/.lpm/**", "--ignore=**/build/**" }

local producers: { Gate.ProducerDraft } = {
	script("links", "tools/check-links.luau"),
	script("comments", "tools/check.luau", "code-comments"),
	script("leakage", "tools/check.luau", "leakage"),
	script("test-manifest", "tools/check-test-manifest.luau"),
	script("verify-check", VERIFY_ROOT .. "/tools/verify-check.luau", "--ruleset", "generic", "tests"),
	{
		id = "clean-clone",
		exclusive = true,
		kind = "command",
		argv = { "lute", "run", "tools/check.luau", "clean-clone" },
		tier = "slow",
		deadlineSeconds = 1800,
		why = "a fresh clone of committed HEAD passes the fast gate without working-tree state",
	},
	script("type-policy", "tools/check.luau", "no-any"),
	script("spec-style", "tools/check.luau", "spec-style"),
	command("format", { "stylua", "--check", table.unpack(SOURCES) }),
	script("agentic", "tools/check-agentic.luau"),
	script("bloat", "tools/check-bloat.luau"),
	script("lint", "tools/run-lint.luau"),
	command("types", { "luau-lsp", "analyze", table.unpack(table.move(SOURCES, 1, #SOURCES, #ANALYZE + 1, ANALYZE)) }),
	{
		id = "tests",
		kind = "tests",
		worker = "tools/test-worker.luau",
		locators = specs,
		tier = "fast",
		why = "the test corpus in tests, run as Verify cases",
		deadlineSeconds = 1800,
	},
	script("boundary", "tools/check-boundary.luau"),
	script("public-surface", "tools/check.luau", "public-surface"),
	script("provenance", "tools/check.luau", "provenance"),
}
for _, example in examples do
	local name = string.gsub(string.gsub(string.sub(example, #"examples/" + 1), "%.luau$", ""), "[^%w]+", "-")
	table.insert(producers, script("example-" .. name, example))
end
if benchmark then
	local producer: Gate.ProducerDraft = {
		id = "benchmark",
		kind = "benchmark",
		benchmark = require "../bench/simple-path",
		tier = "benchmark",
		why = "measures record fingerprinting and encoding; records raw samples and applies no budget",
	}
	table.insert(producers, producer)
end

local exitCode = Lute.gate.cli({
	id = "generate-gate",
	producers = producers,
	policy = {
		commandDeadlineSeconds = 900,
		deadlineSeconds = 3600,
		deferrals = if process.env.CI == "true"
			then { ["clean-clone"] = "CI already runs the gate in a fresh checkout of HEAD" }
			else nil,
	},
}, flags, { usage = USAGE, options = { directory = DIRECTORY } })
if exitCode ~= 0 then process.exit(exitCode) end
