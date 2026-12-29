--!strict
local Lute = require "@verify/src/lute"
local Batch = require "../src/roblox/permission-batch"
local Request = require "../src/roblox/permission-request"
local Grant = require "../src/roblox/permission-grant"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local FIXTURE_UNIVERSE = 123
local PAIR = { { "1" }, { "2" } }

local function host(trace: { string }): Batch.Host<string>
	local function note(step: string) table.insert(trace, step) end
	return {
		universeId = FIXTURE_UNIVERSE,
		encode = Lute.encode,
		read = function(index)
			note("read" .. tostring(index))
			return nil, "chunk unattempted"
		end,
		prepare = function(ids) return Request.prepare(Lute.encode, FIXTURE_UNIVERSE, ids) end,
		check = function() return nil end,
		paths = function(i) return "ahead" .. tostring(i), "terminal" .. tostring(i) end,
		intent = function(_, _, path)
			note(path)
			return true, "bound"
		end,
		send = function(request)
			note "send"
			local ids = request.requestedAssetIds
			return { granted = true, status = 200, diagnostic = "", responseBody = "ok", successAssetIds = ids }
		end,
		terminal = function(_, item, path)
			note(path .. item.status)
			return path, "recorded"
		end,
	}
end

describe("permission batch journal", function()
	it("checks every prior receipt before issuing a patch and retains exact terminal bindings", function()
		local trace: { string } = {}
		local outcomes: { Grant.ChunkOutcome } = {}
		expect((Batch.run(PAIR, outcomes, host(trace)))):toEqual(true)
		expect(table.concat(trace, " ")):toEqual "read1 read2 ahead1 send terminal1GRANTED ahead2 send terminal2GRANTED"
		expect({ outcomes[2].writeAheadSha256, outcomes[2].terminalSha256 }):toEqual { "bound", "recorded" }
	end)
	it("stops before mutation on an uncertain prior chunk or failed intent", function()
		local trace: { string } = {}
		local uncertain = host(trace)
		uncertain.read = function(index) return nil, if index == 2 then "receipt pending" else "chunk unattempted" end
		local ok, _, reason = Batch.run(PAIR, {}, uncertain)
		expect(ok):toEqual(false)
		expect(reason):toEqual "receipt pending"
		expect(trace):toEqual {}
		local taken = host(trace)
		taken.intent = function() return false, "immutable receipt exists" end
		expect((Batch.run({ { "1" } }, {}, taken))):toEqual(false)
		expect(trace):toEqual { "read1" }
	end)
	it("records an ambiguous send once and leaves subsequent chunks unissued", function()
		local trace: { string } = {}
		local deps = host(trace)
		deps.send = function(): Request.Result
			table.insert(trace, "send")
			error "disconnected"
		end
		local ok, terminal = Batch.run(PAIR, {}, deps)
		expect(ok):toEqual(false)
		expect(terminal):toEqual "terminal1"
		expect(trace):toEqual { "read1", "read2", "ahead1", "send", "terminal1FAILED" }
	end)
end)
return nil
