--!strict

local Generate = require "./core"
local Glb = require "./mesh/glb"
local GenerateTypes = require "./core/types"
local Json = require "./core/ordered-json"
local Script = require "./blender/script"

export type Shape = "block" | "cylinder" | "wedge"
export type Part = {
	name: string,
	shape: Shape,
	size: { number },
	position: { number },
	rotation: { number }?,
	color: { number },
	sides: number?,
	bevel: number?,
	roughness: number?,
}
export type Recipe = { parts: { Part } }
export type Ran = { ok: boolean, stdout: string, stderr: string }
export type Host = {
	run: (arguments: { string }) -> Ran,
	write: (path: string, text: string) -> (),
	read: (path: string) -> string,
	digest: (bytes: string) -> string,
	decode: Glb.Decode,
}
export type Config = { binary: string, scratch: string, host: Host }
export type Budget = { triangles: number, size: { number }? }
export type Job = {
	artifactId: string,
	locator: string,
	semanticId: string?,
	recipe: Recipe,
	budget: Budget,
	attempt: number?,
	rights: GenerateTypes.RightsFactsDraft?,
}
export type Stage = "recipe" | "tool" | "run" | "measure" | "budget" | "record"
export type Result =
	{
		ok: true,
		bytes: string,
		reading: Glb.Reading,
		artifact: Generate.Artifact,
		derivation: Generate.Derivation,
	}
	| { ok: false, stage: Stage, reason: string }

local MEDIA_TYPE = "model/gltf-binary"
local SHAPES: { [string]: boolean } = { block = true, cylinder = true, wedge = true }

local function finiteVector(value: { number }?, positive: boolean): boolean
	if value == nil or #value ~= 3 then
		return false
	end
	for _, component in value do
		if type(component) ~= "number" or component ~= component or math.abs(component) == math.huge then
			return false
		end
		if positive and component <= 0 then
			return false
		end
	end
	return true
end

local function validate(recipe: Recipe): string?
	if #recipe.parts == 0 then
		return "the recipe has no parts"
	end
	local names: { [string]: boolean } = {}
	for index, part in recipe.parts do
		local label = `part {index}`
		if type(part.name) ~= "string" or not string.match(part.name, "^[%a][%w_]*$") then
			return `{label} needs a name of letters, digits and underscores`
		end
		if names[part.name] then
			return `{part.name} appears twice`
		end
		names[part.name] = true
		if not SHAPES[part.shape] then
			return `{part.name} has an unknown shape`
		end
		if not finiteVector(part.size, true) then
			return `{part.name} needs three positive size components`
		end
		if not finiteVector(part.position, false) then
			return `{part.name} needs three finite position components`
		end
		if part.rotation ~= nil and not finiteVector(part.rotation, false) then
			return `{part.name} needs three finite rotation components`
		end
		local color = part.color
		if
			not finiteVector(color, false)
			or color[1] < 0
			or color[1] > 1
			or color[2] < 0
			or color[2] > 1
			or color[3] < 0
			or color[3] > 1
		then
			return `{part.name} needs a colour with three channels from 0 to 1`
		end
		local sides = part.sides
		if sides ~= nil and (sides % 1 ~= 0 or sides < 3 or sides > 64) then
			return `{part.name} needs between 3 and 64 sides`
		end
		local bevel = part.bevel
		if bevel ~= nil and not (bevel >= 0 and bevel < math.huge) then
			return `{part.name} needs a finite bevel of zero or more`
		end
		local roughness = part.roughness
		if roughness ~= nil and not (roughness >= 0 and roughness <= 1) then
			return `{part.name} needs a roughness from 0 to 1`
		end
	end
	return nil
end

local function vector(values: { number }): string
	local items: { string } = {}
	for _, value in values do
		table.insert(items, Json.number(value))
	end
	return "[" .. table.concat(items, ", ") .. "]"
end

