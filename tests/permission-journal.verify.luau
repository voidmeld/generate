--!strict
local Test = require "./harness"
local Journal = require "../src/roblox/permission-journal"
local describe, it, expect = Test.describe, Test.it, Test.expect
local scope: Journal.Scope = { root = "archive/test.v1", source = "commit", closure = string.rep("a", 64) }
local hash = string.rep("b", 64)
local policy = { contract = "grant.v1", completed = "COMPLETE", chunkSize = 10 }
local chunk = Journal.chunk(scope, hash, 1)

local function always(): boolean return true end
local function never(): boolean return false end

local function host(root: string, paths: { string }, row: { [string]: unknown }): Journal.Host
	return {
		list = function(listed) return if listed == root then paths else {} end,
		read = function(path) return if path == paths[1] then "receipt" else nil end,
		decode = function() return row end,
		sourceMatches = always,
		grantMatches = always,
		reconciled = never,
	}
end

local function granted(attempt: number, assetIds: { string }, pending: { string }?): { [string]: unknown }
	return {
		contract = policy.contract,
		status = "CHUNK_GRANTED",
		grantSetSha256 = hash,
		grantAssetIds = { "10", "20" },
		pendingAssetIds = pending,
		chunk = { index = 1, count = 1, attempt = attempt, assetIds = assetIds },
		patch = { attempted = true },
	}
end

describe("retained permission journal", function()
	it("selects exact terminal and attempt paths with literal directory names", function()
		local terminal = Journal.stem(scope, hash) .. ".terminal.json"
		local first, ahead = chunk .. ".attempt-1.terminal.json", chunk .. ".attempt-1.write-ahead.json"
		local lookalike = terminal:gsub("test.v1", "test_v1")
		local paths = { first, terminal, ahead, chunk .. ".attempt-a.terminal.json", lookalike }
		expect(Journal.terminals(scope, paths)):toEqual { terminal }
		expect({ Journal.attempts(chunk, paths) }):toEqual { { ahead }, { first } }
	end)
	it("checks request ordering and refuses incomplete or misplaced attempts across roots", function()
		local ids = { "10", "20" }
		local first, second = chunk .. ".attempt-1.terminal.json", chunk .. ".attempt-2.terminal.json"
		local function problem(path: string, row: { [string]: unknown }): string?
			return Journal.problem(scope, { scope.root }, policy, host(scope.root, { path }, row))
		end
		expect(problem(first, granted(1, ids))):toBeNil()
		local malformed = "source commit has malformed mutation state; retry refused"
		expect(problem(first, granted(1, { "20", "10" }))):toEqual(malformed)
		local loose = host(scope.root, { first }, granted(1, ids, { "10", "30" }))
		loose.grantMatches = nil
		expect(Journal.problem(scope, { scope.root }, policy, loose)):toEqual(malformed)
		local misplaced = "source commit has misplaced or malformed mutation state; retry refused"
		expect(problem(second, granted(1, ids, ids))):toEqual(misplaced)
		expect(problem(second, granted(2, ids, ids))):toBeNil()
		local ahead = chunk .. ".attempt-1.write-ahead.json"
		local unread = host(scope.root, { ahead }, granted(1, ids, ids))
		unread.read = function() return nil end
		local orphaned = "chunk has a write-ahead without a terminal outcome; retry refused: " .. ahead
		expect(Journal.problem(scope, { scope.root }, policy, unread)):toEqual(orphaned)
	end)
	it("reads every file under the source prefix, whatever the closure looks like", function()
		for _, closures in { { "1.2.3", "1.2.3" }, { "v9", "v10" } } do
			local closure, other = closures[1], closures[2]
			local dotted = { root = scope.root, source = scope.source, closure = closure }
			local seen = { root = scope.root, source = scope.source, closure = other }
			local term = Journal.chunk(dotted, hash, 1) .. ".attempt-1.terminal.json"
			local held = host(scope.root, { term }, { status = "HOLD", chunk = { index = 1 } })
			held.grantMatches = nil
			expect(Journal.problem(seen, { scope.root }, policy, held)):toEqual "chunk was attempted; retry refused: 1"
		end
	end)
	it("accepts a valid receipt kept in a secondary retention root", function()
		local moved = { root = "retained/test.v1", source = scope.source, closure = scope.closure }
		local term = Journal.chunk(moved, hash, 1) .. ".attempt-1.terminal.json"
		local retained = host(moved.root, { term }, granted(1, { "10", "20" }))
		expect(Journal.problem(scope, { scope.root, moved.root }, policy, retained)):toBeNil()
	end)
end)
return nil
