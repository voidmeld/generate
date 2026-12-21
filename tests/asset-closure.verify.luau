--!strict
local Roblox = require "../src/roblox"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local Closure = Roblox.assetClosure
local URI = "rbxassetid://"
local FIXTURE_UNIVERSE = 4242
local OWNER: Roblox.AssetReadbackOwner = { creatorType = "Group", creatorId = "77" }

local function uri(id: number): string
	return URI .. string.format("%d", id)
end

local LUAU = table.concat({
	"--!strict",
	"-- a retired icon " .. uri(1),
	"local ICON = " .. '"' .. uri(1001) .. '"',
	"local SOUND_ID = 1002 --[[ was " .. uri(2) .. " ]]",
	"--[==[",
	"local OLD = " .. '"' .. uri(3) .. '"',
	"]==]",
	"local props = { MeshId = '1003', count = 12, [\"TextureId\"] = 1004, time = 123456789 }",
	"local web = 'https://www.roblox.com/asset/?id=1005' .. \"rbxthumb:" .. '//type=Asset&id=1006&w=150&h=150"',
	"local map = { 'asset:town.map', `asset:town.map`, \"asset:town.door-2\" }",
	"local built = " .. '"' .. URI .. '" .. tostring(id)',
	"local text = [[ " .. uri(1007) .. " -- not a comment ]]",
	"local same = " .. '"' .. uri(1001) .. " and " .. uri(1001) .. '"',
	"local big = { soundId = 99999999999999999999, modelId = 1.5, cageId = 0 }",
	"if assetId == 55 then end",
	'local head = "rbxthumb:' .. '//type=AvatarHeadShot&id=1008&w=150&h=150"',
	"local soundId: number = 1009",
	"local assetId = 1_010",
	"local model = InsertService:LoadAsset(1011)",
	"local wait = task.wait(5) + math.max(1012, 2)",
	"local typed: { modelId: number? } = { modelId = 1013 }",
	"loadAssets(3) preloadAssets(20, true) waitForAssets(10) assetCount(2) setAssetQuality(2) retryAsset(3, id)",
	"local function loadAsset(123) end function M.LoadAsset(124) end",
	"local hint = 'call LoadAsset(55)' .. [[ LoadAsset(56) ]]",
	"local a, b, c = M.LoadAssetAsync(1014), getAssetId(1015), M:LoadAsset( 1_016 )",
	"local padded = { imageId = 00000000000000001017 }",
}, "\n")

local JSON = '{\n  "imageId": 2001,\n  "label": "' .. uri(2002) .. '",\n  "meshId": "2003",\n  "count": 2004\n}'

local function files(): { [string]: string }
	return {
		["src/ui.luau"] = LUAU,
		["data/catalog.json"] = JSON,
		["models/sign.rbxmx"] = "<url>" .. uri(3001) .. "</url>",
		["notes/readme.md"] = "see " .. uri(4001),
	}
end

type Cloud = { options: Roblox.AssetReadbackOptions, read: { string } }

local function cloud(change: { [string]: { [string]: unknown } }?): Cloud
	local read: { string } = {}
	local records: { [string]: { [string]: unknown } } = {}
	local options: Roblox.AssetReadbackOptions = {
		owner = OWNER,
		send = function(request: Roblox.CloudRequest): Roblox.CloudResponse
			local assetId = assert(string.match(request.url, "/(%d+)$"))
			table.insert(read, assetId)
			local record: { [string]: unknown } = {
				assetId = assetId,
				assetType = "Image",
				displayName = "fixture",
				state = "Active",
				revisionId = "1",
				moderationResult = { moderationState = "Approved" },
				creationContext = { creator = { groupId = "77" } },
			}
			local changed = if change then change[assetId] else nil
			if changed then
				for key, value in changed do
					record[key] = value
				end
			end
			records[assetId] = record
			return { ok = true, status = 200, body = assetId }
		end,
		decode = function(body: string): unknown
			return records[body]
		end,
	}
	return { options = options, read = read }
end

