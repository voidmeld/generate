# Lint and diagnosis

Use this page when an asset request is refused, or when authored code names a delivered asset directly.

## Diagnose an asset request

A refused request names its cause in the error text or the returned `reason`. Find the text below, then open the owner.

| The refusal says | Cause | Owner |
| --- | --- | --- |
| `Generate brief ...` | The brief draft is malformed: an unsupported `kind`, a missing contract, a duplicate view or an unknown rights fact. | [Briefs](api.md#generatebrief) |
| `contains secret-shaped key` | A brief, descriptor, rights record or provider request carries a key such as `token`. | [Credentials](credentials.md#credential-records) |
| `Generate plan ...` or `Generate mutation stage ...` | A stage depends on a later stage, or a mutation declares no rollback. | [Plans](api.md#generateplan) |
| `Generate manifest ...` | The receipt is not accepted, changed after the run, or an artifact lacks an approval bound to its digest. | [Receipts](api.md#generatereceipt) |
| `unknown-history rights fact` or `without parent lineage` | A required rights fact or parent is missing. | [Rights](rights.md#parent-lineage) |
| A `stage` and `reason` from `Image.provider.run`, `Blender.run` or `Studio.accept` | The named stage refused the request, the tool, its output or the budget. | [Image providers](api.md#image-providers), [Blender](api.md#blender), [Studio](api.md#studio) |
| A delivery `verdict` of `hold` or `stop` | The reason column of the delivery table names the cause and whether a retry is safe. | [Direct delivery](api.md#direct-delivery) |

`Generate.needs.coverage` reports a semantic ID that a design needs but nothing delivered as `missing`.

## Consumer lint rule

Add the installed `src/checks/lint-rules/generate_boundaries.luau` to Lute's `rulepaths` for authored code and designs:

```luau
return {
	lute = {
		lint = {
			rulepaths = { ".lpm/generate@<commit>/src/checks/lint-rules/generate_boundaries.luau" },
		},
	},
}
```

Keep provider records, delivery manifests and native adapter fixtures outside that scope. The `asset` category reports:

- a literal numeric asset URI, including one assembled from a literal prefix and a literal number;
- a numeric constant or property whose name ends in asset, mesh, model, cage, texture, animation, sound or image ID;
- a direct entry in a map such as `ASSET_IDS` or `modelByKey`;
- an integer of at least nine digits in an ambiguous field such as `color`, `mesh` or `texture`.

It permits a runtime address assembled from delivered data. Computed strings and manifest coverage require a separate check; [`Roblox.assetClosure`](api.md#asset-closure) reports both for a whole project.

To fix a finding, write `asset:inventory.map` in the design. Pass the result of `Generate.needs.lookup(manifest, address)` to the renderer through a resolver and run `Generate.needs.coverage` on the requested IDs.

## Source checks in this repository

The gate checks strict Luau, explicit types, casts, comments, boundaries, public API documentation and consumer leakage. Authored-brief diagnostics belong to the consumer. Run `lute run tools/gate.luau --tier fast` for the maintained source checks.
