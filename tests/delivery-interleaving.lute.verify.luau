--!strict

local Roblox = require "../src/roblox"
local Test = require "./harness"
local Fixture = require "./fixtures/delivery"
local randomDraw = require "./fixtures/draw"

type World = Fixture.World
type Config = Roblox.DeliveryConfig
type Tally = { [string]: number }
type Names = { [string]: boolean }

local describe, it, expect, Delivery = Test.describe, Test.it, Test.expect, Roblox.delivery
local world, only, restart, send, attach = Fixture.world, Fixture.only, Fixture.restart, Fixture.send, Fixture.attach
local held, inventory, rowOf, explains = Fixture.held, Fixture.inventory, Fixture.rowOf, Fixture.explains

local PRIVATE: Names = { open = true, write = true, read = true }

local function yields(count: number)
	for _ = 1, count do
		coroutine.yield()
	end
end

local function interleave(call: string)
	if not PRIVATE[call] then coroutine.yield() end
end

local function tally(seen: Tally, name: string) seen[name] = (seen[name] or 0) + 1 end

describe("delivery recovery", function()
	local function crash(w: World, steps: number): boolean
		local flow = coroutine.create(function() send(w.config) end)
		w.pause = function() coroutine.yield() end
		for _ = 0, steps do
			assert(coroutine.resume(flow))
			if coroutine.status(flow) == "dead" then return false end
		end
		return true
	end

	local function recover(prepare: (World) -> (), expectedPosts: number)
		local steps, stopped = 0, true
		local seen: Tally = {}
		while stopped do
			local w = world()
			prepare(w)
			stopped = crash(w, steps)
			local config = restart(w)
			local posts = w.posts
			local first = Delivery.reconcile(config)
			expect(w.posts):toBe(posts)
			for _, row in first.rows do
				tally(seen, row.state)
				if row.state == "approved" then
					expect(#w.assets):toBe(1)
					expect(row.assetId):toBe(w.assets[1].assetId)
				end
			end
			if first.status == "stop" then
				expect(rowOf(first).state):toBe "unresolved"
				expect(send(config).verdict):toBe "stop"
				expect(w.posts):toBe(posts)
				local second = Delivery.reconcile(config, { resolve = inventory(w) })
				expect({ steps, second.status }):toEqual { steps, "settled" }
				expect(w.posts):toBe(posts)
			else
				expect(first.status):toBe "settled"
			end
			local final = send(config)
			expect({ steps, final.verdict, final.reason, #w.assets }):toEqual { steps, "approved", "approved", 1 }
			expect(rowOf(Delivery.reconcile(config)).state):toBe "approved"
			if stopped then
				steps += 1
			else
				expect(w.posts):toBe(expectedPosts)
			end
		end
		expect(steps > 12):toBe(true)
		expect((seen.unresolved or 0) > 0 and (seen.approved or 0) > 0):toBe(true)
	end

	local function limited(w: World)
		w.answer = only("POST", 429, "", 1)
		Fixture.matches(send(w.config), { reason = "rate_limited", retry = "safe" })
	end

	it("resumes after a crash at every step and creates one asset", function()
		recover(function() end, 1)
	end)

	it("resumes after a crash at every step of a retry", function() recover(limited, 2) end)

	local journal = "sends nothing after the last revisions were taken out of the journal"
	Fixture.scenarios(journal, 2, { 1, 2, 3, 4, 5 }, function(w, removed: number)
		limited(w)
		w.answer = nil
		expect(send(w.config).verdict):toBe "approved"
		local last = Fixture.lastRevision(w)
		for revision = math.max(last - removed + 1, 2), last do
			w.disk[Fixture.pathOf(revision)] = nil
		end
		local config = restart(w)
		local again = send(config)
		expect(again.verdict == "approved" or again.verdict == "stop"):toBe(true)
		expect(w.posts):toBe(2)
		Fixture.reconciled(config, "settled", { resolve = inventory(w) })
		expect(send(config).verdict):toBe "approved"
		expect(#w.assets):toBe(1)
	end)

	it("creates one asset when two flows upload the same bytes at once", function()
		local draw = randomDraw(11)
		local reasons: Tally = {}
		for round = 1, 240 do
			local w = world()
			if round % 2 == 0 then w.config.store = Fixture.store {} end
			if round % 4 < 2 then limited(w) end
			local results: { Roblox.DeliveryResult } = {}
			local flows: { thread } = {}
			for index = 1, 2 do
				local config = table.clone(w.config)
				config.authorize = function(): (Roblox.DeliveryAuthority?, string?)
					coroutine.yield()
					return {}, nil
				end
				flows[index] = coroutine.create(function() table.insert(results, send(config)) end)
			end
			w.pause = interleave
			while #results < 2 do
				local flow = flows[1 + draw(2)]
				if coroutine.status(flow) ~= "dead" then assert(coroutine.resume(flow)) end
			end
			w.pause = nil
			if #w.assets ~= 1 then error(("round %d created %d assets"):format(round, #w.assets)) end
			for _, result in results do
				tally(reasons, result.reason)
			end
			expect(send(w.config).verdict):toBe "approved"
			expect(#w.assets):toBe(1)
		end
		expect((reasons.concurrent or 0) > 0):toBe(true)
		expect((reasons.approved or 0) >= 240):toBe(true)
	end)

	it("records every asset when uploads, statements, reconciliation and a lost file interleave", function()
		local draw = randomDraw(7)
		local seen: Tally = {}
		for round = 1, 900 do
			local w = world()
			local losing = round % 3 == 0
			if round % 4 < 2 then w.answer = only("POST", 429, "", 1 + draw(2)) end
			local uploads: { Roblox.DeliveryResult } = {}
			local flows: { thread } = {}
			local lost: { [string]: string } = {}
			local function actor(run: (config: Config, journal: Roblox.DeliveryJournal) -> ())
				local journal = if draw(2) == 0 then w.journal else Roblox.deliveryStore.files(w.host)
				local flow = coroutine.create(function()
					coroutine.yield()
					run(Fixture.using(w, journal), journal)
				end)
				table.insert(flows, flow)
			end
			for index = 1, 2 + draw(3) do
				actor(function(config)
					yields(if index > 1 then draw(60) else 0)
					table.insert(uploads, send(config))
				end)
			end
			actor(function(config, journal)
				yields(draw(30))
				local readable, known = pcall(journal.read, Fixture.DIGEST)
				if readable and known ~= nil then
					local reference = assert(inventory(w)(Fixture.DIGEST, known))
					coroutine.yield()
					tally(seen, "attach " .. attach(config, reference).reason)
				end
			end)
			actor(function(config)
				yields(draw(30))
				tally(seen, "reconcile " .. Delivery.reconcile(config, { resolve = inventory(w) }).status)
			end)
			if losing then
				actor(function()
					yields(draw(30))
					local paths: { string } = {}
					for path in w.disk do
						local claim = string.find(path, "_retry_", 1, true) ~= nil
						if string.find(path, "%.json$") ~= nil and not claim then table.insert(paths, path) end
					end
					if #paths > 0 then
						table.sort(paths)
						local path = paths[1 + draw(#paths)]
						lost[path] = w.disk[path]
						w.disk[path] = nil
						tally(seen, "round lost")
					end
				end)
			end
			w.pause = function(call)
				interleave(call)
				if call == "send" then yields(draw(16)) end
			end
			while #flows > 0 do
				local index = 1 + draw(#flows)
				if coroutine.status(flows[index]) == "dead" then
					table.remove(flows, index)
				else
					assert(coroutine.resume(flows[index]))
				end
			end
			w.answer = nil
			for path, bytes in lost do
				w.disk[path] = w.disk[path] or bytes
			end
			local config = restart(w)
			local reported: Names = {}
			for _, outcome in uploads do
				tally(seen, "upload " .. outcome.reason)
				local operation = outcome.operation
				if losing and outcome.reason == "unrecorded" and operation ~= nil then
					local attached = attach(config, { operation = operation })
					if attached.reason == "invalid" then
						expect(attached.detail):toContain "the record already holds"
						reported[operation] = true
					end
				end
			end
			local result = Delivery.reconcile(config, { resolve = inventory(w) })
			local record = Fixture.newest(w)
			local names = held(record)
			local existing: Names = {}
			for _, asset in w.assets do
				existing[asset.assetId] = true
				if reported[asset.operation] then names[asset.assetId] = true end
			end
			expect({ round = round, names = names }):toEqual { round = round, names = existing }
			if #w.assets == 0 then
				expect(result.status):toBe "settled"
				expect(send(config).verdict):toBe "approved"
			elseif record.duplicates == nil then
				expect(rowOf(result).state):toBe "approved"
				expect(send(config).verdict):toBe "approved"
			else
				tally(seen, "round duplicate")
				expect(result.status):toBe "stop"
				local row, again = rowOf(result), send(config)
				for assetId in held(record) do
					explains(row, "duplicate", assetId)
					explains(again, "duplicate", assetId)
				end
				Fixture.reconciled({ creator = Fixture.GROUP, store = w.journal }, "stop")
				local kept = w.assets[#w.assets].assetId
				if held(record)[kept] then
					expect(attach(config, { assetId = kept }).verdict):toBe "approved"
					expect(rowOf(Delivery.reconcile(config)).assetId):toBe(kept)
					expect(send(config).assetId):toBe(kept)
					expect(held(Fixture.newest(w))):toEqual(held(record))
				end
			end
		end
		local reached: { [string]: { string } } = {
			round = { "duplicate", "lost" },
			upload = { "duplicate", "approved", "concurrent", "unreadable" },
			attach = { "unsent", "approved", "concurrent" },
			reconcile = { "stop", "settled" },
		}
		for actor, endings in reached do
			for _, ending in endings do
				local name = actor .. " " .. ending
				if seen[name] == nil then error("no round reached " .. name) end
			end
		end
	end)
end)

return nil
