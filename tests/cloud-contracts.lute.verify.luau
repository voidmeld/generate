--!strict

local Test = require "./harness"
local Wire = require "../src/roblox/wire"
local Readback = require "../src/roblox/asset-readback"
local Permission = require "../src/roblox/permission-request"
local Cloud = require "./fixtures/cloud-mock"

local describe, it, expect = Test.describe, Test.it, Test.expect
local encode, decode, reply = Cloud.encode, Cloud.decode, Cloud.answer

type Trace = { reads: number, publicReads: number, sleeps: { number } }

type Answer = (read: number) -> Wire.Response
local function readback(answer: Answer, maxRetries: number?, public: boolean?): (Readback.Record, Trace)
	local trace: Trace = { reads = 0, publicReads = 0, sleeps = {} }
	local function sendPublic(): Wire.Response
		trace.publicReads += 1
		return reply "{}"
	end
	local record = Readback.readback({
		owner = { creatorType = "Group", creatorId = "4242" },
		decode = decode,
		maxRetries = maxRetries,
		send = function()
			trace.reads += 1
			return answer(trace.reads)
		end,
		sendPublic = if public then sendPublic else nil,
		sleep = function(seconds) table.insert(trace.sleeps, seconds) end,
	}, "77")
	return record, trace
end

describe("cloud response contracts", function()
	it("orders and bounds permission chunks before preparing an exact request", function()
		expect(Permission.chunks({ "9", "2", "11" }, 2)):toEqual { { "11", "2" }, { "9" } }
		expect(function() Permission.chunks({ "2", "2" }, 2) end):toThrow "duplicate asset id"
		expect(function() Permission.chunks({ "2" }, Permission.MAX_ASSETS_PER_REQUEST + 1) end):toThrow "asset bound"
		local request = Permission.prepare(encode, 123, { "88", "77" })
		expect(request.requestedAssetIds):toEqual { "77", "88" }
		local sent: { { string? } } = {}
		local answer = Permission.attempt(function(call)
			table.insert(sent, { call.method, call.body })
			return reply '{"successAssetIds":[88,77],"errors":[]}'
		end, decode, request)
		expect(sent):toEqual { { "PATCH", request.body } }
		expect(answer.granted):toBe(true)
		expect(answer.successAssetIds):toEqual { "77", "88" }
	end)

	it("stops an unauthenticated read without retry or public fallback", function()
		local result, trace = readback(function() return reply("unauthenticated", 401) end, nil, true)
		expect(trace):toEqual { reads = 1, publicReads = 0, sleeps = {} }
		expect(result.status):toBe(401)
		expect(result.ownedByDeclaredCreator):toBe(false)
	end)

	it("uses a bounded reset header and preserves unknown ownership after throttling", function()
		local result, trace = readback(function(read)
			if read == 1 then return reply("", 429, { ["X-RateLimit-Reset"] = "900" }) end
			return reply '{"assetId":"77"}'
		end)
		expect(trace.reads):toBe(2)
		expect(trace.sleeps[1]):toBe(60)
		expect(result.ownedByDeclaredCreator):toBe(false)
		expect(result.moderationState):toBe "unknown"
	end)

	it("ignores malformed reset values and retains the retry bound", function()
		local result, trace = readback(function() return reply("", 503, { ["x-ratelimit-reset"] = {} }) end, 1)
		expect({ reads = trace.reads, sleeps = trace.sleeps }):toEqual { reads = 2, sleeps = { 1 } }
		expect(result.status):toBe(503)
	end)

	it("compares the entire ordered array without ignoring extra or sparse entries", function()
		expect(Wire.sameIds({ "77", "88" }, { "77", "88" })):toBe(true)
		expect(Wire.sameIds({ "88", "77" }, { "77", "88" })):toBe(false)
		expect(Wire.sameIds({ [1] = "77", [3] = "88" }, { "77" })):toBe(false)
		expect(Wire.sameIds({ [1] = "77", extra = "88" }, { "77" })):toBe(false)
	end)

	it("refuses an asset id that numeric request construction would round", function()
		local encodes = 0
		local function counted(): string
			encodes += 1
			return "{}"
		end
		expect(function() Permission.prepare(counted, 123, { "9007199254740993" }) end):toThrow "positive numeric asset ids"
		expect(encodes):toBe(0)
	end)

	it("retains the HTTP result when the permission response is malformed JSON", function()
		local reads = 0
		local result = Permission.attempt(function()
			reads += 1
			return reply "malformed"
		end, decode, Permission.prepare(encode, 123, { "77" }))
		expect(reads):toBe(1)
		expect(result.granted):toBe(false)
		expect(result.status):toBe(200)
		expect(result.responseBody):toBe "malformed"
		expect(result.diagnostic):toContain "unreadable permission response"
	end)
end)

return nil
