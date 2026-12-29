--!strict

local json = require "@std/json"
local Generate = require "../src/core"
local Roblox = require "../src/roblox"

local function address(id: number): string return "rbxassetid://" .. tostring(id) end

local disk: { [string]: string } = {
	["place.project.json"] = '{ "name": "example", "tree": { "$path": "src" } }',
	["src/shop.luau"] = table.concat({
		"-- the old sign was " .. address(1),
		"local SIGN = '" .. address(5001) .. "'",
		"return { sign = SIGN, counter = 'asset:example.counter', bellSoundId = 5002 }",
	}, "\n"),
	["src/data/prices.json"] = '{ "iconImageId": 5003 }',
}

local function below(folder: string, path: string): string?
	return if string.sub(path, 1, #folder + 1) == folder .. "/" then string.sub(path, #folder + 2) else nil
end

local snapshot = Roblox.projectSnapshot.capture("place.project.json", {}, nil, {
	read = function(path) return disk[path] end,
	exists = function(path)
		for known in disk do
			if known == path or below(path, known) then return true end
		end
		return false
	end,
	list = function(path)
		local types: { [string]: string } = {}
		for known in disk do
			local name, rest = string.match(below(path, known) or "", "^([^/]+)(.*)$")
			if name then types[name] = if rest == "" then "file" else "dir" end
		end
		if next(types) == nil then error("not a directory: " .. path) end
		local entries: { { read name: string, read type: string } } = {}
		for name, kind in types do
			table.insert(entries, { name = name, type = kind })
		end
		return entries
	end,
	decode = json.deserialize,
})

local scanned = Roblox.assetClosure.scan(snapshot.files)
assert(#scanned.assetIds == 3, "the commented address is not a reference")
assert(scanned.semanticIds[1] == "example.counter", "a semantic ID is found by its asset: prefix")

local resolved = Generate.needs.catalog({}, { ["example.counter"] = address(5004) })

local function fakeCloud(request: Roblox.CloudRequest): Roblox.CloudResponse
	local assetId = assert(string.match(request.url, "/(%d+)$"))
	local body = json.serialize {
		assetId = assetId,
		assetType = "Image",
		displayName = "example",
		state = "Active",
		revisionId = "1",
		moderationResult = { moderationState = if assetId == "5002" then "Reviewing" else "Approved" },
		creationContext = { creator = { groupId = "77" } },
	}
	return { ok = true, status = 200, body = body }
end

local granted: { [string]: boolean } = { ["5001"] = true, ["5002"] = true, ["5003"] = true }
local report = Roblox.assetClosure.run(snapshot, {
	readback = {
		owner = { creatorType = "Group", creatorId = "77" },
		send = fakeCloud,
		decode = json.deserialize,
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
})
assert(#report.assetIds == 4, "the resolved address of the semantic ID joins the closure")
assert(not report.closed, "one asset is still in review and one is not granted")
assert(report.open[1] == "moderation not approved: 5002: Reviewing", report.open[1])
assert(report.open[2] == "universe permission absent: 5004", report.open[2])

local files, reasons = #scanned.scanned, #report.open
print(`asset closure example: {#report.assetIds} assets from {files} files, {reasons} reasons it stays open`)
