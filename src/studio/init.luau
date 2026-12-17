--!strict

local Generate = require "./core"
local Types = require "./core/types"

export type Arguments = { [string]: string | number | boolean | { [string]: number } }
export type Call = { tool: string, arguments: Arguments }
export type Part = {
	name: string,
	className: string,
	size: { number },
	content: { [string]: string },
	frame: { number }?,
}
export type Clip = { length: number, loop: boolean, poses: { string }, published: string? }
export type Facts = {
	studioVersion: string,
	path: string,
	className: string,
	size: { number },
	triangles: number?,
	parts: { Part },
	clip: Clip?,
}
export type Job = {
	artifactId: string,
	semanticId: string?,
	sizeTolerance: number?,
	digest: (text: string) -> string,
	attempt: number?,
	rights: Types.RightsFactsDraft?,
}
export type Stage = "call" | "facts" | "parts" | "size" | "budget" | "record"
export type Result =
	{
		ok: true,
		artifact: Generate.Artifact,
		derivation: Generate.Derivation,
	}
	| { ok: false, stage: Stage, reason: string }

local MEDIA_TYPE = "application/x-roblox-instance"
local TOOLS: { [Types.AssetKind]: string } = {
	["rigid-mesh"] = "generate_mesh",
	["modular-mesh"] = "generate_mesh",
	material = "generate_material",
	texture = "generate_texture",
	animation = "generate_animation",
	["skinned-mesh"] = "generate_avatar",
}

local function number3(value: unknown): { number }?
	if type(value) ~= "table" then
		return nil
	end
	local items: { number } = {}
	for _, item in value do
		if type(item) ~= "number" then
			return nil
		end
		table.insert(items, item)
	end
	return if #items == 3 then items else nil
end

local function strings(value: unknown): { string }
	local out: { string } = {}
	if type(value) == "table" then
		for _, item in value do
			if type(item) == "string" then
				table.insert(out, item)
			end
		end
	end
	return out
end

local function prompt(brief: Types.Brief): string
	local intent = brief.intent
	local parts = { intent.role }
	if intent.style then
		table.insert(parts, intent.style)
	end
	if intent.description then
		table.insert(parts, intent.description)
	end
	return table.concat(parts, ". ")
end

local function call(brief: Types.Brief): (Call?, string?)
	local tool = TOOLS[brief.kind]
	if tool == nil then
		return nil, `Studio generation has no tool for {brief.kind}`
	end
	local arguments: Arguments = { textPrompt = prompt(brief) }
	local hint = brief.constraints.hintImage
	if hint ~= nil then
		if tool ~= "generate_mesh" or type(hint) ~= "string" or not hint:match "^IMAGEID_[%w_%-]+$" then
			return nil, "hintImage requires a Studio mesh and an IMAGEID_ identifier"
		end
		arguments.hintImage = hint
	end
	if tool == "generate_mesh" then
		local size = number3(brief.constraints.size)
		if size then
			arguments.size = { x = size[1], y = size[2], z = size[3] }
		end
		local triangles = brief.constraints.triangles
		if type(triangles) == "number" then
			if triangles < 12 or triangles > 20000 or triangles % 1 ~= 0 then
				return nil, "a Studio mesh budget is a whole number from 12 to 20000 triangles"
			end
			arguments.maxTriangles = triangles
		end
		local names = strings(brief.constraints.parts)
		if #names > 8 then
			return nil, "Studio mesh generation names at most 8 parts"
		end
		if #names > 0 then
			arguments.segmentation = "explicit"
			arguments.partNames = table.concat(names, ", ")
		else
			arguments.segmentation = "none"
		end
	elseif tool == "generate_avatar" then
		local pipeline = brief.constraints.pipeline
		arguments.pipelineName = if type(pipeline) == "string" then pipeline else "npc"
		arguments.r15Plus = brief.constraints.r15Plus ~= false
		arguments.dynamicHead = false
	elseif tool == "generate_animation" then
		arguments.datamodel_type = "Edit"
		local seconds = brief.constraints.seconds
		if type(seconds) == "number" then
			if seconds < 1 or seconds > 30 then
				return nil, "a Studio animation lasts 1 to 30 seconds"
			end
			arguments.duration = seconds
		end
	end
	return { tool = tool, arguments = arguments }, nil
end

