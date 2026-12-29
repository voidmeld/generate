--!strict
local Roblox = require "../src/roblox"
local Test = require "./harness"
local World = require "./fixtures/permission-world"
local memoryFiles = require "./fixtures/memory-files"
local randomDraw = require "./fixtures/draw"
local sha256 = require "./fixtures/sha256"
local describe, it, expect = Test.describe, Test.it, Test.expect

local Flow, Holds, Journal, Store =
	Roblox.permissionFlow, Roblox.permissionHolds, Roblox.permissionJournal, Roblox.permissionStore
local SCOPE, world, run = World.SCOPE, World.world, World.run

describe("permission holds", function()
	local function read(states: unknown): Roblox.PermissionHoldsOptions
		return { source = "fixture-observer", read = function() return states end }
	end

	it("closes only when every requested asset is observed as held", function()
		local report = Holds.verify(read { ["2"] = "held", ["10"] = "held" }, "4242", { "10", "2" })
		expect(report.closed):toBe(true)
		expect(report.assetIds):toEqual { "10", "2" }
		expect({ report.source, report.universeId }):toEqual { "fixture-observer", "4242" }
		local numeric = Holds.verify(read { ["2"] = "held" }, 4242, { "2" })
		expect(numeric.universeId):toBe "4242"
		expect(numeric.closed):toBe(true)
		local open = Holds.verify(read { ["2"] = "held", ["10"] = true, ["11"] = "held" }, "4242", { "10", "2", "3" })
		expect(open.closed):toBe(false)
		expect({ open.held, open.unknown }):toEqual { { "2" }, { "10", "3" } }
		expect(open.diagnostics):toEqual { "the permission read named an asset outside the request: 11" }
		expect(Holds.verify(read { ["2"] = "held", ["9"] = "held" }, "4242", { "2" }).closed):toBe(false)
	end)

	it("treats a failed or shapeless read as unknown and refuses malformed requests", function()
		local offline: Roblox.PermissionHoldsOptions = {
			source = "fixture-observer",
			read = function() error "offline" end,
		}
		local failed = Holds.verify(offline, "4242", { "2" })
		expect(failed.closed):toBe(false)
		expect(failed.unknown):toEqual { "2" }
		expect(failed.diagnostics[1]):toContain "offline"
		expect(Holds.verify(read {}, "4242", { "2" }).unknown):toEqual { "2" }
		expect(Holds.verify(read "held", "4242", { "2" }).closed):toBe(false)
		local function refuses(options: unknown, universe: string, ids: { string })
			expect((Test.protectedCall(Holds.verify, options, universe, ids))):toBe(false)
		end
		refuses(read {}, "4242", { "2", "2" })
		refuses(read {}, "4242", {})
		refuses(read {}, "x", { "2" })
		refuses(read {}, "9007199254740993", { "2" })
		refuses(read {}, "4242", { "02" })
		refuses({ source = "", read = print }, "4242", { "2" })
		expect(Holds.universe "9007199254740991"):toBe "9007199254740991"
		expect(Holds.universe(2 ^ 53)):toBeNil()
	end)
end)

describe("permission store", function()
	local function refuses(store: Roblox.PermissionStore, path: string, bytes: string, says: string)
		local ok, reason = store.create(path, bytes)
		expect(ok):toBe(false)
		expect(reason):toContain(says)
	end

	it("keeps each record once in memory and lists only the direct files of a root", function()
		local store = Store.memory { ["grants/a.json"] = "seed" }
		expect((store.create("grants/b.json", "one"))):toBe(true)
		refuses(store, "grants/b.json", "two", "already exists")
		expect(store.read "grants/b.json"):toBe "one"
		assert(store.create("grants/deep/c.json", "x"))
		assert(store.create("grants-old/d.json", "x"))
		expect(store.list "grants"):toEqual { "grants/a.json", "grants/b.json" }
		expect(store.read "grants/missing.json"):toBeNil()
	end)

	it("creates each record once and checks that it reads back", function()
		local disk: { [string]: string } = { ["grants/a.json"] = "kept", ["grants/deep/c.json"] = "nested" }
		local fault = ""
		local base = memoryFiles(disk, "grants", function(call)
			if call == fault then error "read-only volume" end
		end)
		local lossy = false
		local fs = table.clone(base)
		fs.write = function(file, contents) base.write(file, if lossy then string.sub(contents, 1, 1) else contents) end
		local store = Store.files { fs = fs }
		disk["grants/a.json.1.tmp"] = "left by a process that ended"
		expect(store.list "grants"):toEqual { "grants/a.json" }
		refuses(store, "grants/a.json", "new", "already exists")
		expect(disk["grants/a.json"]):toBe "kept"
		expect((store.create("grants/n.json", "new"))):toBe(true)
		expect(store.read "grants/n.json"):toBe "new"
		expect(store.read "grants/missing.json"):toBeNil()
		for _, call in { "open", "write", "link" } do
			fault = call
			refuses(store, "grants/locked.json", "x", "read-only volume")
			refuses(store, "grants/locked.json", "x", "grants/locked.json")
		end
		fault, lossy = "", true
		refuses(store, "grants/t.json", "whole", "did not read back")
		expect(function() store.list "elsewhere" end):toThrow "the record directory elsewhere does not exist"
	end)

	it("names what replaces the functions of an earlier host", function()
		local refused, why = Test.protectedCall(Store.files, { list = print, read = print, write = print })
		expect(refused):toBe(false)
		expect(tostring(why)):toContain "permission store requires fs"
		expect(tostring(why)):toContain "it replaces the functions list, read, write and create"
	end)
end)

