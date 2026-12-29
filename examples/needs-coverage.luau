--!strict

local Generate = require "../src/core"

local needs: { Generate.Need } = {
	{ id = "example.roof.thatch", kind = "mesh", field = "meshId", node = "Roof", size = { 8, 3, 4 } },
	{ id = "example.thatch", kind = "texture", field = "textureId", node = "Roof" },
	{ id = "example.roof.thatch", kind = "mesh", field = "meshId", node = "Granary", size = { 6, 4, 4 } },
	{ id = "example.door", kind = "mesh", field = "meshId", node = "Door" },
}

local style: Generate.NeedStyle = {
	version = "v1",
	role = "A modular piece for a small town",
	style = "painted low-poly",
	target = "local",
	review = { rubric = "mesh", rubricFingerprint = "mesh-rubric-v1", views = { "front", "three-quarter" } },
	kinds = { mesh = "rigid-mesh", texture = "texture" },
}

local drafted = Generate.needs.briefs(needs, style)
assert(drafted.ok, "the needs did not map to briefs")
assert(#drafted.briefs == 3, "repeated needs merge into one brief per semantic ID")
for _, draft in drafted.briefs do
	local brief = Generate.brief(draft)
	assert(brief.delivery.semanticId == draft.delivery.semanticId, "each draft is a valid brief")
end

local unmapped = Generate.needs.briefs({ { id = "example.bell", kind = "sound" } }, style)
assert(not unmapped.ok, "a kind the style does not map is refused")

local delivered = { ["example.roof.thatch"] = "store://roof-thatch" }
local resolved = Generate.needs.catalog({
	{ semanticId = "example.thatch", address = "store://existing-thatch" },
	{ semanticId = "example.sign", address = "store://existing-sign" },
}, delivered)

local coverage = Generate.needs.coverage(needs, resolved)
assert(#coverage.missing == 1 and coverage.missing[1] == "example.door", "a needed ID with no address is missing")
assert(#coverage.unused == 1 and coverage.unused[1] == "example.sign", "an address that nothing needs is unused")

local missing, unused = table.concat(coverage.missing, ","), table.concat(coverage.unused, ",")
print(`needs coverage example: {#drafted.briefs} briefs, missing {missing}, unused {unused}`)
