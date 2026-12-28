--!strict
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"
local Test = require "./harness"
local memoryFiles = require "./fixtures/memory-files"
local sha256 = require "./fixtures/sha256"
local field = require("../src/roblox/wire").field
local describe, it, expect = Test.describe, Test.it, Test.expect

local Flow, Holds, Journal, Store =
	Roblox.permissionFlow, Roblox.permissionHolds, Roblox.permissionJournal, Roblox.permissionStore

local function encode(value: unknown): string
	return Generate.orderedJson.value(value)
end

local FIXTURE_UNIVERSE = 4242
local OTHER_UNIVERSE = 5555
local GROUP = "77"
local USER = 5
local SCOPE: Roblox.PermissionJournalScope = { root = "grants", source = "revision-1", closure = sha256 "closure" }

type State = { member: boolean, patchStatus: number, patchThrows: boolean, refuseCreate: string? }
type World = {
	config: Roblox.PermissionFlowConfig,
	files: { [string]: string },
	requests: { string },
	patches: { { string } },
	state: State,
}

local function world(): World
	local files: { [string]: string } = {}
	local requests: { string } = {}
	local patches: { { string } } = {}
	local state: State = { member = true, patchStatus = 200, patchThrows = false, refuseCreate = nil }
	local base = Store.memory()
	local store: Roblox.PermissionStore = {
		list = function(root)
			return base.list(root)
		end,
		read = base.read,
		create = function(path, bytes)
			local refused = state.refuseCreate
			if refused ~= nil and string.find(path, refused, 1, true) ~= nil then
				return false, "disk full"
			end
			local ok, reason = base.create(path, bytes)
			if ok then
				files[path] = bytes
			end
			return ok, reason
		end,
	}
	local function send(request: Roblox.CloudRequest): Roblox.CloudResponse
		table.insert(requests, request.method .. " " .. request.url)
		if request.method == "PATCH" then
			if state.patchThrows then
				error "connection reset"
			end
			local ids: { number } = {}
			local sent: { string } = {}
			local requests = field(json.deserialize(assert(request.body)), "requests")
			if type(requests) == "table" then
				for _, entry in requests do
					local assetId = field(entry, "assetId")
					if type(assetId) == "number" then
						table.insert(ids, assetId)
						table.insert(sent, string.format("%.0f", assetId))
					end
				end
			end
			table.insert(patches, sent)
			if state.patchStatus ~= 200 then
				return { ok = false, status = state.patchStatus, body = "forbidden" }
			end
			return { ok = true, status = 200, body = encode { successAssetIds = ids, errors = {} } }
		end
		local body: unknown
		if string.find(request.url, "/universes/", 1, true) then
			body = { path = "universes/4242", group = "groups/77", visibility = "PRIVATE" }
		elseif string.find(request.url, "/memberships", 1, true) then
			body = {
				groupMemberships = if state.member
					then {
						{ path = "groups/77/memberships/m1", user = "users/5", roles = { "groups/77/roles/9" } },
					}
					else {},
			}
		else
			body = { groupRoles = { { path = "groups/77/roles/9", id = "9", displayName = "Owner", rank = 255 } } }
		end
		return { ok = true, status = 200, body = encode(body) }
	end
	return {
		files = files,
		requests = requests,
		patches = patches,
		state = state,
		config = {
			universeId = FIXTURE_UNIVERSE,
			groupId = GROUP,
			credential = {
				decision = Roblox.permissionGrant.CREDENTIAL_DECISION,
				authorizedUserId = USER,
				permissionOperations = { "write" },
			},
			send = send,
			decode = json.deserialize,
			encode = encode,
			sha256 = sha256,
			store = store,
			scope = SCOPE,
			chunkSize = 2,
		},
	}
end

local function first(value: unknown): unknown
	if type(value) == "table" then
		for key, item in value do
			if key == 1 then
				return item
			end
		end
	end
	return nil
end