describe("two permission flows at once", function()
	type Flight = { step: () -> boolean, outcome: () -> Roblox.PermissionFlowResult }

	local IDS = { "9001", "9002", "9003" }
	local LOST = "was not sent, because its write-ahead already exists"

	local function race(w: World.World): (Flight, Flight)
		local running = false
		local function pause()
			if running then coroutine.yield() end
		end
		local send = w.config.send
		w.config.store = Store.files {
			fs = memoryFiles(w.files, SCOPE.root, function(call)
				if call ~= "open" and call ~= "write" and call ~= "read" then pause() end
			end),
		}
		w.config.send = function(request)
			pause()
			local response = send(request)
			pause()
			return response
		end
		local function flight(): Flight
			local result: Roblox.PermissionFlowResult? = nil
			local thread = coroutine.create(function() result = Flow.run(w.config, IDS) end)
			local function step(): boolean
				if coroutine.status(thread) == "dead" then return false end
				running = true
				assert(coroutine.resume(thread))
				running = false
				return true
			end
			return { step = step, outcome = function() return assert(result) end }
		end
		return flight(), flight()
	end

	local function verify(w: World.World, left: Flight, right: Flight, schedule: string): (string, string)
		local granted: { [string]: boolean } = {}
		for _, sent in w.patches do
			for _, id in sent do
				if granted[id] then error(("%s: asset %s was granted twice"):format(schedule, id)) end
				granted[id] = true
			end
		end
		local first, second = left.outcome(), right.outcome()
		expect(first.sent + second.sent):toBe(#w.patches)
		local finished = Flow.run(w.config, IDS)
		if finished.status ~= "complete" then error(schedule .. ": " .. finished.reason) end
		expect(#w.patches):toBe(2)
		return first.status .. " " .. first.reason, second.status .. " " .. second.reason
	end

	it("sends each chunk once whenever a whole second flow runs inside the first", function()
		local lost, before, alive = 0, 0, true
		while alive do
			local w = world()
			local left, right = race(w)
			for _ = 1, before do
				alive = left.step() and alive
			end
			while right.step() do
			end
			while left.step() do
			end
			local first, second = verify(w, left, right, ("second flow after %d steps"):format(before))
			if string.find(first, LOST, 1, true) then
				lost += 1
				expect(first):toContain "refused chunk "
				expect(first):toContain "another flow started it first; run again after that flow ends"
				expect(second):toBe "complete "
			end
			before += 1
		end
		expect(before > 21):toBe(true)
		expect(lost > 0):toBe(true)
	end)

	it("sends each chunk once under interleaved steps", function()
		local draw = randomDraw(7)
		local lost, complete = 0, 0
		for round = 1, 150 do
			local w = world()
			local left, right = race(w)
			local turn, burst = draw(2) == 0, 1 + draw(6)
			while true do
				local moved = if turn then left.step() else right.step()
				if not moved and not (if turn then right.step() else left.step()) then break end
				burst -= 1
				if burst <= 0 then
					turn, burst = not turn, 1 + draw(6)
				end
			end
			for _, outcome in { verify(w, left, right, ("interleaving %d"):format(round)) } do
				if string.find(outcome, LOST, 1, true) then
					lost += 1
				elseif string.match(outcome, "^complete") then
					complete += 1
				end
			end
		end
		expect(lost > 0):toBe(true)
		expect(complete > 0):toBe(true)
	end)

	it("completes from the record when the other flow writes the batch terminal first", function()
		local w = world()
		local create = w.config.store.create
		local other = table.clone(w.config)
		local entered = false
		w.config.store = table.clone(w.config.store)
		w.config.store.create = function(path, bytes)
			if string.find(path, "chunk", 1, true) == nil and not entered then
				entered = true
				expect(Flow.run(other, IDS).status):toBe "complete"
			end
			return create(path, bytes)
		end
		local result = run(w, IDS, "complete", { sent = 2, chunks = 2 })
		expect(entered):toBe(true)
		expect(result.terminalSha256):toBe(sha256(w.files[assert(result.terminalPath)]))
	end)

	it("names a write-ahead that cannot be read", function()
		local w = world()
		local ahead = Journal.chunk(SCOPE, Flow.grantSet(sha256, IDS), 1) .. ".attempt-1.write-ahead.json"
		assert(w.config.store.create(ahead, '{ "contract": "gen'))
		w.config.reconciled = function() return true end
		local result = run(w, IDS, "refused", { grants = 0 }, "cannot be read")
		expect(result.reason):toContain(ahead)
	end)
end)

return nil
