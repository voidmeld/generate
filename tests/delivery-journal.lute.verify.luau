--!strict

local fs = require "@std/fs"
local json = require "@std/json"
local Roblox = require "../src/roblox"
local Test = require "./harness"
local Fixture = require "./fixtures/delivery"
local memoryFiles = require "./fixtures/memory-files"
local sha256 = require "./fixtures/sha256"

type World = Fixture.World
type Record = Roblox.DeliveryRecord
type Config = Roblox.DeliveryConfig

local describe, it, expect = Test.describe, Test.it, Test.expect
local Delivery, Store = Roblox.delivery, Roblox.deliveryStore
local GROUP, ROOT, KEY, JSON, RUNNING = Fixture.GROUP, Fixture.ROOT, Fixture.DIGEST, Fixture.JSON, Fixture.RUNNING
local only, using, restart, send = Fixture.only, Fixture.using, Fixture.restart, Fixture.send
local rowOf, pathOf, matches, explains = Fixture.rowOf, Fixture.pathOf, Fixture.matches, Fixture.explains
local refuses, reconciled = Fixture.refuses, Fixture.reconciled
local scenario, scenarios = Fixture.scenario, Fixture.scenarios

local ACCEPTED: Record = { attempt = "accepted", operation = "operations/1-a", revision = 2 }
local CHANGED = "another writer changed the record"

local function atLink(w: World, change: () -> ())
	w.pause = function(call)
		if call == "link" then
			w.pause = nil
			change()
		end
	end
end