describe("asset closure scan", function()
	it("finds literal addresses, content fields and semantic IDs outside comments", function()
		local found, computed, diagnostics = Closure.references("src/ui.luau", LUAU)
		expect(diagnostics):toEqual { "src/ui.luau:14: asset id out of range: 99999999999999999999" }
		local seen: { string } = {}
		for _, reference in found do
			table.insert(
				seen,
				("%d %s %s"):format(reference.line, reference.kind, reference.assetId or reference.semanticId or "")
			)
		end
		expect(seen):toEqual {
			"3 uri 1001",
			"4 field 1002",
			"8 field 1003",
			"8 field 1004",
			"9 uri 1005",
			"9 uri 1006",
			"10 semantic town.map",
			"10 semantic town.door-2",
			"12 uri 1007",
			"13 uri 1001",
			"17 field 1009",
			"18 field 1010",
			"19 call 1011",
			"21 field 1013",
			"25 call 1014",
			"25 call 1015",
			"25 call 1016",
			"26 field 1017",
		}
		expect(computed):toEqual { "src/ui.luau:11" }
		expect(found[1].text):toBe(uri(1001))
		expect(found[1].path):toBe "src/ui.luau"
	end)

	it("scans a file map by kind and reports sorted unique IDs", function()
		local scanned = Closure.scan(files())
		expect(scanned.assetIds):toEqual {
			"1001",
			"1002",
			"1003",
			"1004",
			"1005",
			"1006",
			"1007",
			"1009",
			"1010",
			"1011",
			"1013",
			"1014",
			"1015",
			"1016",
			"1017",
			"2001",
			"2002",
			"2003",
			"3001",
		}
		expect(scanned.semanticIds):toEqual { "town.door-2", "town.map" }
		expect(scanned.scanned):toEqual { "data/catalog.json", "models/sign.rbxmx", "src/ui.luau" }
		expect(scanned.skipped):toEqual { "notes/readme.md" }
		expect(scanned.computed):toEqual { "src/ui.luau:11" }
		expect(scanned.diagnostics):toEqual { "src/ui.luau:14: asset id out of range: 99999999999999999999" }
		expect(Closure.scan({ ["a.luau"] = "local x = " .. '"' .. uri(20) .. uri(100) .. '"' }).assetIds):toEqual {
			"20",
			"100",
		}
	end)

	it("lets the consumer choose the files and the fields that hold IDs", function()
		local scanned = Closure.scan(files(), {
			include = function(path)
				return path ~= "src/ui.luau"
			end,
			field = function(name)
				return name == "count"
			end,
		})
		local calls = Closure.scan({ ["a.luau"] = "fetch(77) LoadAsset(78)" }, {
			call = function(name)
				return name == "fetch"
			end,
		})
		expect(calls.assetIds):toEqual { "77" }
		expect(scanned.assetIds):toEqual { "2002", "2004", "3001" }
		expect(scanned.skipped):toEqual { "notes/readme.md", "src/ui.luau" }
		expect((Test.protectedCall(Closure.scan, "not files"))):toBe(false)
	end)
end)

