--!strict
local Roblox = require "../src/roblox"
local Briefs = require "./fixtures/briefs"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local expectFields = Briefs.expectFields

local Closure = Roblox.assetClosure
local URI = "rbxassetid://"
local FIXTURE_UNIVERSE = 4242
local OWNER: Roblox.AssetReadbackOwner = { creatorType = "Group", creatorId = "77" }

type Fields = { [string]: unknown }

local function uri(id: number): string return URI .. string.format("%d", id) end

describe("asset closure check", function()
	local SOURCE = "return { icon = '" .. uri(1001) .. "', map = 'asset:town.map', door = 'asset:town.door' }"
	local ICON = { files = { ["a.luau"] = "return '" .. uri(1001) .. "'" } }

	local function cloud(change: { [string]: Fields }?): (Roblox.AssetReadbackOptions, { string })
		local read: { string } = {}
		local changes: { [string]: Fields } = change or {}
		return {
			owner = OWNER,
			send = function(request: Roblox.CloudRequest): Roblox.CloudResponse
				local assetId = assert(string.match(request.url, "/(%d+)$"))
				table.insert(read, assetId)
				return { ok = true, status = 200, body = assetId }
			end,
			decode = function(assetId: string): unknown
				local record: Fields = {
					assetId = assetId,
					assetType = "Image",
					state = "Active",
					moderationResult = { moderationState = "Approved" },
					creationContext = { creator = { groupId = "77" } },
				}
				for key, value in changes[assetId] or {} do
					record[key] = value
				end
				return record
			end,
		},
			read
	end

	local function holds(states: { [string]: string }?): Roblox.PermissionHoldsOptions
		local function read(_: string, ids: { string }): unknown
			local held: { [string]: string } = {}
			for _, id in ids do
				held[id] = "held"
			end
			return states or held
		end
		return { source = "fixture-observer", read = read }
	end

	it("closes when every referenced asset is owned, approved, resolved and held", function()
		local options, read = cloud()
		local every = { "1001", "1002", "1003" }
		local report = Closure.run({ files = { ["src/ui.luau"] = SOURCE } }, {
			readback = options,
			resolved = { ["town.map"] = uri(1002), ["town.door"] = "1003" },
			universeId = "4242",
			holds = holds(),
		})
		expectFields(report, {
			contract = Closure.CONTRACT,
			closed = true,
			open = {},
			assetIds = every,
			coverage = { missing = {}, unused = {} },
		})
		expect(read):toEqual(every)
		expectFields(report.census, { closed = true, dependencyCount = 2 })
		expect(assert(report.permissions).held):toEqual(every)
		expect(report.scan.semanticIds):toEqual { "town.door", "town.map" }
	end)

	it("lists every reason a closure stays open", function()
		local source = SOURCE .. "\nlocal built = '" .. URI .. "' .. id\nlocal sign = 'asset:town.sign'"
		local report = Closure.run({ files = { ["src/ui.luau"] = source, ["m.rbxm"] = "plain" } }, {
			readback = cloud {
				["1001"] = { creationContext = { creator = { groupId = "88" } } },
				["1002"] = { moderationResult = { moderationState = "Rejected" } },
			},
			resolved = { ["town.map"] = uri(1002), ["town.door"] = "store://door", ["town.well"] = uri(1009) },
			universeId = "4242",
			holds = holds { ["1001"] = "held", ["1002"] = "absent", ["5"] = "held" },
		})
		expectFields(report, {
			closed = false,
			open = {
				"address without an asset id: town.door: store://door",
				"computed asset address at src/ui.luau:2",
				"foreign owner: 1001: Group 88",
				"moderation not approved: 1002: Rejected",
				"permission read: the permission read named an asset outside the request: 5",
				"scan diagnostic: m.rbxm: rbxm: missing binary signature",
				"universe permission absent: 1002",
				"unresolved semantic id: town.sign",
			},
			coverage = { missing = { "town.sign" }, unused = { "town.well" } },
			unverifiable = { "town.door: store://door" },
			assetIds = { "1001", "1002" },
		})
	end)

	it("reads a resolved address by the rules the scan uses", function()
		local fractional = "https://www.example.test/asset?id=1002.5"
		local report = Closure.run({ files = { ["src/ui.luau"] = SOURCE } }, {
			readback = cloud(),
			resolved = {
				["town.map"] = fractional,
				["town.door"] = "HTTPS://www.example.test/Asset/?version=2&ID=1003",
			},
		})
		expectFields(report, { assetIds = { "1001", "1003" }, unverifiable = { "town.map: " .. fractional } })
	end)

	it("names what the readback could not observe", function()
		local report = Closure.run(ICON, {
			readback = {
				owner = OWNER,
				send = function(): Roblox.CloudResponse return { ok = false, status = 403, body = "" } end,
				sendPublic = function(request: Roblox.CloudRequest): Roblox.CloudResponse
					return { ok = true, status = 200, body = assert(string.match(request.url, "/(%d+)/details$")) }
				end,
				decode = function(body: string): unknown
					return { AssetId = tonumber(body), Creator = { CreatorType = "Group", CreatorTargetId = 77 } }
				end,
			},
		})
		expect(assert(report.census).moderationUnobserved):toEqual { "1001" }
	end)

	it("stays open when nothing was scanned or no permission was checked", function()
		local options: Roblox.AssetClosureCheckOptions = { readback = cloud() }
		expectFields(Closure.run(ICON, options), {
			closed = false,
			open = { "universe permission not checked: no permission reader was supplied" },
		})
		local empty = Closure.run({ files = { ["notes.md"] = "nothing" } }, options)
		expectFields(empty, { closed = false, open = { "no file was scanned" } })
	end)

	it("takes the universe as a number and refuses a bad one before any read", function()
		local options, read = cloud()
		local held = holds { ["1001"] = "held" }
		local report = Closure.run(ICON, { readback = options, universeId = FIXTURE_UNIVERSE, holds = held })
		expect(report.closed):toBe(true)
		expect(assert(report.permissions).universeId):toBe "4242"
		local reads = #read
		local function refuses(universe: unknown, reader: unknown?)
			local checked = { readback = options, universeId = universe, holds = reader }
			expect((Test.protectedCall(Closure.run, ICON, checked))):toBe(false)
		end
		refuses("x", held)
		refuses("042", held)
		refuses(0, held)
		refuses "x"
		refuses(FIXTURE_UNIVERSE, { read = print })
		expect(#read):toBe(reads)
	end)

	it("stays open for an asset that is not active or whose record does not say", function()
		local function check(state: unknown, entry: string)
			local report = Closure.run(ICON, {
				readback = cloud { ["1001"] = { state = state } },
				universeId = "4242",
				holds = holds { ["1001"] = "held" },
			})
			expectFields(report, { closed = false, open = { "asset not active: " .. entry } })
			expect(assert(report.census).closed):toBe(false)
		end
		check("Archived", "1001: Archived")
		check(false, "1001: unknown")
	end)

	it("reads nothing for a closure without assets and refuses a reader without a universe", function()
		local options, read = cloud()
		local report = Closure.check({ readback = options }, Closure.scan { ["a.luau"] = "return 1" })
		expect(report.closed):toBe(true)
		expect(report.census):toBeNil()
		expect(report.permissions):toBeNil()
		expect(#read):toBe(0)
		local unscoped = { readback = options, holds = holds {} }
		expect((Test.protectedCall(Closure.check, unscoped, Closure.scan {}))):toBe(false)
		expect((Test.protectedCall(Closure.run, {}, { readback = options }))):toBe(false)
	end)
end)

return nil
