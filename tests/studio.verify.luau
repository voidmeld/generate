--!strict
local Generate = require "../src/core"
local Studio = require "../src/studio"
local Test = require "./harness"
local describe, it, expect = Test.describe, Test.it, Test.expect

local function brief(constraints: { [string]: unknown }?): Generate.Brief
	return Generate.brief {
		id = "town.house.v1",
		kind = "rigid-mesh",
		intent = { role = "A medieval timber house with a thatched roof", style = "painted low-poly" },
		constraints = constraints or { size = { 16, 8, 12 }, triangles = 2000 },
		review = { rubric = "mesh", rubricFingerprint = "mesh-rubric-v1", views = { "three-quarter" } },
		delivery = { semanticId = "town.house", target = "local" },
	}
end

local function facts(change: ((Studio.Facts) -> ())?): Studio.Facts
	local value: Studio.Facts = {
		studioVersion = "0.750.0.7502041",
		path = "Workspace.House",
		className = "Model",
		size = { 9.94, 8, 8.76 },
		triangles = 2000,
		parts = {
			{
				name = "body_geom",
				className = "MeshPart",
				size = { 9.94, 8, 8.76 },
				content = { mesh = "asset://mesh/1", texture = "asset://texture/1" },
			},
		},
	}
	if change then
		change(value)
	end
	return value
end

local job: Studio.Job = {
	artifactId = "town.house.v1.studio",
	digest = function(): string
		return string.rep("e", 64)
	end,
}

describe("Studio generation", function()
	it("makes the Studio tool call a mesh brief asks for", function()
		local made = assert((Studio.call(brief())))
		expect(made.tool):toBe "generate_mesh"
		expect(made.arguments.textPrompt):toBe "A medieval timber house with a thatched roof. painted low-poly"
		expect(made.arguments.size):toEqual { x = 16, y = 8, z = 12 }
		expect(made.arguments.maxTriangles):toBe(2000)
		expect(made.arguments.segmentation):toBe "none"
		local parted = assert((Studio.call(brief { parts = { "walls", "roof" } })))
		expect(parted.arguments.segmentation):toBe "explicit"
		expect(parted.arguments.partNames):toBe "walls, roof"
	end)

	it("binds the Studio image and triangle budget to the mesh request", function()
		local request = brief { hintImage = "IMAGEID_field-42", triangles = 2000 }
		local made = assert((Studio.call(request)))
		expect(made.arguments.hintImage):toBe "IMAGEID_field-42"
		expect(Studio.accept(request, made, facts(), job).ok):toBe(true)
		made.arguments.hintImage = "IMAGEID_other"
		local changed = Studio.accept(request, made, facts(), job)
		expect(if changed.ok then nil else changed.stage):toBe "call"
		local plain = brief()
		local altered = assert((Studio.call(plain)))
		altered.arguments.maxTriangles = 3000
		local result = Studio.accept(plain, altered, facts(), job)
		expect(if result.ok then nil else result.stage):toBe "call"
		for _, invalid in { "IMAGEID_", "file.png", "IMAGEID_a b", 123 } do
			expect((Studio.call(brief { hintImage = invalid }))):toBeNil()
		end
	end)

	it("matches segmented mesh names and preserves the native metadata keys", function()
		local request = brief { parts = { "body", "roof" } }
		local result = Studio.accept(
			request,
			assert((Studio.call(request))),
			facts(function(value)
				table.insert(
					value.parts,
					{ name = "roof", className = "MeshPart", size = { 9, 2, 8 }, content = { mesh = "asset://mesh/2" } }
				)
			end),
			job
		)
		if not result.ok then
			error(result.reason)
		end
		expect(result.artifact.metadata["content.body_geom.mesh"]):toBe "asset://mesh/1"
		expect(result.artifact.metadata["content.roof.mesh"]):toBe "asset://mesh/2"
	end)

	it("requires a distinct mesh for a requested name and its suffixed form", function()
		local request = brief { parts = { "body", "body_geom" } }
		local result = Studio.accept(request, assert((Studio.call(request))), facts(), job)
		expect(not result.ok and result.stage == "parts"):toBe(true)
	end)

	it("refuses a brief Studio cannot generate", function()
		local over, reason = Studio.call(brief { triangles = 50000 })
		expect(over):toBeNil()
		expect(reason ~= nil):toBe(true)
		local audio = Generate.brief {
			id = "town.bell.v1",
			kind = "sound-effect",
			intent = { role = "A bell" },
			review = { rubric = "audio", rubricFingerprint = "audio-rubric-v1", views = { "listen" } },
			delivery = { semanticId = "town.bell", target = "local" },
		}
		expect((Studio.call(audio))):toBeNil()
	end)

	it("accepts a readback within the brief and records Studio as the tool", function()
		local request = brief()
		local made = assert((Studio.call(request)))
		local result = Studio.accept(request, made, facts(), job)
		assert(result.ok, "the readback was refused")
		expect(result.artifact.mediaType):toBe(Studio.MEDIA_TYPE)
		expect(result.artifact.semanticId):toBe "town.house"
		expect(result.artifact.metadata.triangles):toBe "2000"
		local invocation = assert(result.derivation.invocation)
		expect(invocation.tool):toBe "roblox-studio"
		expect(invocation.model):toBe "generate_mesh"
		expect(invocation.toolVersion):toBe "0.750.0.7502041"
		expect(invocation.deterministic):toBe(false)
	end)

	it("refuses a readback that does not match the brief", function()
		local request = brief { size = { 16, 8, 12 }, triangles = 2000, parts = { "roof" } }
		local made = assert((Studio.call(request)))
		local missing = Studio.accept(request, made, facts(), job)
		expect(if missing.ok then nil else missing.stage):toBe "parts"
		local plain = brief()
		local plainCall = assert((Studio.call(plain)))
		local empty = Studio.accept(
			plain,
			plainCall,
			facts(function(value)
				value.parts[1].content = { mesh = "", texture = "" }
			end),
			job
		)
		expect(if empty.ok then nil else empty.stage):toBe "parts"
		local large = Studio.accept(
			plain,
			plainCall,
			facts(function(value)
				value.size = { 30, 8, 8 }
			end),
			job
		)
		expect(if large.ok then nil else large.stage):toBe "size"
		local heavy = Studio.accept(
			plain,
			plainCall,
			facts(function(value)
				value.triangles = 2600
			end),
			job
		)
		expect(if heavy.ok then nil else heavy.stage):toBe "budget"
		local other =
			Studio.accept(plain, { tool = "generate_mesh", arguments = { textPrompt = "a castle" } }, facts(), job)
		expect(if other.ok then nil else other.stage):toBe "call"
	end)

	it("refuses a single-mesh readback that Studio split into parts", function()
		local made = brief()
		local split = Studio.accept(
			made,
			assert((Studio.call(made))),
			facts(function(value: Studio.Facts)
				local crown: Studio.Part = {
					name = "crown_geom",
					className = "MeshPart",
					size = { 3, 3, 3 },
					content = { mesh = "asset://mesh/2" },
				}
				table.insert(value.parts, crown)
			end),
			job
		)
		expect(split.ok):toBe(false)
		if not split.ok then
			expect(split.stage):toBe "parts"
		end
	end)

	it("writes a readback script that finds the result by its generation tag", function()
		local script = Studio.readback "Assistant-tag"
		expect(string.find(script, 'GetTagged("Assistant-tag")', 1, true) ~= nil):toBe(true)
		expect(string.find(script, "CreateEditableMeshAsync", 1, true) ~= nil):toBe(true)
	end)
end)

