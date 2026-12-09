--!strict

local Codec = require "./codec"
local Generate = require "../core"
local Measure = require "./measure"
local Secret = require "../core/secret"
local Types = require "../core/types"

export type Input = { role: string, bytes: string }

export type Request = {
	provider: string,
	model: string,
	prompt: string,
	width: number,
	height: number,
	seed: string?,
	inputs: { Input }?,
	parameters: { [string]: string }?,
}

export type Reply = {
	bytes: string,
	mediaType: string,
	provider: string,
	model: string,
	seed: string?,
	costMicros: number?,
}

export type Config = {
	generate: (request: Request) -> Reply,
	digest: Codec.Digest,
	bounds: Measure.Bounds,
	tool: string,
	toolVersion: string,
}

export type Job = {
	artifactId: string,
	locator: string,
	semanticId: string?,
	request: Request,
	parents: { Generate.ParentRef }?,
	rights: Types.RightsFactsDraft?,
	attempt: number?,
}

export type InputRecord = { role: string, sha256: string, byteCount: number }

export type Parameters = {
	provider: string,
	model: string,
	prompt: string,
	width: number,
	height: number,
	seed: string?,
	inputs: { InputRecord },
	parameters: { [string]: string },
}

export type Success = {
	ok: true,
	bytes: string,
	parameters: Parameters,
	measurement: Measure.Measurement,
	artifact: Generate.Artifact,
	derivation: Generate.Derivation,
}

export type Failure = {
	ok: false,
	stage: "request" | "provider" | "reply" | "measure" | "record",
	reason: string,
	bytes: string?,
}

export type Result = Success | Failure

local MEDIA_TYPE = Measure.MEDIA_TYPE

local function failure(
	stage: "request" | "provider" | "reply" | "measure" | "record",
	reason: string,
	bytes: string?
): Result
	return { ok = false, stage = stage, reason = reason, bytes = bytes }
end

local function text(value: unknown): boolean
	return type(value) == "string" and value ~= ""
end

local function whole(value: unknown): boolean
	return type(value) == "number" and value >= 1 and value % 1 == 0
end

local function describe(config: Config, request: Request): (Parameters?, string?)
	if not text(request.provider) or not text(request.model) then
		return nil, "the request must name the provider and the model"
	end
	if not text(request.prompt) then
		return nil, "the request carries no prompt"
	end
	if not whole(request.width) or not whole(request.height) then
		return nil, "the request size must be whole positive numbers"
	end
	if request.seed ~= nil and not text(request.seed) then
		return nil, "the request seed must be a non-empty string"
	end
	local inputs: { InputRecord } = {}
	local roles: { [string]: boolean } = {}
	for index, input in request.inputs or {} do
		if not text(input.role) or roles[input.role] then
			return nil, ("input %d needs a unique role"):format(index)
		end
		if not text(input.bytes) then
			return nil, ("input %q carries no bytes"):format(input.role)
		end
		roles[input.role] = true
		table.insert(inputs, { role = input.role, sha256 = config.digest(input.bytes), byteCount = #input.bytes })
	end
	table.sort(inputs, function(left: InputRecord, right: InputRecord): boolean
		return left.role < right.role
	end)
	local parameters: { [string]: string } = {}
	for key, value in request.parameters or {} do
		if type(key) ~= "string" or type(value) ~= "string" then
			return nil, "request parameters must map strings to strings"
		end
		parameters[key] = value
	end
	return {
		provider = request.provider,
		model = request.model,
		prompt = request.prompt,
		width = request.width,
		height = request.height,
		seed = request.seed,
		inputs = inputs,
		parameters = parameters,
	},
		nil
end

local function copyRequest(request: Request): Request
	local inputs: { Input } = {}
	for _, input in request.inputs or {} do
		table.insert(inputs, { role = input.role, bytes = input.bytes })
	end
	return {
		provider = request.provider,
		model = request.model,
		prompt = request.prompt,
		width = request.width,
		height = request.height,
		seed = request.seed,
		inputs = inputs,
		parameters = table.clone(request.parameters or {}),
	}
end

local function run(config: Config, job: Job): Result
	if not text(config.tool) or not text(config.toolVersion) then
		return failure("request", "the adapter must name its tool and tool version")
	end
	if not text(job.artifactId) or not text(job.locator) then
		return failure("request", "the job must name the artifact id and the locator of its bytes")
	end
	local parameters, invalid = describe(config, job.request)
	if parameters == nil then
		return failure("request", invalid or "the request is invalid")
	end
	local clean, secret = pcall(Secret.validate, parameters, "the provider request")
	if not clean then
		return failure("request", tostring(secret))
	end
	local fingerprint = Generate.fingerprint(parameters)

	local called, reply = pcall(config.generate, copyRequest(job.request))
	if not called then
		return failure("provider", tostring(reply))
	end
	if type(reply) ~= "table" or not text(reply.bytes) then
		return failure("reply", "the provider returned no image bytes")
	end
	local bytes = reply.bytes
	if reply.mediaType ~= MEDIA_TYPE then
		return failure(
			"reply",
			("the provider returned %s; measurement needs %s"):format(tostring(reply.mediaType), MEDIA_TYPE),
			bytes
		)
	end
	if reply.provider ~= parameters.provider then
		return failure("reply", "the reply names a different provider from the request", bytes)
	end
	if not text(reply.model) then
		return failure("reply", "the reply names no model", bytes)
	end
	if reply.seed ~= nil and not text(reply.seed) then
		return failure("reply", "the reply seed must be a non-empty string", bytes)
	end
	if reply.costMicros ~= nil and (type(reply.costMicros) ~= "number" or reply.costMicros < 0) then
		return failure("reply", "the reply cost must be a non-negative number", bytes)
	end

	local measured = Measure.measure({ digest = config.digest, bounds = config.bounds }, bytes)
	if not measured.ok then
		return failure("measure", measured.diagnostic, bytes)
	end
	local measurement = measured.measurement
	local artifact = Measure.artifact(
		{ digest = config.digest, bounds = config.bounds },
		job.artifactId,
		job.locator,
		measurement,
		job.semanticId
	)
	local inputDigests: { string } = {}
	for _, input in parameters.inputs do
		table.insert(inputDigests, input.sha256)
	end
	local parents = job.parents or {}
	local draft: Generate.DerivationDraft = {
		artifactId = job.artifactId,
		artifactDigest = measurement.digest,
		origin = if #parents > 0 then "derived" else "original",
		parents = parents,
		inputDigests = inputDigests,
		invocation = {
			tool = config.tool,
			toolVersion = config.toolVersion,
			provider = reply.provider,
			model = reply.model,
			seed = reply.seed or parameters.seed,
			parametersFingerprint = fingerprint,
			deterministic = false,
			costMicros = reply.costMicros,
		},
		environment = { requestedModel = parameters.model },
		attempt = job.attempt,
		rights = job.rights,
	}
	local recorded, derivation = pcall(Generate.derivation, draft)
	if not recorded then
		return failure("record", tostring(derivation), bytes)
	end
	return {
		ok = true,
		bytes = bytes,
		parameters = parameters,
		measurement = measurement,
		artifact = artifact,
		derivation = derivation,
	}
end

return {
	MEDIA_TYPE = MEDIA_TYPE,
	run = run,
}
