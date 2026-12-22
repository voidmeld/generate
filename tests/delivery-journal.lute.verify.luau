--!strict

local crypto = require "@lute/crypto"
local fs = require "@std/fs"
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"
local Test = require "./harness"
local memoryFiles = require "./fixtures/memory-files"
local field = require("../src/roblox/wire").field

local describe, it, expect = Test.describe, Test.it, Test.expect
local Delivery = Roblox.delivery
local Store = Roblox.deliveryStore

local GROUP: Roblox.DeliveryCreator = { kind = "group", id = "1234567" }
local ROOT = "records"
local ABSENT = "the creator's inventory lists no asset made from these bytes"

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

local JSON: Roblox.DeliveryJson = {
	encode = function(value: unknown): string
		return Generate.orderedJson.value(value)
	end,
	decode = json.deserialize,
}

type Asset = {
	bytes: string,
	assetType: string,
	moderation: string?,
	operation: string,
	assetId: string,
	running: boolean?,
	problem: { code: number, message: string, details: { unknown }? }?,
}
type Answer = (method: string, count: number) -> Roblox.DeliveryReply?
type World = {
	disk: { [string]: string },
	assets: { Asset },
	posts: number,
	reads: number,
	answer: Answer?,
	pause: ((call: string) -> ())?,
	host: Roblox.DeliveryStoreHost,
	config: Roblox.DeliveryConfig,
	journal: Roblox.DeliveryJournal,
}

local function only(method: string, status: number, body: string, count: number?): Answer
	return function(asked: string, at: number): Roblox.DeliveryReply?
		if asked ~= method or (count ~= nil and at ~= count) then
			return nil
		end
		return { status = status, body = body }
	end
end

