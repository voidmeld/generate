--!strict

local crypto = require "@lute/crypto"
local fs = require "@std/fs"
local json = require "@std/json"
local task = require "@std/task"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local ROOT = "build/example-deliveries"

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

local function createFile(path: string, bytes: string): boolean
	for attempt = 1, 100 do
		local pending = ("%s.%d.tmp"):format(path, attempt)
		local opened, file = pcall(fs.open, pending, "x")
		if opened then
			fs.write(file, bytes)
			fs.close(file)
			local linked = pcall(fs.link, pending, path)
			fs.remove(pending)
			if not linked and not fs.exists(path) then
				error("could not create " .. path)
			end
			return linked
		end
	end
	error("could not open a temporary file beside " .. path)
end

local codec: Roblox.DeliveryJson = {
	encode = function(value: unknown): string
		return Generate.orderedJson.value(value)
	end,
	decode = json.deserialize,
}
local host: Roblox.DeliveryFileHost = {
	root = ROOT,
	json = codec,
	list = function(root)
		local names: { string } = {}
		for _, entry in fs.listDirectory(root) do
			table.insert(names, entry.name)
		end
		return names
	end,
	read = function(path)
		return if fs.exists(path) then fs.readFileToString(path) else nil
	end,
	create = createFile,
}

if fs.exists(ROOT) then
	fs.removeDirectory(ROOT, { recursive = true })
end
fs.createDirectory(ROOT, { makeParents = true })

local creator: Roblox.DeliveryCreator = { kind = "group", id = "1000001" }
local held: { [string]: string } = {}
local posts, crash = 0, true
local function fakeCloud(request: Roblox.DeliveryRequest): Roblox.DeliveryReply
	if request.method == "POST" then
		posts += 1
		held["example_crate"] = "70001"
		if crash then
			coroutine.yield()
		end
		return { status = 200, body = json.serialize { path = "operations/0a1b-2c3d" } }
	end
	return {
		status = 200,
		body = json.serialize {
			assetId = "70001",
			revisionId = "1",
			assetType = "Image",
			creationContext = { creator = { groupId = creator.id } },
			moderationResult = { moderationState = "Approved" },
		},
	}
end

local function start(): (Roblox.DeliveryConfig, Roblox.DeliveryJournal)
	local journal = Roblox.delivery.fileStore(host)
	return {
		creator = creator,
		store = journal,
		sha256 = sha256,
		json = codec,
		headers = function()
			return { ["x-api-key"] = "example-key" }
		end,
		send = fakeCloud,
		now = function()
			return 0
		end,
		polls = 1,
	},
		journal
end

local bytes = "\137PNG\r\n\26\n example crate bytes"
local upload: Roblox.DeliveryUpload = {
	label = "art/crate.png",
	bytes = bytes,
	name = "example_crate",
	format = "png",
	review = { by = "example-reviewer", verdict = "complies", shows = "a wooden crate icon", sha256 = sha256(bytes) },
}

task.spawn(function()
	Roblox.delivery.upload((start()), upload)
end)
for _ = 1, 500 do
	if posts > 0 then
		break
	end
	task.wait(0.01)
end
assert(posts == 1, "the service took the file, and the first process died before the reply arrived")

crash = false
local config, journal = start()
local open = Roblox.delivery.reconcile(config, journal)
assert(open.status == "stop" and open.rows[1].state == "unresolved", "an unproven upload is never reported as done")
assert(Roblox.delivery.upload(config, upload).reason == "ambiguous", "a plain retry does not send the file again")
assert(posts == 1, "nothing was sent while the outcome was unknown")

local closed = Roblox.delivery.reconcile(config, journal, {
	resolve = function(_, record)
		local name = record.displayName
		local assetId = if name then held[name] else nil
		return if assetId then { assetId = assetId } else { absent = "the creator's inventory holds no such name" }
	end,
})
assert(closed.status == "settled" and closed.rows[1].state == "approved", closed.reason)
assert(closed.rows[1].assetId == "70001" and posts == 1, "the asset of the first process is adopted, not duplicated")

local fresh = Roblox.delivery.reconcile(start())
assert(fresh.counts.approved == 1 and posts == 1, "a later process reads the proof from the files alone")
fs.removeDirectory(ROOT, { recursive = true })

print(
	("delivery journal example: %d record settled as %s after a crash, %d create sent"):format(
		#closed.rows,
		closed.rows[1].state,
		posts
	)
)
