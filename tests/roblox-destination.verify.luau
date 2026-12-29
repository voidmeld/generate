--!strict

local Generate = require "../src/core"
local Destination = require "../src/roblox/destination"
local Test = require "./harness"
local iconBrief = require "./fixtures/icon-brief"

local describe, it, expect = Test.describe, Test.it, Test.expect

type Fields = { [string]: unknown }

local function lawful(overrides: Fields): Fields
	local draft: Fields = {
		creator = { type = "group", id = "123456" },
		assetType = "Image",
		credentialName = "FIXTURE_PUBLISH_KEY",
	}
	for key, value in overrides do
		draft[key] = value
	end
	return draft
end

local function declare(overrides: Fields): Destination.DestinationFields
	return Destination.read(Destination.create(lawful(overrides)))
end

local function refuses(message: string, ...: Fields)
	for _, overrides in { ... } do
		expect(function() Destination.create(lawful(overrides)) end):toThrow(message)
	end
end

describe("Roblox publication destination", function()
	it("normalizes a destination into the opaque descriptor of the Roblox adapter", function()
		local declared = Destination.create(lawful {})
		expect(declared.adapter):toEqual "roblox"
		expect(declared.descriptor):toEqual(lawful { visibility = "private", verifyDependencies = false })
		local plain = iconBrief("roblox", nil, nil)
		local branded = iconBrief("roblox", declared, nil)
		expect(Generate.briefFingerprint(branded)).never:toEqual(Generate.briefFingerprint(plain))
		expect(Destination.read(assert(branded.delivery.destination)).visibility):toEqual "private"
		local named = declare { displayName = "Fixture Icon", description = "A fixture icon" }
		expect({ named.displayName, named.description }):toEqual { "Fixture Icon", "A fixture icon" }
		local update = declare { visibility = "restricted", assetId = "555" }
		expect(update.assetId):toEqual "555"
		expect(update.visibility):toEqual "restricted"
		expect(declare({ grantUniverses = { 111, 222 } }).grantUniverses):toEqual { 111, 222 }
		expect(declare({ grantUniverses = { 111 }, verifyDependencies = true }).verifyDependencies):toEqual(true)
		refuses("requires grantUniverses", { verifyDependencies = true })
		refuses("must be a boolean", { grantUniverses = { 111 }, verifyDependencies = "yes" })
	end)

	it("reads back only the normalized roblox descriptor", function()
		local function unreadable(message: string, adapter: string, descriptor: Fields)
			expect(function() Destination.read { adapter = adapter, descriptor = descriptor } end):toThrow(message)
		end
		unreadable("roblox adapter", "other", {})
		unreadable("assetType", "roblox", { creator = { type = "group", id = "1" } })
		unreadable("normalized descriptor", "roblox", lawful {})
	end)

	it("refuses a malformed grantUniverses", function()
		refuses("non-empty", { grantUniverses = {} })
		refuses("repeat", { grantUniverses = { 111, 111 } })
		for _, universes in { { 0 }, { -1 }, { 1.5 }, { "111" }, "111" } do
			refuses("grantUniverses", { grantUniverses = universes })
		end
	end)

	it("refuses a credential value, public visibility, an unowned creator, and unknown fields", function()
		local smuggled = { type = "group", id = "1", token = "smuggled" }
		refuses("environment variable", { credentialName = "sk-live-0123456789abcdef" })
		refuses("environment variable", { credentialName = "lowercase_name" })
		refuses("private or restricted", { visibility = "public" })
		refuses("creator", { creator = { type = "studio", id = "1" } }, { creator = { type = "group", id = "" } })
		refuses("assetType", { assetType = "" })
		refuses("assetId", { assetId = "" })
		refuses("displayName and description", { displayName = "Fixture Icon" })
		refuses("displayName and description", { displayName = "", description = "Fixture description" })
		refuses("unknown field", { apiKey = "smuggled" }, { creator = smuggled })
	end)
end)

return nil
