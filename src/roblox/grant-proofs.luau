--!strict
local Wire = require "./wire"
export type GrantProof = { path: string, sha256: string, assetIds: { string } }
local function idSet(ids: { string }): { [string]: boolean }
	local result = {}
	for _, id in ids do
		result[id] = true
	end
	return result
end

local function pendingIds(wanted: { string }, seen: { [string]: boolean }): { string }
	local pending = {}
	for _, id in wanted do
		if not seen[id] then
			table.insert(pending, id)
		end
	end
	return pending
end

local function pending(
	proofs: { GrantProof },
	wanted: { string },
	readVerified: (GrantProof) -> { string }?
): ({ string }?, string)
	local allowed = idSet(wanted)
	local seen: { [string]: boolean } = {}
	for key in proofs do
		if type(key) ~= "number" or key < 1 or key > #proofs or key % 1 ~= 0 then
			return nil, "retained proofs must be a dense array"
		end
	end
	local paths: { [string]: boolean } = {}
	for _, proof in proofs do
		if
			type(proof.path) ~= "string"
			or type(proof.sha256) ~= "string"
			or paths[proof.path]
			or type(proof.assetIds) ~= "table"
			or #proof.assetIds == 0
			or not Wire.sameIds(proof.assetIds, proof.assetIds)
		then
			return nil, "malformed or duplicate retained grant proof"
		end
		paths[proof.path] = true
		local ok, ids = pcall(readVerified, proof)
		if not ok or ids == nil then
			return nil, "retained grant receipt missing, changed or outside exact scope: " .. proof.path
		end
		for _, id in proof.assetIds do
			if not allowed[id] or seen[id] or table.find(ids, id) == nil then
				return nil, "retained receipt does not prove unique grant: " .. tostring(id)
			end
			seen[id] = true
		end
	end
	return pendingIds(wanted, seen), ""
end

export type Candidate = {
	digest: () -> string,
	claimed: { string },
	readVerified: (GrantProof) -> { string }?,
	witnessed: (() -> { string })?,
}

local function select(
	wanted: { string },
	paths: { string },
	open: (string) -> Candidate?,
	onVisit: ((number, number) -> ())?,
	onError: ((string, string) -> ())?
): ({ GrantProof }, { string }, { [string]: string })
	local allowed, granted, resolved = idSet(wanted), {}, {}
	local remaining = #wanted
	local rejected: { [string]: string } = {}
	local proofs: { GrantProof } = {}
	local ordered = table.clone(paths)
	table.sort(ordered)
	local function resolve(id: string)
		if allowed[id] and not resolved[id] then
			resolved[id] = true
			remaining -= 1
		end
	end
	for index, path in ordered do
		if onVisit then
			onVisit(index, #ordered)
		end
		local candidate = open(path)
		if candidate == nil then
			continue
		end
		local relevant = false
		for _, id in candidate.claimed do
			if allowed[id] and not granted[id] then
				relevant = true
				break
			end
		end
		if not relevant then
			continue
		end
		local proof: GrantProof = { path = path, sha256 = candidate.digest(), assetIds = {} }
		local ok, ids = pcall(candidate.readVerified, proof)
		if not ok or ids == nil then
			rejected[path] = if ok
				then "scope, binding or digest checks refused it"
				else "read or validation raised: " .. tostring(ids)
			if not ok and onError then
				onError(path, tostring(ids))
			end
			continue
		end
		for _, id in ids do
			if allowed[id] and not granted[id] then
				granted[id] = true
				resolve(id)
				table.insert(proof.assetIds, id)
			end
		end
		if #proof.assetIds > 0 then
			table.insert(proofs, proof)
			if candidate.witnessed then
				for _, id in candidate.witnessed() do
					resolve(id)
				end
			end
		end
		if remaining == 0 then
			break
		end
	end
	return proofs, pendingIds(wanted, granted), rejected
end

return { pending = pending, select = select, idSet = idSet, pendingIds = pendingIds }