local function count(files: { [string]: string }, suffix: string): number
	local found = 0
	for path in files do
		if string.sub(path, -#suffix) == suffix then
			found += 1
		end
	end
	return found
end

describe("permission flow", function()
	it("takes an asset set through authority, journal, batch and proof", function()
		local w = world()
		w.config.holds = {
			source = "fixture-observer",
			read = function(_: string, ids: { string }): unknown
				local states: { [string]: string } = {}
				for _, id in ids do
					states[id] = Holds.STATES.held
				end
				return states
			end,
		}
		local result = Flow.run(w.config, { "9003", "9001", "9002" })
		expect(result.status):toBe "complete"
		expect(result.reason):toBe ""
		expect(result.contract):toBe(Flow.CONTRACT)
		expect(result.universeId):toBe "4242"
		expect(result.assetIds):toEqual { "9001", "9002", "9003" }
		expect(result.grantSetSha256):toBe(sha256 "9001\n9002\n9003")
		expect(result.grantSetSha256):toBe(Flow.grantSet(sha256, result.assetIds))
		expect(w.patches):toEqual { { "9001", "9002" }, { "9003" } }
		expect(result.sent):toBe(2)
		expect(assert(result.authority).decision):toBe(Roblox.permissionGrant.DECISIONS.bound)
		expect(assert(result.proof).closed):toBe(true)
		expect(count(w.files, ".write-ahead.json")):toBe(2)
		expect(count(w.files, ".attempt-1.terminal.json")):toBe(2)
		local terminal = Journal.stem(SCOPE, result.grantSetSha256) .. ".terminal.json"
		expect(result.terminalPath):toBe(terminal)
		expect(result.terminalSha256):toBe(sha256(w.files[terminal]))
		local row = json.deserialize(w.files[terminal])
		expect(field(row, "status")):toBe(Flow.COMPLETED)
		expect(field(row, "universeId")):toBe "4242"
		expect(field(field(row, "authority"), "membership")):toBe "CURRENT"
		local first = Journal.chunk(SCOPE, result.grantSetSha256, 1) .. ".attempt-1."
		expect(result.chunks[1].writeAheadPath):toBe(first .. "write-ahead.json")
		expect(result.chunks[1].terminalSha256):toBe(sha256(w.files[first .. "terminal.json"]))
		expect(field(field(json.deserialize(w.files[first .. "write-ahead.json"]), "patch"), "attempted")):toBe(false)
		expect(string.find(w.files[first .. "write-ahead.json"], "x-api-key", 1, true) ~= nil):toBe(true)

		local before = #w.requests
		local again = Flow.run(w.config, { "9001", "9002", "9003" })
		expect(again.status):toBe "complete"
		expect(again.sent):toBe(0)
		expect(#w.requests):toBe(before)
		expect(#again.chunks):toBe(2)
		expect(again.chunks[2].terminalSha256):toBe(result.chunks[2].terminalSha256)
		expect(again.terminalSha256):toBe(result.terminalSha256)
	end)

	it("refuses before any write when the key holder has no authority", function()
		local w = world()
		w.state.member = false
		local result = Flow.run(w.config, { "9001" })
		expect(result.status):toBe "refused"
		expect(result.reason):toContain(Roblox.permissionGrant.REASONS.membershipAbsent)
		expect(assert(result.authority).decision):toBe(Roblox.permissionGrant.DECISIONS.refused)
		expect(#w.patches):toBe(0)
		expect(next(w.files)):toBeNil()
		local uncovered = world()
		uncovered.config.credential.permissionOperations = { "read" }
		expect(Flow.run(uncovered.config, { "9001" }).status):toBe "refused"
		expect(#uncovered.requests):toBe(0)
	end)

	it("holds on a refused or ambiguous grant and never sends that chunk again", function()
		for _, ambiguous in { false, true } do
			local w = world()
			w.state.patchStatus = 403
			w.state.patchThrows = ambiguous
			local result = Flow.run(w.config, { "9001", "9002", "9003" })
			expect(result.status):toBe "hold"
			expect(result.reason):toContain "retry refused"
			expect(result.sent):toBe(1)
			expect(#w.patches):toBe(if ambiguous then 0 else 1)
			expect(result.chunks[1].status):toBe "FAILED"
			expect(count(w.files, ".attempt-1.terminal.json")):toBe(1)
			expect(count(w.files, ".write-ahead.json")):toBe(1)
			expect(result.terminalPath):toBeNil()

			w.state.patchStatus, w.state.patchThrows = 200, false
			local requests = #w.requests
			local again = Flow.run(w.config, { "9001", "9002", "9003" })
			expect(again.status):toBe "hold"
			expect(again.reason):toBe "chunk 1 of attempt 1 was attempted without a confirmed grant; retry refused"
			local other = Flow.run(w.config, { "9003" })
			expect(other.status):toBe "refused"
			expect(other.reason):toBe "chunk was attempted; retry refused: 1"
			expect(#w.requests):toBe(requests)

			w.config.reconciled = function(path)
				return string.find(path, "chunk-001", 1, true) ~= nil
			end
			local sentBefore = #w.patches
			local same = Flow.run(w.config, { "9001", "9002", "9003" })
			expect(same.status):toBe "complete"
			expect(same.attempt):toBe(2)
			expect(same.sent):toBe(2)
			expect(#w.patches):toBe(sentBefore + 2)
			expect(w.patches[#w.patches - 1]):toEqual { "9001", "9002" }
			expect(w.patches[#w.patches]):toEqual { "9003" }
			expect(count(w.files, ".attempt-2.terminal.json")):toBe(2)
			local rest = Flow.run(w.config, { "9003" })
			expect(rest.status):toBe "complete"
			expect(rest.assetIds):toEqual { "9003" }
		end
	end)

	it("recovers a held single-chunk set on a plain rerun once it is reconciled", function()
		local w = world()
		w.state.patchStatus = 403
		local held = Flow.run(w.config, { "9001" })
		expect(held.status):toBe "hold"
		expect(held.attempt):toBe(1)
		w.state.patchStatus = 200
		expect(Flow.run(w.config, { "9001" }).status):toBe "hold"
		expect(#w.patches):toBe(1)

		w.config.reconciled = function()
			return true
		end
		local recovered = Flow.run(w.config, { "9001" })
		expect(recovered.status):toBe "complete"
		expect(recovered.reason):toBe ""
		expect(recovered.attempt):toBe(2)
		expect(recovered.sent):toBe(1)
		expect(w.patches):toEqual { { "9001" }, { "9001" } }
		expect(recovered.chunks[1].attempt):toBe(2)
		local second = Journal.chunk(SCOPE, recovered.grantSetSha256, 1) .. ".attempt-2."
		expect(recovered.chunks[1].terminalPath):toBe(second .. "terminal.json")
		local ahead = json.deserialize(w.files[second .. "write-ahead.json"])
		expect(field(ahead, "pendingAssetIds")):toEqual { "9001" }
		expect(field(field(ahead, "chunk"), "attempt")):toBe(2)
		local terminal = json.deserialize(w.files[assert(recovered.terminalPath)])
		local resolved = field(terminal, "reconciled")
		expect(field(first(resolved), "attempt")):toBe(1)
		expect(field(first(resolved), "grantedAssetIds")):toEqual {}
		expect(string.find(tostring(field(first(resolved), "path")), "attempt-1.terminal.json", 1, true) ~= nil):toBe(
			true
		)

		local requests = #w.requests
		local again = Flow.run(w.config, { "9001" })
		expect(again.status):toBe "complete"
		expect(again.attempt):toBe(2)
		expect(again.sent):toBe(0)
		expect(#w.requests):toBe(requests)

		w.config.reconciled = nil
		expect(Flow.run(w.config, { "9001" }).status):toBe "complete"
		local other = Flow.run(w.config, { "9002" })
		expect(other.status):toBe "refused"
		expect(other.reason):toBe "chunk was attempted; retry refused: 1"
	end)

	it("sends only what a reconciliation leaves pending and records a set with nothing left", function()
		local w = world()
		w.state.patchStatus = 403
		expect(Flow.run(w.config, { "9001", "9002", "9003" }).status):toBe "hold"
		w.state.patchStatus = 200
		w.config.reconciled = function()
			return true
		end
		w.config.confirmed = function()
			return { "9001" }
		end
		local partial = Flow.run(w.config, { "9001", "9002", "9003" })
		expect(partial.status):toBe "complete"
		expect(w.patches[#w.patches]):toEqual { "9002", "9003" }
		expect(partial.sent):toBe(1)
		expect(#partial.chunks):toBe(1)
		expect(Flow.run(w.config, { "9001", "9002", "9003" }).sent):toBe(0)

		local done = world()
		done.state.patchStatus = 403
		expect(Flow.run(done.config, { "9001" }).status):toBe "hold"
		done.config.reconciled = function()
			return true
		end
		done.config.confirmed = function()
			return { "9001" }
		end
		local requests = #done.requests
		local settled = Flow.run(done.config, { "9001" })
		expect(settled.status):toBe "complete"
		expect(settled.sent):toBe(0)
		expect(#settled.chunks):toBe(0)
		expect(settled.authority):toBeNil()
		expect(#done.requests):toBe(requests)
		local row = json.deserialize(done.files[assert(settled.terminalPath)])
		expect(field(row, "status")):toBe(Flow.COMPLETED)
		expect(field(row, "chunks")):toEqual {}
		expect(field(first(field(row, "reconciled")), "grantedAssetIds")):toEqual { "9001" }
		expect(Flow.run(done.config, { "9001" }).status):toBe "complete"

		local stray = world()
		stray.state.patchStatus = 403
		expect(Flow.run(stray.config, { "9001" }).status):toBe "hold"
		stray.config.reconciled = function()
			return true
		end
		stray.config.confirmed = function()
			return { "9009" }
		end
		local refused = Flow.run(stray.config, { "9001" })
		expect(refused.status):toBe "refused"
		expect(refused.reason):toContain "outside chunk 1"
	end)

	it("holds when the terminal record cannot be written and refuses the orphaned write-ahead", function()
		local w = world()
		w.state.refuseCreate = "attempt-1.terminal.json"
		local result = Flow.run(w.config, { "9001" })
		expect(result.status):toBe "hold"
		expect(result.reason):toContain "chunk terminal receipt unavailable"
		expect(result.reason):toContain "disk full"
		w.state.refuseCreate = nil
		local again = Flow.run(w.config, { "9001" })
		expect(again.status):toBe "hold"
		expect(again.reason):toBe(
			"chunk 1 of attempt 1 has a write-ahead without a terminal outcome; "
				.. "retry refused; another flow may still be sending it"
		)
		expect(#w.patches):toBe(1)
		local blocked = Flow.run(w.config, { "9002" })
		expect(blocked.status):toBe "refused"
		expect(blocked.reason):toContain "chunk has a write-ahead without a terminal outcome; retry refused: grants/"
		expect(blocked.reason):toContain ".chunk-001.attempt-1.write-ahead.json"
		w.config.reconciled = function(path)
			return string.find(path, "write-ahead.json", 1, true) ~= nil
		end
		local retried = Flow.run(w.config, { "9001" })
		expect(retried.status):toBe "complete"
		expect(retried.attempt):toBe(2)
		local pending = Flow.run(w.config, { "9002" })
		expect(pending.status):toBe "complete"
		expect(w.patches):toEqual { { "9001" }, { "9001" }, { "9002" } }

		local late = world()
		late.state.refuseCreate = ".terminal.json"
		late.config.chunkSize = 50
		late.state.refuseCreate = sha256("9001"):sub(1, 16) .. ".terminal.json"
		local unfinished = Flow.run(late.config, { "9001" })
		expect(unfinished.status):toBe "hold"
		expect(unfinished.reason):toContain "batch terminal is unavailable"
		late.state.refuseCreate = nil
		local readsBefore = #late.requests
		local finished = Flow.run(late.config, { "9001" })
		expect(finished.status):toBe "complete"
		expect(finished.sent):toBe(0)
		expect(#late.requests):toBe(readsBefore)
		expect(finished.authority):toBeNil()
		expect(#late.patches):toBe(1)
	end)

	it("stops between chunks on a source refusal and resumes with only the rest", function()
		local w = world()
		local checks = 0
		w.config.check = function()
			checks += 1
			return if checks == 2 then "the source changed" else nil
		end
		local stopped = Flow.run(w.config, { "9001", "9002", "9003" })
		expect(stopped.status):toBe "refused"
		expect(stopped.reason):toBe "the source changed"
		expect(stopped.sent):toBe(1)
		local resumed = Flow.run(w.config, { "9001", "9002", "9003" })
		expect(resumed.status):toBe "complete"
		expect(resumed.sent):toBe(1)
		expect(w.patches):toEqual { { "9001", "9002" }, { "9003" } }
	end)

	it("reports a recorded grant the universe was not observed to hold as unproven", function()
		local w = world()
		w.config.holds = {
			source = "fixture-observer",
			read = function()
				return { ["9001"] = "held", ["9002"] = "absent" }
			end,
		}
		local result = Flow.run(w.config, { "9001", "9002", "9003" })
		expect(result.status):toBe "unproven"
		expect(result.reason):toContain "2 of 3"
		local proof = assert(result.proof)
		expect(proof.held):toEqual { "9001" }
		expect(proof.absent):toEqual { "9002" }
		expect(proof.unknown):toEqual { "9003" }
		expect(result.terminalPath ~= nil):toBe(true)
	end)

	it("refuses a retained hold in another root, a changed chunk size and malformed input", function()
		local w = world()
		w.state.patchStatus = 403
		expect(Flow.run(w.config, { "9001" }).status):toBe "hold"
		local moved = world()
		local source = Journal.chunk(SCOPE, sha256 "9001", 1) .. ".attempt-1.terminal.json"
		local retained = string.gsub(source, "^grants/", "retained/")
		assert(moved.config.store.create(retained, w.files[source]))
		moved.config.retained = { "retained" }
		local blocked = Flow.run(moved.config, { "9002" })
		expect(blocked.status):toBe "refused"
		expect(blocked.reason):toContain "chunk was attempted"
		expect(#moved.requests):toBe(0)

		local sized = world()
		expect(Flow.run(sized.config, { "9001", "9002", "9003" }).status):toBe "complete"
		sized.config.chunkSize = 3
		expect(Flow.run(sized.config, { "9004" }).reason):toContain "malformed mutation state"

		local changes: { (Roblox.PermissionFlowConfig) -> () } = {
			function(config: Roblox.PermissionFlowConfig)
				config.universeId = 0
			end,
			function(config: Roblox.PermissionFlowConfig)
				config.groupId = "group"
			end,
			function(config: Roblox.PermissionFlowConfig)
				config.scope = { root = "grants", source = "a/b", closure = SCOPE.closure }
			end,
			function(config: Roblox.PermissionFlowConfig)
				config.scope = { root = "grants", source = "revision-1", closure = "short" }
			end,
			function(config: Roblox.PermissionFlowConfig)
				config.sha256 = function()
					return "not-a-digest"
				end
			end,
		}
		for _, change in changes do
			local bad = world()
			change(bad.config)
			expect(Flow.run(bad.config, { "9001" }).status):toBe "refused"
			expect(#bad.requests):toBe(0)
		end
		local duplicate = world()
		local refused = Flow.run(duplicate.config, { "9001", "9001" })
		expect(refused.status):toBe "refused"
		expect(refused.reason):toBe "Generate universe-use grant refuses a duplicate asset id 9001"
		expect(Flow.run(duplicate.config, {}).status):toBe "refused"
	end)
end)

describe("permission flow recovery", function()
	local ALL = { "9001", "9002", "9003" }

	local function always(): boolean
		return true
	end

	local function terminalOf(w: World, ids: { string }): string
		return Journal.stem(SCOPE, Flow.grantSet(sha256, ids)) .. ".terminal.json"
	end

	it("refuses a completed set under another universe, contract or a forged terminal", function()
		local w = world()
		expect(Flow.run(w.config, { "9001" }).status):toBe "complete"
		local requests = #w.requests
		w.config.universeId = OTHER_UNIVERSE
		local moved = Flow.run(w.config, { "9001" })
		expect(moved.status):toBe "refused"
		expect(moved.reason):toContain "not a completed record of this contract, source, universe and asset set"
		w.config.universeId = FIXTURE_UNIVERSE
		w.config.contract = "other.contract.v1"
		expect(Flow.run(w.config, { "9001" }).status):toBe "refused"
		w.config.contract = nil
		expect(Flow.run(w.config, { "9001" }).status):toBe "complete"
		expect(#w.requests):toBe(requests)

		local half = world()
		half.state.patchStatus = 403
		expect(Flow.run(half.config, { "9001" }).status):toBe "hold"
		half.config.universeId = OTHER_UNIVERSE
		local switched = Flow.run(half.config, { "9001" })
		expect(switched.status):toBe "refused"
		expect(switched.reason):toContain "does not match the assets pending in this call"

		local function forged(change: (row: { [string]: unknown }) -> ()): Roblox.PermissionFlowResult
			local f = world()
			local row: { [string]: unknown } = {
				contract = Flow.CONTRACT,
				status = Flow.COMPLETED,
				source = SCOPE.source,
				closure = SCOPE.closure,
				universeId = "4242",
				grantSetSha256 = sha256 "9001",
				grantAssetIds = { "9001" },
				patch = { attempted = true, complete = true },
				chunks = {},
				reconciled = {},
			}
			change(row)
			assert(f.config.store.create(terminalOf(f, { "9001" }), encode(row)))
			local result = Flow.run(f.config, { "9001" })
			expect(#f.requests):toBe(0)
			return result
		end
		local bare = forged(function() end)
		expect(bare.status):toBe "refused"
		expect(bare.reason):toContain "does not cover asset 9001"
		local claimed = forged(function(row)
			row.reconciled = { { grantedAssetIds = { "9001" } } }
		end)
		expect(claimed.status):toBe "refused"
		expect(claimed.reason):toContain "malformed reconciled entry"
		local pointed = forged(function(row)
			row.reconciled = {
				{ attempt = 1, index = 1, path = "grants/none.json", sha256 = "x", grantedAssetIds = { "9001" } },
			}
		end)
		expect(pointed.reason):toContain "reconciled file grants/none.json does not match"
		local receipted = forged(function(row)
			row.chunks = { { attempt = 1.5, index = 1, assetIds = { "9001" } } }
		end)
		expect(receipted.reason):toContain "malformed chunk receipt"
		local unbacked = forged(function(row)
			row.chunks = { { attempt = 1, index = 1, assetIds = { "9001" } } }
		end)
		expect(unbacked.reason):toContain "is not a recorded grant"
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
		local held = Flow.run(w.config, ALL)
		expect(held.status):toBe "hold"
		expect(held.sent):toBe(2)
		expect(#held.chunks):toBe(2)
		expect(held.reconciled):toEqual {}
		w.config.reconciled = always
		local recovered = Flow.run(w.config, ALL)
		expect(recovered.status):toBe "complete"
		expect(recovered.attempt):toBe(2)
		expect(recovered.sent):toBe(2)
		expect(w.patches):toEqual { { "9001" }, { "9002" }, { "9002" }, { "9003" } }
		expect(#recovered.chunks):toBe(3)
		expect(recovered.chunks[1].attempt):toBe(1)
		expect(recovered.chunks[3].attempt):toBe(2)
		expect(#recovered.reconciled):toBe(1)
		expect(recovered.reconciled[1].index):toBe(2)
		expect(recovered.reconciled[1].grantedAssetIds):toEqual {}
		local again = Flow.run(w.config, ALL)
		expect(again.status):toBe "complete"
		expect(again.sent):toBe(0)
		expect(again.reconciled):toEqual(recovered.reconciled)
		expect(#again.chunks):toBe(3)
	end)

	it("carries a second hold and an orphaned second write-ahead into a third attempt", function()
		for _, orphan in { false, true } do
			local w = world()
			w.state.patchStatus = 403
			expect(Flow.run(w.config, { "9001" }).status):toBe "hold"
			w.config.reconciled = function(path)
				return string.find(path, "attempt-1.", 1, true) ~= nil
			end
			if orphan then
				w.state.patchStatus = 200
				w.state.refuseCreate = "attempt-2.terminal.json"
			end
			local second = Flow.run(w.config, { "9001" })
			expect(second.status):toBe "hold"
			expect(second.attempt):toBe(2)
			w.state.patchStatus = 200
			w.state.refuseCreate = nil
			local stuck = Flow.run(w.config, { "9001" })
			expect(stuck.status):toBe "hold"
			expect(stuck.reason):toContain(
				if orphan
					then "chunk 1 of attempt 2 has a write-ahead without a terminal outcome"
					else "chunk 1 of attempt 2 was attempted without a confirmed grant"
			)
			expect(#w.patches):toBe(2)
			w.config.reconciled = always
			local third = Flow.run(w.config, { "9001" })
			expect(third.status):toBe "complete"
			expect(third.attempt):toBe(3)
			expect(#third.reconciled):toBe(2)
			expect(#w.patches):toBe(3)

			w.config.reconciled = function()
				return false
			end
			expect(Flow.run(w.config, { "9001" }).status):toBe "complete"
		end
	end)

	it("holds again when reconciled stops accepting a file before the set is finished", function()
		local w = world()
		w.state.patchStatus = 403
		expect(Flow.run(w.config, ALL).status):toBe "hold"
		w.config.reconciled = always
		w.state.patchStatus = 200
		w.state.refuseCreate = string.sub(Flow.grantSet(sha256, ALL), 1, 16) .. ".terminal.json"
		expect(Flow.run(w.config, ALL).reason):toContain "batch terminal is unavailable"
		w.state.refuseCreate = nil
		w.config.reconciled = function()
			return false
		end
		local requests = #w.requests
		local flipped = Flow.run(w.config, ALL)
		expect(flipped.status):toBe "hold"
		expect(flipped.attempt):toBe(1)
		expect(#w.requests):toBe(requests)
		w.config.reconciled = always
		local finished = Flow.run(w.config, ALL)
		expect(finished.status):toBe "complete"
		expect(finished.sent):toBe(0)
	end)

	it("refuses a confirmed answer that changes, repeats, strays or is not a list", function()
		local w = world()
		w.state.patchStatus = 403
		expect(Flow.run(w.config, ALL).status):toBe "hold"
		w.state.patchStatus = 200
		w.config.reconciled = always
		local answer: unknown = { "9001" }
		local function run(): { status: string, reason: string }
			local base = w.config
			local loose: { [string]: unknown } = {
				universeId = base.universeId,
				groupId = base.groupId,
				credential = base.credential,
				send = base.send,
				decode = base.decode,
				encode = base.encode,
				sha256 = base.sha256,
				store = base.store,
				scope = base.scope,
				chunkSize = base.chunkSize,
				reconciled = base.reconciled,
				confirmed = function(): unknown
					return answer
				end,
			}
			local ok, result = Test.protectedCall(Flow.run, loose, ALL)
			expect(ok):toBe(true)
			return { status = tostring(field(result, "status")), reason = tostring(field(result, "reason")) }
		end
		for _, junk in { "9001", 5, { "9001", "9001" }, { "9003" }, { 9001 }, { one = "9001" } } do
			answer = junk
			local refused = run()
			expect(refused.status):toBe "refused"
			expect(refused.reason):toContain "confirmed"
		end
		answer = nil
		expect(run().reason):toContain "confirmed must return a list"
		expect(#w.patches):toBe(1)

		answer = { "9001" }
		w.state.refuseCreate = string.sub(Flow.grantSet(sha256, ALL), 1, 16) .. ".terminal.json"
		local unfinished = run()
		expect(unfinished.status):toBe "hold"
		expect(unfinished.reason):toContain "batch terminal is unavailable"
		expect(w.patches):toEqual { { "9001", "9002" }, { "9002", "9003" } }
		w.state.refuseCreate = nil
		answer = {}
		local changed = run()
		expect(changed.status):toBe "refused"
		expect(changed.reason):toContain "keep the asset set, chunk size and confirmed answers unchanged"
		answer = { "9001", "9002" }
		expect(run().status):toBe "refused"
		expect(#w.patches):toBe(2)
		answer = { "9001" }
		expect(run().status):toBe "complete"
		expect(#w.patches):toBe(2)
	end)

	it("refuses a confirmed answer widened past an attempt that already ran", function()
		for _, secondGranted in { false, true } do
			local w = world()
			local four = { "9001", "9002", "9003", "9004" }
			w.config.chunkSize = 50
			w.config.reconciled = always
			local answer = { "9001", "9002" }
			w.config.confirmed = function(path: string): { string }
				local none: { string } = {}
				return if string.find(path, "attempt-1.", 1, true) ~= nil then answer else none
			end
			w.state.patchStatus = 403
			expect(Flow.run(w.config, four).status):toBe "hold"
			if secondGranted then
				w.state.patchStatus = 200
				w.state.refuseCreate = string.sub(Flow.grantSet(sha256, four), 1, 16) .. ".terminal.json"
			end
			local second = Flow.run(w.config, four)
			expect(second.status):toBe "hold"
			expect(second.attempt):toBe(2)
			expect(w.patches[#w.patches]):toEqual { "9003", "9004" }
			w.state.patchStatus = 200
			w.state.refuseCreate = nil
			answer = four
			local sends = #w.patches
			local widened = Flow.run(w.config, four)
			expect(widened.status):toBe "refused"
			expect(widened.reason):toContain "the journal of attempt 2 holds more chunks than the assets pending in this call"
			expect(widened.terminalPath):toBeNil()
			expect(#w.patches):toBe(sends)
			expect(w.files[Journal.stem(SCOPE, Flow.grantSet(sha256, four)) .. ".terminal.json"]):toBeNil()
		end
	end)

	it("offers only held files to reconciled and stops a set at twenty attempts", function()
		local w = world()
		expect(Flow.run(w.config, { "9001" }).status):toBe "complete"
		local offered: { string } = {}
		w.config.reconciled = function(path)
			table.insert(offered, path)
			return true
		end
		expect(Flow.run(w.config, { "9002" }).status):toBe "complete"
		expect(offered):toEqual {}

		w.state.patchStatus = 403
		local last = Flow.run(w.config, { "9003" })
		for _ = 2, 20 do
			last = Flow.run(w.config, { "9003" })
		end
		expect(last.status):toBe "hold"
		expect(last.attempt):toBe(20)
		expect(#w.patches):toBe(22)
		for _, path in offered do
			expect(string.match(path, "attempt%-%d+%.terminal%.json$")):toBeTruthy()
		end
		w.state.patchStatus = 200
		local capped = Flow.run(w.config, { "9003" })
		expect(capped.status):toBe "refused"
		expect(capped.reason):toBe "the grant set reached 20 attempts; start a new source revision"
		expect(capped.attempt):toBe(20)
		expect(#w.patches):toBe(22)
		w.config.confirmed = function(path: string): { string }
			local none: { string } = {}
			local all: { string } = { "9003" }
			return if string.find(path, "attempt-20.", 1, true) ~= nil then all else none
		end
		local settled = Flow.run(w.config, { "9003" })
		expect(settled.status):toBe "complete"
		expect(settled.sent):toBe(0)
		expect(#settled.reconciled):toBe(20)
	end)

	it("refuses a chunk size that no longer matches the journal of an unfinished set", function()
		local w = world()
		w.state.patchStatus = 403
		expect(Flow.run(w.config, ALL).status):toBe "hold"
		w.config.chunkSize = 3
		local resized = Flow.run(w.config, ALL)
		expect(resized.status):toBe "refused"
		expect(resized.reason):toContain "keep the asset set, chunk size and confirmed answers unchanged"
		w.config.chunkSize = 1
		expect(Flow.run(w.config, ALL).status):toBe "refused"
		expect(#w.patches):toBe(1)
	end)
end)

describe("permission flow inputs", function()
	it("refuses an unusable permission reader before anything is sent", function()
		for _, holds in { { read = print }, { source = "fixture-observer" }, { source = "", read = print } } do
			local w = world()
			local base = w.config
			local config: { [string]: unknown } = {
				universeId = base.universeId,
				groupId = base.groupId,
				credential = base.credential,
				send = base.send,
				decode = base.decode,
				encode = base.encode,
				sha256 = base.sha256,
				store = base.store,
				scope = base.scope,
				chunkSize = base.chunkSize,
				holds = holds,
			}
			local ok, result = Test.protectedCall(Flow.run, config, { "9001", "9002", "9003" })
			expect(ok):toBe(true)
			expect(field(result, "status")):toBe "refused"
			expect(field(result, "reason")):toContain "reader and the name of its source"
			expect(#w.requests):toBe(0)
			expect(next(w.files)):toBeNil()
		end
	end)

	it("takes the universe as a number or a numeric string and refuses anything else", function()
		local w = world()
		w.config.universeId = "4242"
		local result = Flow.run(w.config, { "9001" })
		expect(result.status):toBe "complete"
		expect(result.universeId):toBe "4242"
		expect(string.find(w.files[assert(result.terminalPath)], '"universeId": "4242"', 1, true) ~= nil):toBe(true)
		for _, universe in { "04242", "x", "-1", 1.5, "9007199254740993", 2 ^ 53 } do
			local bad = world()
			bad.config.universeId = universe
			expect(Flow.run(bad.config, { "9001" }).status):toBe "refused"
			expect(#bad.requests):toBe(0)
		end
	end)

	it("keeps the journal source to one plain path segment", function()
		for _, source in { "..\\x", "a..b", "a b", "a/b", "revision-1.5", "v1.2_rc-3" } do
			local w = world()
			w.config.scope = { root = "grants", source = source, closure = SCOPE.closure }
			local refused = Flow.run(w.config, { "9001" })
			expect(refused.status):toBe "refused"
			expect(refused.reason):toContain "only letters, digits, underscores and hyphens"
			expect(#w.requests):toBe(0)
		end
		local empty = world()
		empty.config.scope = { root = "grants", source = "", closure = SCOPE.closure }
		expect(Flow.run(empty.config, { "9001" }).status):toBe "refused"
		local plain = world()
		plain.config.scope = { root = "grants", source = "v1_2_rc-3", closure = SCOPE.closure }
		expect(Flow.run(plain.config, { "9001" }).status):toBe "complete"
	end)

	it("refuses instead of raising when the journal cannot be read", function()
		local w = world()
		local store = w.config.store
		w.config.store = {
			list = store.list,
			create = store.create,
			read = function(_: string): string?
				error "volume offline"
			end,
		}
		local ok, result = Test.protectedCall(Flow.run, w.config, { "9001" })
		expect(ok):toBe(true)
		expect(field(result, "status")):toBe "refused"
		expect(#w.requests):toBe(0)
	end)
end)

describe("permission holds", function()
	local function read(states: { [string]: unknown }): Roblox.PermissionHoldsOptions
		return {
			source = "fixture-observer",
			read = function()
				return states
			end,
		}
	end

	it("closes only when every requested asset is observed as held", function()
		local report = Holds.verify(read { ["2"] = "held", ["10"] = "held" }, "4242", { "10", "2" })
		expect(report.closed):toBe(true)
		expect(report.assetIds):toEqual { "10", "2" }
		expect(report.source):toBe "fixture-observer"
		expect(report.universeId):toBe "4242"
		expect(Holds.verify(read { ["2"] = "held" }, 4242, { "2" }).universeId):toBe "4242"
		expect(Holds.verify(read { ["2"] = "held" }, 4242, { "2" }).closed):toBe(true)
		local open = Holds.verify(read { ["2"] = "held", ["10"] = true, ["11"] = "held" }, "4242", { "10", "2", "3" })
		expect(open.closed):toBe(false)
		expect(open.held):toEqual { "2" }
		expect(open.unknown):toEqual { "10", "3" }
		expect(open.diagnostics):toEqual { "the permission read named an asset outside the request: 11" }
		local extra = Holds.verify(read { ["2"] = "held", ["9"] = "held" }, "4242", { "2" })
		expect(extra.closed):toBe(false)
	end)

	it("treats a failed or shapeless read as unknown and refuses malformed requests", function()
		local failed = Holds.verify({
			source = "fixture-observer",
			read = function()
				error "offline"
			end,
		}, "4242", { "2" })
		expect(failed.closed):toBe(false)
		expect(failed.unknown):toEqual { "2" }
		expect(failed.diagnostics[1]):toContain "offline"
		expect(Holds.verify(read {}, "4242", { "2" }).unknown):toEqual { "2" }
		local shapeless: Roblox.PermissionHoldsOptions = {
			source = "fixture-observer",
			read = function()
				return "held"
			end,
		}
		expect(Holds.verify(shapeless, "4242", { "2" }).closed):toBe(false)
		expect((Test.protectedCall(Holds.verify, read {}, "4242", { "2", "2" }))):toBe(false)
		expect((Test.protectedCall(Holds.verify, read {}, "4242", {}))):toBe(false)
		expect((Test.protectedCall(Holds.verify, read {}, "x", { "2" }))):toBe(false)
		expect((Test.protectedCall(Holds.verify, read {}, "9007199254740993", { "2" }))):toBe(false)
		expect(Holds.universe "9007199254740991"):toBe "9007199254740991"
		expect(Holds.universe(2 ^ 53)):toBeNil()
		expect((Test.protectedCall(Holds.verify, read {}, "4242", { "02" }))):toBe(false)
		expect((Test.protectedCall(Holds.verify, { source = "", read = print }, "4242", { "2" }))):toBe(false)
	end)
end)

describe("permission store", function()
	it("keeps each record once in memory and lists only the direct files of a root", function()
		local store = Store.memory { ["grants/a.json"] = "seed" }
		expect((store.create("grants/b.json", "one"))):toBe(true)
		local ok, reason = store.create("grants/b.json", "two")
		expect(ok):toBe(false)
		expect(reason):toContain "already exists"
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
			if call == fault then
				error "read-only volume"
			end
		end)
		local lossy = false
		local store = Store.files {
			fs = {
				exists = base.exists,
				listDirectory = base.listDirectory,
				readFileToString = base.readFileToString,
				open = base.open,
				write = function(file, contents)
					base.write(file, if lossy then string.sub(contents, 1, 1) else contents)
				end,
				close = base.close,
				link = base.link,
				remove = base.remove,
			},
		}
		disk["grants/a.json.1.tmp"] = "left by a process that ended"
		expect(store.list "grants"):toEqual { "grants/a.json" }
		local kept, keptReason = store.create("grants/a.json", "new")
		expect(kept):toBe(false)
		expect(keptReason):toContain "already exists"
		expect(disk["grants/a.json"]):toBe "kept"
		expect((store.create("grants/n.json", "new"))):toBe(true)
		expect(store.read "grants/n.json"):toBe "new"
		expect(store.read "grants/missing.json"):toBeNil()
		for _, call in { "open", "write", "link" } do
			fault = call
			local locked, lockedReason = store.create("grants/locked.json", "x")
			expect(locked):toBe(false)
			expect(lockedReason):toContain "read-only volume"
			expect(lockedReason):toContain "grants/locked.json"
		end
		fault = ""
		lossy = true
		local torn, tornReason = store.create("grants/t.json", "whole")
		expect(torn):toBe(false)
		expect(tornReason):toContain "did not read back"
		local listed, reason = Test.protectedCall(store.list, "elsewhere")
		expect(listed):toBe(false)
		expect(tostring(reason)):toContain "the record directory elsewhere does not exist"
	end)

	it("names what replaces the functions of an earlier host", function()
		local refused, why = Test.protectedCall(Store.files, { list = print, read = print, write = print })
		expect(refused):toBe(false)
		expect(tostring(why)):toContain "permission store requires fs"
		expect(tostring(why)):toContain "it replaces the functions list, read, write and create"
	end)
end)

describe("two permission flows at once", function()
	type Flight = { thread: thread, result: Roblox.PermissionFlowResult? }

	local function race(w: World, ids: { string }): (Flight, Flight, (Flight) -> boolean)
		local disk = w.files
		local running = false
		local function pause()
			if running then
				coroutine.yield()
			end
		end
		local files = Store.files {
			fs = memoryFiles(disk, SCOPE.root, function(call)
				if call ~= "open" and call ~= "write" and call ~= "read" then
					pause()
				end
			end),
		}
		local send = w.config.send
		w.config.store = files
		w.config.send = function(request)
			pause()
			local response = send(request)
			pause()
			return response
		end
		local function flight(): Flight
			local own: Flight = { thread = coroutine.create(function() end), result = nil }
			own.thread = coroutine.create(function()
				own.result = Flow.run(w.config, ids)
			end)
			return own
		end
		return flight(),
			flight(),
			function(own: Flight): boolean
				if coroutine.status(own.thread) == "dead" then
					return false
				end
				running = true
				assert(coroutine.resume(own.thread))
				running = false
				return true
			end
	end

	local function verify(w: World, ids: { string }, left: Flight, right: Flight, schedule: string): (string, string)
		local times: { [string]: number } = {}
		for _, sent in w.patches do
			for _, id in sent do
				times[id] = (times[id] or 0) + 1
			end
		end
		for id, count in times do
			if count ~= 1 then
				error(("%s: asset %s was granted %d times"):format(schedule, id, count))
			end
		end
		local first, second = assert(left.result), assert(right.result)
		expect(first.sent + second.sent):toBe(#w.patches)
		local finished = Flow.run(w.config, ids)
		if finished.status ~= "complete" then
			error(schedule .. ": " .. finished.reason)
		end
		expect(#w.patches):toBe(2)
		return first.status .. " " .. first.reason, second.status .. " " .. second.reason
	end

	local IDS = { "9001", "9002", "9003" }
	local LOST = "was not sent, because its write-ahead already exists"

	it("sends each chunk once whenever a whole second flow runs inside the first", function()
		local lost = 0
		local before = 0
		while true do
			local w = world()
			local left, right, step = race(w, IDS)
			local alive = true
			for _ = 1, before do
				alive = step(left) and alive
			end
			while step(right) do
			end
			while step(left) do
			end
			local first, second = verify(w, IDS, left, right, ("second flow after %d steps"):format(before))
			if string.find(first, LOST, 1, true) then
				lost += 1
				expect(first):toContain "refused chunk "
				expect(first):toContain "another flow started it first; run again after that flow ends"
				expect(second):toBe "complete "
			end
			if not alive then
				break
			end
			before += 1
		end
		expect(before > 20):toBe(true)
		expect(lost > 0):toBe(true)
	end)

	it("sends each chunk once under interleaved steps", function()
		local seed = 7
		local function draw(limit: number): number
			seed = (seed * 48271) % 2147483647
			return seed % limit
		end
		local outcomes: { [string]: number } = {}
		for round = 1, 150 do
			local w = world()
			local left, right, step = race(w, IDS)
			local turn, burst = draw(2) == 0, 1 + draw(6)
			while true do
				local moved = step(if turn then left else right)
				if not moved and not step(if turn then right else left) then
					break
				end
				burst -= 1
				if burst <= 0 then
					turn, burst = not turn, 1 + draw(6)
				end
			end
			local first, second = verify(w, IDS, left, right, ("interleaving %d"):format(round))
			for _, outcome in { first, second } do
				local kind = if string.find(outcome, LOST, 1, true)
					then "lost"
					else string.match(outcome, "^%a+") or "none"
				outcomes[kind] = (outcomes[kind] or 0) + 1
			end
		end
		expect((outcomes.lost or 0) > 0):toBe(true)
		expect((outcomes.complete or 0) > 0):toBe(true)
	end)

	it("completes from the record when the other flow writes the batch terminal first", function()
		local w = world()
		local base = w.config.store
		local other = table.clone(w.config)
		local entered = false
		w.config.store = {
			list = base.list,
			read = base.read,
			create = function(path, bytes)
				if string.find(path, "chunk", 1, true) == nil and not entered then
					entered = true
					expect(Flow.run(other, IDS).status):toBe "complete"
				end
				return base.create(path, bytes)
			end,
		}
		local result = Flow.run(w.config, IDS)
		expect(result.status):toBe "complete"
		expect(entered):toBe(true)
		expect(result.sent):toBe(2)
		expect(#result.chunks):toBe(2)
		expect(result.terminalSha256):toBe(sha256(w.files[assert(result.terminalPath)]))
	end)

	it("names a write-ahead that cannot be read", function()
		local w = world()
		local stem = Journal.chunk(SCOPE, Flow.grantSet(sha256, IDS), 1) .. ".attempt-1."
		assert(w.config.store.create(stem .. "write-ahead.json", '{ "contract": "gen'))
		w.config.reconciled = function()
			return true
		end
		local result = Flow.run(w.config, IDS)
		expect(result.status):toBe "refused"
		expect(result.reason):toContain(stem .. "write-ahead.json")
		expect(result.reason):toContain "cannot be read"
		expect(#w.patches):toBe(0)
	end)
end)

describe("channel planning", function()
	local function selection(): Roblox.AssetSelection
		return Roblox.assetClosure.scenario({
			["a.lua"] = string.format('return "rbxassetid://%d"', 9002),
			["b.lua"] = string.format('return "rbxassetid://%d"', 9001),
			["unused.lua"] = string.format('return "rbxassetid://%d"', 9999),
		}, { entries = { "a.lua" }, dependencies = { ["a.lua"] = { "b.lua" }, ["b.lua"] = { "a.lua" } } })
	end

	it("unions reachable places once per universe before sending", function()
		local first, second = world(), world()
		second.config.universeId = OTHER_UNIVERSE
		second.config.scope = { root = "other", source = SCOPE.source, closure = SCOPE.closure }
		first.config.chunkSize = 1
		local place = selection()
		local channels: { [string]: Roblox.PermissionChannel } = {
			z = { config = second.config, places = { place } },
			a = { config = first.config, places = { place, place } },
		}
		local plans = Flow.plan(channels)
		expect(#plans):toBe(2)
		expect(plans[1].name):toBe "a"
		expect(#plans[1].chunks):toBe(2)
		expect(table.concat(plans[1].assetIds, ",")):toBe "9001,9002"
		expect(plans[1].grantSetSha256):toBe(sha256 "9001\n9002")
		expect(#first.patches + #second.patches):toBe(0)
		second.config.scope = first.config.scope
		local ok = pcall(Flow.runChannels, channels)
		expect(ok):toBe(false)
		expect(#first.patches + #second.patches):toBe(0)
	end)

	it("refuses incomplete reachability before granting", function()
		local w = world()
		local place = Roblox.assetClosure.scenario({}, { entries = { "absent.lua" }, dependencies = {} })
		expect(table.concat(place.open)):toContain "absent.lua"
		local ok = pcall(Flow.runChannels, { a = { config = w.config, places = { place } } })
		expect(ok):toBe(false)
		expect(#w.patches):toBe(0)
	end)

	it("stops after an unproven grant", function()
		local w, other = world(), world()
		other.config.universeId = OTHER_UNIVERSE
		other.config.scope = { root = "other", source = SCOPE.source, closure = SCOPE.closure }
		w.config.holds = {
			source = "observer",
			read = function(_: string, _ids: { string }): unknown
				return {}
			end,
		}
		local results = Flow.runChannels {
			a = { config = w.config, places = { selection() } },
			b = { config = other.config, places = { selection() } },
		}
		expect(results.b):toBe(nil)
		expect(#other.patches):toBe(0)
		expect(results.a.status):toBe "unproven"
		expect(results.a.sent):toBe(1)
	end)
end)
return nil
