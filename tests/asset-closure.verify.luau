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

describe("asset closure numbers", function()
	local function read(path: string, source: string): { string }
		local out: { string } = {}
		local found, computed = Closure.references(path, source)
		for _, reference in found do
			table.insert(out, assert(reference.assetId or reference.semanticId))
		end
		for _, place in computed do
			table.insert(out, "computed " .. place)
		end
		return out
	end

	it("reads no asset ID from a decimal, exponent, hex number, hash, date or key", function()
		for _, value in
			{
				"0.4611330032348633",
				"4611330032348633.5",
				"12345678.",
				"1e15",
				"12345678e3",
				"1.5E+12",
				"0x4611330032",
				"0b1011",
				'"12345678abcdef"',
				'"12345678-9abc-4def-8123-456789abcdef"',
				'"2026-12-21T09:30:00Z"',
				'"12345678.25"',
				'"1234 5678"',
				'"123_456"',
				"-12345678",
			}
		do
			for _, name in { "assetId", "meshId", "texture_id", "modelId" } do
				expect(read("a.luau", ("local row = { %s = %s }"):format(name, value))):toEqual {}
				expect(read("a.luau", ('local row = { ["%s"] = %s }'):format(name, value))):toEqual {}
				expect(read("a.luau", ("local %s: number = %s"):format(name, value))):toEqual {}
				expect(read("a.json", ('{ "%s": %s }'):format(name, value))):toEqual {}
			end
			expect(read("a.luau", ("LoadAsset(%s)"):format(value))):toEqual {}
		end
		local table = "local M = { extents = { 0.4611330032348633, 1.9282467365264893 }, { 0.579271674156189 } }"
		expect(read("a.luau", table .. "\nlocal t = { assetKey = 1700000000, updated = 1766307600 }")):toEqual {}
		expect(read("a.json", '{ "extents": [0.4611330032348633, 1.9e10], "updatedAt": 1766307600 }')):toEqual {}
	end)

	it("reads the whole number beside such values", function()
		local mixed = "{ scale = 0.4611330032348633, meshId = 4611330032, size = 1e3, textureId = '77' }"
		expect(read("a.luau", mixed)):toEqual { "4611330032", "77" }
		expect(read("a.json", '{ "scale": 0.46113300, "meshId": 4611330032, "textureId": "77" }')):toEqual {
			"4611330032",
			"77",
		}
	end)

	it("reports an address whose number is assembled or malformed instead of reading part of it", function()
		for _, source in
			{
				"return '" .. URI .. "123abc'",
				"return '" .. URI .. "12.5'",
				"return `" .. URI .. "12{suffix}`",
				"return `" .. URI .. "{id}`",
				"return 'https://www.example.com/asset/?id=' .. id",
				"return `https://www.example.com/asset/?id={id}`",
				"return 'https://www.example.com/asset/?id=0b12'",
				"return '" .. "rbxthumb:" .. "//type=Asset&w=150&h=150&id=' .. id",
				"local assetId = 5 + offset",
				"local assetId = 12 .. suffix",
			}
		do
			expect(read("a.luau", source)):toEqual { "computed a.luau:1" }
		end
	end)

	it("finds the ID anywhere in a web address and past an escaped slash", function()
		local web = "https://www.example.com/asset/?version=2&id=81 https://www.example.com/asset/?version=1&amp;id=82"
		expect(read("a.rbxmx", web)):toEqual { "81", "82" }
		expect(read("a.json", '{ "icon": "rbxassetid:\\/\\/83" }')):toEqual { "83" }
	end)
end)

