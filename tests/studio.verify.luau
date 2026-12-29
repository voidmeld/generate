--!strict
local Generate = require "../src/core"
local Studio = require "../src/studio"
local Briefs = require "./fixtures/briefs"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect
local expectShape, refuses = Briefs.expectShape, Briefs.refuses

type Constraints = { [string]: unknown }

local JOB: Studio.Job = { artifactId = "studio.v1", digest = function(): string return string.rep("e", 64) end }

local function request(kind: Generate.AssetKind, id: string, role: string, constraints: Constraints?): Generate.Brief
	local identity = Briefs.rubric("studio", "studio-rubric-v1")
	local draft = Briefs.draft(id .. ".v1", kind, role, identity, { "front" }, id, constraints)
	draft.intent.style = "painted low-poly"
	return Generate.brief(draft)
end

local function house(constraints: Constraints?): Generate.Brief
	local limits: Constraints = constraints or { size = { 16, 8, 12 }, triangles = 2000 }
	return request("rigid-mesh", "town.house", "A medieval timber house with a thatched roof", limits)
end

local function part(name: string, size: { number }, content: { [string]: string }): Studio.Part
	return { name = name, className = "MeshPart", size = size, content = content }
end

local function readback(
	className: string,
	size: { number },
	parts: { Studio.Part },
	clip: Studio.Clip?
): Studio.Facts
	return {
		studioVersion = "0.750.0.7502041",
		path = "Workspace.Result",
		className = className,
		size = size,
		parts = parts,
		clip = clip,
	}
end

local function facts(change: ((Studio.Facts) -> ())?): Studio.Facts
	local size = { 9.94, 8, 8.76 }
	local value =
		readback("Model", size, { part("body_geom", size, { mesh = "asset://mesh/1", texture = "asset://texture/1" }) })
	value.triangles = 2000
	if change then change(value) end
	return value
end

local function withPart(added: Studio.Part): Studio.Facts
	return facts(function(value) table.insert(value.parts, added) end)
end

local function called(brief: Generate.Brief): Studio.Call return assert((Studio.call(brief))) end

local function accept(brief: Generate.Brief, read: Studio.Facts, call: Studio.Call?): Studio.Result
	return Studio.accept(brief, call or called(brief), read, JOB)
end

local function refusesAt(stage: string, brief: Generate.Brief, read: Studio.Facts, call: Studio.Call?)
	expectShape(accept(brief, read, call), { ok = false, stage = stage })
end

local function expectMetadata(result: Studio.Result, metadata: { [string]: string })
	expectShape(result, { ok = true, artifact = { metadata = metadata } })
end

