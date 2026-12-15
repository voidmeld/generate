--!strict

local Types = require "./types"

export type Need = {
	id: string,
	kind: string,
	field: string?,
	node: string?,
	size: { number }?,
}

export type Style = {
	version: string,
	role: string,
	style: string?,
	target: string,
	review: {
		rubric: string,
		rubricFingerprint: string,
		views: { string },
		blindness: Types.ReviewRequirement?,
		independence: Types.ReviewRequirement?,
	},
	kinds: { [string]: Types.AssetKind },
}

type Held = { kind: Types.AssetKind, size: { number }?, usedBy: { string } }

export type Coverage = { missing: { string }, unused: { string } }
export type Result = { ok: true, briefs: { Types.BriefDraft } } | { ok: false, reason: string }

local function briefs(needs: { Need }, style: Style): Result
	local order: { string } = {}
	local merged: { [string]: Held } = {}
	for _, need in needs do
		local kind = style.kinds[need.kind]
		if kind == nil then
			return {
				ok = false,
				reason = `{need.id} needs a {need.kind}, which the style does not map to an asset kind`,
			}
		end
		local existing = merged[need.id]
		local held: Held
		if existing == nil then
			local fresh: Held = { kind = kind, usedBy = {} }
			held = fresh
			merged[need.id] = fresh
			table.insert(order, need.id)
		else
			held = existing
		end
		if held.kind ~= kind then
			return { ok = false, reason = `{need.id} is needed as both {held.kind} and {kind}` }
		end
		local size = need.size
		if size then
			local current = held.size
			held.size = if current
				then { math.max(current[1], size[1]), math.max(current[2], size[2]), math.max(current[3], size[3]) }
				else { size[1], size[2], size[3] }
		end
		local user = need.node or need.field
		if user and not table.find(held.usedBy, user) then
			table.insert(held.usedBy, user)
		end
	end
	table.sort(order)
	local out: { Types.BriefDraft } = {}
	for _, id in order do
		local held = merged[id]
		table.sort(held.usedBy)
		local constraints: { [string]: unknown } = { usedBy = held.usedBy }
		if held.size then
			constraints.size = held.size
		end
		table.insert(out, {
			id = `{id}.{style.version}`,
			kind = held.kind,
			intent = { role = `{style.role}: {id}`, style = style.style },
			constraints = constraints,
			review = {
				rubric = style.review.rubric,
				rubricFingerprint = style.review.rubricFingerprint,
				views = table.clone(style.review.views),
				blindness = style.review.blindness,
				independence = style.review.independence,
			},
			delivery = { semanticId = id, target = style.target },
		})
	end
	return { ok = true, briefs = out }
end

local function lookup(
	manifest: Types.DeliveryManifest,
	address: (entry: Types.DeliveryEntry) -> string?
): { [string]: string }
	local out: { [string]: string } = {}
	for _, entry in manifest.entries do
		local value = address(entry)
		if value ~= nil then
			out[entry.semanticId] = value
		end
	end
	return out
end

local function catalog(
	entries: { { semanticId: string, address: string } },
	delivered: { [string]: string }?
): { [string]: string }
	local out: { [string]: string } = {}
	for id, address in delivered or {} do
		out[id] = address
	end
	for _, entry in entries do
		local id, address = entry.semanticId, entry.address
		if not id:find "%S" then
			error("Generate catalog requires a semantic ID", 2)
		end
		if not address:find "%S" then
			error(`Generate catalog requires an address for {id}`, 2)
		end
		if out[id] ~= nil and out[id] ~= address then
			error(`Generate catalog has conflicting addresses for {id}`, 2)
		end
		out[id] = address
	end
	return out
end

local function coverage(needs: { Need }, resolved: { [string]: string }): Coverage
	local wanted: { [string]: boolean } = {}
	local missing: { string } = {}
	for _, need in needs do
		if not wanted[need.id] then
			wanted[need.id] = true
			if resolved[need.id] == nil then
				table.insert(missing, need.id)
			end
		end
	end
	local unused: { string } = {}
	for id in resolved do
		if not wanted[id] then
			table.insert(unused, id)
		end
	end
	table.sort(missing)
	table.sort(unused)
	return { missing = missing, unused = unused }
end

return table.freeze { briefs = briefs, lookup = lookup, catalog = catalog, coverage = coverage }
