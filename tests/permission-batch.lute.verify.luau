--!strict
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local Batch = require "../src/roblox/permission-batch"
local Request = require "../src/roblox/permission-request"
local Grant = require "../src/roblox/permission-grant"
local Lute = require "@verify/src/lute"
local FIXTURE_UNIVERSE = 123

local function host(trace: { string }): Batch.Host<string>
	local function prepare(ids: { string }): Request.Request
		return Request.prepare(Lute.encode, FIXTURE_UNIVERSE, ids)
	end
	return {
		read = function(index)
			table.insert(trace, "read" .. tostring(index))
			return nil, "chunk unattempted"
		end,
		prepare = prepare,
		universeId = FIXTURE_UNIVERSE,
		encode = Lute.encode,
		check = function()
			return nil
		end,
		paths = function(i)
			return "ahead" .. tostring(i), "terminal" .. tostring(i)
		end,
		intent = function(_, _, path)
			table.insert(trace, path)
			return true, "bound"
		end,
		send = function(request)
			table.insert(trace, "send")
			return {
				granted = true,
				status = 200,
				diagnostic = "",
				responseBody = "ok",
				successAssetIds = request.requestedAssetIds,
			}
		end,
		terminal = function(_, item, path)
			table.insert(trace, path .. item.status)
			return path, "recorded"
		end,
	}
end

describe("permission batch journal", function()
	it("checks every prior receipt before issuing a patch and retains exact terminal bindings", function()
		local trace: { string } = {}
		local outcomes: { Grant.ChunkOutcome } = {}
		local ok = Batch.run({ { "1" }, { "2" } }, outcomes, host(trace))
		expect(ok):toEqual(true)
		expect(trace):toEqual {
			"read1",
			"read2",
			"ahead1",
			"send",
			"terminal1GRANTED",
			"ahead2",
			"send",
			"terminal2GRANTED",
		}
		expect(outcomes[2].writeAheadSha256):toEqual "bound"
		expect(outcomes[2].terminalSha256):toEqual "recorded"
	end)
	it("stops before mutation on an uncertain prior chunk or failed intent", function()
		local trace: { string } = {}
		local deps = host(trace)
		deps.read = function(index)
			return nil, if index == 2 then "receipt pending" else "chunk unattempted"
		end
		local ok, _, reason = Batch.run({ { "1" }, { "2" } }, {}, deps)
		expect(ok):toEqual(false)
		expect(reason):toEqual "receipt pending"
		expect(trace):toEqual {}
		deps = host(trace)
		deps.intent = function()
			return false, "immutable receipt exists"
		end
		expect((Batch.run({ { "1" } }, {}, deps))):toEqual(false)
		expect(trace):toEqual { "read1" }
	end)
	it("records an ambiguous send once and leaves subsequent chunks unissued", function()
		local trace: { string } = {}
		local deps = host(trace)
		deps.send = function(): Request.Result
			table.insert(trace, "send")
			error "disconnected"
		end
		local ok, terminal = Batch.run({ { "1" }, { "2" } }, {}, deps)
		expect(ok):toEqual(false)
		expect(terminal):toEqual "terminal1"
		expect(trace):toEqual { "read1", "read2", "ahead1", "send", "terminal1FAILED" }
	end)
end)
return nil