describe("Studio generation", function()
	it("makes the Studio tool call a mesh brief asks for", function()
		local made = called(house())
		expect(made.arguments.size):toEqual { x = 16, y = 8, z = 12 }
		expectShape(made, {
			tool = "generate_mesh",
			arguments = {
				textPrompt = "A medieval timber house with a thatched roof. painted low-poly",
				maxTriangles = 2000,
				segmentation = "none",
			},
		})
		local parted = called(house { parts = { "walls", "roof" } })
		expectShape(parted.arguments, { segmentation = "explicit", partNames = "walls, roof" })
	end)

	it("binds the Studio image and triangle budget to the mesh request", function()
		local pictured = house { hintImage = "IMAGEID_field-42", triangles = 2000 }
		local made = called(pictured)
		expect(made.arguments.hintImage):toBe "IMAGEID_field-42"
		expect(accept(pictured, facts(), made).ok):toBe(true)
		made.arguments.hintImage = "IMAGEID_other"
		refusesAt("call", pictured, facts(), made)
		local altered = called(house())
		altered.arguments.maxTriangles = 3000
		refusesAt("call", house(), facts(), altered)
		for _, invalid in { "IMAGEID_", "file.png", "IMAGEID_a b", 123 } do
			expect((Studio.call(house { hintImage = invalid }))):toBeNil()
		end
	end)

	it("matches segmented mesh names and preserves the native metadata keys", function()
		local read = withPart(part("roof", { 9, 2, 8 }, { mesh = "asset://mesh/2" }))
		expectMetadata(accept(house { parts = { "body", "roof" } }, read), {
			["content.body_geom.mesh"] = "asset://mesh/1",
			["content.roof.mesh"] = "asset://mesh/2",
		})
	end)

	it(
		"requires a distinct mesh for a requested name and its suffixed form",
		function() refusesAt("parts", house { parts = { "body", "body_geom" } }, facts()) end
	)

	it("refuses a brief Studio cannot generate", function()
		local over, reason = Studio.call(house { triangles = 50000 })
		expect(over):toBeNil()
		expect(reason).never:toBeNil()
		expect((Studio.call(request("sound-effect", "town.bell", "A bell")))):toBeNil()
	end)

	it("accepts a readback within the brief and records Studio as the tool", function()
		local result = accept(house(), facts())
		expectMetadata(result, { triangles = "2000" })
		expectShape(result, {
			artifact = { mediaType = Studio.MEDIA_TYPE, semanticId = "town.house" },
			derivation = {
				invocation = {
					tool = "roblox-studio",
					model = "generate_mesh",
					toolVersion = "0.750.0.7502041",
					deterministic = false,
				},
			},
		})
	end)

	it("refuses a readback that does not match the brief", function()
		refusesAt("parts", house { size = { 16, 8, 12 }, triangles = 2000, parts = { "roof" } }, facts())
		local blank = facts(function(value) value.parts[1].content = { mesh = "", texture = "" } end)
		refusesAt("parts", house(), blank)
		refusesAt("size", house(), facts(function(value) value.size = { 30, 8, 8 } end))
		refusesAt("budget", house(), facts(function(value) value.triangles = 2600 end))
		refusesAt("call", house(), facts(), { tool = "generate_mesh", arguments = { textPrompt = "a castle" } })
	end)

	it("refuses a single-mesh readback that Studio split into parts", function()
		local split = withPart(part("crown_geom", { 3, 3, 3 }, { mesh = "asset://mesh/2" }))
		refusesAt("parts", house(), split)
	end)

	it("writes a readback script that finds the result by its generation tag", function()
		local script = Studio.readback "Assistant-tag"
		expect(script):toContain 'GetTagged("Assistant-tag")'
		expect(script):toContain "CreateEditableMeshAsync"
	end)
end)