local function plan(made: Generate.Brief): Generate.Plan
	return Generate.plan(made, { { id = "studio", operation = "generate" } })
end

local function record(made: Generate.Brief, compiled: Generate.Plan, verdict: Generate.Verdict): Generate.StageRecord
	local call = assert((Studio.call(made)))
	local accepted = Studio.accept(made, call, facts(), job)
	if not accepted.ok then
		error(accepted.reason)
	end
	local artifact = accepted.artifact
	local packet = Generate.reviewPacket({
		id = "town.house.v1.review",
		candidate = {
			candidateId = "town.house",
			revision = 1,
			producer = "roblox-studio",
			artifacts = { { id = artifact.id, digest = artifact.digest, digestAlgorithm = "sha256" } },
		},
		evidence = {
			{
				id = "three-quarter.png",
				digest = string.rep("a", 64),
				digestAlgorithm = "sha256",
				view = "three-quarter",
				role = "capture",
			},
		},
		rubric = made.review.rubric,
		requestedViews = { "three-quarter" },
		captureEnvironment = { studio = "0.750" },
	}, {
		briefId = made.id,
		briefFingerprint = Generate.briefFingerprint(made),
		planFingerprint = compiled.fingerprint,
		stageId = "studio",
	})
	local decision = Generate.reviewDecision {
		packetId = packet.id,
		packetFingerprint = packet.fingerprint,
		candidateFingerprint = packet.candidate.fingerprint,
		evidenceFingerprint = packet.evidenceFingerprint,
		rubric = packet.rubric,
		actor = "reviewer",
		role = "art-director",
		context = "independent",
		blind = true,
		certainty = "high",
		verdict = verdict,
		reasons = { "the house matches the brief" },
	}
	return {
		id = "studio",
		operation = "generate",
		status = "returned",
		startedMicros = 0,
		durationMicros = 1,
		inputArtifacts = {},
		artifacts = { artifact },
		invocations = { assert(accepted.derivation.invocation) },
		reviewPacket = packet,
		decisions = { decision },
		derivations = { accepted.derivation },
		idempotencyKey = "town.house.v1.studio",
		costMicros = 0,
		metadata = {},
	}