describe("asset closure syntax", function()
	local function read(source: string): { string }
		local out: { string } = {}
		for _, reference in (Closure.references("a.luau", source)) do
			table.insert(out, reference.line .. " " .. reference.kind .. " " .. reference.text)
		end
		return out
	end

	it("reads a call inside an interpolated string, at any depth", function()
		expect(read "return `made {LoadAsset(123)} now`"):toEqual { "1 call LoadAsset(123)" }
		expect(read "return `a {f { x = `b {LoadAsset(124)}` }} LoadAsset(9)`"):toEqual { "1 call LoadAsset(124)" }
		expect(read "return `{'}'}{LoadAsset(125)}`"):toEqual { "1 call LoadAsset(125)" }
		expect(read "return `\\{LoadAsset(9)}` .. `\\u{41}{LoadAsset(126)}`"):toEqual { "1 call LoadAsset(126)" }
		expect(read "return `{--[[ LoadAsset(9) } ]] LoadAsset(127)}` -- LoadAsset(9)"):toEqual {
			"1 call LoadAsset(127)",
		}
		expect(read "return `a {n} b`, 'LoadAsset(9)', [[LoadAsset(9)]], LoadAsset(128)"):toEqual {
			"1 call LoadAsset(128)",
		}
		expect(read "return `one\n{LoadAsset(\n\t129\n)}\n`, LoadAsset(130)"):toEqual {
			"2 call LoadAsset(129)",
			"5 call LoadAsset(130)",
		}
	end)

	it("does not let a nested string hide or expose what follows it", function()
		local comment = "local a = `{f(`x`)}` -- " .. uri(9) .. "\nlocal b = '" .. uri(131) .. "'"
		expect(read(comment)):toEqual { "2 uri " .. uri(131) }
		expect(read("local a = `{f('`')}` -- " .. uri(9))):toEqual {}
		expect(read "local unfinished = `{f("):toEqual {}
	end)
end)

describe("asset closure semantic IDs", function()
	it("reads an ID that contains a colon and every earlier form unchanged", function()
		local source = "return { 'asset:icon.panel:search', \"asset:town.door-2\", `asset:a_b.v1`, 'asset:9:x-1.y' }"
		local scanned = Closure.scan { ["a.luau"] = source, ["b.json"] = '{ "icon": "asset:icon.panel:off" }' }
		expect(scanned.semanticIds):toEqual { "9:x-1.y", "a_b.v1", "icon.panel:off", "icon.panel:search", "town.door-2" }
		expect(scanned.computed):toEqual {}
		expect(scanned.references[1].text):toBe "asset:icon.panel:search"
	end)

	it("reports an assembled or unreadable ID and ignores prose and a bare prefix", function()
		local source = table.concat({
			"local a = 'asset:' .. id",
			"local b = `asset:{id}`",
			"local c = `asset:icon.{id}`",
			"local d = 'asset:%s'",
			"local e = 'asset:icon:' .. id",
			"local f = 'asset:icons/search'",
			"if string.sub(id, 1, 6) == 'asset:' then print 'asset: missing' end",
			"asset:Destroy()",
		}, "\n")
		local found, computed = Closure.references("a.luau", source)
		expect(found):toEqual {}
		expect(computed):toEqual { "a.luau:1", "a.luau:2", "a.luau:3", "a.luau:4", "a.luau:5", "a.luau:6" }
	end)
end)