local function canonicalFacts(facts: Facts): string
	local parts: { string } = {}
	for _, part in facts.parts do
		local content: { string } = {}
		for key, value in part.content do
			table.insert(content, `{key}={value}`)
		end
		table.sort(content)
		local frame = part.frame
		local placed = if frame then table.concat(frame, ",") else ""
		table.insert(
			parts,
			`{part.name}|{part.className}|{part.size[1]},{part.size[2]},{part.size[3]}|{table.concat(content, ";")}|{placed}`
		)
	end
	table.sort(parts)
	local clip = facts.clip
	local motion = ""
	if clip then
		local poses = table.clone(clip.poses)
		table.sort(poses)
		motion = `clip|{clip.length}|{clip.loop}|{clip.published or ""}|{table.concat(poses, ",")}\n`
	end
	return `{facts.path}\n{facts.className}\n{facts.size[1]},{facts.size[2]},{facts.size[3]}\n{table.concat(parts, "\n")}\n{motion}`
end

local function failure(stage: Stage, reason: string): Result
	return { ok = false, stage = stage, reason = reason }
end

local function record(brief: Types.Brief, made: Call, facts: Facts, job: Job, metadata: { [string]: string }): Result
	local canonical = canonicalFacts(facts)
	local digest = job.digest(canonical)
	local artifact: Generate.Artifact = {
		id = job.artifactId,
		digest = digest,
		digestAlgorithm = "sha256",
		mediaType = MEDIA_TYPE,
		byteCount = #canonical,
		locator = facts.path,
		semanticId = job.semanticId or brief.delivery.semanticId,
		metadata = metadata,
	}
	local draft: Generate.DerivationDraft = {
		artifactId = job.artifactId,
		artifactDigest = digest,
		origin = "original",
		invocation = {
			tool = "roblox-studio",
			toolVersion = facts.studioVersion,
			provider = "roblox-studio",
			model = made.tool,
			parametersFingerprint = Generate.fingerprint(made.arguments),
			deterministic = false,
		},
		attempt = job.attempt,
		rights = job.rights,
	}
	local recorded, derivation = pcall(Generate.derivation, draft)
	if not recorded then
		return failure("record", tostring(derivation))
	end
	return { ok = true, artifact = artifact, derivation = derivation }
end

local function animation(brief: Types.Brief, made: Call, facts: Facts, job: Job): Result
	local clip = facts.clip
	local published = if clip then clip.published else nil
	if clip == nil or published == nil or published == "" then
		return failure("facts", "the readback names no animation clip or no published animation")
	end
	if clip.length <= 0 then
		return failure("facts", "the animation clip has no length")
	end
	local seconds = brief.constraints.seconds
	if type(seconds) == "number" then
		local tolerance = job.sizeTolerance or 0.1
		if math.abs(clip.length - seconds) > seconds * tolerance then
			return failure("size", `the clip lasts {clip.length} seconds, not {seconds}`)
		end
	end
	for _, joint in strings(brief.constraints.joints) do
		if not table.find(clip.poses, joint) then
			return failure("parts", `the clip does not pose {joint}`)
		end
	end
	return record(brief, made, facts, job, {
		className = facts.className,
		length = string.format("%.3f", clip.length),
		loop = tostring(clip.loop),
		["content.clip.animation"] = published,
	})
end

