--!strict

local Roblox = require "../../src/roblox"

local sha256 = require "./sha256"

local function store(records: { [string]: Roblox.DeliveryRecord }): Roblox.DeliveryStore
	return {
		read = function(key) return records[key] end,
		create = function(key, record)
			if records[key] ~= nil then return false end
			records[key] = record
			return true
		end,
		write = function(key, record) records[key] = record end,
	}
end

local function upload(bytes: string, label: string?): Roblox.DeliveryUpload
	return {
		label = label or "art/fixture.png",
		bytes = bytes,
		name = "fixture",
		format = "png",
		review = { by = "reviewer", verdict = "complies", shows = "a plain fixture square", sha256 = sha256(bytes) },
	}
end

return { store = store, upload = upload }
