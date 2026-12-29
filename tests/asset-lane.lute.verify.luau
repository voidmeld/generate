--!strict

local Roblox = require "../src/roblox"
local Rbxm = require "../src/roblox/rbxm"
local Bytes = require "./fixtures/rbxm"
local Cloud = require "./fixtures/cloud-mock"
local Briefs = require "./fixtures/briefs"
local Test = require "./harness"

local describe, it, expect = Test.describe, Test.it, Test.expect
local expectFields = Briefs.expectFields
local Readback, Permission = Roblox.assetReadback, Roblox.permissionGrant
local answer = Cloud.answer

type Fields = { [string]: unknown }

describe("Roblox.assetReadback", function()
	local UNOBSERVABLE, SOURCES = Readback.UNOBSERVABLE, Readback.SOURCES

	local function reader(record: (assetId: string) -> Roblox.CloudResponse, details: Fields?)
		local read: { string } = {}
		local options: Roblox.AssetReadbackOptions = {
			decode = Cloud.decode,
			owner = { creatorType = "Group", creatorId = "4242" },
			send = function(request)
				local assetId = assert(string.match(request.url, "/(%d+)$"))
				table.insert(read, assetId)
				return record(assetId)
			end,
			sendPublic = function(request)
				table.insert(read, assert(string.match(request.url, "/(%d+/details)$")))
				return answer(details)
			end,
		}
		if details == nil then options.sendPublic = nil end
		return options, read
	end

	local function ownedBy(groupId: string): Fields return { creator = { groupId = groupId } } end

	local function model(assetId: string, change: Fields?): Fields
		local record: Fields = {
			assetId = assetId,
			assetType = "Model",
			state = "Active",
			moderationResult = { moderationState = "Approved" },
			creationContext = ownedBy "4242",
		}
		for key, value in change or {} do
			record[key] = value
		end
		return record
	end

	local CREATOR = { CreatorType = "Group", CreatorTargetId = 4242 }

	it("reads the declared creator out of the asset record", function()
		local options = reader(function(id) return answer(model(id, { displayName = "marker", revisionId = "1" })) end)
		expectFields(Readback.readback(options, "77"), {
			assetId = "77",
			ownedByDeclaredCreator = true,
			foreignOwnershipPossible = false,
			privacy = UNOBSERVABLE.privacy,
			source = SOURCES.record,
		})
	end)

	it("falls back to the public details read when the record refuses with 403", function()
		local details = { AssetId = 77, Name = "marker", AssetTypeId = 40, Creator = CREATOR }
		local options, read = reader(function() return answer("", 403) end, details)
		expectFields(Readback.readback(options, "77"), {
			source = SOURCES.details,
			assetType = "MeshPart",
			ownedByDeclaredCreator = true,
			moderationState = UNOBSERVABLE.moderation,
		})
		expect(read):toEqual { "77", "77/details" }
	end)

	it("paces consecutive reads through the injected clock and sleep", function()
		local slept: { number } = {}
		local options = reader(function() return answer("", 404) end)
		options.paced = true
		options.clock = function(): number return 0 end
		options.sleep = function(seconds) table.insert(slept, seconds) end
		Readback.readback(options, "77")
		Readback.readback(options, "78")
		expect(#slept):toBe(1)
		expect(slept[1] > 0):toBe(true)
	end)

	it("never defaults an unparsed record to a passing value", function()
		local record = Readback.readback((reader(function() return answer "not-a-table" end)), "77")
		expectFields(record, { moderationState = "unknown", ownedByDeclaredCreator = false })
		expect(record.diagnostic ~= ""):toBe(true)
	end)

	it("censuses exactly the ids it was handed", function()
		local options, read = reader(function(id)
			local groupId = if id == "9" then "1" else "4242"
			return answer(model(id, { creationContext = ownedBy(groupId) }))
		end)
		local census = Readback.census(options, "7", { "8", "8", "9" })
		expectFields(census, { dependencyCount = 2, closed = false })
		expect(#census.foreignOwned):toBe(1)
		expect(read):toEqual { "7", "8", "9" }
	end)

	it("closes a census only on what the service proved about each named asset", function()
		local function census(change: Fields, dependencies: { string }?)
			local options = reader(function(id)
				if id ~= "8" then return answer(model(id)) end
				if change.refused then return answer("", 403) end
				local record = model(id, change)
				if change.unnamed then record.assetId = nil end
				return answer(record)
			end, { AssetId = 8, AssetTypeId = 40, Creator = CREATOR })
			return Readback.census(options, "7", dependencies or { "8" })
		end
		local malformed = { "12x: the asset id is not a positive integer" }
		local unnamed = { "8: the record does not name its asset" }
		local mistaken = { "9: the record answered for 9 rather than 8" }
		expect(census({}).closed):toBe(true)
		expectFields(census { state = "Archived" }, { inactive = { "8: Archived" }, closed = false })
		expectFields(census({}, { "8", "12x" }), { unresolved = malformed, closed = false })
		expectFields(census { unnamed = true }, { unresolved = unnamed, closed = false })
		expect(census({ unnamed = true, path = "assets/8" }).closed):toBe(true)
		expect(census({ unnamed = true, path = "assets/9" }).unresolved):toEqual(mistaken)
		local public = census { refused = true }
		expectFields(public, { moderationUnobserved = { "8" }, closed = true })
		expect(public.dependencies[1].state):toBe(UNOBSERVABLE.state)
	end)

	it("still reads a dependency whose record the root answered with", function()
		local options, read = reader(function() return answer { assetId = "8", creationContext = ownedBy "4242" } end)
		expect(Readback.census(options, "7", { "8" }).closed):toBe(false)
		expect(read):toEqual { "7", "8" }
	end)
end)

describe("Roblox.permissionGrant subject authority", function()
	local DECISIONS, REASONS = Permission.DECISIONS, Permission.REASONS

	local function credential(operations: { string }): Fields
		return {
			decision = Permission.CREDENTIAL_DECISION,
			operation = "grant",
			nonce = "n",
			freezeCommit = "c",
			authorizedUserId = 5,
			permissionOperations = operations,
		}
	end

	local function authorize(value: Fields, routes: Fields, visibilities: { string }?): Fields
		local reads = 0
		local receipt, reason = Permission.subjectAuthority({
			decode = Cloud.decode,
			allowedVisibilities = visibilities,
			send = function(request)
				reads += 1
				for fragment, body in routes do
					if string.find(request.url, fragment, 1, true) ~= nil then return answer(body) end
				end
				return answer("", 404)
			end,
		}, value, "10", "4242")
		if receipt == nil then return { reason = reason, reads = reads } end
		local role = receipt.assignedRoles[1]
		return {
			reason = reason,
			reads = reads,
			decision = receipt.decision,
			membership = receipt.membership,
			role = if role then role.name else nil,
		}
	end

	local function universe(groupId: string, visibility: string): Fields
		return { path = "universes/10", group = "groups/" .. groupId, visibility = visibility }
	end

	local function memberRoutes(visibility: string): Fields
		local role = { path = "groups/4242/roles/r1", id = "r1", displayName = "Builder", rank = 10 }
		local membership = { path = "groups/4242/memberships/m1", user = "users/5", roles = { role.path } }
		return {
			["/universes/10"] = universe("4242", visibility),
			["/memberships"] = { groupMemberships = { membership } },
			["/roles"] = { groupRoles = { role } },
		}
	end

	local GRANTED =
		{ reason = "bound", reads = 3, decision = DECISIONS.bound, membership = "CURRENT", role = "Builder" }
	local FOREIGN = { reason = "universe ownership is not the required group", reads = 1 }

	local function refused(reason: string, reads: number): Fields
		return { reason = reason, reads = reads, decision = DECISIONS.refused, membership = "ABSENT" }
	end

	it("refuses malformed credential identity fields before reading authority", function()
		for _, name in { "decision", "operation", "nonce", "freezeCommit" } do
			local value = credential { "write" }
			value[name] = false
			expect(authorize(value, {})):toEqual { reason = "subject authority input is malformed", reads = 0 }
		end
	end)

	it(
		"refuses before any read when the credential scopes do not cover the write",
		function() expect(authorize(credential { "read" }, {})):toEqual(refused(REASONS.scopesUncovered, 0)) end
	)

	it(
		"binds a current membership to the authoritative role collection",
		function() expect(authorize(credential { "read", "write" }, memberRoutes "PRIVATE")):toEqual(GRANTED) end
	)

	it("refuses a universe that is not owned by the required group", function()
		local routes = { ["/universes/10"] = universe("1", "PRIVATE") }
		expect(authorize(credential { "write" }, routes)):toEqual(FOREIGN)
	end)

	it("refuses a public universe unless the caller allows public visibility", function()
		local value, routes = credential { "read", "write" }, memberRoutes "PUBLIC"
		expect(authorize(value, routes)):toEqual(FOREIGN)
		expect(authorize(value, routes, { "PRIVATE", "PUBLIC" })):toEqual(GRANTED)
	end)

	it("reports an absent membership as a refusal receipt rather than a fault", function()
		local routes = {
			["/universes/10"] = universe("4242", "PRIVATE"),
			["/memberships"] = { groupMemberships = {} },
		}
		expect(authorize(credential { "write" }, routes)):toEqual(refused(REASONS.membershipAbsent, 2))
	end)
end)

describe("Roblox.rbxm", function()
	local KINDS, property, texts, interleaved = Bytes.KINDS, Bytes.property, Bytes.texts, Bytes.interleaved
	local PREFIX = "rbxassetid" .. "://"
	local XML = '<roblox version="4"><Item/></roblox>'

	local function fixture(): string
		local surface = "SurfaceAppearance"
		local function slots(name: string, uri: string): string
			return property(name, KINDS.content, Bytes.contents({ 2, 0 }, { uri }) .. interleaved { 0, 0 })
		end
		return Bytes.model({ { name = surface, referents = { 0, 2 } }, { name = "Folder", referents = { 4 } } }, {
			property("Name", KINDS.text, texts { surface, surface }),
			property("TexturePack", KINDS.text, texts { "rbxassetid://909", "" }),
			slots("TexturePackContent", "rbxassetid://910"),
			slots("ColorMapContent", "rbxassetid://4242"),
			property("HSRData", KINDS.shared, interleaved { 0, 0 }),
			property("EmissiveStrength", KINDS.float, string.rep("\0", 8)),
			property("MeshId", KINDS.text, texts { "55501" }, 1),
		}, "rbxassetid://777")
	end

	local function container(properties: { string }, class: string?): string
		return Bytes.model({ { name = class or "Decal", referents = { 0 } } }, properties)
	end

	local function named(name: string, value: string): string return property(name, KINDS.text, texts { value }) end

	it("feeds a binary model's references into the asset closure scan", function()
		local scanned = Roblox.assetClosure.scan { ["models/prop.rbxm"] = fixture(), ["models/broken.rbxm"] = "plain" }
		local expected: { string } = {}
		for _, assetId in Rbxm.read(fixture()).assetIds do
			table.insert(expected, string.format("%.0f", assetId))
		end
		expect(#expected > 3):toBe(true)
		expectFields(scanned, {
			assetIds = expected,
			scanned = { "models/broken.rbxm", "models/prop.rbxm" },
			diagnostics = { "models/broken.rbxm: rbxm: missing binary signature" },
		})
		expectFields(scanned.references[1], { kind = "instance", path = "models/prop.rbxm", line = 0 })
		expect(string.find(scanned.references[1].text, ".", 1, true) ~= nil):toBe(true)
	end)

	it("decompresses lz4 literals, matches, and length extensions", function()
		local literals = string.rep("z", 20)
		local repeated = "\53" .. "abc" .. string.pack("<I2", 3) .. "\16" .. "X"
		for block, plain in { [repeated] = "abcabcabcabcX", ["\240\5" .. literals] = literals } do
			expect(buffer.tostring(Rbxm.decompressLz4(buffer.fromstring(block), #plain))):toBe(plain)
		end
	end)

	it("refuses bytes without the binary signature", function()
		expect(Rbxm.isBinary(XML)):toBe(false)
		local diagnostics = { "rbxm: missing binary signature" }
		expectFields(Rbxm.read(XML), { ok = false, assetIds = {}, diagnostics = diagnostics })
		expectFields(Rbxm.instances(XML), { ok = false, instances = {} })
	end)

	it("collects string, Content, and SharedString ids from a hand-built container", function()
		local bytes = fixture()
		expect(Rbxm.isBinary(bytes)):toBe(true)
		local document = Rbxm.read(bytes)
		expectFields(document, { ok = true, assetIds = { 777, 909, 910, 4242, 55501 } })
		expect(#document.classes):toBe(2)
		expect(document.classes[1].className):toBe "Folder"
		expect(document.classes[2].className):toBe "SurfaceAppearance"
		local references: { string } = {}
		for _, found in document.references do
			table.insert(references, found.className .. "." .. found.property .. " " .. found.kind .. " " .. found.uri)
			expect(string.match(found.uri, "%d+$")):toBe(string.format("%.0f", found.assetId))
		end
		expect(references):toEqual {
			"SurfaceAppearance.HSRData shared rbxassetid://777",
			"SurfaceAppearance.TexturePack string rbxassetid://909",
			"SurfaceAppearance.TexturePackContent content rbxassetid://910",
			"SurfaceAppearance.ColorMapContent content rbxassetid://4242",
			"Folder.MeshId string 55501",
		}
	end)

	it("reads named instances with their content slots, empty slots kept as empty strings", function()
		local tree = Rbxm.instances(fixture())
		expect(tree.ok):toBe(true)
		expect(#tree.instances):toBe(3)
		local first, second, third = tree.instances[1], tree.instances[2], tree.instances[3]
		expectFields(first, { className = "SurfaceAppearance", name = "SurfaceAppearance", parent = -1 })
		expect(first.content):toEqual {
			ColorMapContent = "rbxassetid://4242",
			TexturePack = "rbxassetid://909",
			TexturePackContent = "rbxassetid://910",
		}
		expect(second.content):toEqual { ColorMapContent = "", TexturePack = "", TexturePackContent = "" }
		expect(third.content.MeshId):toBe "55501"
		expect(Rbxm.instancePath(tree, 0)):toBe "SurfaceAppearance"
	end)

	it("names the content-shaped property set both readers share", function()
		expectFields(
			Rbxm.CONTENT_PROPERTY_NAMES,
			{ MeshContent = true, CageMeshContent = true, TexturePackContent = true }
		)
		expect(Rbxm.CONTENT_PROPERTY_NAMES.EmissiveStrength):toBe(nil)
	end)

	it("reads an address in any letter case and never part of a malformed one", function()
		expect(Rbxm.read(container { named("Texture", "RBXAssetID://88") }).assetIds):toEqual { 88 }
		for _, address in { PREFIX .. "12abc", PREFIX .. "12.5", "https://www.example.test/asset?id=12_3" } do
			local bytes = container { named("Texture", address) }
			expectFields(Rbxm.read(bytes), { assetIds = {}, unread = { "Decal.Texture" } })
			expect(Roblox.assetClosure.scan({ ["m.rbxm"] = bytes }).computed):toEqual { "m.rbxm: Decal.Texture" }
		end
		expect(Rbxm.read(container { named("Texture", PREFIX) }).unread):toEqual {}
	end)

	it("reads or reports every property that names an asset ID", function()
		local function integer(name: string, value: number): string
			local raw = if value < 0 then -value * 2 - 1 else value * 2
			return property(name, KINDS.integer, string.pack(">I8", raw))
		end
		local scanned = Roblox.assetClosure.scan {
			["m.rbxm"] = container({
				integer("MeshId", 88),
				integer("BaseTextureId", 0),
				integer("SourceAssetId", 5),
				integer("OverlayTextureId", -7),
				named("CageMeshId", "89"),
				named("SoundId", "90 "),
				named("AnimationId", "rbxasset://run.png"),
				named("Value", "asset:town.sign"),
				named("Texture", "asset:town/sign"),
				property("Broken", "", ""),
			}, "CharacterMesh"),
		}
		expectFields(scanned, {
			assetIds = { "88", "89" },
			semanticIds = { "town.sign" },
			computed = {
				"m.rbxm: CharacterMesh.OverlayTextureId",
				"m.rbxm: CharacterMesh.SoundId",
				"m.rbxm: CharacterMesh.Texture",
			},
		})
		expect(#scanned.diagnostics):toBe(1)
		expect(scanned.diagnostics[1]):toContain "m.rbxm: rbxm: property header refused"
	end)

	it("reads the scripts inside a binary model by the rules for source files", function()
		local source = table.concat({
			"-- LoadAsset(900) " .. PREFIX .. "901",
			"local mark = InsertService:LoadAsset(902)",
			"local icon = '" .. PREFIX .. "903'",
			"local door = 'asset:town.door'",
			"local built = '" .. PREFIX .. "' .. id",
		}, "\n")
		local bytes = container({ named("Name", "Main"), named("Source", source) }, "ModuleScript")
		local scanned = Roblox.assetClosure.scan { ["models/a.rbxm"] = bytes }
		expectFields(scanned, {
			assetIds = { "902", "903" },
			semanticIds = { "town.door" },
			computed = { "models/a.rbxm/Main.luau:5" },
			scanned = { "models/a.rbxm" },
		})
		expect(scanned.references[1]):toEqual {
			path = "models/a.rbxm/Main.luau",
			line = 2,
			kind = "call",
			assetId = "902",
			text = "LoadAsset(902)",
		}
	end)

	it("reports a binary model that ends early or points at text it does not hold", function()
		local whole = fixture()
		local cut = string.sub(whole, 1, #whole - #Bytes.FINISH)
		local broken = Bytes.header(1, 1) .. Bytes.chunk("INST", Bytes.u32(0) .. Bytes.u32(900)) .. Bytes.FINISH
		local shared = container { property("HSRData", KINDS.shared, interleaved { 3 }) }
		local content = container { property("ColorMapContent", KINDS.content, Bytes.contents({ 2 }, {})) }
		for bytes, reason in
			{
				[cut] = "stops before its END chunk",
				[broken] = "chunk INST refused",
				[shared] = "shared string 3 is absent",
				[content] = "content uri 1 is absent",
			}
		do
			local document = Rbxm.read(bytes)
			expect(document.ok):toBe(false)
			expect(document.diagnostics[1]):toContain(reason)
		end
		expect(Rbxm.instances(cut).ok):toBe(false)
		expect(Rbxm.instances(broken).ok):toBe(false)
	end)

	it("names a truncated chunk instead of raising", function()
		local document = Rbxm.read(string.sub(fixture(), 1, 48))
		expect(document.ok):toBe(false)
		expect(#document.diagnostics):toBe(1)
		expect(document.diagnostics[1]):toContain "truncated chunk"
	end)

	it("refuses an instance chunk that declares a negative instance count", function()
		local payload = Bytes.u32(0) .. Bytes.texts { "Part" } .. "\0" .. Bytes.u32(0xFFFFFFFF)
		local tree = Rbxm.instances(Bytes.header(1, 1) .. Bytes.chunk("INST", payload) .. Bytes.FINISH)
		expect(tree.ok):toBe(false)
		expect(tree.instances):toEqual {}
	end)
end)

return nil
