--!strict

local Generate = require "../../src/core"
local Briefs = require "./briefs"

return function(target: string, destination: Generate.Destination?, hostVerification: boolean?): Generate.Brief
	local identity = Briefs.rubric("icon", "rubric-icon-v1")
	local draft = Briefs.draft("fixture.icon.v1", "image", "fixture icon", identity, { "canonical" }, "fixture.icon")
	draft.delivery.target = target
	draft.delivery.destination = destination
	draft.delivery.hostVerification = hostVerification
	return Generate.brief(draft)
end