local function world(): World
	local disk: { [string]: string } = {}
	local assets: { Asset } = {}
	local w: World
	local function pause(call: string)
		local hook = w.pause
		if hook then
			hook(call)
		end
	end
	local host: Roblox.DeliveryStoreHost = { root = ROOT, json = JSON, fs = memoryFiles(disk, ROOT, pause) }
	local function respond(request: Roblox.DeliveryRequest): Roblox.DeliveryReply
		if request.method == "POST" then
			w.posts += 1
		else
			w.reads += 1
		end
		local answer = w.answer
		local scripted = if answer
			then answer(request.method, if request.method == "POST" then w.posts else w.reads)
			else nil
		if scripted then
			return scripted
		end
		if request.method == "POST" then
			local body = assert(request.body)
			local envelope = json.deserialize(assert(string.match(body, "application/json\r\n\r\n(.-)\r\n%-%-")))
			local bytes = assert(string.match(body, "Content%-Type: %a+/[%w%-]+\r\n\r\n([^{].-)\r\n%-%-"))
			local index = #assets + 1
			table.insert(assets, {
				bytes = bytes,
				assetType = tostring(field(envelope, "assetType")),
				moderation = "Approved",
				operation = ("operations/%04x-0001"):format(index),
				assetId = tostring(70000 + index),
			})
			return { status = 200, body = JSON.encode { path = assets[index].operation } }
		end
		for _, asset in assets do
			if string.sub(request.url, -#asset.operation) == asset.operation then
				local finished: { [string]: unknown } = { done = not asset.running }
				if asset.running then
					return { status = 200, body = JSON.encode(finished) }
				elseif asset.problem then
					finished.error = asset.problem
				else
					finished.response = { assetId = asset.assetId }
				end
				return { status = 200, body = JSON.encode(finished) }
			elseif string.sub(request.url, -#asset.assetId - 1) == "/" .. asset.assetId then
				return {
					status = 200,
					body = JSON.encode {
						assetId = asset.assetId,
						revisionId = "1",
						assetType = asset.assetType,
						creationContext = { creator = { groupId = GROUP.id } },
						moderationResult = { moderationState = asset.moderation },
					},
				}
			end
		end
		return { status = 404, body = "{}" }
	end
	local journal = Store.files(host)
	local built: World = {
		disk = disk,
		assets = assets,
		posts = 0,
		reads = 0,
		answer = nil,
		pause = nil,
		host = host,
		journal = journal,
		config = {
			creator = GROUP,
			store = journal,
			sha256 = sha256,
			json = JSON,
			headers = function(purpose: "create" | "read"): { [string]: string }
				return { ["x-api-key"] = "fixture-key-" .. purpose }
			end,
			send = function(request)
				pause "send"
				local reply = respond(request)
				pause "receive"
				return reply
			end,
		},
	}
	w = built
	return w
end

local PRIVATE: { [string]: boolean } = { open = true, write = true, read = true }

local function interleave(call: string)
	if not PRIVATE[call] then
		coroutine.yield()
	end
end

local function upload(bytes: string): Roblox.DeliveryUpload
	return {
		label = "art/fixture.png",
		bytes = bytes,
		name = "fixture",
		format = "png",
		review = { by = "reviewer", verdict = "complies", shows = "a plain fixture square", sha256 = sha256(bytes) },
	}
end

local function restart(w: World): Roblox.DeliveryConfig
	w.pause = nil
	w.journal = Store.files(w.host)
	local config = table.clone(w.config)
	config.store = w.journal
	return config
end

local function inventory(w: World): (key: string, record: Roblox.DeliveryRecord) -> Roblox.DeliveryReference?
	return function(key)
		for _, asset in w.assets do
			if Delivery.key("png", sha256(asset.bytes)) == key then
				return { operation = asset.operation }
			end
		end
		return { absent = ABSENT }
	end
end

local function rowOf(result: Roblox.DeliveryReconcileResult, key: string): Roblox.DeliveryReconcileRow
	for _, row in result.rows do
		if row.key == key then
			return row
		end
	end
	error("no row for " .. key)
end

local BYTES = "\137PNG\r\n\26\n fixture"
local KEY = assert(Delivery.key("png", sha256(BYTES)))

describe("delivery file store", function()
	it("keeps every revision of a record as its own file", function()
		local w = world()
		expect(w.journal.read(KEY)):toBeNil()
		expect(w.journal.create(KEY, { attempt = "sending", creator = GROUP, startedAt = 4 })):toBe(true)
		expect(w.journal.create(KEY, { attempt = "again" })):toBe(false)
		local accepted: Roblox.DeliveryRecord =
			{ attempt = "accepted", creator = GROUP, operation = "operations/1-a", revision = 2 }
		w.journal.write(KEY, accepted)
		local paths: { string } = {}
		for path in w.disk do
			table.insert(paths, path)
		end
		table.sort(paths)
		expect(paths):toEqual { ROOT .. "/" .. KEY .. ".2.json", ROOT .. "/" .. KEY .. ".json" }
		expect(w.journal.read(KEY)):toEqual(accepted)
		expect(field(json.deserialize(w.disk[ROOT .. "/" .. KEY .. ".json"]), "contract")):toBe "generate.roblox.delivery-record.v1"
		expect(w.journal.list()):toEqual { KEY }
	end)

	it("round-trips a full record and a key with a colon", function()
		local w = world()
		local record: Roblox.DeliveryRecord = {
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

	it("reads a record that another store wrote as plain JSON", function()
		local w = world()
		w.disk[ROOT .. "/" .. KEY .. ".json"] = [[{
			"attempt": "accepted",
			"operation": "operations/1-a",
			"assetType": "Image",
			"creator": { "kind": "group", "id": "1234567" },
			"authority": { "operatorId": 7, "expires": null },
			"moderation": null,
			"note": "an extra field"
		}]]
		expect(assert(w.journal.read(KEY)).operation):toBe "operations/1-a"
		w.journal.write(KEY, { attempt = "accepted", operation = "operations/1-a", assetId = "5", revision = 2 })
		expect(assert(w.journal.read(KEY)).assetId):toBe "5"
		expect(w.disk[ROOT .. "/" .. KEY .. ".json"]):toContain "an extra field"
	end)

	it("refuses a journal that is damaged, incomplete or mixed with other files", function()
		local cases: { { name: string, bytes: string, says: string } } = {
			{ name = KEY .. ".json", bytes = "{ torn", says = "is not a delivery record" },
			{ name = KEY .. ".json", bytes = "{}", says = "malformed attempt" },
			{ name = KEY .. ".json", bytes = '{ "attempt": "sent", "assetId": 5 }', says = "malformed assetId" },
			{
				name = KEY .. ".json",
				bytes = '{ "contract": "other", "key": "a" }',
				says = "not a record of this contract",
			},
			{ name = KEY .. ".2.json", bytes = "{}", says = "revision 1 of the record" },
			{ name = "notes.txt.json", bytes = "{}", says = "keep other files outside its root" },
			{ name = KEY .. ".1.json", bytes = "{}", says = "keep other files outside its root" },
		}
		for _, case in cases do
			local w = world()
			w.disk[ROOT .. "/" .. case.name] = case.bytes
			local read, reason = Test.protectedCall(w.journal.read, KEY)
			expect(read):toBe(false)
			expect(tostring(reason)):toContain(case.says)
			local outcome = Delivery.upload(w.config, upload(BYTES))
			expect(outcome.reason):toBe "unreadable"
			expect(w.posts):toBe(0)
		end
		local w = world()
		w.journal.create("icon:search", { attempt = "saved" })
		w.disk[ROOT .. "/other.json"] = w.disk[ROOT .. "/icon%3Asearch.json"]
		local read, reason = Test.protectedCall(w.journal.read, "other")
		expect(read):toBe(false)
		expect(tostring(reason)):toContain "holds the key icon:search, not other"
		w.disk[ROOT .. "/other.json"] = nil
		w.disk[ROOT .. "/icon%3Asearch.json.7.tmp"] = "half"
		expect(w.journal.list()):toEqual { "icon:search" }
	end)

	it("refuses a record that was edited, or that lost a revision between two others", function()
		local w = world()
		expect(Delivery.upload(w.config, upload(BYTES)).verdict):toBe "approved"
		w.journal.create("whole", { attempt = "saved" })
		local last = 1
		while w.disk[("%s/%s.%d.json"):format(ROOT, KEY, last + 1)] ~= nil do
			last += 1
		end
		expect(last > 2):toBe(true)
		local path = ("%s/%s.%d.json"):format(ROOT, KEY, last)
		local bytes = w.disk[path]
		local edited = string.gsub(bytes, '"assetId": "7', '"assetId": "8')
		expect(edited == bytes):toBe(false)
		w.disk[path] = edited
		local changed = Delivery.reconcile(w.config)
		expect(changed.status):toBe "stop"
		expect(rowOf(changed, KEY).reason):toBe "unreadable"
		expect(rowOf(changed, KEY).detail):toContain "changed after it was written"
		expect(rowOf(changed, "whole").reason):toBe "ambiguous"

		w.disk[path] = bytes
		local middle = ("%s/%s.2.json"):format(ROOT, KEY)
		local held = w.disk[middle]
		w.disk[middle] = nil
		for _, journal in { w.journal, Store.files(w.host) } do
			local config = table.clone(w.config)
			config.store = journal
			expect(Delivery.upload(config, upload(BYTES)).reason):toBe "unreadable"
			local gap = Delivery.reconcile(config)
			expect(rowOf(gap, KEY).detail):toContain "revision 2 of the record"
			expect(#gap.rows):toBe(2)
		end
		w.disk[middle] = held
		expect(Delivery.upload(w.config, upload(BYTES)).verdict):toBe "approved"
		expect(w.posts):toBe(1)
	end)

	it("reads a revision that another writer adds while the journal is listed", function()
		local w = world()
		w.journal.create(KEY, { attempt = "claim" })
		local pending = 1
		local other = Store.files {
			root = ROOT,
			json = JSON,
			fs = memoryFiles(w.disk, ROOT, function(call)
				if call == "list" and pending > 0 then
					pending -= 1
					w.journal.write(KEY, { attempt = "sent", revision = 2 })
				end
			end),
		}
		expect(assert(other.read(KEY)).attempt):toBe "sent"
		expect(pending):toBe(0)
	end)

	it("refuses a root that is empty, ends in a slash or does not exist", function()
		local w = world()
		for _, root in { "", "records/" } do
			local bad = table.clone(w.host)
			bad.root = root
			expect((Test.protectedCall(Store.files, bad))):toBe(false)
		end
		local absent = table.clone(w.host)
		absent.root = "elsewhere"
		local config = table.clone(w.config)
		config.store = Store.files(absent)
		local outcome = Delivery.upload(config, upload(BYTES))
		expect(outcome.reason):toBe "unreadable"
		expect(outcome.detail):toContain "the record directory elsewhere does not exist"
		expect(w.posts):toBe(0)
	end)

	it("names what replaced the functions of an earlier host", function()
		local built, reason = Test.protectedCall(Store.files, { root = ROOT, json = JSON, list = print, read = print })
		expect(built):toBe(false)
		expect(tostring(reason)):toContain "requires fs"
		expect(tostring(reason)):toContain "it replaces the functions list, read, write and create"
	end)

	it("leaves no temporary file and creates nothing when a write, a close or a link fails", function()
		for _, broken in { "write", "close", "link", "remove" } do
			local w = world()
			local base = memoryFiles(w.disk, ROOT)
			local function fail(): ()
				error("no space for " .. broken)
			end
			local config = table.clone(w.config)
			config.store = Store.files {
				root = ROOT,
				json = JSON,
				fs = {
					exists = base.exists,
					listDirectory = base.listDirectory,
					readFileToString = base.readFileToString,
					open = base.open,
					write = if broken == "write" then fail else base.write,
					close = if broken == "close" then fail else base.close,
					link = if broken == "link" then fail else base.link,
					remove = if broken == "remove" then fail else base.remove,
				},
			}
			local outcome = Delivery.upload(config, upload(BYTES))
			if broken == "remove" then
				expect(outcome.verdict):toBe "approved"
				expect(config.store.read(KEY) ~= nil):toBe(true)
				expect(assert(config.store.list)()):toEqual { KEY }
				continue
			end
			expect(outcome.reason):toBe "unrecorded"
			expect(outcome.detail):toContain("no space for " .. broken)
			expect(next(w.disk)):toBeNil()
			expect(w.posts):toBe(0)
		end
	end)

	it("refuses a write that does not follow the newest revision", function()
		local w = world()
		w.journal.create(KEY, { attempt = "sending" })
		local other = Store.files(w.host)
		local entered = false
		w.pause = function()
			if not entered and w.disk[ROOT .. "/" .. KEY .. ".json"] ~= nil then
				entered = true
				other.write(KEY, { attempt = "accepted", operation = "operations/1-a", revision = 2 })
			end
		end
		local late: Roblox.DeliveryRecord = { attempt = "unsent", revision = 2 }
		local written, reason = Test.protectedCall(w.journal.write, KEY, late)
		w.pause = nil
		expect(written):toBe(false)
		expect(tostring(reason)):toContain "another writer changed the record"
		expect(assert(w.journal.read(KEY)).attempt):toBe "accepted"
		for _, revision in { 1, 2, 4, 2.5 } do
			late.revision = revision
			expect((Test.protectedCall(w.journal.write, KEY, late))):toBe(false)
		end
		late.revision = nil
		local unnamed, why = Test.protectedCall(w.journal.write, KEY, late)
		expect(unnamed):toBe(false)
		expect(tostring(why)):toContain "must carry the revision"
		expect(w.disk[ROOT .. "/" .. KEY .. ".3.json"]):toBeNil()
	end)

	it("refuses a write that loses the race for its own file", function()
		local w = world()
		w.journal.create(KEY, { attempt = "sending" })
		local other = Store.files(w.host)
		w.pause = function(call)
			if call == "link" then
				w.pause = nil
				other.write(KEY, { attempt = "accepted", operation = "operations/1-a", revision = 2 })
			end
		end
		local written, reason = Test.protectedCall(w.journal.write, KEY, { attempt = "unsent", revision = 2 })
		expect(written):toBe(false)
		expect(tostring(reason)):toContain "another writer changed the record"
		expect(assert(w.journal.read(KEY)).attempt):toBe "accepted"
	end)

	it("refuses a revision that fills a gap below newer ones", function()
		local w = world()
		local other = Store.files(w.host)
		local path = ("%s/%s.2.json"):format(ROOT, KEY)
		w.journal.create(KEY, { attempt = "sending" })
		w.pause = function(call)
			if call == "link" then
				w.pause = nil
				other.write(KEY, { attempt = "accepted", operation = "operations/1-a", revision = 2 })
				other.write(KEY, { attempt = "accepted", assetId = "5", revision = 3 })
				w.disk[path] = nil
			end
		end
		local written, reason = Test.protectedCall(w.journal.write, KEY, { attempt = "unsent", revision = 2 })
		expect(written):toBe(false)
		expect(tostring(reason)):toContain "another writer changed the record"
		expect(assert(w.journal.read(KEY)).assetId):toBe "5"
	end)

	it("sends nothing when the first revision was lost while another process uploaded", function()
		local w = world()
		local path = ROOT .. "/" .. KEY .. ".json"
		w.pause = function(call)
			if call == "link" then
				w.pause = nil
				local other = table.clone(w.config)
				other.store = Store.files(w.host)
				expect(Delivery.upload(other, upload(BYTES)).verdict):toBe "approved"
				w.disk[path] = nil
			end
		end
		local late = Delivery.upload(w.config, upload(BYTES))
		expect({ late.verdict, late.reason }):toEqual { "stop", "concurrent" }
		expect(w.posts):toBe(1)
		for _, config in { w.config, restart(w) } do
			local again = Delivery.upload(config, upload(BYTES))
			expect({ again.verdict, again.assetId }):toEqual { "approved", "70001" }
			expect(Delivery.reconcile(config).status):toBe "settled"
		end
		expect(w.posts):toBe(1)
	end)

	it("never treats a record as new after it lost its first revision or every file", function()
		for lost = 1, 2 do
			for _, fresh in { false, true } do
				local w = world()
				expect(Delivery.upload(w.config, upload(BYTES)).verdict):toBe "approved"
				local config = if fresh and lost == 1 then restart(w) else w.config
				for path in table.clone(w.disk) do
					if lost == 2 or path == ROOT .. "/" .. KEY .. ".json" then
						w.disk[path] = nil
					end
				end
				local again = Delivery.upload(config, upload(BYTES))
				expect(again.reason):toBe "unreadable"
				expect(again.detail):toContain "revision 1 of the record"
				expect((Test.protectedCall(config.store.create, KEY, { attempt = "sending" }))):toBe(false)
				expect(w.posts):toBe(1)
			end
		end
	end)

	it("keeps delivery records in real files", function()
		local root = "build/delivery-journal-spec"
		if fs.exists(root) then
			fs.removeDirectory(root, { recursive = true })
		end
		fs.createDirectory(root, { makeParents = true })
		local host: Roblox.DeliveryStoreHost = { root = root, json = JSON, fs = fs }
		local w = world()
		local config = table.clone(w.config)
		config.store = Store.files(host)
		expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
		local reopened = Store.files(host)
		expect(reopened.list()):toEqual { KEY }
		config.store = reopened
		expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
		expect(w.posts):toBe(1)
		expect(Delivery.reconcile(config).counts.approved):toBe(1)
		fs.removeDirectory(root, { recursive = true })
	end)
end)

describe("delivery recovery", function()
	local function crash(w: World, steps: number): boolean
		local flow = coroutine.create(function()
			Delivery.upload(w.config, upload(BYTES))
		end)
		w.pause = function()
			coroutine.yield()
		end
		for _ = 0, steps do
			assert(coroutine.resume(flow))
			if coroutine.status(flow) == "dead" then
				return false
			end
		end
		return true
	end

	local function recover(prepare: (World) -> (), expectedPosts: number)
		local steps = 0
		local seen: { [string]: number } = {}
		while true do
			local w = world()
			prepare(w)
			local stopped = crash(w, steps)
			local config = restart(w)
			local posts = w.posts
			local first = Delivery.reconcile(config)
			expect(w.posts):toBe(posts)
			for _, row in first.rows do
				seen[row.state] = (seen[row.state] or 0) + 1
				if row.state == "approved" then
					expect(#w.assets):toBe(1)
					expect(row.assetId):toBe(w.assets[1].assetId)
				end
			end
			if first.status == "stop" then
				expect(rowOf(first, KEY).state):toBe "unresolved"
				local blocked = Delivery.upload(config, upload(BYTES))
				expect(blocked.verdict):toBe "stop"
				expect(w.posts):toBe(posts)
				local second = Delivery.reconcile(config, { resolve = inventory(w) })
				if second.status ~= "settled" then
					error(("crash after %d steps: %s"):format(steps, second.reason))
				end
				expect(w.posts):toBe(posts)
			else
				expect(first.status):toBe "settled"
			end
			local final = Delivery.upload(config, upload(BYTES))
			if final.verdict ~= "approved" then
				error(("crash after %d steps: %s %s"):format(steps, final.reason, tostring(final.detail)))
			end
			if #w.assets ~= 1 then
				error(("crash after %d steps created %d assets"):format(steps, #w.assets))
			end
			expect(rowOf(Delivery.reconcile(config), KEY).state):toBe "approved"
			if not stopped then
				expect(w.posts):toBe(expectedPosts)
				break
			end
			steps += 1
		end
		expect(steps > 12):toBe(true)
		expect((seen.unresolved or 0) > 0 and (seen.approved or 0) > 0):toBe(true)
	end

	it("resumes after a crash at every step and creates one asset", function()
		recover(function() end, 1)
	end)

	it("resumes after a crash at every step of a retry", function()
		recover(function(w)
			w.answer = only("POST", 429, "", 1)
			expect(Delivery.upload(w.config, upload(BYTES)).reason):toBe "rate_limited"
		end, 2)
	end)

	it("sends nothing after the last revisions were taken out of the journal", function()
		for removed = 1, 5 do
			local w = world()
			w.answer = only("POST", 429, "", 1)
			expect(Delivery.upload(w.config, upload(BYTES)).reason):toBe "rate_limited"
			w.answer = nil
			expect(Delivery.upload(w.config, upload(BYTES)).verdict):toBe "approved"
			local last = 1
			while w.disk[("%s/%s.%d.json"):format(ROOT, KEY, last + 1)] ~= nil do
				last += 1
			end
			for revision = math.max(last - removed + 1, 2), last do
				w.disk[("%s/%s.%d.json"):format(ROOT, KEY, revision)] = nil
			end
			local config = restart(w)
			local again = Delivery.upload(config, upload(BYTES))
			expect(again.verdict == "approved" or again.verdict == "stop"):toBe(true)
			expect(w.posts):toBe(2)
			expect(Delivery.reconcile(config, { resolve = inventory(w) }).status):toBe "settled"
			expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
			expect(#w.assets):toBe(1)
		end
	end)

	local function plain(): Roblox.DeliveryStore
		local records: { [string]: Roblox.DeliveryRecord } = {}
		return {
			read = function(key)
				return records[key]
			end,
			create = function(key, record)
				if records[key] ~= nil then
					return false
				end
				records[key] = record
				return true
			end,
			write = function(key, record)
				records[key] = record
			end,
		}
	end

	it("creates one asset when two flows upload the same bytes at once", function()
		local seed = 11
		local function draw(limit: number): number
			seed = (seed * 48271) % 2147483647
			return seed % limit
		end
		local reasons: { [string]: number } = {}
		for round = 1, 240 do
			local w = world()
			local simple = round % 2 == 0
			if simple then
				w.config.store = plain()
			end
			if round % 4 < 2 then
				w.answer = only("POST", 429, "", 1)
				expect(Delivery.upload(w.config, upload(BYTES)).retry):toBe "safe"
			end
			local results: { Roblox.DeliveryResult } = {}
			local flows: { thread } = {}
			for _ = 1, 2 do
				table.insert(
					flows,
					coroutine.create(function()
						local config = table.clone(w.config)
						config.authorize = function(): (Roblox.DeliveryAuthority?, string?)
							coroutine.yield()
							local evidence: Roblox.DeliveryAuthority = {}
							return evidence, nil
						end
						table.insert(results, Delivery.upload(config, upload(BYTES)))
					end)
				)
			end
			w.pause = interleave
			while #results < 2 do
				local flow = flows[1 + draw(2)]
				if coroutine.status(flow) ~= "dead" then
					assert(coroutine.resume(flow))
				end
			end
			w.pause = nil
			if #w.assets ~= 1 then
				error(("round %d created %d assets"):format(round, #w.assets))
			end
			for _, result in results do
				reasons[result.reason] = (reasons[result.reason] or 0) + 1
			end
			expect(Delivery.upload(w.config, upload(BYTES)).verdict):toBe "approved"
			expect(#w.assets):toBe(1)
		end
		expect((reasons.concurrent or 0) > 0):toBe(true)
		expect((reasons.approved or 0) >= 240):toBe(true)
	end)

	local function newest(w: World, store: Roblox.DeliveryStore): Roblox.DeliveryRecord
		local record = store.read(KEY)
		if record == nil then
			error(("the journal lost the record of %d assets"):format(#w.assets))
		end
		return record
	end

	local function held(record: Roblox.DeliveryRecord): { [string]: boolean }
		local names: { [string]: boolean } = {}
		names[record.assetId or record.operation or "none"] = true
		for _, duplicate in record.duplicates or {} do
			names[duplicate.assetId or duplicate.operation or "none"] = true
		end
		names.none = nil
		return names
	end

	local function count(names: { [string]: boolean }): number
		local total = 0
		for _ in names do
			total += 1
		end
		return total
	end

	it("records every asset when uploads, statements, reconciliation and a lost file interleave", function()
		local seed = 7
		local function draw(limit: number): number
			seed = (seed * 48271) % 2147483647
			return seed % limit
		end
		local seen: { [string]: number } = {}
		local function saw(name: string)
			seen[name] = (seen[name] or 0) + 1
		end
		for round = 1, 900 do
			local w = world()
			local losing = round % 3 == 0
			if round % 4 < 2 then
				w.answer = only("POST", 429, "", 1 + draw(2))
			end
			local uploads: { Roblox.DeliveryResult } = {}
			local flows: { thread } = {}
			local function actor(run: (config: Roblox.DeliveryConfig, journal: Roblox.DeliveryJournal) -> ())
				local journal = if draw(2) == 0 then w.journal else Store.files(w.host)
				local config = table.clone(w.config)
				config.store = journal
				table.insert(
					flows,
					coroutine.create(function()
						coroutine.yield()
						run(config, journal)
					end)
				)
			end
			for index = 1, 2 + draw(3) do
				actor(function(config)
					for _ = 1, if index > 1 then draw(60) else 0 do
						coroutine.yield()
					end
					table.insert(uploads, Delivery.upload(config, upload(BYTES)))
				end)
			end
			actor(function(config, journal)
				for _ = 1, draw(30) do
					coroutine.yield()
				end
				local readable, known = pcall(journal.read, KEY)
				if readable and known ~= nil then
					local reference = assert(inventory(w)(KEY, known))
					coroutine.yield()
					saw("attach " .. Delivery.attach(config, KEY, reference).reason)
				end
			end)
			actor(function(config)
				for _ = 1, draw(30) do
					coroutine.yield()
				end
				saw("reconcile " .. Delivery.reconcile(config, { resolve = inventory(w) }).status)
			end)
			local lost: { [string]: string } = {}
			if losing then
				actor(function()
					for _ = 1, draw(30) do
						coroutine.yield()
					end
					local paths: { string } = {}
					for path in w.disk do
						if string.find(path, "%.json$") ~= nil and string.find(path, "_retry_", 1, true) == nil then
							table.insert(paths, path)
						end
					end
					if #paths > 0 then
						table.sort(paths)
						local path = paths[1 + draw(#paths)]
						lost[path] = w.disk[path]
						w.disk[path] = nil
						saw "lost"
					end
				end)
			end
			w.pause = function(call)
				interleave(call)
				if call == "send" then
					for _ = 1, draw(16) do
						coroutine.yield()
					end
				end
			end
			while #flows > 0 do
				local index = 1 + draw(#flows)
				local flow = flows[index]
				if coroutine.status(flow) == "dead" then
					table.remove(flows, index)
				else
					assert(coroutine.resume(flow))
				end
			end
			w.pause = nil
			w.answer = nil
			for path, bytes in lost do
				w.disk[path] = w.disk[path] or bytes
			end
			local config = restart(w)
			local reported: { [string]: boolean } = {}
			for _, outcome in uploads do
				saw("upload " .. outcome.reason)
				local operation = outcome.operation
				if losing and outcome.reason == "unrecorded" and operation ~= nil then
					local attached = Delivery.attach(config, KEY, { operation = operation })
					if attached.reason == "invalid" then
						expect(attached.detail):toContain "the record already holds"
						reported[operation] = true
					end
				end
			end
			local result = Delivery.reconcile(config, { resolve = inventory(w) })
			local record = newest(w, w.journal)
			local names = held(record)
			for _, asset in w.assets do
				names[asset.assetId] = names[asset.assetId] or reported[asset.operation]
			end
			for _, asset in w.assets do
				if not names[asset.assetId] then
					error(("round %d: nothing names asset %s"):format(round, asset.assetId))
				end
			end
			if count(names) ~= #w.assets then
				error(("round %d: %d assets, %d named"):format(round, #w.assets, count(names)))
			end
			if #w.assets == 0 then
				expect(result.status):toBe "settled"
				expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
			elseif record.duplicates == nil then
				expect(rowOf(result, KEY).state):toBe "approved"
				expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
			else
				saw "duplicate"
				expect(result.status):toBe "stop"
				local row = rowOf(result, KEY)
				expect(row.reason):toBe "duplicate"
				local again = Delivery.upload(config, upload(BYTES))
				expect(again.reason):toBe "duplicate"
				for assetId in held(record) do
					expect(row.detail):toContain(assetId)
					expect(again.detail):toContain(assetId)
				end
				expect(Delivery.reconcile({
					creator = GROUP,
					store = w.journal,
				}).status):toBe "stop"
				local kept = w.assets[#w.assets].assetId
				if held(record)[kept] then
					expect(Delivery.attach(config, KEY, { assetId = kept }).verdict):toBe "approved"
					expect(rowOf(Delivery.reconcile(config), KEY).assetId):toBe(kept)
					expect(Delivery.upload(config, upload(BYTES)).assetId):toBe(kept)
					expect(held(newest(w, w.journal))):toEqual(held(record))
				end
			end
		end
		for _, name in
			{
				"duplicate",
				"lost",
				"upload duplicate",
				"upload approved",
				"upload concurrent",
				"upload unreadable",
				"attach unsent",
				"attach approved",
				"attach concurrent",
				"reconcile stop",
				"reconcile settled",
			}
		do
			if seen[name] == nil then
				error("no round reached " .. name)
			end
		end
	end)

	it("records its asset again when a lost file let another process reopen the record", function()
		local w = world()
		local path = ("%s/%s.2.json"):format(ROOT, KEY)
		w.answer = function(method: string, count: number): Roblox.DeliveryReply?
			if method == "GET" and count == 1 then
				w.disk[path] = nil
				local other = table.clone(w.config)
				other.store = Store.files(w.host)
				expect(Delivery.attach(other, KEY, { absent = ABSENT }).reason):toBe "unsent"
			end
			return nil
		end
		local outcome = Delivery.upload(w.config, upload(BYTES))
		expect({ outcome.verdict, outcome.assetId }):toEqual { "approved", "70001" }
		expect(assert(w.journal.read(KEY)).assetId):toBe "70001"
		expect(rowOf(Delivery.reconcile(restart(w)), KEY).state):toBe "approved"
		expect(Delivery.upload(w.config, upload(BYTES)).verdict):toBe "approved"
		expect(w.posts):toBe(1)
	end)

	local function started(w: World): thread
		local config = table.clone(w.config)
		config.store = Store.files(w.host)
		local flow = coroutine.create(function()
			return Delivery.upload(config, upload(BYTES))
		end)
		w.pause = function(call)
			if call == "receive" then
				coroutine.yield()
			end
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

	local function abandoned(w: World): Roblox.DeliveryConfig
		local first = started(w)
		local config = restart(w)
		expect(Delivery.attach(config, KEY, { absent = ABSENT }).reason):toBe "unsent"
		started(w)
		local outcome = finished(first)
		expect(outcome.reason):toBe "concurrent"
		expect(outcome.detail):toContain "asset 70001"
		return config
	end

	local function settled(w: World, config: Roblox.DeliveryConfig, assetId: string)
		local record = newest(w, w.journal)
		expect({ record.assetId, record.verdict }):toEqual { assetId, "approved" }
		local again = Delivery.upload(config, upload(BYTES))
		expect({ again.verdict, again.assetId }):toEqual { "approved", assetId }
		local result = Delivery.reconcile(config)
		expect(result.status):toBe "settled"
		expect(rowOf(result, KEY).assetId):toBe(assetId)
	end

	it("refuses an absent statement while the record names an operation or an asset", function()
		local references: { Roblox.DeliveryReference } =
			{ { operation = "operations/0001-0001" }, { assetId = "70001" } }
		for _, reference in references do
			local w = world()
			started(w)
			local config = restart(w)
			if reference.operation ~= nil then
				w.answer = only("GET", 200, '{ "done": false }')
			else
				w.assets[1].moderation = nil
			end
			expect(Delivery.attach(config, KEY, reference).reason):toBe "pending"
			local refused = Delivery.attach(config, KEY, { absent = ABSENT })
			expect(refused.reason):toBe "invalid"
			expect(refused.detail):toContain "the record already holds"
			expect(Delivery.upload(config, upload(BYTES)).reason):toBe "pending"
			w.answer = nil
			w.assets[1].moderation = "Approved"
			expect(Delivery.reconcile(config).status):toBe "settled"
			settled(w, config, "70001")
			expect(w.posts):toBe(1)
		end
	end)

	it("names the other upload when the attached operation failed", function()
		local w = world()
		local config = abandoned(w)
		w.assets[2].problem = { code = 3, message = "conversion broke" }
		local attached = Delivery.attach(config, KEY, { operation = "operations/0002-0001" })
		expect({ attached.verdict, attached.assetId }):toEqual { "approved", "70001" }
		expect(newest(w, w.journal).duplicates):toBeNil()
		settled(w, config, "70001")
		expect(w.posts):toBe(2)
	end)

	it("names the other upload when a recorded operation failed", function()
		local w = world()
		local first = started(w)
		local config = restart(w)
		Delivery.attach(config, KEY, { absent = ABSENT })
		w.answer = only("GET", 200, '{ "done": false }')
		expect(Delivery.upload(config, upload(BYTES)).reason):toBe "pending"
		expect(finished(first).reason):toBe "duplicate"
		w.answer = nil
		w.assets[2].problem = { code = 3, message = "conversion broke" }
		local again = Delivery.upload(config, upload(BYTES))
		expect({ again.verdict, again.assetId }):toEqual { "approved", "70001" }
		settled(w, config, "70001")
		expect(w.posts):toBe(2)
	end)

	it("goes on to the next upload when several operations failed", function()
		for _, attaching in { false, true } do
			local w = world()
			for index = 1, 3 do
				table.insert(w.assets, {
					bytes = BYTES,
					assetType = "Image",
					moderation = "Approved",
					operation = ("operations/%04x-0001"):format(index),
					assetId = tostring(70000 + index),
					problem = if index < 3 then { code = 3, message = "conversion broke" } else nil,
				})
			end
			local first = w.assets[1].operation
			w.journal.create(KEY, {
				attempt = if attaching then "sending" else "accepted",
				creator = GROUP,
				assetType = "Image",
				sha256 = KEY,
				operation = if attaching then nil else first,
				duplicates = { { operation = w.assets[2].operation }, { operation = w.assets[3].operation } },
			})
			if attaching then
				Delivery.attach(w.config, KEY, { operation = first })
			else
				w.answer = only("GET", 200, '{ "done": false }', 2)
				Delivery.upload(w.config, upload(BYTES))
			end
			settled(w, w.config, "70003")
			expect(w.posts):toBe(0)
		end
	end)

	it("names the other upload when the service refuses the later one", function()
		for _, status in { 400, 429 } do
			local w = world()
			local first = started(w)
			Delivery.attach(restart(w), KEY, { absent = ABSENT })
			w.answer = only("POST", status, "", 2)
			local later = started(w)
			expect(finished(first).reason):toBe "concurrent"
			local outcome = finished(later)
			expect({ outcome.verdict, outcome.assetId }):toEqual { "approved", "70001" }
			settled(w, restart(w), "70001")
			expect(w.posts):toBe(2)
		end
	end)

	it("names the other upload when a statement says that the later one created nothing", function()
		local w = world()
		local config = abandoned(w)
		local reopened = Delivery.attach(config, KEY, { absent = ABSENT })
		expect({ reopened.verdict, reopened.assetId }):toEqual { "approved", "70001" }
		settled(w, config, "70001")
		expect(w.posts):toBe(2)
	end)

	it("keeps an asset that was attached while a refused upload was still running", function()
		local w = world()
		w.answer = only("POST", 429, "")
		local late = started(w)
		w.answer = nil
		table.insert(w.assets, {
			bytes = BYTES,
			assetType = "Image",
			moderation = "Approved",
			operation = "operations/cccc-0001",
			assetId = "80001",
		})
		local config = restart(w)
		expect(Delivery.attach(config, KEY, { assetId = "80001" }).verdict):toBe "approved"
		local outcome = finished(late)
		expect({ outcome.reason, outcome.assetId }):toEqual { "concurrent", "80001" }
		settled(w, config, "80001")
	end)

	it("keeps the asset that a result named when the other upload has no outcome", function()
		local w = world()
		local config = abandoned(w)
		local kept = Delivery.attach(config, KEY, { assetId = "70001" })
		expect({ kept.verdict, kept.assetId, kept.operation }):toEqual { "approved", "70001", "operations/0001-0001" }
		expect(newest(w, w.journal).duplicates):toBeNil()
		settled(w, config, "70001")
	end)

	it("reports two assets when the later upload ends while the first one is read", function()
		local w = world()
		local first = started(w)
		Delivery.attach(restart(w), KEY, { absent = ABSENT })
		local later = started(w)
		local reads = 0
		w.answer = function(method: string): Roblox.DeliveryReply?
			if method == "GET" then
				reads += 1
				if reads == 1 then
					expect(finished(later).reason):toBe "duplicate"
				end
			end
			return nil
		end
		local outcome = finished(first)
		expect(outcome.reason):toBe "duplicate"
		expect(outcome.detail):toContain "asset 70001"
		expect(outcome.detail):toContain "asset 70002"
		expect(held(newest(w, w.journal))):toEqual { ["70001"] = true, ["70002"] = true }
	end)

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

	it("follows the choice between two assets that was made while the other one was read", function()
		local w = world()
		local first = started(w)
		local config = restart(w)
		Delivery.attach(config, KEY, { absent = ABSENT })
		local later = started(w)
		finished(first)
		expect(finished(later).reason):toBe "duplicate"
		expect(newest(w, w.journal).assetId):toBe "70002"
		during(w, function()
			expect(Delivery.attach(config, KEY, { assetId = "70001" }).verdict):toBe "approved"
		end)
		local late = Delivery.upload(restart(w), upload(BYTES))
		expect({ late.reason, late.assetId }):toEqual { "concurrent", "70001" }
		settled(w, config, "70001")
	end)

	it("never puts a failed operation back after another process sent the upload again", function()
		local w = world()
		w.answer = only("GET", 200, '{ "done": false }')
		expect(Delivery.upload(w.config, upload(BYTES)).reason):toBe "pending"
		w.assets[1].problem = { code = 3, message = "conversion broke" }
		local config = restart(w)
		during(w, function()
			expect(Delivery.upload(config, upload(BYTES)).reason):toBe "failed"
			expect(Delivery.attach(config, KEY, { absent = ABSENT }).reason):toBe "unsent"
			expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
		end)
		local late = Delivery.upload(restart(w), upload(BYTES))
		expect({ late.reason, late.assetId }):toEqual { "concurrent", "70002" }
		expect(newest(w, w.journal).duplicates):toBeNil()
		settled(w, config, "70002")
		expect(w.posts):toBe(2)
	end)

	it("never puts a wrong asset back after another process corrected it", function()
		local w = world()
		started(w)
		table.insert(w.assets, {
			bytes = "other",
			assetType = "Image",
			operation = "operations/cccc-0001",
			assetId = "80001",
		})
		local config = restart(w)
		expect(Delivery.attach(config, KEY, { assetId = "80001" }).reason):toBe "pending"
		during(w, function()
			expect(Delivery.attach(config, KEY, { assetId = "70001" }).verdict):toBe "approved"
		end)
		local late = Delivery.upload(restart(w), upload(BYTES))
		expect({ late.reason, late.assetId }):toEqual { "concurrent", "70001" }
		expect(newest(w, w.journal).duplicates):toBeNil()
		settled(w, config, "70001")
	end)

	it("keeps an operation without an asset open when another asset is chosen", function()
		local w = world()
		local first = started(w)
		local config = restart(w)
		Delivery.attach(config, KEY, { absent = ABSENT })
		w.assets[1].running = true
		expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
		expect(finished(first).reason):toBe "duplicate"
		local early = Delivery.attach(config, KEY, { assetId = "70002" })
		expect(early.reason):toBe "duplicate"
		expect(early.detail):toContain "operations/0001-0001"
		expect(Delivery.reconcile(config).status):toBe "stop"
		w.assets[1].running = nil
		expect(Delivery.upload(config, upload(BYTES)).detail):toContain "asset 70001"
		expect(Delivery.attach(config, KEY, { assetId = "70002" }).verdict):toBe "approved"
		expect(held(newest(w, w.journal))):toEqual { ["70001"] = true, ["70002"] = true }
		settled(w, config, "70002")
	end)

	it("settles every record when the service explains why an operation failed", function()
		local cases: { { reason: string, holds: string, details: { unknown }? } } = {
			{ reason = "failed", holds = "conversion broke" },
			{ reason = "rejected", holds = "MODERATED", details = { { reason = "MODERATED" } } },
		}
		for _, case in cases do
			local w = world()
			started(w)
			w.assets[1].problem = { code = 3, message = "conversion broke", details = case.details }
			local config = restart(w)
			local attached = Delivery.attach(config, KEY, { operation = "operations/0001-0001" })
			expect(attached.reason):toBe(case.reason)
			expect(attached.detail):toContain(case.holds)
			local result = Delivery.reconcile(config)
			expect(result.status):toBe "settled"
			expect(rowOf(result, KEY).state):toBe(case.reason)
		end
		local w = world()
		w.answer = only("GET", 200, '{ "done": true, "error": { "message": "broke", "details": [null, {}, null] } }')
		local outcome = Delivery.upload(w.config, upload(BYTES))
		expect(outcome.reason):toBe "failed"
		expect(outcome.detail):toContain "broke"
	end)

	it("keeps an operation that the service accepted when the record cannot be written", function()
		local w = world()
		local full = false
		local host = table.clone(w.host)
		host.fs = memoryFiles(w.disk, ROOT, function(call)
			if full and call == "write" then
				error "disk full"
			end
		end)
		w.answer = function(method: string): Roblox.DeliveryReply?
			full = method == "POST"
			return nil
		end
		local journal = Store.files(host)
		w.config.store = journal
		local outcome = Delivery.upload(w.config, upload(BYTES))
		expect(outcome.verdict):toBe "stop"
		expect(outcome.reason):toBe "unrecorded"
		expect(outcome.operation):toBe(w.assets[1].operation)
		expect(outcome.detail):toContain "disk full"
		full = false
		expect(Delivery.upload(w.config, upload(BYTES)).reason):toBe "ambiguous"
		local attached = Delivery.attach(w.config, KEY, { operation = outcome.operation })
		expect(attached.verdict):toBe "approved"
		expect(w.posts):toBe(1)
	end)

	it("sends nothing when the write-ahead record cannot be created", function()
		local w = world()
		local host = table.clone(w.host)
		host.fs = memoryFiles(w.disk, ROOT, function(call)
			if call == "open" then
				error "read-only volume"
			end
		end)
		w.config.store = Store.files(host)
		local outcome = Delivery.upload(w.config, upload(BYTES))
		expect({ outcome.verdict, outcome.reason, outcome.retry }):toEqual { "hold", "unrecorded", "safe" }
		expect(outcome.detail):toContain "read-only volume"
		expect(w.posts):toBe(0)
	end)

	it("sends nothing when the headers cannot be made", function()
		local w = world()
		w.config.headers = function(): { [string]: string }
			error "the key is locked"
		end
		expect((Test.protectedCall(Delivery.upload, w.config, upload(BYTES)))):toBe(false)
		expect(w.posts):toBe(0)
		expect(w.journal.read(KEY)):toBeNil()
	end)
end)

describe("delivery reconcile", function()
	local function deliver(w: World, bytes: string): string
		local value = upload(bytes)
		Delivery.upload(w.config, value)
		return assert(Delivery.key("png", sha256(bytes)))
	end

	it("reports each record once with the state that its evidence supports", function()
		local w = world()
		local approved = deliver(w, "one")
		w.answer = only("POST", 429, "")
		local unsent = deliver(w, "two")
		w.answer = only("POST", 403, "")
		local refused = deliver(w, "three")
		w.answer = only("POST", 502, "")
		local ambiguous = deliver(w, "four")
		w.answer = nil
		local rejected = deliver(w, "five")
		w.assets[2].moderation = "Rejected"
		deliver(w, "five")
		w.answer = only("GET", 200, '{ "done": false }')
		local pending = deliver(w, "six")

		local reads = w.reads
		local result = Delivery.reconcile(w.config)
		expect(result.status):toBe "stop"
		expect(result.reason):toContain(ambiguous)
		expect(#result.rows):toBe(6)
		expect(result.counts):toEqual {
			approved = 1,
			rejected = 1,
			failed = 1,
			unsent = 1,
			pending = 1,
			unresolved = 1,
		}
		expect(rowOf(result, approved).assetId):toBe "70001"
		expect(rowOf(result, unsent).state):toBe "unsent"
		expect(rowOf(result, refused).state):toBe "failed"
		expect(rowOf(result, rejected).state):toBe "rejected"
		expect(rowOf(result, pending).state):toBe "pending"
		expect(rowOf(result, ambiguous).reason):toBe "ambiguous"
		expect(w.reads - reads):toBe(1)

		w.answer = nil
		local resolved = Delivery.reconcile(w.config, { resolve = inventory(w) })
		expect(resolved.status):toBe "settled"
		expect(resolved.counts.approved):toBe(2)
		expect(resolved.counts.unsent):toBe(2)
		expect(rowOf(resolved, ambiguous).state):toBe "unsent"
	end)

	it("never calls an approval proven without its evidence", function()
		local w = world()
		local digest = sha256 "claimed"
		local function claim(): Roblox.DeliveryRecord
			return {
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
		end
		local cases: { { key: string, change: (Roblox.DeliveryRecord) -> () } } = {
			{
				key = digest,
				change = function(record)
					record.version = nil
				end,
			},
			{
				key = digest,
				change = function(record)
					record.moderation = nil
				end,
			},
			{
				key = digest,
				change = function(record)
					record.verdict = "hold"
				end,
			},
			{ key = sha256 "other", change = function() end },
			{
				key = digest,
				change = function(record)
					record.creator = { kind = "user", id = "9" }
				end,
			},
		}
		for _, case in cases do
			w = world()
			local record = claim()
			case.change(record)
			w.journal.create(case.key, record)
			local offline = table.clone(w.config)
			offline.send = nil
			expect(rowOf(Delivery.reconcile(offline), case.key).state ~= "approved"):toBe(true)
			local result = Delivery.reconcile(w.config)
			expect(rowOf(result, case.key).state):toBe "unresolved"
			expect(result.status):toBe "stop"
		end
		w = world()
		w.journal.create(digest, claim())
		w.config.send = nil
		expect(Delivery.reconcile(w.config).status):toBe "settled"
	end)

	it("stops reading at the first rate limit and finishes on the next run", function()
		local w = world()
		w.answer = only("GET", 200, '{ "done": false }')
		for _, bytes in { "one", "two", "three" } do
			deliver(w, bytes)
		end
		local reads = w.reads
		w.answer = only("GET", 429, "")
		local limited = Delivery.reconcile(w.config)
		expect(limited.status):toBe "hold"
		expect(w.reads - reads):toBe(1)
		expect(limited.counts.pending):toBe(3)
		expect(limited.rows[1].reason):toBe "rate_limited"
		expect(limited.rows[2].detail):toContain "not read, because an earlier read ended as rate_limited"
		w.answer = nil
		local waits: { number } = {}
		w.config.wait = function(seconds)
			table.insert(waits, seconds)
		end
		local settled = Delivery.reconcile(w.config, { spacing = 2 })
		expect(settled.status):toBe "settled"
		expect(settled.counts.approved):toBe(3)
		expect(waits):toEqual { 2, 2 }
	end)

	it("reports an unreadable record and keeps going", function()
		local w = world()
		local good = deliver(w, "one")
		w.disk[ROOT .. "/damaged.json"] = "{ torn"
		local result = Delivery.reconcile(w.config)
		expect(result.status):toBe "stop"
		expect(rowOf(result, "damaged").reason):toBe "unreadable"
		expect(rowOf(result, good).state):toBe "approved"
	end)

	it("keeps a wrong answer from resolve out of the record", function()
		local w = world()
		w.answer = only("POST", 502, "")
		local key = deliver(w, "one")
		w.answer = nil
		table.insert(w.assets, {
			bytes = "a model",
			assetType = "Model",
			moderation = "Approved",
			operation = "operations/bbbb-0001",
			assetId = "80001",
		})
		local answers: { Roblox.DeliveryReference } = {
			{ assetId = "80001" },
			{ operation = "operations/bbbb-0001" },
			{ assetId = "123" },
			{ assetId = "not an id" },
			{ absent = "no" },
		}
		for _, answer in answers do
			local result = Delivery.reconcile(w.config, {
				resolve = function()
					return answer
				end,
			})
			expect(rowOf(result, key).state):toBe "unresolved"
			expect(assert(w.journal.read(key)).attempt):toBe "sending"
		end
		local failed = Delivery.reconcile(w.config, {
			resolve = function()
				error "inventory offline"
			end,
		})
		expect(rowOf(failed, key).detail):toContain "inventory offline"
		expect(w.posts):toBe(1)
	end)

	it("refuses a journal without a listing and an unusable creator", function()
		local w = world()
		local offline = table.clone(w.config)
		offline.store = {
			read = w.journal.read,
			create = w.journal.create,
			write = w.journal.write,
			list = function(): { string }
				error "no such directory"
			end,
		}
		local unlisted = Delivery.reconcile(offline)
		expect(unlisted.status):toBe "stop"
		expect(unlisted.reason):toContain "no such directory"
		offline.store = { read = w.journal.read, create = w.journal.create, write = w.journal.write }
		local without = Delivery.reconcile(offline)
		expect(without.status):toBe "stop"
		expect(without.reason):toContain "config.store must have list"
		expect(Delivery.reconcile(w.config).status):toBe "settled"
		for _, id in { "abc", "0", "" } do
			local config = table.clone(w.config)
			config.creator = { kind = "group", id = id }
			local unusable = Delivery.reconcile(config)
			expect(unusable.status):toBe "stop"
			expect(unusable.reason):toContain "numeric id"
		end
	end)
end)

return nil
