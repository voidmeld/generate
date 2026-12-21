# Permissions

A universe can load a restricted asset only when the asset's creator grants that universe the `Use` action. This guide grants a set of assets in journaled chunks. The [API](api.md#permission-grants) owns each call's contract, and [credentials](credentials.md) lists the key scopes.

## The steps

| Step | Module | What it establishes |
| --- | --- | --- |
| Check who holds the key | `Roblox.permissionGrant.subjectAuthority` | The key's user is a current member of the group that owns the universe, with recorded roles. |
| Check earlier attempts | `Roblox.permissionJournal.problem` | No retained file forbids a new batch. |
| Subtract proven grants | `Roblox.grantProofs.select` and `pending` | Assets with a verified receipt are not granted again. |
| Order the rest | `Roblox.permissionGrant.chunks` | Sorted chunks of at most 50 unique IDs. |
| Grant each chunk once | `Roblox.permissionBatch.run` | A write-ahead file before each PATCH and a terminal file after it. |

A step that refuses ends the flow. An attempted chunk without a confirmed result is terminal: reconcile it outside Generate before a new batch.

## Check earlier attempts

A source can have receipts in several retention directories. The scan checks their [file names](api.md#permission-journal), statuses and write-ahead partners. Supply both binding checks to also verify the recorded ordered chunks.

```luau
local Journal = Roblox.permissionJournal
local scope = { root = outputDirectory, source = commit, closure = closureDigest }
local problem = Journal.problem(scope, { outputDirectory, retainedDirectory }, {
	contract = "grants.v1", completed = "COMPLETE", chunkSize = 50,
}, {
	list = listPaths, read = readBytes, decode = decodeReceipt,
	sourceMatches = matchesFrozenSource, grantMatches = matchesGrantSet,
	reconciled = hasVerifiedReconciliation,
})
assert(problem == nil, problem)
local firstChunk = Journal.chunk(scope, grantSetDigest, 1)
```

## Run the batch

Prepare the chunks, bind the host to one authorized universe, and supply an immutable receipt store. For each new chunk the runner checks the exact prepared request, rechecks source policy, records intent and attempts one PATCH.

```luau
local chunks = Roblox.permissionGrant.chunks(pendingIds, 50)
local outcomes = {}
local ok, terminal, reason = Roblox.permissionBatch.run(chunks, outcomes, host)
if not ok then
	reportHold(terminal, reason)
end
```

The [permission batch example](../examples/permission-batch.luau) runs these steps against an in-memory store and a scripted transport.

## Limits

- A confirmed PATCH proves that the service accepted the grant at that time. It does not prove that the universe can still load the asset later.
- `Roblox.assetReadback.census` reports owners and moderation. It does not report which universes may use an asset.
- Generate holds no key, and a refused step opens no other way to grant.
