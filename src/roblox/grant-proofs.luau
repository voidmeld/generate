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
return { pending = pending }