describe("asset closure files", function()
	it("reads the text formats a project can mount", function()
		local scanned = Closure.scan {
			["icons.toml"] = "imageId = 41\n\"soundId\" = 42\nname = 'asset:town.map'",
			["icons.yaml"] = "imageId: 43\ncreated: 2026-12-21\nmeshId: 2026-12-21\nmap: asset:town.bridge\n",
			["icons.csv"] = "key,address\nsign," .. uri(44) .. "\nmap,asset:town.sign,x",
			["note.txt"] = "see " .. uri(45) .. ".",
		}
		expect(scanned.assetIds):toEqual { "41", "42", "43", "44", "45" }
		expect(scanned.semanticIds):toEqual { "town.bridge", "town.map", "town.sign" }
		expect(#scanned.scanned):toBe(4)
	end)

	it("reads the whole numbers under a table heading that names an asset ID", function()
		local quoted = '\239\187\191key,"Icon Image ID",price,soundId\r\n'
			.. "sign,61,900001,\r\n"
			.. '"map, ""old""\nnorth","62",900002,63\r\n'
			.. "bell,6.4,900003,0x41"
		local scanned = Closure.scan {
			["a.csv"] = quoted,
			["b.tsv"] = "key\tmeshId\nhill\t64\nroad\t2026-12-21\n",
			["c.csv"] = "key;texture_id;note\nwall;65;asset:town.wall\n",
			["d.csv"] = "key,price\nsign,900004\n",
			["e.txt"] = "key,meshId\nsign,900005\n",
		}
		expect(scanned.assetIds):toEqual { "61", "62", "63", "64", "65" }
		expect(scanned.semanticIds):toEqual { "town.wall" }
		local second = scanned.references[2]
		expect({ second.path, second.text }):toEqual { "a.csv", "Icon Image ID = 62" }
		expect(second.line):toBe(4)
		local custom = Closure.scan({ ["d.csv"] = "key,price\nsign,900004\n" }, {
			field = function(name)
				return name == "price"
			end,
		})
		expect(custom.assetIds):toEqual { "900004" }
	end)

	it("gives the file filter the path and the bytes", function()
		local seen: { string } = {}
		local scanned = Closure.scan({ ["a.luau"] = "return " .. "1", ["b.luau"] = "return '" .. uri(51) .. "'" }, {
			include = function(path, bytes)
				table.insert(seen, path .. " " .. #bytes)
				return string.find(bytes, URI, 1, true) ~= nil
			end,
		})
		expect(seen):toEqual { "a.luau 8", "b.luau 24" }
		expect(scanned.assetIds):toEqual { "51" }
		expect(scanned.skipped):toEqual { "a.luau" }
	end)

	it("passes over large files without asset text and still lists them as scanned", function()
		local rows: { string } = {}
		for index = 1, 60000 do
			table.insert(
				rows,
				("\t{ %d, x = 0.4611330032348633, y = %d, name = 'row %d' },"):format(index, index, index)
			)
		end
		local bytes = "return {\n" .. table.concat(rows, "\n") .. "\n}"
		local scanned = Closure.scan { ["data/a.luau"] = bytes, ["data/b.luau"] = bytes, ["data/c.json"] = bytes }
		expect(scanned.scanned):toEqual { "data/a.luau", "data/b.luau", "data/c.json" }
		expect(scanned.assetIds):toEqual {}
		local custom = Closure.scan({ ["data/a.luau"] = "return { y = 71 }" }, {
			field = function(name)
				return name == "y"
			end,
		})
		expect(custom.assetIds):toEqual { "71" }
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

	it("reads a resolved address by the rules the scan uses", function()
		local world = cloud()
		local resolved: { [string]: string } = {
			["town.map"] = "https://www.example.test/asset?id=1002.5",
			["town.door"] = "HTTPS://www.example.test/Asset/?version=2&ID=1003",
		}
		local report = Closure.run({ files = { ["src/ui.luau"] = SOURCE } }, {
			readback = world.options,
			resolved = resolved,
		})
		expect(report.assetIds):toEqual { "1001", "1003" }
		expect(report.unverifiable):toEqual { "town.map: https://www.example.test/asset?id=1002.5" }
	end)

	it("names what the readback could not observe", function()
		local world = cloud()
		local options = world.options
		options.send = function(): Roblox.CloudResponse
			return { ok = false, status = 403, body = "" }
		end
		options.sendPublic = function(request: Roblox.CloudRequest): Roblox.CloudResponse
			return { ok = true, status = 200, body = assert(string.match(request.url, "/(%d+)/details$")) }
		end
		options.decode = function(body: string): unknown
			return { AssetId = tonumber(body), Creator = { CreatorType = "Group", CreatorTargetId = 77 } }
		end
		local report = Closure.run({ files = { ["a.luau"] = "local icon = '" .. uri(1001) .. "'" } }, {
			readback = options,
		})
		expect(report.unobserved):toEqual { "moderation: 1001" }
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
