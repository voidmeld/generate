--!strict
local json = require "@std/json"
local Roblox = require "../src/roblox"
local Test = require "./harness"
local World = require "./fixtures/permission-world"
local sha256 = require "./fixtures/sha256"
local Wire = require "../src/roblox/wire"
local describe, it, expect = Test.describe, Test.it, Test.expect

local Flow, Holds, Journal, Grant =
	Roblox.permissionFlow, Roblox.permissionHolds, Roblox.permissionJournal, Roblox.permissionGrant
local SCOPE, world, run, at = World.SCOPE, World.world, World.run, World.at

local FIXTURE_UNIVERSE, OTHER_UNIVERSE = 4242, 5555
local ONE, ALL = { "9001" }, { "9001", "9002", "9003" }
local UNCHANGED = "keep the asset set, chunk size and confirmed answers unchanged"
local ATTEMPTED = "chunk was attempted; retry refused: 1"

local function always(): boolean return true end
local function never(): boolean return false end

local function accepting(text: string): (string, string) -> boolean
	return function(path, _) return string.find(path, text, 1, true) ~= nil end
end

local function answering(text: string, ids: { string }): (string, string) -> { string }
	return function(path, _)
		if string.find(path, text, 1, true) == nil then return {} end
		return ids
	end
end

local function observer(read: Roblox.PermissionHoldsRead): Roblox.PermissionHoldsOptions
	return { source = "fixture-observer", read = read }
end

local function scoped(root: string, source: string, closure: string?): Roblox.PermissionJournalScope
	return { root = root, source = source, closure = closure or SCOPE.closure }
end

local function held(ids: { string }, nextStatus: number): World.World
	local w = world()
	w.state.patchStatus = 403
	run(w, ids, "hold", { attempt = 1 })
	w.state.patchStatus = nextStatus
	return w
end

local function batchTerminal(ids: { string }): string
	return string.sub(Flow.grantSet(sha256, ids), 1, 16) .. ".terminal.json"
end

