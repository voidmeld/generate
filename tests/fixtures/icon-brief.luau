--!strict

local Generate = require "../../src/core"

return function(target: string, destination: Generate.Destination?, hostVerification: boolean?): Generate.Brief
	return Generate.brief {
		id = "fixture.icon.v1",
		kind = "image",
		intent = { role = "fixture icon" },
		review = { rubric = "icon", rubricFingerprint = "rubric-icon-v1", views = { "canonical" } },
		delivery = {
			semanticId = "fixture.icon",
			target = target,
			destination = destination,
			hostVerification = hostVerification,
		},
	}
end
