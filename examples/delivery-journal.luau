--!strict

local crypto = require "@lute/crypto"
local fs = require "@std/fs"
local json = require "@std/json"
local task = require "@std/task"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local ROOT = "build/example-deliveries"
local LISTING_DELAY = 3600

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

if fs.exists(ROOT) then
	fs.removeDirectory(ROOT, { recursive = true })
end
fs.createDirectory(ROOT, { makeParents = true })

local host: Roblox.DeliveryStoreHost = {
	root = ROOT,
	fs = fs,
	json = {
		encode = function(value: unknown): string
			return Generate.orderedJson.value(value)
		end,
		decode = json.deserialize,
	},
}

type Listed = { assetId: string, description: string, listedAt: number }
local creator: Roblox.DeliveryCreator = { kind = "group", id = "1000001" }
local inventory: { Listed } = {}
local clock, posts, crash = 10000, 0, true
local function fakeCloud(request: Roblox.DeliveryRequest): Roblox.DeliveryReply
	if request.method == "POST" then
		posts += 1
		local digest = string.match(assert(request.body), "sha256:%x+")
		table.insert(inventory, { assetId = "70001", description = assert(digest), listedAt = clock + 60 })
		if crash then
			coroutine.yield()
		end
		return { status = 200, body = host.json.encode { path = "operations/0a1b-2c3d" } }
	end
	return {
		status = 200,
		body = host.json.encode {
			assetId = "70001",
			revisionId = "1",
			assetType = "Image",
			creationContext = { creator = { groupId = creator.id } },
			moderationResult = { moderationState = "Approved" },
		},
	}
end

local function start(): Roblox.DeliveryConfig
	return {
		creator = creator,
		store = Roblox.deliveryStore.files(host),
		sha256 = sha256,
		json = host.json,
		headers = function()
			return { ["x-api-key"] = "example-key" }
		end,
		send = fakeCloud,
		now = function()
			return clock
		end,
	}
end

local function findUpload(_: string, record: Roblox.DeliveryRecord): Roblox.DeliveryReference?
	local digest, startedAt = record.sha256, record.startedAt
	if digest == nil or startedAt == nil then
		return nil
	end
	for _, asset in inventory do
		if asset.listedAt <= clock and asset.description == "sha256:" .. digest then
			return { assetId = asset.assetId }
		end
	end
	if clock < startedAt + LISTING_DELAY then
		return nil
	end
	return { absent = "no listed asset carries the digest, an hour after the only sender ended" }
end

local bytes = "\137PNG\r\n\26\n example crate bytes"
local digest = sha256(bytes)
local upload: Roblox.DeliveryUpload = {
	label = "art/crate.png",
	bytes = bytes,
	name = "example_crate",
	description = "sha256:" .. digest,
	format = "png",
	review = { by = "example-reviewer", verdict = "complies", shows = "a wooden crate icon", sha256 = digest },
}

task.spawn(function()
	Roblox.delivery.upload(start(), upload)
end)
for _ = 1, 500 do
	if posts > 0 then
		break
	end
	task.wait(0.01)
end
assert(posts == 1, "the service took the file, and the first process died before the reply arrived")
crash = false

local config = start()
local early = Roblox.delivery.reconcile(config, { resolve = findUpload })
assert(early.status == "stop" and early.rows[1].reason == "ambiguous", "an asset that is not listed yet is not absent")
assert(Roblox.delivery.upload(config, upload).reason == "ambiguous", "nothing is sent while the outcome is unknown")

clock += 120
local later = Roblox.delivery.reconcile(config, { resolve = findUpload })
assert(later.status == "settled" and later.rows[1].assetId == "70001", later.reason)

local fresh = Roblox.delivery.reconcile(start())
assert(fresh.counts.approved == 1 and posts == 1, "a later process reads the proof from the files alone")
fs.removeDirectory(ROOT, { recursive = true })

print(
	("delivery journal example: %d record settled as %s after a crash, %d create sent"):format(
		#later.rows,
		later.rows[1].state,
		posts
	)
)
