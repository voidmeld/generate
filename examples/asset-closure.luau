--!strict

local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local PREFIX = "rbxassetid://"
local function address(id: number): string
	return PREFIX .. string.format("%d", id)
end

local disk: { [string]: string } = {
	["place.project.json"] = '{ "name": "example", "tree": { "$path": "src" } }',
	["src/shop.luau"] = table.concat({
		"-- the old sign was " .. address(1),
		"local SIGN = '" .. address(5001) .. "'",
		"return { sign = SIGN, counter = 'asset:example.counter', bellSoundId = 5002 }",
	}, "\n"),
	["src/data/prices.json"] = '{ "iconImageId": 5003 }',
}

local snapshot = Roblox.projectSnapshot.capture("place.project.json", {}, nil, {
	read = function(path)
		return disk[path]
	end,
	exists = function(path)
		for known in disk do
			if known == path or string.sub(known, 1, #path + 1) == path .. "/" then
				return true
			end
		end
		return false
	end,
	list = function(path)
		local entries: { { read name: string, read type: string } } = {}
		local seen: { [string]: boolean } = {}
		for known in disk do
			if string.sub(known, 1, #path + 1) == path .. "/" then
				local rest = string.sub(known, #path + 2)
				local name = string.match(rest, "^[^/]+") or rest
				if not seen[name] then
					seen[name] = true
					table.insert(entries, { name = name, type = if name == rest then "file" else "dir" })
				end
			end
		end
		if #entries == 0 then
			error("not a directory: " .. path)
		end
		return entries
	end,
	decode = json.deserialize,
})

local scanned = Roblox.assetClosure.scan(snapshot.files)
assert(#scanned.assetIds == 3, "the commented address is not a reference")
assert(scanned.semanticIds[1] == "example.counter", "a semantic ID is found by its asset: prefix")

local delivered = { ["example.counter"] = address(5004) }
local resolved = Generate.needs.catalog({}, delivered)

local records: { [string]: { [string]: unknown } } = {}
local function fakeCloud(request: Roblox.CloudRequest): Roblox.CloudResponse
	local assetId = assert(string.match(request.url, "/(%d+)$"))
	records[assetId] = {
		assetId = assetId,
		assetType = "Image",
		displayName = "example",
		state = "Active",
		revisionId = "1",
		moderationResult = { moderationState = if assetId == "5002" then "Reviewing" else "Approved" },
		creationContext = { creator = { groupId = "77" } },
	}
	return { ok = true, status = 200, body = assetId }
end

local granted: { [string]: boolean } = { ["5001"] = true, ["5002"] = true, ["5003"] = true }
local options: Roblox.AssetClosureCheckOptions = {
	readback = {
		owner = { creatorType = "Group", creatorId = "77" },
		send = fakeCloud,
		decode = function(body: string): unknown
			return records[body]
		end,
	},
	resolved = resolved,
	universeId = "4242",
	holds = {
		source = "example-observer",
		read = function(_: string, assetIds: { string }): unknown
			local states: { [string]: string } = {}
			for _, assetId in assetIds do
				states[assetId] = if granted[assetId] then "held" else "absent"
			end
			return states
		end,
	},
}

local report = Roblox.assetClosure.check(options, scanned)
assert(#report.assetIds == 4, "the resolved address of the semantic ID joins the closure")
assert(not report.closed, "one asset is still in review and one is not granted")
assert(report.open[1] == "moderation not approved: 5002: Reviewing", report.open[1])
assert(report.open[2] == "universe permission absent: 5004", report.open[2])

print(
	("asset closure example: %d assets from %d files, %d reasons it stays open"):format(
		#report.assetIds,
		#scanned.scanned,
		#report.open
	)
)
