--!strict

local json = require "@std/json"
local Generate = require "../../src/core"
local Roblox = require "../../src/roblox"
local Test = require "../harness"
local Wire = require "../../src/roblox/wire"
local memoryFiles = require "./memory-files"
local sha256 = require "./sha256"

type Config = Roblox.DeliveryConfig
type Record = Roblox.DeliveryRecord
type Reference = Roblox.DeliveryReference
type Reply = Roblox.DeliveryReply
type Asset = {
	bytes: string,
	operation: string,
	assetId: string,
	assetType: string,
	moderation: string?,
	running: boolean?,
	problem: { code: number, message: string }?,
}
export type Expected = { [string]: unknown }
export type Scripted = Reply | string
export type Answer = (method: string, count: number) -> Reply?
export type Rig = {
	config: Config,
	requests: { Roblox.DeliveryRequest },
	records: { [string]: Record },
	waits: { number },
	native: { creates: { string }, readbacks: number },
	push: ({ Scripted }) -> (),
}
export type World = {
	disk: { [string]: string },
	assets: { Asset },
	posts: number,
	reads: number,
	answer: Answer?,
	pause: ((call: string) -> ())?,
	host: Roblox.DeliveryStoreHost,
	config: Config,
	journal: Roblox.DeliveryJournal,
}

local expect, field, Delivery = Test.expect, Wire.field, Roblox.delivery
local SECRET, ROOT, NONE = "fixture-secret-value", "records", "(nothing)"
local BYTES = "\137PNG\r\n\26\n\0original bytes\255"
local DIGEST = sha256(BYTES)
local GROUP: Roblox.DeliveryCreator = { kind = "group", id = "1234567" }
local ABSENT: Reference = { absent = "the creator's inventory lists no asset made from these bytes" }
local JSON: Roblox.DeliveryJson = {
	encode = function(value: unknown): string return Generate.orderedJson.value(value) end,
	decode = json.deserialize,
}

local function http(status: number, body: string?): Reply return { status = status, body = body or "" } end
local function ok(body: unknown): Reply return http(200, JSON.encode(body)) end
local function assetReply(id: string, version: string, assetType: string, creator: unknown, state: string?): Reply
	return ok {
		assetId = id,
		revisionId = version,
		assetType = assetType,
		creationContext = { creator = creator },
		moderationResult = { moderationState = state },
	}
end

local Fixture = {
	SECRET = SECRET,
	NONE = NONE,
	ROOT = ROOT,
	BYTES = BYTES,
	DIGEST = DIGEST,
	GROUP = GROUP,
	ABSENT = ABSENT,
	JSON = JSON,
	RUNNING = '{ "done": false }',
	PROBLEM = { code = 3, message = "conversion broke" },
	http = http,
	ok = ok,
	created = ok { path = "operations/1234-abcd" },
	running = ok { done = false },
	done = ok { done = true, response = { assetId = "12345" } },
}

function Fixture.readback(assetType: string, creator: { groupId: string?, userId: string? }?, state: string?): Reply
	return assetReply("12345", "7", assetType, creator or { groupId = GROUP.id }, state or "Approved")
end

function Fixture.completed(asset: Reply?): { Scripted }
	return { Fixture.created, Fixture.done, asset or Fixture.readback "Image" }
end

function Fixture.envelope(body: string?): unknown
	return json.deserialize(assert(string.match(body or "", "application/json\r\n\r\n(.-)\r\n%-%-")))
end

function Fixture.upload(bytes: string?): Roblox.DeliveryUpload
	local given = bytes or BYTES
	return {
		label = "icons/fixture.png",
		bytes = given,
		name = "fixture",
		format = "png",
		review = { by = "reviewer", verdict = "complies", shows = "a plain fixture square", sha256 = sha256(given) },
	}
end

local function pick(actual: unknown, expected: Expected): Expected
	local seen: Expected = {}
	for name, wanted in expected do
		local found = field(actual, name)
		local inner = if type(wanted) == "table" and #wanted == 0 then Wire.object(wanted) else nil
		seen[name] = if inner then pick(found, inner) elseif found == nil then NONE else found
	end
	return seen
end

function Fixture.matches(actual: unknown, expected: Expected) expect(pick(actual, expected)):toEqual(expected) end

