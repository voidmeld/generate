# Permissions

A universe can load a restricted asset only when the asset's creator grants that universe the `Use` action. This guide grants a set of assets and checks the result. The [API](api.md#permission-flow) owns each call's contract, and [credentials](credentials.md) lists the key scopes.

## Grant a set of assets

`Roblox.permissionFlow.run` takes the set through every step:

| Step | What it establishes |
| --- | --- |
| Order the set | Sorted chunks of at most 50 unique IDs, and one digest for the set. |
| Check earlier attempts | No retained file forbids a new batch. |
| Check who holds the key | The key's user is a current member of the group that owns the universe, with recorded roles. |
| Grant each chunk once | A write-ahead file before each PATCH and a terminal file after it. |
| Check the result | An observation shows the universe holding every asset. |

```luau
local Roblox = require "@generate/src/roblox"
local result = Roblox.permissionFlow.run(config, assetIds)
if result.status ~= "complete" then
	report(result.status, result.reason)
end
```

The [permission flow example](../examples/permission-flow.luau) runs it against an in-memory store and a scripted transport. Read the [status table](api.md#permission-flow) before you act on a result. A repeated call never sends a chunk twice. After `refused`, fix the cause and call again. After `hold`, reconcile the chunk first.

## Keep the journal

Give the flow a [file store](api.md#journal-store) with an exclusive `create` on durable storage and one retention root per destination and closure. The [journal](api.md#permission-journal) owns the file names. Keep every file: a later run reads them to decide what is already granted and what must not be sent again.

Two flows that start the same set at once cannot both send a chunk. The second one returns `refused` or `hold` and names the chunk. Run it again after the first one ends.

When you move old files to another directory, pass that directory in `retained`. The flow then still sees their attempts.

## Prove the grant holds

Pass `holds` to make the flow check an observation once the grant is recorded. Write the reader against a source that reflects the universe itself, and return `held` only for an asset that source confirmed.

```luau
holds = {
	source = "studio-load-probe",
	read = function(universeId, assetIds)
		return readProbeResults(universeId, assetIds)
	end,
}
```

Without `holds`, `complete` means that the service confirmed each grant when it was sent. `Roblox.assetReadback.census` reports owners and moderation; it does not report which universes may use an asset.

## Resume after a hold

A `hold` means a grant was sent and its result is not recorded. Follow [recover from a hold](api.md#recover-from-a-hold); once the chunk is reconciled, a plain rerun finishes the set.

## Build your own flow

Use the parts when the flow does not fit, for example a universe that a user owns. Check earlier attempts first:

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
```

Then prepare the chunks and run them with your own [batch host](api.md#permission-batches):

```luau
local chunks = Roblox.permissionGrant.chunks(pendingIds, 50)
local outcomes = {}
local ok, terminal, reason = Roblox.permissionBatch.run(chunks, outcomes, host)
```

The [permission batch example](../examples/permission-batch.luau) writes such a host.

## Limits

- `subjectAuthority` binds a universe that a group owns. The flow refuses any other owner.
- An observation is as true as its reader. Generate reads no permission state itself.
- Generate holds no key, and a refused step opens no other way to grant.
