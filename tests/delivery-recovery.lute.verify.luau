--!strict

local Roblox = require "../src/roblox"
local Test = require "./harness"
local Fixture = require "./fixtures/delivery"

type World = Fixture.World
type Config = Roblox.DeliveryConfig

local describe, expect = Test.describe, Test.expect
local only, using, restart = Fixture.only, Fixture.using, Fixture.restart
local PROBLEM, RUNNING, ABSENT, NONE = Fixture.PROBLEM, Fixture.RUNNING, Fixture.ABSENT, Fixture.NONE
local send, attach, newest, pathOf = Fixture.send, Fixture.attach, Fixture.newest, Fixture.pathOf
local matches, explains, reconciled = Fixture.matches, Fixture.explains, Fixture.reconciled
local scenario, scenarios = Fixture.scenario, Fixture.scenarios

local function started(w: World): thread
	local config = using(w)
	local flow = coroutine.create(function() return send(config) end)
	w.pause = function(call)
		if call == "receive" then coroutine.yield() end
	end
	assert(coroutine.resume(flow))
	w.pause = nil
	return flow
end

local function finished(flow: thread): Roblox.DeliveryResult
	local alive, outcome = coroutine.resume(flow)
	assert(alive and coroutine.status(flow) == "dead", tostring(outcome))
	return outcome
end

local function reopened(w: World): (thread, Config)
	local first, config = started(w), restart(w)
	explains(attach(config, ABSENT), "unsent")
	return first, config
end

local function abandoned(w: World): Config
	local first, config = reopened(w)
	started(w)
	explains(finished(first), "concurrent", "asset 70001")
	return config
end

local function names(outcome: Roblox.DeliveryResult, assetId: string)
	matches(outcome, { verdict = "approved", assetId = assetId })
end

local function settled(w: World, config: Config, assetId: string, duplicates: string?)
	matches(newest(w), { assetId = assetId, verdict = "approved", duplicates = duplicates })
	names(send(config), assetId)
	expect(Fixture.rowOf(reconciled(config, "settled")).assetId):toBe(assetId)
end

local function during(w: World, change: () -> ())
	local entered = false
	w.answer = function(method: string): Roblox.DeliveryReply?
		if method == "GET" and not entered then
			entered = true
			change()
		end
		return nil
	end
end