end

local function receipt(made: Generate.Brief, compiled: Generate.Plan, stage: Generate.StageRecord): Generate.Receipt
	return Generate.receipt {
		id = "town.house.v1.run",
		brief = made,
		plan = compiled,
		host = "roblox-studio",
		environment = { studio = "0.750" },
		startedMicros = 0,
		durationMicros = 1,
		stages = { stage },
	}
end

describe("Studio delivery", function()
	it("delivers an approved generation and resolves its content by semantic ID", function()
		local made = brief()
		local compiled = plan(made)
		local done = receipt(made, compiled, record(made, compiled, "approved"))
		expect(done.status):toBe "accepted"
		expect(done.fingerprint):toBe(Generate.receiptFingerprint(done))
		expect(#done.reviews):toBe(1)
		local manifest = Generate.manifest(done, { "town.house.v1.studio" })
		local resolved = Generate.needs.lookup(manifest, function(entry: Generate.DeliveryEntry): string?
			local mesh = entry.metadata["content.body_geom.mesh"]
			return if type(mesh) == "string" then mesh else nil
		end)
		expect(resolved["town.house"]):toBe "asset://mesh/1"
		expect(manifest.entries[1].metadata["content.body_geom.texture"]):toBe "asset://texture/1"
		expect(manifest.entries[1].metadata.size):toBe "9.940 8.000 8.760"
	end)

	it("keeps a rejected generation out of delivery", function()
		local made = brief()
		local compiled = plan(made)
		local done = receipt(made, compiled, record(made, compiled, "rejected"))
		expect(done.status):toBe "rejected"
		expect(function()
			Generate.manifest(done, { "town.house.v1.studio" })
		end):toThrow "accepted receipt"
	end)

	it("records a faulted stage as a failed run", function()
		local made = brief()
		local compiled = plan(made)
		local stage = record(made, compiled, "approved")
		stage.status = "faulted"
		expect(receipt(made, compiled, stage).status):toBe "failed"
	end)

	it("refuses a plan from another brief and a run that skips a stage", function()
		local made = brief()
		local compiled = plan(made)
		local other = plan(brief { size = { 8, 8, 8 }, triangles = 1000 })
		local stage = record(made, compiled, "approved")
		expect(function()
			receipt(made, other, stage)
		end):toThrow "compiled from its brief"
		expect(function()
			Generate.receipt {
				id = "town.house.v1.run",
				brief = made,
				plan = compiled,
				host = "roblox-studio",
				environment = {},
				startedMicros = 0,
				durationMicros = 1,
				stages = {},
			}
		end):toThrow "one record for each plan stage"
	end)
end)

local function clipBrief(constraints: { [string]: unknown }?): Generate.Brief
	return Generate.brief {
		id = "unit.walk.v1",
		kind = "animation",
		intent = { role = "A soldier walking forward at a steady march", style = "looping" },
		constraints = constraints or { seconds = 2.5, joints = { "LeftUpperLeg", "RightUpperLeg" } },
		review = { rubric = "motion", rubricFingerprint = "motion-rubric-v1", views = { "side" } },
		delivery = { semanticId = "unit.walk", target = "local" },
	}
end

local function clipFacts(change: ((Studio.Facts) -> ())?): Studio.Facts
	local value: Studio.Facts = {
		studioVersion = "0.750.0.7502041",
		path = "ServerStorage.Generated.Walk",
		className = "KeyframeSequence",
		size = { 0, 0, 0 },
		parts = {},
		clip = {
			length = 2.567,
			loop = true,
			poses = { "HumanoidRootPart", "LeftUpperLeg", "LowerTorso", "RightUpperLeg", "UpperTorso" },
			published = "asset://animation/1",
		},
	}
	if change then
		change(value)
	end
	return value
end

local clipJob: Studio.Job = {
	artifactId = "unit.walk.v1.studio",
	digest = function(): string
		return string.rep("f", 64)
	end,
}

describe("Studio animation", function()
	it("accepts a published clip that poses the named joints and records its address", function()
		local made = clipBrief()
		local call = assert((Studio.call(made)))
		expect(call.tool):toBe "generate_animation"
		expect(call.arguments.duration):toBe(2.5)
		local accepted = Studio.accept(made, call, clipFacts(), clipJob)
		if not accepted.ok then
			error(accepted.reason)
		end
		expect(accepted.artifact.metadata["content.clip.animation"]):toBe "asset://animation/1"
		expect(accepted.artifact.metadata.loop):toBe "true"
		expect(accepted.artifact.metadata.length):toBe "2.567"
	end)

	it("refuses a clip that is unpublished, too long or missing a joint", function()
		local made = clipBrief()
		local call = assert((Studio.call(made)))
		local unpublished = Studio.accept(
			made,
			call,
			clipFacts(function(value: Studio.Facts)
				local clip = assert(value.clip)
				clip.published = nil
			end),
			clipJob
		)
		expect(unpublished.ok):toBe(false)
		local long = Studio.accept(
			made,
			call,
			clipFacts(function(value: Studio.Facts)
				local clip = assert(value.clip)
				clip.length = 4
			end),
			clipJob
		)
		expect(not long.ok and long.stage == "size"):toBe(true)
		local required = clipBrief { joints = { "RightUpperArm" } }
		local armless = Studio.accept(required, assert((Studio.call(required))), clipFacts(), clipJob)
		expect(not armless.ok and armless.stage == "parts"):toBe(true)
	end)

	it("reads a generated clip back by its tag", function()
		local script = Studio.readback "Assistant-AnimationGenLink-tag"
		expect(string.find(script, 'IsA("KeyframeSequence")', 1, true) ~= nil):toBe(true)
	end)
end)

local function avatarBrief(): Generate.Brief
	return Generate.brief {
		id = "people.villager.v1",
		kind = "skinned-mesh",
		intent = { role = "A villager in a plain wool tunic", style = "realistic" },
		constraints = { parts = { "Head", "UpperTorso", "LeftUpperLeg" } },
		review = { rubric = "people", rubricFingerprint = "people-rubric-v1", views = { "front" } },
		delivery = { semanticId = "people.villager", target = "local" },
	}
end

local function avatarFacts(): Studio.Facts
	local function part(name: string, y: number): Studio.Part
		return {
			name = name,
			className = "MeshPart",
			size = { 1, 1, 1 },
			content = { mesh = `asset://mesh/{name}`, texture = "", surface = `asset://image/{name}` },
			frame = { 0, y, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 },
		}
	end
	return {
		studioVersion = "0.750.0.7502041",
		path = "Workspace.Villager",
		className = "Model",
		size = { 4, 6, 1.5 },
		parts = { part("Head", 2.5), part("UpperTorso", 1), part("LeftUpperLeg", -1.5) },
	}
end

describe("Studio avatars", function()
	it("calls the avatar generator with a baked R15 plus body for a skinned mesh brief", function()
		local made = assert((Studio.call(avatarBrief())))
		expect(made.tool):toBe "generate_avatar"
		expect(made.arguments.pipelineName):toBe "npc"
		expect(made.arguments.r15Plus):toBe(true)
		expect(made.arguments.dynamicHead):toBe(false)
	end)

	it("records each body part's frame from the root and its surface texture", function()
		local made = avatarBrief()
		local accepted = Studio.accept(made, assert((Studio.call(made))), avatarFacts(), {
			artifactId = "people.villager.v1.studio",
			digest = function(): string
				return string.rep("c", 64)
			end,
		})
		if not accepted.ok then
			error(accepted.reason)
		end
		expect(accepted.artifact.metadata["frame.Head"]):toBe "0.0000 2.5000 0.0000 1.0000 0.0000 0.0000 0.0000 1.0000 0.0000 0.0000 0.0000 1.0000"
		expect(accepted.artifact.metadata["content.Head.surface"]):toBe "asset://image/Head"
		expect(accepted.artifact.metadata["size.Head"]):toBe "1.000 1.000 1.000"
	end)

	it("requires exact avatar joint names", function()
		local request, read = avatarBrief(), avatarFacts()
		read.parts[1].name = "Head_geom"
		local result = Studio.accept(request, assert((Studio.call(request))), read, job)
		expect(not result.ok and result.stage == "parts"):toBe(true)
	end)

	it("reads a generated avatar back by its path", function()
		local script = Studio.readbackAt "Workspace.Villager"
		expect(string.find(script, 'gmatch("Workspace.Villager"', 1, true) ~= nil):toBe(true)
		expect(string.find(script, "ToObjectSpace", 1, true) ~= nil):toBe(true)
	end)
end)

return nil