describe("delivery file store", function()
	scenario("keeps every revision of a record as its own file", 0, function(w)
		expect(w.journal.read(KEY)):toBeNil()
		expect(w.journal.create(KEY, { attempt = "sending", creator = GROUP, startedAt = 4 })):toBe(true)
		expect(w.journal.create(KEY, { attempt = "again" })):toBe(false)
		local accepted = table.clone(ACCEPTED)
		accepted.creator = GROUP
		w.journal.write(KEY, accepted)
		local paths: { string } = {}
		for path in w.disk do
			table.insert(paths, path)
		end
		table.sort(paths)
		expect(paths):toEqual { pathOf(2), pathOf(1) }
		expect(w.journal.read(KEY)):toEqual(accepted)
		matches(json.deserialize(w.disk[pathOf(1)]), { contract = "generate.roblox.delivery-record.v1" })
		expect(w.journal.list()):toEqual { KEY }
	end)

	scenario("round-trips a full record and a key with a colon", 0, function(w)
		local record: Record = {
			attempt = "sending",
			source = "art/a.png",
			sha256 = sha256 "a",
			byteCount = 1,
			assetType = "Image",
			displayName = "a",
			description = "",
			privacy = "restricted",
			creator = { kind = "user", id = "9" },
			review = { by = "reviewer", verdict = "complies", shows = "a square", sha256 = sha256 "a" },
			identity = { source = "workshop:a" },
			provenance = { artifactId = "a", semanticId = "icon:a", receiptFingerprint = "f" },
			authority = { operatorId = 7, scopes = { "asset:write" } },
			startedAt = 12.5,
			verdict = "hold",
			reason = "pending",
			retries = 2,
			revision = 1,
			duplicates = { { operation = "operations/1-b" }, { assetId = "8", settled = true } },
		}
		for _, key in { "icon:search", "icon/search", "icon.search.2", "a%3Ab", "icône" } do
			expect(w.journal.create(key, record)):toBe(true)
			expect(w.journal.read(key)):toEqual(record)
		end
		expect(w.journal.list()):toEqual { "a%3Ab", "icon.search.2", "icon/search", "icon:search", "icône" }
	end)

	scenario("reads a record that another store wrote as plain JSON", 0, function(w)
		w.disk[pathOf(1)] = [[{
			"attempt": "accepted",
			"operation": "operations/1-a",
			"assetType": "Image",
			"creator": { "kind": "group", "id": "1234567" },
			"authority": { "operatorId": 7, "expires": null },
			"moderation": null,
			"note": "an extra field"
		}]]
		matches(w.journal.read(KEY), { operation = "operations/1-a" })
		w.journal.write(KEY, { attempt = "accepted", operation = "operations/1-a", assetId = "5", revision = 2 })
		matches(w.journal.read(KEY), { assetId = "5" })
		expect(w.disk[pathOf(1)]):toContain "an extra field"
	end)

	it("refuses a journal that is damaged, incomplete or mixed with other files", function()
		local cases = {
			{ KEY .. ".json", "{ torn", "is not a delivery record" },
			{ KEY .. ".json", "{}", "malformed attempt" },
			{ KEY .. ".json", '{ "attempt": "sent", "assetId": 5 }', "malformed assetId" },
			{ KEY .. ".json", '{ "contract": "other", "key": "a" }', "not a record of this contract" },
			{ KEY .. ".2.json", "{}", "revision 1 of the record" },
			{ "notes.txt.json", "{}", "keep other files outside its root" },
			{ KEY .. ".1.json", "{}", "keep other files outside its root" },
		}
		for _, case in cases do
			local w = Fixture.world()
			w.disk[ROOT .. "/" .. case[1]] = case[2]
			refuses(case[3], w.journal.read, KEY)
			explains(send(w.config), "unreadable", case[3])
			expect(w.posts):toBe(0)
		end
		local w = Fixture.world()
		local saved, other = pathOf(1, "icon%3Asearch"), pathOf(1, "other")
		w.journal.create("icon:search", { attempt = "saved" })
		w.disk[other] = w.disk[saved]
		refuses("holds the key icon:search, not other", w.journal.read, "other")
		w.disk[other] = nil
		w.disk[saved .. ".7.tmp"] = "half"
		expect(w.journal.list()):toEqual { "icon:search" }
	end)

	scenario("refuses a record that was edited, or that lost a revision between two others", 1, function(w)
		expect(send(w.config).verdict):toBe "approved"
		w.journal.create("whole", { attempt = "saved" })
		local last = Fixture.lastRevision(w)
		expect(last > 2):toBe(true)
		local bytes = w.disk[pathOf(last)]
		local edited = string.gsub(bytes, '"assetId": "7', '"assetId": "8')
		expect(edited == bytes):toBe(false)
		w.disk[pathOf(last)] = edited
		local changed = reconciled(w.config, "stop")
		explains(rowOf(changed, KEY), "unreadable", "changed after it was written")
		explains(rowOf(changed, "whole"), "ambiguous")

		w.disk[pathOf(last)] = bytes
		local held = w.disk[pathOf(2)]
		w.disk[pathOf(2)] = nil
		for _, config in { w.config, using(w) } do
			explains(send(config), "unreadable")
			local gap = Delivery.reconcile(config)
			explains(rowOf(gap, KEY), "unreadable", "revision 2 of the record")
			expect(#gap.rows):toBe(2)
		end
		w.disk[pathOf(2)] = held
		expect(send(w.config).verdict):toBe "approved"
	end)

	scenario("reads a revision that another writer adds while the journal is listed", 0, function(w)
		w.journal.create(KEY, { attempt = "claim" })
		local pending = 1
		local other = Store.files(Fixture.hostOver(w.disk, function(call)
			if call == "list" and pending > 0 then
				pending -= 1
				w.journal.write(KEY, { attempt = "sent", revision = 2 })
			end
		end))
		matches(other.read(KEY), { attempt = "sent" })
		expect(pending):toBe(0)
	end)

	scenario("refuses a root that is empty, ends in a slash or does not exist", 0, function(w)
		for _, root in { "", "records/" } do
			local host = { root = root, json = JSON, fs = w.host.fs }
			refuses("requires a root path without a final slash", Store.files, host)
		end
		local absent = Store.files { root = "elsewhere", json = JSON, fs = w.host.fs }
		explains(send(using(w, absent)), "unreadable", "the record directory elsewhere does not exist")
	end)

	it("names what replaced the functions of an earlier host", function()
		for _, says in { "requires fs", "it replaces the functions list, read, write and create" } do
			refuses(says, Store.files, { root = ROOT, json = JSON, list = print, read = print })
		end
	end)

	it("leaves no temporary file and creates nothing when a write, a close or a link fails", function()
		for _, broken in { "write", "close", "link", "remove" } do
			local w = Fixture.world()
			local function fail(): () error("no space for " .. broken) end
			local files = memoryFiles(w.disk, ROOT, function(call)
				if call == broken then fail() end
			end)
			if broken == "close" then files.close = fail end
			local store = Store.files { root = ROOT, json = JSON, fs = files }
			local outcome = send(using(w, store))
			if broken == "remove" then
				expect(outcome.verdict):toBe "approved"
				expect(store.read(KEY) ~= nil):toBe(true)
				expect(store.list()):toEqual { KEY }
			else
				explains(outcome, "unrecorded", "no space for " .. broken)
				expect({ next(w.disk), w.posts }):toEqual { nil, 0 }
			end
		end
	end)

	scenario("refuses a write that does not follow the newest revision", 0, function(w)
		w.journal.create(KEY, { attempt = "sending" })
		local other = Store.files(w.host)
		local entered = false
		w.pause = function()
			if not entered and w.disk[pathOf(1)] ~= nil then
				entered = true
				other.write(KEY, ACCEPTED)
			end
		end
		refuses(CHANGED, w.journal.write, KEY, { attempt = "unsent", revision = 2 })
		w.pause = nil
		matches(w.journal.read(KEY), { attempt = "accepted" })
		local unnumbered = "must carry the revision"
		for revision, says in { [1] = unnumbered, [2] = CHANGED, [4] = CHANGED, [2.5] = unnumbered } do
			refuses(says, w.journal.write, KEY, { attempt = "unsent", revision = revision })
		end
		refuses(unnumbered, w.journal.write, KEY, { attempt = "unsent" })
		expect(w.disk[pathOf(3)]):toBeNil()
	end)

	scenario("refuses a write that loses the race for its own file", 0, function(w)
		w.journal.create(KEY, { attempt = "sending" })
		local other = Store.files(w.host)
		atLink(w, function() other.write(KEY, ACCEPTED) end)
		refuses(CHANGED, w.journal.write, KEY, { attempt = "unsent", revision = 2 })
		matches(w.journal.read(KEY), { attempt = "accepted" })
	end)

	scenario("refuses a revision that fills a gap below newer ones", 0, function(w)
		local other = Store.files(w.host)
		w.journal.create(KEY, { attempt = "sending" })
		atLink(w, function()
			other.write(KEY, ACCEPTED)
			other.write(KEY, { attempt = "accepted", assetId = "5", revision = 3 })
			w.disk[pathOf(2)] = nil
		end)
		refuses(CHANGED, w.journal.write, KEY, { attempt = "unsent", revision = 2 })
		matches(w.journal.read(KEY), { assetId = "5" })
	end)

	scenario("sends nothing when the first revision was lost while another process uploaded", 1, function(w)
		atLink(w, function()
			expect(send(using(w)).verdict):toBe "approved"
			w.disk[pathOf(1)] = nil
		end)
		matches(send(w.config), { verdict = "stop", reason = "concurrent" })
		expect(w.posts):toBe(1)
		for _, config in { w.config, restart(w) } do
			matches(send(config), { verdict = "approved", assetId = "70001" })
			reconciled(config, "settled")
		end
	end)

	local losses = { { every = false }, { every = false, fresh = true }, { every = true } }
	local lost = "never treats a record as new after it lost its first revision or every file"
	scenarios(lost, 1, losses, function(w, loss)
		expect(send(w.config).verdict):toBe "approved"
		local config = if loss.fresh then restart(w) else w.config
		for path in table.clone(w.disk) do
			if loss.every or path == pathOf(1) then w.disk[path] = nil end
		end
		local missing = "revision 1 of the record"
		explains(send(config), "unreadable", missing)
		refuses(missing, config.store.create, KEY, { attempt = "sending" })
	end)

	it("keeps delivery records in real files", function()
		local root = "build/delivery-journal-spec"
		if fs.exists(root) then fs.removeDirectory(root, { recursive = true }) end
		fs.createDirectory(root, { makeParents = true })
		local host: Roblox.DeliveryStoreHost = { root = root, json = JSON, fs = fs }
		local w = Fixture.world()
		expect(send(using(w, Store.files(host))).verdict):toBe "approved"
		local reopened = Store.files(host)
		expect(reopened.list()):toEqual { KEY }
		local config = using(w, reopened)
		expect(send(config).verdict):toBe "approved"
		expect(w.posts):toBe(1)
		expect(Delivery.reconcile(config).counts.approved):toBe(1)
		fs.removeDirectory(root, { recursive = true })
	end)
end)

describe("delivery reconcile", function()
	local function deliver(w: World, bytes: string, answer: Fixture.Answer?): string
		w.answer = answer
		Delivery.upload(w.config, Fixture.upload(bytes))
		return assert(Delivery.key("png", sha256(bytes)))
	end

	scenario("reports each record once with the state that its evidence supports", 6, function(w)
		local approved = deliver(w, "one")
		local unsent = deliver(w, "two", only("POST", 429, ""))
		local refused = deliver(w, "three", only("POST", 403, ""))
		local ambiguous = deliver(w, "four", only("POST", 502, ""))
		local rejected = deliver(w, "five")
		w.assets[2].moderation = "Rejected"
		deliver(w, "five")
		local pending = deliver(w, "six", only("GET", 200, RUNNING))
		local reads = w.reads
		local result = reconciled(w.config, "stop")
		expect(result.reason):toContain(ambiguous)
		expect(#result.rows):toBe(6)
		expect(result.counts):toEqual { approved = 1, rejected = 1, failed = 1, unsent = 1, pending = 1, unresolved = 1 }
		local states: { [string]: string } = {}
		for _, row in result.rows do
			states[row.key] = row.state
		end
		expect(states):toEqual {
			[approved] = "approved",
			[unsent] = "unsent",
			[refused] = "failed",
			[rejected] = "rejected",
			[pending] = "pending",
			[ambiguous] = "unresolved",
		}
		expect(rowOf(result, approved).assetId):toBe "70001"
		expect(rowOf(result, ambiguous).reason):toBe "ambiguous"
		expect(w.reads - reads):toBe(1)

		w.answer = nil
		local resolved = reconciled(w.config, "settled", { resolve = Fixture.inventory(w) })
		matches(resolved.counts, { approved = 2, unsent = 2 })
		expect(rowOf(resolved, ambiguous).state):toBe "unsent"
	end)

	it("never calls an approval proven without its evidence", function()
		local digest = sha256 "claimed"
		local function claimed(change: (Record) -> ()): World
			local w = Fixture.world()
			local record: Record = {
				attempt = "accepted",
				sha256 = digest,
				assetType = "Image",
				creator = GROUP,
				operation = "operations/ffff-0001",
				assetId = "90001",
				version = "1",
				moderation = "Approved",
				verdict = "approved",
				reason = "approved",
			}
			change(record)
			w.journal.create(digest, record)
			return w
		end
		local changes: { (Record) -> () } = {
			function(record) record.version = nil end,
			function(record) record.moderation = nil end,
			function(record) record.verdict = "hold" end,
			function(record) record.creator = { kind = "user", id = "9" } end,
			function(record) record.sha256 = sha256 "other" end,
		}
		for _, change in changes do
			local w = claimed(change)
			local offline = using(w, w.journal)
			offline.send = nil
			expect(rowOf(Delivery.reconcile(offline), digest).state ~= "approved"):toBe(true)
			expect(rowOf(reconciled(w.config, "stop"), digest).state):toBe "unresolved"
		end
		local w = claimed(function() end)
		w.config.send = nil
		reconciled(w.config, "settled")
	end)

	scenario("stops reading at the first rate limit and finishes on the next run", 3, function(w)
		for _, bytes in { "one", "two", "three" } do
			deliver(w, bytes, only("GET", 200, RUNNING))
		end
		local reads = w.reads
		w.answer = only("GET", 429, "")
		local limited = reconciled(w.config, "hold")
		expect(w.reads - reads):toBe(1)
		expect(limited.counts.pending):toBe(3)
		expect(limited.rows[1].reason):toBe "rate_limited"
		expect(limited.rows[2].detail):toContain "not read, because an earlier read ended as rate_limited"
		w.answer = nil
		local waits: { number } = {}
		w.config.wait = function(seconds) table.insert(waits, seconds) end
		local settled = reconciled(w.config, "settled", { spacing = 2 })
		expect(settled.counts.approved):toBe(3)
		expect(waits):toEqual { 2, 2 }
	end)

	scenario("reports an unreadable record and keeps going", 1, function(w)
		local good = deliver(w, "one")
		w.disk[pathOf(1, "damaged")] = "{ torn"
		local result = reconciled(w.config, "stop")
		expect(rowOf(result, "damaged").reason):toBe "unreadable"
		expect(rowOf(result, good).state):toBe "approved"
	end)

	scenario("keeps a wrong answer from resolve out of the record", 1, function(w)
		local key = deliver(w, "one", only("POST", 502, ""))
		w.answer = nil
		table.insert(w.assets, Fixture.asset("a model", "bbbb-0001", "80001", "Approved", "Model"))
		local answers: { Roblox.DeliveryReference } = {
			{ assetId = "80001" },
			{ operation = "operations/bbbb-0001" },
			{ assetId = "123" },
			{ assetId = "not an id" },
			{ absent = "no" },
		}
		for _, answer in answers do
			local result = Delivery.reconcile(w.config, { resolve = function() return answer end })
			expect(rowOf(result, key).state):toBe "unresolved"
			matches(w.journal.read(key), { attempt = "sending" })
		end
		local failed = Delivery.reconcile(w.config, { resolve = function() error "inventory offline" end })
		expect(rowOf(failed, key).detail):toContain "inventory offline"
	end)

	scenario("refuses a journal without a listing and an unusable creator", 0, function(w)
		local function stops(config: Config, says: string) expect(reconciled(config, "stop").reason):toContain(says) end
		local read, create, write = w.journal.read, w.journal.create, w.journal.write
		local function list(): { string } error "no such directory" end
		stops(using(w, { read = read, create = create, write = write }), "config.store must have list")
		stops(using(w, { read = read, create = create, write = write, list = list }), "no such directory")
		reconciled(w.config, "settled")
		for _, id in { "abc", "0", "" } do
			local config = table.clone(w.config)
			config.creator = { kind = "group", id = id }
			stops(config, "numeric id")
		end
	end)
end)

return nil