describe("asset closure check", function()
	local SOURCE = "return { icon = '" .. uri(1001) .. "', map = 'asset:town.map', door = 'asset:town.door' }"

	it("closes when every referenced asset is owned, approved, resolved and held", function()
		local world = cloud()
		local report = Closure.run({ files = { ["src/ui.luau"] = SOURCE } }, {
			readback = world.options,
			resolved = { ["town.map"] = uri(1002), ["town.door"] = "1003" },
			universeId = "4242",
			holds = {
				source = "fixture-observer",
				read = function(_: string, ids: { string }): unknown
					local states: { [string]: string } = {}
					for _, id in ids do
						states[id] = "held"
					end
					return states
				end,
			},
		})
		expect(report.contract):toBe(Closure.CONTRACT)
		expect(report.closed):toBe(true)
		expect(report.open):toEqual {}
		expect(report.assetIds):toEqual { "1001", "1002", "1003" }
		expect(world.read):toEqual { "1001", "1002", "1003" }
		expect(assert(report.census).closed):toBe(true)
		expect(assert(report.census).dependencyCount):toBe(2)
		expect(assert(report.permissions).held):toEqual { "1001", "1002", "1003" }
		expect(report.coverage):toEqual { missing = {}, unused = {} }
		expect(report.scan.semanticIds):toEqual { "town.door", "town.map" }
	end)

	it("lists every reason a closure stays open", function()
		local world = cloud {
			["1001"] = { creationContext = { creator = { groupId = "88" } } },
			["1002"] = { moderationResult = { moderationState = "Rejected" } },
		}
		local source = SOURCE .. "\nlocal built = '" .. URI .. "' .. id\nlocal sign = 'asset:town.sign'"
		local report = Closure.run({ files = { ["src/ui.luau"] = source, ["m.rbxm"] = "plain" } }, {
			readback = world.options,
			resolved = { ["town.map"] = uri(1002), ["town.door"] = "store://door", ["town.well"] = uri(1009) },
			universeId = "4242",
			holds = {
				source = "fixture-observer",
				read = function(): unknown
					return { ["1001"] = "held", ["1002"] = "absent", ["5"] = "held" }
				end,
			},
		})
		expect(report.closed):toBe(false)
		expect(report.open):toEqual {
			"address without an asset id: town.door: store://door",
			"computed asset address at src/ui.luau:2",
			"foreign owner: 1001: Group 88",
			"moderation not approved: 1002: Rejected",
			"permission read: the permission read named an asset outside the request: 5",
			"scan diagnostic: m.rbxm: rbxm: missing binary signature",
			"universe permission absent: 1002",
			"unresolved semantic id: town.sign",
		}
		expect(report.coverage):toEqual { missing = { "town.sign" }, unused = { "town.well" } }
		expect(report.unverifiable):toEqual { "town.door: store://door" }
		expect(report.assetIds):toEqual { "1001", "1002" }
	end)

	it("stays open when nothing was scanned or no permission was checked", function()
		local world = cloud()
		local unchecked = Closure.run({ files = { ["src/ui.luau"] = "return '" .. uri(1001) .. "'" } }, {
			readback = world.options,
		})
		expect(unchecked.closed):toBe(false)
		expect(unchecked.open):toEqual { "universe permission not checked: no permission reader was supplied" }
		local empty = Closure.run({ files = { ["notes.md"] = "nothing" } }, { readback = world.options })
		expect(empty.closed):toBe(false)
		expect(empty.open):toEqual { "no file was scanned" }
	end)

	it("takes the universe as a number and refuses a bad one before any read", function()
		local world = cloud()
		local holds: Roblox.PermissionHoldsOptions = {
			source = "fixture-observer",
			read = function(): unknown
				return { ["1001"] = "held" }
			end,
		}
		local files = { files = { ["src/ui.luau"] = "return '" .. uri(1001) .. "'" } }
		local report = Closure.run(files, { readback = world.options, universeId = FIXTURE_UNIVERSE, holds = holds })
		expect(report.closed):toBe(true)
		expect(assert(report.permissions).universeId):toBe "4242"
		local reads = #world.read
		for _, universe in { "x", "042", 0 } do
			local options: Roblox.AssetClosureCheckOptions =
				{ readback = world.options, universeId = universe, holds = holds }
			expect((Test.protectedCall(Closure.run, files, options))):toBe(false)
		end
		local unread: Roblox.AssetClosureCheckOptions = { readback = world.options, universeId = "x" }
		expect((Test.protectedCall(Closure.run, files, unread))):toBe(false)
		local sourceless: { [string]: unknown } =
			{ readback = world.options, universeId = FIXTURE_UNIVERSE, holds = { read = print } }
		expect((Test.protectedCall(Closure.run, files, sourceless))):toBe(false)
		expect(#world.read):toBe(reads)
	end)

	it("reads nothing for a closure without assets and refuses a reader without a universe", function()
		local world = cloud()
		local report = Closure.check({ readback = world.options }, Closure.scan { ["a.luau"] = "return 1" })
		expect(report.closed):toBe(true)
		expect(report.census):toBeNil()
		expect(report.permissions):toBeNil()
		expect(#world.read):toBe(0)
		local unscoped: Roblox.AssetClosureCheckOptions = {
			readback = world.options,
			holds = {
				source = "fixture-observer",
				read = function(): unknown
					return {}
				end,
			},
		}
		expect((Test.protectedCall(Closure.check, unscoped, Closure.scan {}))):toBe(false)
		expect((Test.protectedCall(Closure.run, {}, { readback = world.options }))):toBe(false)
	end)
end)

return nil