local function accept(brief: Types.Brief, made: Call, facts: Facts, job: Job): Result
	local expected, problem = call(brief)
	if not expected then
		return failure("call", problem or "the brief has no Studio call")
	end
	if expected.tool ~= made.tool or Generate.canonical(expected.arguments) ~= Generate.canonical(made.arguments) then
		return failure("call", "the call that ran is not the call the brief makes")
	end
	if type(facts.studioVersion) ~= "string" or facts.studioVersion == "" then
		return failure("facts", "the readback names no Studio version")
	end
	if expected.tool == "generate_animation" then
		return animation(brief, made, facts, job)
	end
	if #facts.parts == 0 then
		return failure("facts", "the readback names no parts")
	end
	local available: { [string]: boolean } = {}
	for _, part in facts.parts do
		available[part.name] = true
		local hasContent = false
		for _, value in part.content do
			if value ~= "" then
				hasContent = true
			end
		end
		if not hasContent then
			return failure("parts", `{part.name} has no generated content`)
		end
	end
	local named = strings(brief.constraints.parts)
	if expected.tool == "generate_mesh" and #named == 0 and #facts.parts > 1 then
		return failure("parts", `Studio split a single-mesh brief into {#facts.parts} parts`)
	end
	table.sort(named)
	for _, name in named do
		local key = name
		if not available[key] and expected.tool == "generate_mesh" then
			key = `{name}_geom`
		end
		if not available[key] then
			return failure("parts", `the readback has no part named {name}`)
		end
		available[key] = nil
	end
	local size = number3(brief.constraints.size)
	if size then
		local tolerance = job.sizeTolerance or 0.1
		for axis = 1, 3 do
			if facts.size[axis] > size[axis] * (1 + tolerance) then
				return failure("size", `the model is {facts.size[axis]} on axis {axis}, over {size[axis]}`)
			end
		end
	end
	local budget = made.arguments.maxTriangles
	if type(budget) == "number" and facts.triangles and facts.triangles > budget then
		return failure("budget", `the model has {facts.triangles} triangles, over {budget}`)
	end
	local metadata: { [string]: string } = {
		className = facts.className,
		size = string.format("%.3f %.3f %.3f", facts.size[1], facts.size[2], facts.size[3]),
		parts = tostring(#facts.parts),
		triangles = if facts.triangles then tostring(facts.triangles) else "unknown",
	}
	for _, part in facts.parts do
		for key, value in part.content do
			metadata[`content.{part.name}.{key}`] = value
		end
		local frame = part.frame
		if frame then
			local numbers: { string } = {}
			for _, value in frame do
				table.insert(numbers, string.format("%.4f", value))
			end
			metadata[`frame.{part.name}`] = table.concat(numbers, " ")
		end
		metadata[`size.{part.name}`] = string.format("%.3f %.3f %.3f", part.size[1], part.size[2], part.size[3])
	end
	return record(brief, made, facts, job, metadata)
end

local BY_TAG = [==[
local root = game:GetService("CollectionService"):GetTagged(%q)[1]
]==]

local BY_PATH = [==[
local root = game
for name in string.gmatch(%q, "[^%%.]+") do
	root = if root then root:FindFirstChild(name) else nil
end
]==]

local READBACK = [==[
if not root then
	return "{}"
end
local assets = game:GetService("AssetService")
local http = game:GetService("HttpService")
if root:IsA("KeyframeSequence") then
	local frames = root:GetKeyframes()
	local length = 0
	local seen = {}
	local poses = {}
	for _, frame in frames do
		length = math.max(length, frame.Time)
		for _, pose in frame:GetDescendants() do
			if pose:IsA("Pose") and not seen[pose.Name] then
				seen[pose.Name] = true
				table.insert(poses, pose.Name)
			end
		end
	end
	table.sort(poses)
	return http:JSONEncode({
		studioVersion = version(),
		path = root:GetFullName(),
		className = root.ClassName,
		size = { 0, 0, 0 },
		parts = {},
		clip = { length = length, loop = root.Loop, poses = poses },
	})
end
local function size(instance)
	if instance:IsA("Model") then
		local _, extent = instance:GetBoundingBox()
		return { extent.X, extent.Y, extent.Z }
	elseif instance:IsA("BasePart") then
		return { instance.Size.X, instance.Size.Y, instance.Size.Z }
	end
	return { 0, 0, 0 }
end
local anchor = root:FindFirstChild("HumanoidRootPart")
local origin = if anchor and anchor:IsA("BasePart") then anchor.CFrame elseif root:IsA("Model") then root:GetPivot() elseif root:IsA("BasePart") then root.CFrame else CFrame.identity
local parts = {}
local triangles = 0
local counted = true
local candidates = root:GetDescendants()
table.insert(candidates, root)
for _, item in candidates do
	if item:IsA("MeshPart") then
		local content = { mesh = tostring(item.MeshContent.Uri or ""), texture = tostring(item.TextureContent.Uri or "") }
		for _, child in item:GetChildren() do
			if child:IsA("SurfaceAppearance") then
				content.surface = tostring(child.ColorMap)
			end
		end
		local ok, editable = pcall(function()
			return assets:CreateEditableMeshAsync(item.MeshContent)
		end)
		if ok then
			triangles += #editable:GetFaces()
			editable:Destroy()
		else
			counted = false
		end
		table.insert(parts, {
			name = item.Name,
			className = item.ClassName,
			size = size(item),
			content = content,
			frame = { origin:ToObjectSpace(item.CFrame):GetComponents() },
		})
	end
end
return http:JSONEncode({
	studioVersion = version(),
	path = root:GetFullName(),
	className = root.ClassName,
	size = size(root),
	triangles = if counted then triangles else nil,
	parts = parts,
})
]==]

local function readback(tag: string): string
	return string.format(BY_TAG, tag) .. READBACK
end

local function readbackAt(path: string): string
	return string.format(BY_PATH, path) .. READBACK
end

return table.freeze {
	MEDIA_TYPE = MEDIA_TYPE,
	call = call,
	accept = accept,
	readback = readback,
	readbackAt = readbackAt,
}