describe("delivery recovery", function()
	scenario("records its asset again when a lost file let another process reopen the record", 1, function(w)
		during(w, function()
			w.disk[pathOf(2)] = nil
			explains(attach(using(w), ABSENT), "unsent")
		end)
		names(send(w.config), "70001")
		expect(newest(w).assetId):toBe "70001"
		expect(Fixture.rowOf(Roblox.delivery.reconcile(restart(w))).state):toBe "approved"
		expect(send(w.config).verdict):toBe "approved"
	end)

	local references: { Roblox.DeliveryReference } = { { operation = "operations/0001-0001" }, { assetId = "70001" } }
	local held = "refuses an absent statement while the record names an operation or an asset"
	scenarios(held, 1, references, function(w, reference)
		started(w)
		local config = restart(w)
		w.answer = if reference.operation then only("GET", 200, RUNNING) else nil
		w.assets[1].moderation = nil
		explains(attach(config, reference), "pending")
		explains(attach(config, ABSENT), "invalid", "the record already holds")
		explains(send(config), "pending")
		w.answer = nil
		w.assets[1].moderation = "Approved"
		reconciled(config, "settled")
		settled(w, config, "70001")
	end)

	scenario("names the other upload when the attached operation failed", 2, function(w)
		local config = abandoned(w)
		w.assets[2].problem = PROBLEM
		names(attach(config, { operation = "operations/0002-0001" }), "70001")
		settled(w, config, "70001", NONE)
	end)

	scenario("names the other upload when a recorded operation failed", 2, function(w)
		local first, config = reopened(w)
		w.answer = only("GET", 200, RUNNING)
		explains(send(config), "pending")
		explains(finished(first), "duplicate")
		w.answer = nil
		w.assets[2].problem = PROBLEM
		names(send(config), "70001")
		settled(w, config, "70001")
	end)

	scenarios("goes on to the next upload when several operations failed", 0, { false, true }, function(w, attaching)
		for index = 1, 3 do
			local id = tostring(70000 + index)
			w.assets[index] = Fixture.asset(Fixture.BYTES, ("%04x-0001"):format(index), id, "Approved")
			w.assets[index].problem = if index < 3 then PROBLEM else nil
		end
		local first = w.assets[1].operation
		w.journal.create(Fixture.DIGEST, {
			attempt = if attaching then "sending" else "accepted",
			creator = Fixture.GROUP,
			assetType = "Image",
			sha256 = Fixture.DIGEST,
			operation = if attaching then nil else first,
			duplicates = { { operation = w.assets[2].operation }, { operation = w.assets[3].operation } },
		})
		if attaching then
			attach(w.config, { operation = first })
		else
			w.answer = only("GET", 200, RUNNING, 2)
			send(w.config)
		end
		settled(w, w.config, "70003")
	end)

	scenarios("names the other upload when the service refuses the later one", 2, { 400, 429 }, function(w, status)
		local first = reopened(w)
		w.answer = only("POST", status, "", 2)
		local later = started(w)
		explains(finished(first), "concurrent")
		names(finished(later), "70001")
		settled(w, restart(w), "70001")
	end)

	scenario("names the other upload when a statement says that the later one created nothing", 2, function(w)
		local config = abandoned(w)
		names(attach(config, ABSENT), "70001")
		settled(w, config, "70001")
	end)

	scenario("keeps an asset that was attached while a refused upload was still running", 1, function(w)
		w.answer = only("POST", 429, "")
		local late = started(w)
		w.answer = nil
		table.insert(w.assets, Fixture.asset(Fixture.BYTES, "cccc-0001", "80001", "Approved"))
		local config = restart(w)
		expect(attach(config, { assetId = "80001" }).verdict):toBe "approved"
		matches(finished(late), { reason = "concurrent", assetId = "80001" })
		settled(w, config, "80001")
	end)

	scenario("keeps the asset that a result named when the other upload has no outcome", 2, function(w)
		local config = abandoned(w)
		local kept = attach(config, { assetId = "70001" })
		matches(kept, { verdict = "approved", assetId = "70001", operation = "operations/0001-0001" })
		settled(w, config, "70001", NONE)
	end)

	scenario("reports two assets when the later upload ends while the first one is read", 2, function(w)
		local first = reopened(w)
		local later = started(w)
		during(w, function() explains(finished(later), "duplicate") end)
		explains(finished(first), "duplicate", "asset 70001", "asset 70002")
		expect(Fixture.held(newest(w))):toEqual { ["70001"] = true, ["70002"] = true }
	end)

	scenario("follows the choice between two assets that was made while the other one was read", 2, function(w)
		local first, config = reopened(w)
		local later = started(w)
		finished(first)
		explains(finished(later), "duplicate")
		expect(newest(w).assetId):toBe "70002"
		during(w, function() expect(attach(config, { assetId = "70001" }).verdict):toBe "approved" end)
		matches(send(restart(w)), { reason = "concurrent", assetId = "70001" })
		settled(w, config, "70001")
	end)

	scenario("never puts a failed operation back after another process sent the upload again", 2, function(w)
		w.answer = only("GET", 200, RUNNING)
		explains(send(w.config), "pending")
		w.assets[1].problem = PROBLEM
		local config = restart(w)
		during(w, function()
			explains(send(config), "failed")
			explains(attach(config, ABSENT), "unsent")
			expect(send(config).verdict):toBe "approved"
		end)
		matches(send(restart(w)), { reason = "concurrent", assetId = "70002" })
		settled(w, config, "70002", NONE)
	end)

	scenario("never puts a wrong asset back after another process corrected it", 1, function(w)
		started(w)
		table.insert(w.assets, Fixture.asset("other", "cccc-0001", "80001"))
		local config = restart(w)
		explains(attach(config, { assetId = "80001" }), "pending")
		during(w, function() expect(attach(config, { assetId = "70001" }).verdict):toBe "approved" end)
		matches(send(restart(w)), { reason = "concurrent", assetId = "70001" })
		settled(w, config, "70001", NONE)
	end)

	scenario("keeps an operation without an asset open when another asset is chosen", 2, function(w)
		local first, config = reopened(w)
		w.assets[1].running = true
		expect(send(config).verdict):toBe "approved"
		explains(finished(first), "duplicate")
		explains(attach(config, { assetId = "70002" }), "duplicate", "operations/0001-0001")
		reconciled(config, "stop")
		w.assets[1].running = nil
		expect(send(config).detail):toContain "asset 70001"
		expect(attach(config, { assetId = "70002" }).verdict):toBe "approved"
		expect(Fixture.held(newest(w))):toEqual { ["70001"] = true, ["70002"] = true }
		settled(w, config, "70002")
	end)

	local endings: { { reason: string, says: string, problem: string } } = {
		{ reason = "failed", says = "conversion broke", problem = '"code": 3, "message": "conversion broke"' },
		{
			reason = "rejected",
			says = "MODERATED",
			problem = '"message": "conversion broke", "details": [{ "reason": "MODERATED" }]',
		},
		{ reason = "failed", says = "broke", problem = '"message": "broke", "details": [null, {}, null]' },
	}
	scenarios("settles every record when the service explains why an operation failed", 1, endings, function(w, ending)
		started(w)
		w.answer = only("GET", 200, ('{ "done": true, "error": { %s } }'):format(ending.problem))
		local config = restart(w)
		explains(attach(config, { operation = "operations/0001-0001" }), ending.reason, ending.says)
		expect(Fixture.rowOf(reconciled(config, "settled")).state):toBe(ending.reason)
		local direct = Fixture.world()
		direct.answer = w.answer
		explains(send(direct.config), ending.reason, ending.says)
	end)

	scenario("keeps an operation that the service accepted when the record cannot be written", 1, function(w)
		local full = false
		local host = Fixture.hostOver(w.disk, function(call)
			if full and call == "write" then error "disk full" end
		end)
		local config = using(w, Roblox.deliveryStore.files(host))
		w.answer = function(method: string): Roblox.DeliveryReply?
			full = method == "POST"
			return nil
		end
		local outcome = send(config)
		matches(outcome, { verdict = "stop", operation = w.assets[1].operation })
		explains(outcome, "unrecorded", "disk full")
		full = false
		explains(send(config), "ambiguous")
		expect(attach(config, { operation = outcome.operation }).verdict):toBe "approved"
	end)

	scenario("sends nothing when the write-ahead record cannot be created", 0, function(w)
		local host = Fixture.hostOver(w.disk, function(call)
			if call == "open" then error "read-only volume" end
		end)
		local outcome = send(using(w, Roblox.deliveryStore.files(host)))
		matches(outcome, { verdict = "hold", retry = "safe" })
		explains(outcome, "unrecorded", "read-only volume")
	end)

	scenario("sends nothing when the headers cannot be made", 0, function(w)
		w.config.headers = function(): { [string]: string } error "the key is locked" end
		Fixture.refuses("the key is locked", send, w.config)
		expect(w.journal.read(Fixture.DIGEST)):toBeNil()
	end)
end)

return nil