local function encode(recipe: Recipe): string
	local parts: { string } = {}
	for _, part in recipe.parts do
		local entries: { { string } } = {
			{ "name", Json.string(part.name) },
			{ "shape", Json.string(part.shape) },
			{ "size", vector(part.size) },
			{ "position", vector(part.position) },
			{ "rotation", vector(part.rotation or { 0, 0, 0 }) },
			{ "color", vector(part.color) },
		}
		if part.sides then
			table.insert(entries, { "sides", Json.number(part.sides) })
		end
		if part.bevel then
			table.insert(entries, { "bevel", Json.number(part.bevel) })
		end
		if part.roughness then
			table.insert(entries, { "roughness", Json.number(part.roughness) })
		end
		table.insert(parts, Json.object(entries, 2))
	end
	return Json.object({ { "parts", Json.array(parts, 1) } }, 0) .. "\n"
end

local function failure(stage: Stage, reason: string): Result
	return { ok = false, stage = stage, reason = reason }
end

local function run(config: Config, job: Job): Result
	local problem = validate(job.recipe)
	if problem then
		return failure("recipe", problem)
	end
	local host = config.host
	local version = host.run { config.binary, "--version" }
	local toolVersion = if version.ok then string.match(version.stdout, "Blender (%d+%.%d+%.%d+)") else nil
	if not toolVersion then
		return failure("tool", "the Blender binary did not report a version")
	end
	local recipeText = encode(job.recipe)
	local scriptPath = `{config.scratch}/generate-blender.py`
	local fileName = string.gsub(job.artifactId, "[^%w%._%-]", function(character: string): string
		return ("%%%02X"):format(string.byte(character))
	end)
	local recipePath = `{config.scratch}/{fileName}.recipe.json`
	host.write(scriptPath, Script)
	host.write(recipePath, recipeText)
	local ran = host.run {
		config.binary,
		"--background",
		"--factory-startup",
		"--python",
		scriptPath,
		"--",
		recipePath,
		job.locator,
	}
	if not ran.ok or not string.find(ran.stdout, "generate-blender: exported", 1, true) then
		return failure("run", "Blender did not export the model")
	end
	local bytes = host.read(job.locator)
	local measured = Glb.read(bytes, host.decode)
	if not measured.ok then
		return failure("measure", measured.reason)
	end
	local reading = measured.reading
	if reading.triangles > job.budget.triangles then
		return failure(
			"budget",
			`the model has {reading.triangles} triangles, over the budget of {job.budget.triangles}`
		)
	end
	local extent = {
		reading.bounds.max.x - reading.bounds.min.x,
		reading.bounds.max.y - reading.bounds.min.y,
		reading.bounds.max.z - reading.bounds.min.z,
	}
	local size = job.budget.size
	if size then
		for axis = 1, 3 do
			if extent[axis] > size[axis] + 1e-4 then
				return failure(
					"budget",
					`the model is {extent[axis]} wide on axis {axis}, over the size of {size[axis]}`
				)
			end
		end
	end
	local digest = host.digest(bytes)
	local artifact: Generate.Artifact = {
		id = job.artifactId,
		digest = digest,
		digestAlgorithm = "sha256",
		mediaType = MEDIA_TYPE,
		byteCount = #bytes,
		locator = job.locator,
		semanticId = job.semanticId,
		metadata = {
			triangles = tostring(reading.triangles),
			vertices = tostring(reading.vertices),
			primitives = tostring(#reading.primitives),
			width = Json.number(extent[1]),
			height = Json.number(extent[2]),
			depth = Json.number(extent[3]),
		},
	}
	local draft: Generate.DerivationDraft = {
		artifactId = job.artifactId,
		artifactDigest = digest,
		origin = "original",
		invocation = {
			tool = "blender",
			toolVersion = toolVersion,
			parametersFingerprint = Generate.fingerprint(recipeText),
			deterministic = true,
		},
		attempt = job.attempt,
		rights = job.rights,
	}
	local recorded, derivation = pcall(Generate.derivation, draft)
	if not recorded then
		return failure("record", tostring(derivation))
	end
	return { ok = true, bytes = bytes, reading = reading, artifact = artifact, derivation = derivation }
end

return table.freeze { MEDIA_TYPE = MEDIA_TYPE, script = Script, validate = validate, encode = encode, run = run }