describe("Studio delivery", function()
	local function planned(brief: Generate.Brief): Generate.Plan
		return Generate.plan(brief, { { id = "studio", operation = "generate" } })
	end

	local function record(verdict: Generate.Verdict): (Generate.Brief, Generate.Plan, Generate.StageRecord)
		local brief = house()
		local plan = planned(brief)
		local result = accept(brief, facts())
		if not result.ok then error(result.reason) end
		local stage = Briefs.reviewedStage(brief, plan, result.artifact, result.derivation, verdict)
		stage.invocations = { assert(result.derivation.invocation) }
		return brief, plan, stage
	end

	it("delivers an approved generation and resolves its content by semantic ID", function()
		local brief, plan, stage = record "approved"
		local done = Briefs.receipt(brief, plan, { stage })
		expectShape(done, { status = "accepted", fingerprint = Generate.receiptFingerprint(done) })
		expect(#done.reviews):toBe(1)
		local manifest = Generate.manifest(done, { JOB.artifactId })
		local resolved = Generate.needs.lookup(manifest, function(entry: Generate.DeliveryEntry): string?
			local mesh = entry.metadata["content.body_geom.mesh"]
			return if type(mesh) == "string" then mesh else nil
		end)
		expect(resolved["town.house"]):toBe "asset://mesh/1"
		expectShape(manifest.entries[1].metadata, {
			["content.body_geom.texture"] = "asset://texture/1",
			size = "9.940 8.000 8.760",
		})
	end)

	it("keeps a rejected generation out of delivery", function()
		local brief, plan, stage = record "rejected"
		local done = Briefs.receipt(brief, plan, { stage })
		expect(done.status):toBe "rejected"
		refuses("accepted receipt", Generate.manifest, done, { JOB.artifactId })
	end)

	it("records a faulted stage as a failed run", function()
		local brief, plan, stage = record "approved"
		stage.status = "faulted"
		expect(Briefs.receipt(brief, plan, { stage }).status):toBe "failed"
	end)

	it("refuses a plan from another brief and a run that skips a stage", function()
		local brief, plan, stage = record "approved"
		local other = planned(house { size = { 8, 8, 8 }, triangles = 1000 })
		refuses("compiled from its brief", Briefs.receipt, brief, other, { stage })
		refuses("one record for each plan stage", Briefs.receipt, brief, plan, {})
	end)
end)

describe("Studio animation", function()
	local function clipBrief(...: string): Generate.Brief
		return request("animation", "unit.walk", "A soldier marching", { seconds = 2.5, joints = { ... } })
	end

	local function clipFacts(change: ((Studio.Clip) -> ())?): Studio.Facts
		local clip: Studio.Clip = {
			length = 2.567,
			loop = true,
			poses = { "HumanoidRootPart", "LeftUpperLeg", "LowerTorso", "RightUpperLeg", "UpperTorso" },
			published = "asset://animation/1",
		}
		if change then change(clip) end
		return readback("KeyframeSequence", { 0, 0, 0 }, {}, clip)
	end

	it("accepts a published clip that poses the named joints and records its address", function()
		local march = clipBrief("LeftUpperLeg", "RightUpperLeg")
		expectShape(called(march), { tool = "generate_animation", arguments = { duration = 2.5 } })
		expectMetadata(accept(march, clipFacts()), {
			["content.clip.animation"] = "asset://animation/1",
			loop = "true",
			length = "2.567",
		})
	end)

	it("refuses a clip that is unpublished, too long or missing a joint", function()
		local march = clipBrief("LeftUpperLeg", "RightUpperLeg")
		expect(accept(march, clipFacts(function(clip) clip.published = nil end)).ok):toBe(false)
		refusesAt("size", march, clipFacts(function(clip) clip.length = 4 end))
		refusesAt("parts", clipBrief "RightUpperArm", clipFacts())
	end)

	it(
		"reads a generated clip back by its tag",
		function() expect(Studio.readback "Assistant-AnimationGenLink-tag"):toContain 'IsA("KeyframeSequence")' end
	)
end)

describe("Studio avatars", function()
	local AVATAR = request("skinned-mesh", "people.villager", "A villager in a plain wool tunic", {
		parts = { "Head", "UpperTorso", "LeftUpperLeg" },
	})

	local function limb(name: string, y: number): Studio.Part
		local content = { mesh = `asset://mesh/{name}`, texture = "", surface = `asset://image/{name}` }
		local made = part(name, { 1, 1, 1 }, content)
		made.frame = { 0, y, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }
		return made
	end

	local function villager(head: string): Studio.Facts
		local limbs = { limb(head, 2.5), limb("UpperTorso", 1), limb("LeftUpperLeg", -1.5) }
		return readback("Model", { 4, 6, 1.5 }, limbs)
	end

	it("calls the avatar generator with a baked R15 plus body for a skinned mesh brief", function()
		local arguments = { pipelineName = "npc", r15Plus = true, dynamicHead = false }
		expectShape(called(AVATAR), { tool = "generate_avatar", arguments = arguments })
	end)

	it(
		"records each body part's frame from the root and its surface texture",
		function()
			expectMetadata(accept(AVATAR, villager "Head"), {
				["frame.Head"] = "0.0000 2.5000 0.0000 1.0000 0.0000 0.0000 0.0000 1.0000 0.0000 0.0000 0.0000 1.0000",
				["content.Head.surface"] = "asset://image/Head",
				["size.Head"] = "1.000 1.000 1.000",
			})
		end
	)

	it("requires exact avatar joint names", function() refusesAt("parts", AVATAR, villager "Head_geom") end)

	it("reads a generated avatar back by its path", function()
		local script = Studio.readbackAt "Workspace.Villager"
		expect(script):toContain 'gmatch("Workspace.Villager"'
		expect(script):toContain "ToObjectSpace"
	end)
end)

return nil
