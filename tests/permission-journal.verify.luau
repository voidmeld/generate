--!strict
local Test = require "./harness"
local Journal = require "../src/roblox/permission-journal"
local describe, it, expect = Test.describe, Test.it, Test.expect
local scope = { root = "archive/test.v1", source = "commit", closure = string.rep("a", 64) }
local hash = string.rep("b", 64)
local policy = { contract = "grant.v1", completed = "COMPLETE", chunkSize = 10 }

describe("retained permission journal", function()
	it("selects exact terminal and attempt paths with literal directory names", function()
		local stem = Journal.stem(scope, hash)
		local chunk = Journal.chunk(scope, hash, 1)
		local terminal = stem .. ".terminal.json"
		local first = chunk .. ".attempt-1.terminal.json"
		local ahead = chunk .. ".attempt-1.write-ahead.json"
		local paths =
			{ first, terminal, ahead, chunk .. ".attempt-a.terminal.json", (terminal:gsub("test.v1", "test_v1")) }
		expect(Journal.terminals(scope, paths)):toEqual { terminal }
		local writes, results = Journal.attempts(chunk, paths)
		expect(writes):toEqual { ahead }
		expect(results):toEqual { first }
	end)
	it("checks request ordering and refuses incomplete or misplaced attempts across roots", function()
		local chunk = Journal.chunk(scope, hash, 1)
		local term = chunk .. ".attempt-1.terminal.json"
		local ahead = chunk .. ".attempt-1.write-ahead.json"
		local paths = { term }
		local ids = { "10", "20" }
		local row = {
			contract = policy.contract,
			status = "CHUNK_GRANTED",
			grantSetSha256 = hash,
			grantAssetIds = ids,
			chunk = { index = 1, count = 1, attempt = 1, assetIds = ids },
			patch = { attempted = true },
		}
		local host: Journal.Host = {
			list = function()
				return paths
			end,
			read = function(path)
				return if path == term then "receipt" else nil
			end,
			decode = function()
				return row
			end,
			sourceMatches = function()
				return true
			end,
			grantMatches = function()
				return true
			end,
			reconciled = function()
				return false
			end,
		}
		local function problem()
			return Journal.problem(scope, { scope.root }, policy, host)
		end
		expect(problem() == nil):toEqual(true)
		row.chunk.assetIds = { "20", "10" }
		expect(problem() ~= nil):toEqual(true)
		row.chunk.assetIds = ids
		row.pendingAssetIds = { "10", "30" }
		local full = host.grantMatches
		host.grantMatches = nil
		expect(problem()):toEqual "source commit has malformed mutation state; retry refused"
		host.grantMatches = full
		row.pendingAssetIds = ids
		paths[1] = chunk .. ".attempt-2.terminal.json"
		expect(problem() ~= nil):toEqual(true)
		row.chunk.attempt = 2
		expect(problem() == nil):toEqual(true)
		row.chunk.attempt = 1
		paths[1] = ahead
		host.read = function()
			return nil
		end
		expect(problem()):toEqual("chunk has a write-ahead without a terminal outcome; retry refused: " .. ahead)
	end)
	it("reads every file under the source prefix, whatever the closure looks like", function()
		for _, closure in { "1.2.3", "v9" } do
			local dotted = { root = scope.root, source = scope.source, closure = closure }
			local term = Journal.chunk(dotted, hash, 1) .. ".attempt-1.terminal.json"
			local host: Journal.Host = {
				list = function()
					return { term }
				end,
				read = function()
					return "receipt"
				end,
				decode = function()
					return { status = "HOLD", chunk = { index = 1 } }
				end,
				sourceMatches = function()
					return true
				end,
				reconciled = function()
					return false
				end,
			}
			local seen =
				{ root = scope.root, source = scope.source, closure = if closure == "v9" then "v10" else closure }
			expect(Journal.problem(seen, { scope.root }, policy, host)):toEqual "chunk was attempted; retry refused: 1"
		end
	end)

	it("accepts a valid receipt kept in a secondary retention root", function()
		local retained = "retained/test.v1"
		local moved = { root = retained, source = scope.source, closure = scope.closure }
		local term = Journal.chunk(moved, hash, 1) .. ".attempt-1.terminal.json"
		local ids = { "10", "20" }
		local row = {
			contract = policy.contract,
			status = "CHUNK_GRANTED",
			grantSetSha256 = hash,
			grantAssetIds = ids,
			chunk = { index = 1, count = 1, attempt = 1, assetIds = ids },
			patch = { attempted = true },
		}
		local host: Journal.Host = {
			list = function(root)
				return if root == retained then { term } else {}
			end,
			read = function(path)
				return if path == term then "receipt" else nil
			end,
			decode = function()
				return row
			end,
			sourceMatches = function()
				return true
			end,
			grantMatches = function()
				return true
			end,
			reconciled = function()
				return false
			end,
		}
		expect(Journal.problem(scope, { scope.root, retained }, policy, host) == nil):toEqual(true)
	end)
end)
return nil