function Fixture.explains(subject: unknown, reason: string, ...: string)
	Fixture.matches(subject, { reason = reason })
	for _, text in { ... } do
		expect(field(subject, "detail")):toContain(text)
	end
end

function Fixture.refuses(says: string, call: unknown, ...: unknown)
	local passed, reason = Test.protectedCall(call, ...)
	expect(passed):toBe(false)
	expect(tostring(reason)):toContain(says)
end

function Fixture.store(records: { [string]: Record }): Roblox.DeliveryStore
	return {
		read = function(key) return records[key] end,
		create = function(key, record)
			if records[key] ~= nil then return false end
			records[key] = record
			return true
		end,
		write = function(key, record) records[key] = record end,
	}
end

local function configure(store: Roblox.DeliveryStore, send: (Roblox.DeliveryRequest) -> Reply): Config
	return {
		creator = GROUP,
		store = store,
		sha256 = sha256,
		json = JSON,
		headers = function() return { ["x-api-key"] = SECRET } end,
		send = send,
	}
end

function Fixture.rig(creator: Roblox.DeliveryCreator?, polls: number?): Rig
	local replies: { Scripted } = {}
	local requests: { Roblox.DeliveryRequest } = {}
	local records: { [string]: Record } = {}
	local waits: { number } = {}
	local clock = 0
	local config = configure(Fixture.store(records), function(sent)
		table.insert(requests, sent)
		expect(sent.headers["x-api-key"]):toBe(SECRET)
		local reply = table.remove(replies, 1)
		if reply == nil then error("no scripted reply for " .. sent.method .. " " .. sent.url) end
		if type(reply) == "string" then error(reply) end
		return reply
	end)
	config.creator, config.polls, config.interval = creator or GROUP, polls or 1, 30
	config.now = function() return clock end
	config.wait = function(seconds: number)
		table.insert(waits, seconds)
		clock += seconds
	end
	return {
		config = config,
		requests = requests,
		records = records,
		waits = waits,
		native = { creates = {}, readbacks = 0 },
		push = function(added) table.move(added, 1, #added, #replies + 1, replies) end,
	}
end

function Fixture.expectOutcome(r: Rig, key: string, outcome: unknown, expected: Expected)
	local seen = assert(Wire.object(outcome))
	local posts = 0
	for _, sent in r.requests do
		if sent.method == "POST" then
			posts += 1
		end
	end
	seen.requests, seen.posts = #r.requests, posts
	seen.creates, seen.readbacks, seen.saved = #r.native.creates, r.native.readbacks, r.records[key]
	expect(tostring(seen.detail)).never:toContain(SECRET)
	local says = expected.says
	if type(says) == "string" then
		expect(seen.detail):toContain(says)
		seen.says = says
	end
	Fixture.matches(seen, expected)
end

function Fixture.asset(bytes: string, operation: string, id: string, moderation: string?, assetType: string?): Asset
	return {
		bytes = bytes,
		operation = "operations/" .. operation,
		assetId = id,
		moderation = moderation,
		assetType = assetType or "Image",
	}
end

function Fixture.only(method: string, status: number, body: string, count: number?): Answer
	return function(asked: string, at: number): Reply?
		return if asked == method and (count or at) == at then http(status, body) else nil
	end
end

function Fixture.hostOver(disk: { [string]: string }, step: (call: string) -> ()): Roblox.DeliveryStoreHost
	return { root = ROOT, json = JSON, fs = memoryFiles(disk, ROOT, function(call) step(call) end) }
end

local function accept(w: World, body: string): Reply
	local bytes = assert(string.match(body, "Content%-Type: %a+/[%w%-]+\r\n\r\n([^{].-)\r\n%-%-"))
	local index, assetType = #w.assets + 1, tostring(field(Fixture.envelope(body), "assetType"))
	local made = Fixture.asset(bytes, ("%04x-0001"):format(index), tostring(70000 + index), "Approved", assetType)
	table.insert(w.assets, made)
	return ok { path = made.operation }
end

local function lookup(w: World, url: string): Reply
	for _, held in w.assets do
		if string.sub(url, -#held.operation) == held.operation then
			if held.running then return Fixture.running end
			if held.problem then return ok { done = true, error = held.problem } end
			return ok { done = true, response = { assetId = held.assetId } }
		elseif string.sub(url, -#held.assetId - 1) == "/" .. held.assetId then
			return assetReply(held.assetId, "1", held.assetType, { groupId = GROUP.id }, held.moderation)
		end
	end
	return http(404, "{}")
end

function Fixture.world(): World
	local w: World
	local function pause(call: string)
		local hook = w.pause
		if hook then hook(call) end
	end
	local function respond(request: Roblox.DeliveryRequest): Reply
		local posting, answer = request.method == "POST", w.answer
		if posting then
			w.posts += 1
		else
			w.reads += 1
		end
		local scripted = if answer then answer(request.method, if posting then w.posts else w.reads) else nil
		if scripted then return scripted end
		return if posting then accept(w, assert(request.body)) else lookup(w, request.url)
	end
	local disk: { [string]: string } = {}
	local host = Fixture.hostOver(disk, pause)
	local journal = Roblox.deliveryStore.files(host)
	local config = configure(journal, function(request)
		pause "send"
		local answered = respond(request)
		pause "receive"
		return answered
	end)
	local built: World =
		{ disk = disk, assets = {}, posts = 0, reads = 0, host = host, config = config, journal = journal }
	w = built
	return w
end

function Fixture.scenarios<Row>(name: string, posts: number, rows: { Row }, run: (w: World, row: Row) -> ())
	Test.it(name, function()
		for index, row in rows do
			local w = Fixture.world()
			local passed, reason = Test.protectedCall(run, w, row)
			if not passed then error(("row %d: %s"):format(index, tostring(reason)), 0) end
			expect({ row = index, posts = w.posts }):toEqual { row = index, posts = posts }
		end
	end)
end

function Fixture.scenario(name: string, posts: number, run: (w: World) -> ())
	Fixture.scenarios(name, posts, { true }, function(w) run(w) end)
end

function Fixture.using(w: World, store: Roblox.DeliveryStore?): Config
	local config = table.clone(w.config)
	config.store = store or Roblox.deliveryStore.files(w.host)
	return config
end

function Fixture.restart(w: World): Config
	w.pause = nil
	w.journal = Roblox.deliveryStore.files(w.host)
	return Fixture.using(w, w.journal)
end

function Fixture.inventory(w: World): (key: string, record: Record) -> Reference?
	return function(key)
		for _, held in w.assets do
			if Delivery.key("png", sha256(held.bytes)) == key then return { operation = held.operation } end
		end
		return ABSENT
	end
end

function Fixture.rowOf(result: Roblox.DeliveryReconcileResult, key: string?): Roblox.DeliveryReconcileRow
	for _, row in result.rows do
		if row.key == (key or DIGEST) then return row end
	end
	error("no row for " .. (key or DIGEST))
end

function Fixture.pathOf(revision: number, key: string?): string
	local stem = ROOT .. "/" .. (key or DIGEST)
	return if revision == 1 then stem .. ".json" else ("%s.%d.json"):format(stem, revision)
end

function Fixture.lastRevision(w: World): number
	local last = 1
	while w.disk[Fixture.pathOf(last + 1)] ~= nil do
		last += 1
	end
	return last
end

function Fixture.send(config: Config): Roblox.DeliveryResult return Delivery.upload(config, Fixture.upload()) end

function Fixture.attach(config: Config, reference: Reference): Roblox.DeliveryResult
	return Delivery.attach(config, DIGEST, reference)
end

function Fixture.reconciled(
	config: Config,
	status: string,
	options: Roblox.DeliveryReconcileOptions?
): Roblox.DeliveryReconcileResult
	local result = Delivery.reconcile(config, options)
	expect(result.status):toBe(status)
	return result
end

function Fixture.newest(w: World): Record
	local record = w.journal.read(DIGEST)
	if record == nil then error(("the journal lost the record of %d assets"):format(#w.assets)) end
	return record
end

function Fixture.held(record: Record): { [string]: boolean }
	local names: { [string]: boolean } = { [record.assetId or record.operation or "none"] = true }
	for _, duplicate in record.duplicates or {} do
		names[duplicate.assetId or duplicate.operation or "none"] = true
	end
	names.none = nil
	return names
end

return Fixture
