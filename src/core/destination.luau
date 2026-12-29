--!strict

local Canonical = require "./canonical"
local Secret = require "./secret"
local Types = require "./types"
local Validation = require "./validation"

local FIELDS: { [string]: boolean } = { adapter = true, descriptor = true }

local function destination(draft: unknown, hostVerification: unknown): (Types.Destination?, boolean?)
	if draft == nil then
		if hostVerification ~= nil and hostVerification ~= false then
			error("Generate brief delivery.hostVerification requires delivery.destination", 3)
		end
		return nil, nil
	end
	if type(draft) ~= "table" then error("Generate brief delivery.destination must be a table", 3) end
	Validation.onlyFields(draft, FIELDS, "Generate brief delivery.destination", 4)
	local fields = Validation.named(draft, "", 0)
	local adapter, descriptor = fields.adapter, fields.descriptor
	if type(adapter) ~= "string" or adapter == "" or string.match(adapter, "^[a-z][a-z0-9%-]*$") == nil then
		error("Generate brief delivery.destination.adapter must name one adapter in lowercase", 3)
	end
	if type(descriptor) ~= "table" then
		error("Generate brief delivery.destination.descriptor must be a data table", 3)
	end
	Secret.validate(descriptor, "Generate brief delivery.destination.descriptor")
	local data = Validation.named(descriptor, "Generate brief delivery.destination.descriptor requires string keys", 4)
	if hostVerification ~= nil and type(hostVerification) ~= "boolean" then
		error("Generate brief delivery.hostVerification must be a boolean when declared", 3)
	end
	return { adapter = adapter, descriptor = Canonical.copy(data) }, hostVerification == true
end

return { normalize = destination }
