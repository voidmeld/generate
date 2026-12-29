--!strict

local json = require "@std/json"
local Lute = require "@verify/src/lute"
local Roblox = require "../../src/roblox"

local function encode(value: unknown): string return Lute.encode(value) end
local function decode(text: string): unknown return json.deserialize(text) end

local function answer(body: unknown, status: number?, headers: { [string]: unknown }?): Roblox.CloudResponse
	local code, text = status or 200, if type(body) == "string" then body else encode(body)
	return { ok = code == 200, status = code, body = text, headers = headers }
end

local function assetRecord(assetId: string, change: { [string]: unknown }?): { [string]: unknown }
	local record: { [string]: unknown } = {
		assetId = assetId,
		assetType = "Image",
		displayName = "fixture",
		state = "Active",
		revisionId = "1",
		moderationResult = { moderationState = "Approved" },
		creationContext = { creator = { groupId = "77" } },
	}
	for key, value in change or {} do
		record[key] = value
	end
	return record
end

return { encode = encode, decode = decode, answer = answer, assetRecord = assetRecord }
