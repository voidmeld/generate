--!strict

local Generate = require "../src/core"

local CANDIDATE = "example.wall.candidate"
local function wall(digest: string): { Generate.ArtifactRef }
	return { { id = "wall", digest = string.rep(digest, 64), digestAlgorithm = "sha256" } }
end

local history = Generate.revisionLedger(CANDIDATE, {
	{ revision = 1, producer = "example-author", outcome = "rejected", packetId = "example.wall.v1/packet" },
	{ revision = 2, producer = "example-author", outcome = "unresolved", packetId = "example.wall.v2/packet" },
})

local rolled = Generate.rollCandidate(history, { producer = "example-author", artifacts = wall "b" })

local settled = Generate.revisionLedger(CANDIDATE, {
	{ revision = 1, producer = "example-author", outcome = "rejected" },
	{ revision = 2, producer = "example-author", outcome = "unresolved" },
	{ revision = 3, producer = "example-author", outcome = "approved" },
})

local reroll: Generate.RevisionRollDraft = { producer = "example-author", artifacts = wall "a" }
local refused = select(2, pcall(Generate.rollCandidate, settled, reroll))
local superseding = table.clone(reroll)
superseding.supersede = true

print(history.head.outcome)
print(tostring(history.nextRevision))
print(rolled.candidateId .. " revision " .. tostring(rolled.revision))
print(tostring(settled.settled))
print(tostring(refused))
print("supersede to revision " .. tostring(Generate.rollCandidate(settled, superseding).revision))

return { history = history, rolled = rolled, settled = settled }
