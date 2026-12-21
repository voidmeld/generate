--!strict

local crypto = require "@lute/crypto"
local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local function sha256(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces: { string } = {}
	for index = 0, buffer.len(digest) - 1 do
		table.insert(pieces, string.format("%02x", buffer.readu8(digest, index)))
	end
	return table.concat(pieces)
end

local records: { [string]: Roblox.DeliveryRecord } = {}
local store: Roblox.DeliveryStore = {
	read = function(key)
		return records[key]
	end,
	create = function(key, record)
		if records[key] then
			return false
		end
		records[key] = record
		return true
	end,
	write = function(key, record)
		records[key] = record
	end,
}

local creator: Roblox.DeliveryCreator = { kind = "group", id = "1000001" }
local sent: { string } = {}
local purposes: { string } = {}

local function fakeCloud(request: Roblox.DeliveryRequest): Roblox.DeliveryReply
	table.insert(sent, request.method .. " " .. request.url)
	if request.method == "POST" then
		return { status = 200, body = json.serialize { path = "operations/0a1b-2c3d" } }
	elseif string.find(request.url, "operations/", 1, true) then
		return { status = 200, body = json.serialize { done = true, response = { assetId = "70001" } } }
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

local config: Roblox.DeliveryConfig = {
	creator = creator,
	store = store,
	sha256 = sha256,
	json = {
		encode = function(value: unknown): string
			return Generate.orderedJson.value(value)
		end,
		decode = json.deserialize,
	},
	headers = function(purpose)
		table.insert(purposes, purpose)
		return { ["x-api-key"] = "example-key-for-" .. purpose }
	end,
	send = fakeCloud,
	now = function()
		return 0
	end,
	wait = function() end,
	polls = 1,
	interval = 1,
}

local bytes = "\137PNG\r\n\26\n example image bytes"
local review: Roblox.DeliveryReview = {
	by = "example-reviewer",
	verdict = "complies",
	shows = "a wooden crate icon",
	sha256 = sha256(bytes),
}
local link: Roblox.DeliveryProvenance = {
	artifactId = "example.crate.v1",
	semanticId = "example.crate",
	sha256 = sha256(bytes),
	derivationFingerprint = Generate.fingerprint { artifactId = "example.crate.v1" },
}
local upload: Roblox.DeliveryUpload = {
	label = "art/crate.png",
	bytes = bytes,
	name = "example_crate",
	format = "png",
	review = review,
	provenance = link,
}

local unreviewed = Roblox.delivery.upload(config, {
	label = "art/crate.png",
	bytes = bytes,
	name = "example_crate",
	format = "png",
	review = { by = "example-reviewer", verdict = "complies", shows = "a crate", sha256 = sha256 "other bytes" },
})
assert(unreviewed.verdict == "stop" and unreviewed.reason == "unreviewed", "a review of other bytes sends nothing")
assert(#sent == 0, "a refused upload never reaches the transport")

local first = Roblox.delivery.upload(config, upload)
assert(first.verdict == "approved" and first.assetId == "70001", "the upload is approved after readback")
assert(purposes[1] == "create" and purposes[2] == "read", "the create and the reads ask for their own headers")
local key = assert(Roblox.delivery.key("png", sha256(bytes)))
assert(records[key].assetId == "70001", "the record under the bytes' digest keeps the asset")
assert(assert(records[key].provenance).artifactId == "example.crate.v1", "the record links back to its artifact")

local posts = 0
local again = Roblox.delivery.upload(config, upload)
for _, line in sent do
	if string.sub(line, 1, 4) == "POST" then
		posts += 1
	end
end
assert(again.verdict == "approved" and posts == 1, "a repeated call resumes from the record and never creates twice")

local created = 0
local nativeHost: Roblox.DeliveryNativeHost = {
	create = function(_, _, _)
		created += 1
		return { result = "Success", assetId = 70002 }
	end,
	readback = function(assetId)
		return { assetId = assetId, creator = creator, assetType = "Model", version = "1", moderation = "Approved" }
	end,
}
local nativeRequest: Roblox.DeliveryNativeRequest = {
	key = "example-model-1",
	object = {},
	kind = "Model",
	name = "example_model",
	review = { by = "example-reviewer", verdict = "complies", shows = "a crate model" },
}
local saved = Roblox.delivery.native.save(config, nativeHost, nativeRequest)
assert(saved.verdict == "approved" and saved.assetId == "70002", "the native object is saved and read back")
local resumed = Roblox.delivery.native.save(config, nativeHost, nativeRequest)
assert(resumed.verdict == "approved" and created == 1, "a repeated native save reads back and never creates twice")

local exported = Roblox.delivery.native.records(store, { "example-model-1", "example-model-2" })
assert(#exported.records == 1 and exported.missing[1] == "example-model-2", "records export as plain data")

print "roblox delivery example: one reviewed upload and one native save, each created once and resumed from its record"
