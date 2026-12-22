--!strict

local crypto = require "@lute/crypto"
local fs = require "@std/fs"
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"
local Test = require "./harness"
local field = require("../src/roblox/wire").field

local describe, it, expect = Test.describe, Test.it, Test.expect
local Delivery = Roblox.delivery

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

type Asset = { bytes: string, assetType: string, moderation: string, operation: string, assetId: string }
type Answer = (method: string, count: number) -> Roblox.DeliveryReply?
type World = {
	disk: { [string]: string },
	assets: { Asset },
	posts: number,
	reads: number,
	answer: Answer?,
	pause: (() -> ())?,
	host: Roblox.DeliveryFileHost,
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
	local function pause()
		local hook = w.pause
		if hook then
			hook()
		end
	end
	local host: Roblox.DeliveryFileHost = {
		root = ROOT,
		json = JSON,
		list = function(root)
			pause()
			local names: { string } = {}
			for path in disk do
				if string.sub(path, 1, #root + 1) == root .. "/" then
					table.insert(names, path)
				end
			end
			return names
		end,
		read = function(path)
			pause()
			return disk[path]
		end,
		create = function(path, bytes)
			pause()
			if disk[path] ~= nil then
				return false
			end
			disk[path] = bytes
			pause()
			return true
		end,
	}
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
				return {
					status = 200,
					body = JSON.encode { done = true, response = { assetId = asset.assetId } },
				}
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
	local journal = Delivery.fileStore(host)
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
				pause()
				local reply = respond(request)
				pause()
				return reply
			end,
		},
	}
	w = built
	return w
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
	w.journal = Delivery.fileStore(w.host)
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
		w.journal.write(KEY, { attempt = "accepted", creator = GROUP, operation = "operations/1-a" })
		w.journal.write(KEY, { attempt = "accepted", creator = GROUP, operation = "operations/1-a" })
		local paths: { string } = {}
		for path in w.disk do
			table.insert(paths, path)
		end
		table.sort(paths)
		expect(paths):toEqual { ROOT .. "/" .. KEY .. ".2.json", ROOT .. "/" .. KEY .. ".json" }
		expect(w.journal.read(KEY)):toEqual { attempt = "accepted", creator = GROUP, operation = "operations/1-a" }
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
		w.journal.write(KEY, { attempt = "accepted", operation = "operations/1-a", assetId = "5" })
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
		local changed = Delivery.reconcile(w.config, w.journal)
		expect(changed.status):toBe "stop"
		expect(rowOf(changed, KEY).reason):toBe "unreadable"
		expect(rowOf(changed, KEY).detail):toContain "changed after it was written"
		expect(rowOf(changed, "whole").reason):toBe "ambiguous"

		w.disk[path] = bytes
		local middle = ("%s/%s.2.json"):format(ROOT, KEY)
		local held = w.disk[middle]
		w.disk[middle] = nil
		for _, journal in { w.journal, Delivery.fileStore(w.host) } do
			local config = table.clone(w.config)
			config.store = journal
			expect(Delivery.upload(config, upload(BYTES)).reason):toBe "unreadable"
			local gap = Delivery.reconcile(config, journal)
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
		local host = table.clone(w.host)
		local pending = 1
		host.list = function(root)
			if pending > 0 then
				pending -= 1
				w.journal.write(KEY, { attempt = "sent" })
			end
			return w.host.list(root)
		end
		local other = Delivery.fileStore(host)
		expect(assert(other.read(KEY)).attempt):toBe "sent"
		expect(pending):toBe(0)
	end)

	it("refuses a host that cannot create a file exclusively", function()
		local w = world()
		local host = table.clone(w.host)
		host.create = function(path, bytes)
			w.disk[path] = bytes
			return true
		end
		local config = table.clone(w.config)
		config.store = Delivery.fileStore(host)
		local outcome = Delivery.upload(config, upload(BYTES))
		expect(outcome.reason):toBe "unrecorded"
		expect(outcome.detail):toContain "must return false when the file exists"
		expect(w.posts):toBe(0)
		for _, root in { "", "records/" } do
			local bad = table.clone(w.host)
			bad.root = root
			expect((Test.protectedCall(Delivery.fileStore, bad))):toBe(false)
		end
	end)

	it("keeps both changes when two writers append at once", function()
		local w = world()
		w.journal.create(KEY, { attempt = "sending" })
		local other = Delivery.fileStore(w.host)
		local entered = false
		w.pause = function()
			if not entered and w.disk[ROOT .. "/" .. KEY .. ".json"] ~= nil then
				entered = true
				other.write(KEY, { attempt = "accepted", operation = "operations/1-a" })
			end
		end
		w.journal.write(KEY, { attempt = "resolved", assetId = "5" })
		w.pause = nil
		expect(w.disk[ROOT .. "/" .. KEY .. ".3.json"] ~= nil):toBe(true)
		expect(assert(w.journal.read(KEY)).attempt):toBe "resolved"
	end)

	it("works on real files with a hard link as the exclusive create", function()
		local root = "build/delivery-journal-spec"
		if fs.exists(root) then
			fs.removeDirectory(root, { recursive = true })
		end
		fs.createDirectory(root, { makeParents = true })
		local host: Roblox.DeliveryFileHost = {
			root = root,
			json = JSON,
			list = function(at)
				local names: { string } = {}
				for _, entry in fs.listDirectory(at) do
					table.insert(names, entry.name)
				end
				return names
			end,
			read = function(path)
				return if fs.exists(path) then fs.readFileToString(path) else nil
			end,
			create = function(path, bytes)
				local pending = path .. ".tmp"
				fs.writeStringToFile(pending, bytes)
				local linked = pcall(fs.link, pending, path)
				fs.remove(pending)
				if not linked and not fs.exists(path) then
					error("could not create " .. path)
				end
				return linked
			end,
		}
		local w = world()
		local config = table.clone(w.config)
		config.store = Delivery.fileStore(host)
		expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
		local reopened = Delivery.fileStore(host)
		expect(reopened.list()):toEqual { KEY }
		config.store = reopened
		expect(Delivery.upload(config, upload(BYTES)).verdict):toBe "approved"
		expect(w.posts):toBe(1)
		expect(Delivery.reconcile(config, reopened).counts.approved):toBe(1)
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
			local first = Delivery.reconcile(config, w.journal)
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
				local second = Delivery.reconcile(config, w.journal, { resolve = inventory(w) })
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
			expect(rowOf(Delivery.reconcile(config, w.journal), KEY).state):toBe "approved"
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
			expect(Delivery.reconcile(config, w.journal, { resolve = inventory(w) }).status):toBe "settled"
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
			w.pause = function()
				coroutine.yield()
			end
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

	it("keeps an operation that the service accepted when the record cannot be written", function()
		local w = world()
		local full = false
		local host = table.clone(w.host)
		host.create = function(path, bytes)
			if full then
				error "disk full"
			end
			return w.host.create(path, bytes)
		end
		w.answer = function(method: string): Roblox.DeliveryReply?
			full = method == "POST"
			return nil
		end
		local journal = Delivery.fileStore(host)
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
		host.create = function(): boolean
			error "read-only volume"
		end
		w.config.store = Delivery.fileStore(host)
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

		local reads, logged = w.reads, 0
		local result = Delivery.reconcile(w.config, w.journal, {
			log = function()
				logged += 1
			end,
		})
		expect(result.status):toBe "stop"
		expect(result.reason):toContain(ambiguous)
		expect(#result.rows):toBe(6)
		expect(logged):toBe(6)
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
		local resolved = Delivery.reconcile(w.config, w.journal, { resolve = inventory(w) })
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
			expect(rowOf(Delivery.reconcile(offline, w.journal), case.key).state ~= "approved"):toBe(true)
			local result = Delivery.reconcile(w.config, w.journal)
			expect(rowOf(result, case.key).state):toBe "unresolved"
			expect(result.status):toBe "stop"
		end
		w = world()
		w.journal.create(digest, claim())
		w.config.send = nil
		expect(Delivery.reconcile(w.config, w.journal).status):toBe "settled"
	end)

	it("stops reading at the first rate limit and finishes on the next run", function()
		local w = world()
		w.answer = only("GET", 200, '{ "done": false }')
		for _, bytes in { "one", "two", "three" } do
			deliver(w, bytes)
		end
		local reads = w.reads
		w.answer = only("GET", 429, "")
		local limited = Delivery.reconcile(w.config, w.journal)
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
		local settled = Delivery.reconcile(w.config, w.journal, { spacing = 2 })
		expect(settled.status):toBe "settled"
		expect(settled.counts.approved):toBe(3)
		expect(waits):toEqual { 2, 2 }
	end)

	it("reports an unreadable record and keeps going", function()
		local w = world()
		local good = deliver(w, "one")
		w.disk[ROOT .. "/damaged.json"] = "{ torn"
		local result = Delivery.reconcile(w.config, w.journal)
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
			local result = Delivery.reconcile(w.config, w.journal, {
				resolve = function()
					return answer
				end,
			})
			expect(rowOf(result, key).state):toBe "unresolved"
			expect(assert(w.journal.read(key)).attempt):toBe "sending"
		end
		local failed = Delivery.reconcile(w.config, w.journal, {
			resolve = function()
				error "inventory offline"
			end,
		})
		expect(rowOf(failed, key).detail):toContain "inventory offline"
		expect(w.posts):toBe(1)
	end)

	it("refuses a journal without a listing and an unusable creator", function()
		local w = world()
		local partial = table.clone(w.journal)
		partial.list = function(): { string }
			error "no such directory"
		end
		local unlisted = Delivery.reconcile(w.config, partial)
		expect(unlisted.status):toBe "stop"
		expect(unlisted.reason):toContain "no such directory"
		expect(Delivery.reconcile(w.config, w.journal).status):toBe "settled"
		for _, id in { "abc", "0", "" } do
			local config = table.clone(w.config)
			config.creator = { kind = "group", id = id }
			local unusable = Delivery.reconcile(config, w.journal)
			expect(unusable.status):toBe "stop"
			expect(unusable.reason):toContain "numeric id"
		end
	end)
end)

return nil