local function count(w: World.World, suffix: string): number
	local found = 0
	for path in w.files do
		if string.sub(path, -#suffix) == suffix then
			found += 1
		end
	end
	return found
end

local function record(w: World.World, path: string?): unknown return json.deserialize(w.files[assert(path)]) end

local function runWith(w: World.World, change: { [string]: unknown }, ids: { string }, status: string, says: string)
	local config = assert(Wire.object(w.config))
	for name, value in change do
		config[name] = value
	end
	local ok, result = Test.protectedCall(Flow.run, config, ids)
	expect({ ok = ok, status = at(result, "status") }):toEqual { ok = true, status = status }
	expect(at(result, "reason")):toContain(says)
end

local function refusesUnsent(change: { [string]: unknown }, says: string)
	local w = world()
	runWith(w, change, ONE, "refused", says)
	expect(#w.requests):toBe(0)
	expect(next(w.files)):toBeNil()
end

describe("permission flow", function()
	it("takes an asset set through authority, journal, batch and proof", function()
		local w = world()
		w.config.holds = observer(function(_, ids)
			local states: { [string]: string } = {}
			for _, id in ids do
				states[id] = Holds.STATES.held
			end
			return states
		end)
		local digest = sha256 "9001\n9002\n9003"
		local result = run(w, { "9003", "9001", "9002" }, "complete", {
			reason = "",
			contract = Flow.CONTRACT,
			universeId = "4242",
			assetIds = ALL,
			grantSetSha256 = digest,
			patches = { { "9001", "9002" }, { "9003" } },
			sent = 2,
		})
		expect(Flow.grantSet(sha256, result.assetIds)):toBe(digest)
		expect(assert(result.authority).decision):toBe(Grant.DECISIONS.bound)
		expect(assert(result.proof).closed):toBe(true)
		expect(count(w, ".write-ahead.json")):toBe(2)
		expect(count(w, ".attempt-1.terminal.json")):toBe(2)
		local terminal = Journal.stem(SCOPE, digest) .. ".terminal.json"
		expect(result.terminalPath):toBe(terminal)
		expect(result.terminalSha256):toBe(sha256(w.files[terminal]))
		local row = record(w, terminal)
		expect(at(row, "status")):toBe(Flow.COMPLETED)
		expect(at(row, "universeId")):toBe "4242"
		expect(at(row, "authority", "membership")):toBe "CURRENT"
		local first = Journal.chunk(SCOPE, digest, 1) .. ".attempt-1."
		expect(result.chunks[1].writeAheadPath):toBe(first .. "write-ahead.json")
		expect(result.chunks[1].terminalSha256):toBe(sha256(w.files[first .. "terminal.json"]))
		expect(at(record(w, first .. "write-ahead.json"), "patch", "attempted")):toBe(false)
		expect(w.files[first .. "write-ahead.json"]):toContain "x-api-key"

		local again = run(w, ALL, "complete", { sent = 0, asked = 0, chunks = 2 })
		expect(again.chunks[2].terminalSha256):toBe(result.chunks[2].terminalSha256)
		expect(again.terminalSha256):toBe(result.terminalSha256)
	end)

	it("refuses before any write when the key holder has no authority", function()
		local w = world()
		w.state.member = false
		local result = run(w, ONE, "refused", { grants = 0 }, Grant.REASONS.membershipAbsent)
		expect(assert(result.authority).decision):toBe(Grant.DECISIONS.refused)
		expect(next(w.files)):toBeNil()
		local uncovered = world()
		uncovered.config.credential.permissionOperations = { "read" }
		run(uncovered, ONE, "refused", { asked = 0 })
	end)

	it("holds on a refused or ambiguous grant and never sends that chunk again", function()
		for _, ambiguous in { false, true } do
			local w = world()
			w.state.patchStatus, w.state.patchThrows = 403, ambiguous
			local sent = if ambiguous then 0 else 1
			local result = run(w, ALL, "hold", { sent = 1, grants = sent, recorded = false }, "retry refused")
			expect(result.chunks[1].status):toBe "FAILED"
			expect(count(w, ".attempt-1.terminal.json")):toBe(1)
			expect(count(w, ".write-ahead.json")):toBe(1)

			w.state.patchStatus, w.state.patchThrows = 200, false
			local unconfirmed = "chunk 1 of attempt 1 was attempted without a confirmed grant; retry refused"
			run(w, ALL, "hold", { reason = unconfirmed, asked = 0 })
			run(w, { "9003" }, "refused", { reason = ATTEMPTED, asked = 0 })

			w.config.reconciled = accepting "chunk-001"
			run(w, ALL, "complete", { attempt = 2, sent = 2, grants = sent + 2 })
			expect({ table.unpack(w.patches, sent + 1) }):toEqual { { "9001", "9002" }, { "9003" } }
			expect(count(w, ".attempt-2.terminal.json")):toBe(2)
			run(w, { "9003" }, "complete", { assetIds = { "9003" } })
		end
	end)

	it("recovers a held single-chunk set on a plain rerun once it is reconciled", function()
		local w = held(ONE, 200)
		run(w, ONE, "hold", { grants = 1 })

		w.config.reconciled = always
		local recovered = run(w, ONE, "complete", { reason = "", attempt = 2, sent = 1, patches = { ONE, ONE } })
		expect(recovered.chunks[1].attempt):toBe(2)
		local second = Journal.chunk(SCOPE, recovered.grantSetSha256, 1) .. ".attempt-2."
		expect(recovered.chunks[1].terminalPath):toBe(second .. "terminal.json")
		local ahead = record(w, second .. "write-ahead.json")
		expect(at(ahead, "pendingAssetIds")):toEqual(ONE)
		expect(at(ahead, "chunk", "attempt")):toBe(2)
		local resolved = at(record(w, recovered.terminalPath), "reconciled", 1)
		expect(at(resolved, "attempt")):toBe(1)
		expect(at(resolved, "grantedAssetIds")):toEqual {}
		expect(at(resolved, "path")):toContain "attempt-1.terminal.json"

		run(w, ONE, "complete", { attempt = 2, sent = 0, asked = 0 })
		w.config.reconciled = nil
		run(w, ONE, "complete", {})
		run(w, { "9002" }, "refused", { reason = ATTEMPTED })
	end)

	it("sends only what a reconciliation leaves pending and records a set with nothing left", function()
		local w = held(ALL, 200)
		w.config.reconciled, w.config.confirmed = always, answering("", ONE)
		run(w, ALL, "complete", { sent = 1, chunks = 1 })
		expect(w.patches[#w.patches]):toEqual { "9002", "9003" }
		run(w, ALL, "complete", { sent = 0 })

		local done = held(ONE, 403)
		done.config.reconciled, done.config.confirmed = always, answering("", ONE)
		local settled = run(done, ONE, "complete", { sent = 0, chunks = 0, authorized = false, asked = 0 })
		local row = record(done, settled.terminalPath)
		expect(at(row, "status")):toBe(Flow.COMPLETED)
		expect(at(row, "chunks")):toEqual {}
		expect(at(row, "reconciled", 1, "grantedAssetIds")):toEqual(ONE)
		run(done, ONE, "complete", {})

		local stray = held(ONE, 403)
		stray.config.reconciled, stray.config.confirmed = always, answering("", { "9009" })
		run(stray, ONE, "refused", {}, "outside chunk 1")
	end)

	it("holds when the terminal record cannot be written and refuses the orphaned write-ahead", function()
		local w = world()
		w.state.refuseCreate = "attempt-1.terminal.json"
		local result = run(w, ONE, "hold", {}, "chunk terminal receipt unavailable")
		expect(result.reason):toContain "disk full"
		w.state.refuseCreate = nil
		local orphaned = "chunk 1 of attempt 1 has a write-ahead without a terminal outcome; "
			.. "retry refused; another flow may still be sending it"
		run(w, ONE, "hold", { reason = orphaned, grants = 1 })
		local waiting = "chunk has a write-ahead without a terminal outcome; retry refused: grants/"
		local blocked = run(w, { "9002" }, "refused", {}, waiting)
		expect(blocked.reason):toContain ".chunk-001.attempt-1.write-ahead.json"
		w.config.reconciled = accepting "write-ahead.json"
		run(w, ONE, "complete", { attempt = 2 })
		run(w, { "9002" }, "complete", { patches = { ONE, ONE, { "9002" } } })

		local late = world()
		late.config.chunkSize = 50
		late.state.refuseCreate = batchTerminal(ONE)
		run(late, ONE, "hold", {}, "batch terminal is unavailable")
		late.state.refuseCreate = nil
		run(late, ONE, "complete", { sent = 0, asked = 0, authorized = false, grants = 1 })
	end)

	it("stops between chunks on a source refusal and resumes with only the rest", function()
		local w = world()
		local checks = 0
		w.config.check = function()
			checks += 1
			return if checks == 2 then "the source changed" else nil
		end
		run(w, ALL, "refused", { reason = "the source changed", sent = 1 })
		run(w, ALL, "complete", { sent = 1, patches = { { "9001", "9002" }, { "9003" } } })
	end)

	it("reports a recorded grant the universe was not observed to hold as unproven", function()
		local w = world()
		w.config.holds = observer(function() return { ["9001"] = "held", ["9002"] = "absent" } end)
		local proof = assert(run(w, ALL, "unproven", { recorded = true }, "2 of 3").proof)
		expect({ proof.held, proof.absent, proof.unknown }):toEqual { { "9001" }, { "9002" }, { "9003" } }
	end)

	it("refuses a retained hold in another root, a changed chunk size and malformed input", function()
		local w, moved = held(ONE, 403), world()
		local source = Journal.chunk(SCOPE, sha256 "9001", 1) .. ".attempt-1.terminal.json"
		local retained = string.gsub(source, "^grants/", "retained/")
		assert(moved.config.store.create(retained, w.files[source]))
		moved.config.retained = { "retained" }
		run(moved, { "9002" }, "refused", { asked = 0 }, "chunk was attempted")

		local sized = world()
		run(sized, ALL, "complete", {})
		sized.config.chunkSize = 3
		run(sized, { "9004" }, "refused", {}, "malformed mutation state")

		refusesUnsent({ universeId = 0 }, "universe id")
		refusesUnsent({ groupId = "group" }, "group id")
		refusesUnsent({ scope = scoped("grants", "a/b") }, "journal source")
		refusesUnsent({ scope = scoped("grants", "revision-1", "short") }, "closure digest")
		refusesUnsent({ sha256 = function() return "not-a-digest" end }, "64 lowercase hex digits")
		local duplicate = "Generate universe-use grant refuses a duplicate asset id 9001"
		run(world(), { "9001", "9001" }, "refused", { reason = duplicate })
		run(world(), {}, "refused", {})
	end)
end)

describe("permission flow recovery", function()
	it("refuses a completed set under another universe, contract or a forged terminal", function()
		local w = world()
		run(w, ONE, "complete", {})
		w.config.universeId = OTHER_UNIVERSE
		local foreign = "not a completed record of this contract, source, universe and asset set"
		run(w, ONE, "refused", { asked = 0 }, foreign)
		w.config.universeId, w.config.contract = FIXTURE_UNIVERSE, "other.contract.v1"
		run(w, ONE, "refused", { asked = 0 })
		w.config.contract = nil
		run(w, ONE, "complete", { asked = 0 })

		local half = held(ONE, 403)
		half.config.universeId = OTHER_UNIVERSE
		run(half, ONE, "refused", {}, "does not match the assets pending in this call")

		local function forged(change: { [string]: unknown }, says: string)
			local f = world()
			local row: { [string]: unknown } = {
				contract = Flow.CONTRACT,
				status = Flow.COMPLETED,
				source = SCOPE.source,
				closure = SCOPE.closure,
				universeId = "4242",
				grantSetSha256 = sha256 "9001",
				grantAssetIds = ONE,
				patch = { attempted = true, complete = true },
				chunks = change.chunks or {},
				reconciled = change.reconciled or {},
			}
			local path = Journal.stem(SCOPE, Flow.grantSet(sha256, ONE)) .. ".terminal.json"
			assert(f.config.store.create(path, World.encode(row)))
			run(f, ONE, "refused", { asked = 0 }, says)
		end
		local pointer = { attempt = 1, index = 1, path = "grants/none.json", sha256 = "x", grantedAssetIds = ONE }
		forged({}, "does not cover asset 9001")
		forged({ reconciled = { { grantedAssetIds = ONE } } }, "malformed reconciled entry")
		forged({ reconciled = { pointer } }, "reconciled file grants/none.json does not match")
		forged({ chunks = { { attempt = 1.5, index = 1, assetIds = ONE } } }, "malformed chunk receipt")
		forged({ chunks = { { attempt = 1, index = 1, assetIds = ONE } } }, "is not a recorded grant")
	end)

	it("keeps an earlier granted chunk and retries only the held and unsent ones", function()
		local w = world()
		w.config.chunkSize = 1
		local sends = 0
		w.config.check = function()
			sends += 1
			w.state.patchStatus = if sends == 2 then 403 else 200
			return nil
		end
		run(w, ALL, "hold", { sent = 2, chunks = 2, reconciled = 0 })
		w.config.reconciled = always
		local patches = { { "9001" }, { "9002" }, { "9002" }, { "9003" } }
		local recovered =
			run(w, ALL, "complete", { attempt = 2, sent = 2, patches = patches, chunks = 3, reconciled = 1 })
		expect({ recovered.chunks[1].attempt, recovered.chunks[3].attempt }):toEqual { 1, 2 }
		expect(recovered.reconciled[1].index):toBe(2)
		expect(recovered.reconciled[1].grantedAssetIds):toEqual {}
		expect(run(w, ALL, "complete", { sent = 0, chunks = 3 }).reconciled):toEqual(recovered.reconciled)
	end)

	it("carries a second hold and an orphaned second write-ahead into a third attempt", function()
		for _, orphan in { false, true } do
			local w = held(ONE, if orphan then 200 else 403)
			w.config.reconciled = accepting "attempt-1."
			if orphan then w.state.refuseCreate = "attempt-2.terminal.json" end
			run(w, ONE, "hold", { attempt = 2 })
			w.state.patchStatus, w.state.refuseCreate = 200, nil
			local stuck = if orphan
				then "chunk 1 of attempt 2 has a write-ahead without a terminal outcome"
				else "chunk 1 of attempt 2 was attempted without a confirmed grant"
			run(w, ONE, "hold", { grants = 2 }, stuck)
			w.config.reconciled = always
			run(w, ONE, "complete", { attempt = 3, reconciled = 2, grants = 3 })
			w.config.reconciled = never
			run(w, ONE, "complete", {})
		end
	end)

	it("holds again when reconciled stops accepting a file before the set is finished", function()
		local w = held(ALL, 200)
		w.config.reconciled = always
		w.state.refuseCreate = batchTerminal(ALL)
		run(w, ALL, "hold", {}, "batch terminal is unavailable")
		w.state.refuseCreate = nil
		w.config.reconciled = never
		run(w, ALL, "hold", { attempt = 1, asked = 0 })
		w.config.reconciled = always
		run(w, ALL, "complete", { sent = 0 })
	end)

	it("refuses a confirmed answer that changes, repeats, strays or is not a list", function()
		local w = held(ALL, 200)
		w.config.reconciled = always
		local function confirm(answer: unknown, status: string, says: string, grants: number)
			runWith(w, { confirmed = function(): unknown return answer end }, ALL, status, says)
			expect(#w.patches):toBe(grants)
		end
		local junk: { unknown } = { "9001", 5, { "9001", "9001" }, { "9003" }, { 9001 }, { one = "9001" } }
		for _, answer in junk do
			confirm(answer, "refused", "confirmed", 1)
		end
		confirm(nil, "refused", "confirmed must return a list", 1)

		w.state.refuseCreate = batchTerminal(ALL)
		confirm(ONE, "hold", "batch terminal is unavailable", 2)
		expect(w.patches):toEqual { { "9001", "9002" }, { "9002", "9003" } }
		w.state.refuseCreate = nil
		confirm({}, "refused", UNCHANGED, 2)
		confirm({ "9001", "9002" }, "refused", "", 2)
		confirm(ONE, "complete", "", 2)
	end)

	it("refuses a confirmed answer widened past an attempt that already ran", function()
		local four = { "9001", "9002", "9003", "9004" }
		for _, secondGranted in { false, true } do
			local w = world()
			w.config.chunkSize = 50
			w.config.reconciled = always
			w.config.confirmed = answering("attempt-1.", { "9001", "9002" })
			w.state.patchStatus = 403
			run(w, four, "hold", {})
			if secondGranted then
				w.state.patchStatus, w.state.refuseCreate = 200, batchTerminal(four)
			end
			run(w, four, "hold", { attempt = 2 })
			expect(w.patches[#w.patches]):toEqual { "9003", "9004" }
			w.state.patchStatus, w.state.refuseCreate = 200, nil
			w.config.confirmed = answering("attempt-1.", four)
			local widened = "the journal of attempt 2 holds more chunks than the assets pending in this call"
			run(w, four, "refused", { recorded = false, grants = #w.patches }, widened)
			expect(count(w, batchTerminal(four))):toBe(0)
		end
	end)

	it("offers only held files to reconciled and stops a set at twenty attempts", function()
		local w, last = world(), { "9003" }
		run(w, ONE, "complete", {})
		local offered: { string } = {}
		w.config.reconciled = function(path)
			table.insert(offered, path)
			return true
		end
		run(w, { "9002" }, "complete", {})
		expect(offered):toEqual {}

		w.state.patchStatus = 403
		for attempt = 1, 20 do
			run(w, last, "hold", { attempt = attempt, grants = attempt + 2 })
		end
		for _, path in offered do
			expect(string.match(path, "attempt%-%d+%.terminal%.json$")):toBeTruthy()
		end
		w.state.patchStatus = 200
		local capped = "the grant set reached 20 attempts; start a new source revision"
		run(w, last, "refused", { reason = capped, attempt = 20, grants = 22 })
		w.config.confirmed = answering("attempt-20.", last)
		run(w, last, "complete", { sent = 0, reconciled = 20 })
	end)

	it("refuses a chunk size that no longer matches the journal of an unfinished set", function()
		local w = held(ALL, 403)
		w.config.chunkSize = 3
		run(w, ALL, "refused", {}, UNCHANGED)
		w.config.chunkSize = 1
		run(w, ALL, "refused", { grants = 1 })
	end)
end)

describe("permission flow inputs", function()
	it("refuses an unusable permission reader before anything is sent", function()
		for _, holds in { { read = print }, { source = "fixture-observer" }, { source = "", read = print } } do
			refusesUnsent({ holds = holds }, "reader and the name of its source")
		end
	end)

	it("takes the universe as a number or a numeric string and refuses anything else", function()
		local w = world()
		w.config.universeId = "4242"
		local result = run(w, ONE, "complete", { universeId = "4242" })
		expect(w.files[assert(result.terminalPath)]):toContain '"universeId": "4242"'
		for _, universe in { "04242", "x", "-1", 1.5, "9007199254740993", 2 ^ 53 } do
			refusesUnsent({ universeId = universe }, "universe id")
		end
	end)

	it("keeps the journal source to one plain path segment", function()
		for _, source in { "..\\x", "a..b", "a b", "a/b", "revision-1.5", "v1.2_rc-3" } do
			refusesUnsent({ scope = scoped("grants", source) }, "only letters, digits, underscores and hyphens")
		end
		refusesUnsent({ scope = scoped("grants", "") }, "journal scope needs")
		local plain = world()
		plain.config.scope = scoped("grants", "v1_2_rc-3")
		run(plain, ONE, "complete", {})
	end)

	it("refuses instead of raising when the journal cannot be read", function()
		local store = table.clone(world().config.store)
		store.read = function(_): string? error "volume offline" end
		refusesUnsent({ store = store }, "volume offline")
	end)
end)

return nil
