# Roblox API

| Call / value | Contract |
| --- | --- |
| [`Roblox.destination(draft)`](#roblox-destinations) / `Roblox.readDestination(dest)` | Normalize and read a Roblox `Generate.Destination`. |
| [`Roblox.delivery`](#direct-delivery) | Direct Open Cloud & native Studio delivery: `Roblox.delivery.upload`, `Roblox.delivery.queue`, `Roblox.delivery.status`, `Roblox.delivery.attach`, `Roblox.delivery.reconcile`, `Roblox.delivery.key`, `Roblox.delivery.provenance`, `Roblox.delivery.native.save`, `Roblox.delivery.native.adopt`, `Roblox.delivery.native.attributeStore`, `Roblox.delivery.native.records`. |
| [`Roblox.deliveryStore.files(host)`](#delivery-journal) | Append-only fingerprinted file journal (`DeliveryJournal`). |
| [`Roblox.permissionGrant`](#permission-grants) | `Roblox.permissionGrant.ENDPOINT`, `Roblox.permissionGrant.MAX_ASSETS_PER_REQUEST` (50), `Roblox.permissionGrant.CREDENTIAL_DECISION`, `Roblox.permissionGrant.DECISIONS`, `Roblox.permissionGrant.REASONS`, `Roblox.permissionGrant.chunks`, `Roblox.permissionGrant.prepare`, `Roblox.permissionGrant.attempt`, `Roblox.permissionGrant.subjectAuthority`. |
| [`Roblox.permissionFlow`](#permission-flow) | `Roblox.permissionFlow.CONTRACT`, `Roblox.permissionFlow.COMPLETED`, `Roblox.permissionFlow.grantSet`, `Roblox.permissionFlow.run(config, assetIds)`. |
| [`Roblox.permissionHolds`](#permission-observation) | `Roblox.permissionHolds.STATES`, `Roblox.permissionHolds.problem`, `Roblox.permissionHolds.universe`, `Roblox.permissionHolds.verify(options, universeId, assetIds)`. |
| [`Roblox.permissionStore`](#journal-store) | `Roblox.permissionStore.memory`, `Roblox.permissionStore.files`. |
| [`Roblox.permissionBatch`](#permission-batches) | `Roblox.permissionBatch.run`, `Roblox.permissionBatch.complete`. |
| [`Roblox.permissionJournal`](#permission-journal) | `Roblox.permissionJournal.stem`, `Roblox.permissionJournal.chunk`, `Roblox.permissionJournal.terminals`, `Roblox.permissionJournal.attempts`, `Roblox.permissionJournal.problem`. |
| [`Roblox.grantProofs`](#retained-grant-proofs) | `Roblox.grantProofs.select`, `Roblox.grantProofs.pending`, `Roblox.grantProofs.idSet`, `Roblox.grantProofs.pendingIds`. |
| [`Roblox.assetReadback`](#asset-readback) | `Roblox.assetReadback.SOURCES`, `Roblox.assetReadback.UNOBSERVABLE`, `Roblox.assetReadback.readback(options, assetId)`, `Roblox.assetReadback.census(options, rootAssetId, depIds)`. |
| [`Roblox.assetClosure`](#asset-closure) | `Roblox.assetClosure.CONTRACT`, `Roblox.assetClosure.references(path, source, options?)`, `Roblox.assetClosure.scan(files, options?)`, `Roblox.assetClosure.check(options, scan)`, `Roblox.assetClosure.run(snapshot, options)`. |
| [`Roblox.assetAudit`](#asset-audit) | `Roblox.assetAudit.FIELDS`, `Roblox.assetAudit.referenceViolations(input)`. |
| [`Roblox.rbxm`](#binary-instance-files) | `Roblox.rbxm.isBinary`, `Roblox.rbxm.read`, `Roblox.rbxm.instances`, `Roblox.rbxm.instancePath`. |
| [`Roblox.projectMounts`](#project-inputs) | `Roblox.projectMounts.mounts`, `Roblox.projectMounts.reachable`, `Roblox.projectMounts.productPaths`, `Roblox.projectMounts.replaceMount`. |
| [`Roblox.projectSnapshot`](#project-inputs) | `Roblox.projectSnapshot.capture`, `Roblox.projectSnapshot.digest`. |
| [`Roblox.snapshotModules`](#project-inputs) | `Roblox.snapshotModules.loader(files, sourceRoot, evaluate)`. |

Public types ([src/roblox/init.luau](../src/roblox/init.luau)):
- Assets & audit: `Roblox.AssetAuditConfig`, `Roblox.AssetAuditFields`, `Roblox.AssetAuditFiles`, `Roblox.AssetAuditInput`, `Roblox.AssetAuditModel`, `Roblox.AssetAuditReference`, `Roblox.AssetCensus`, `Roblox.AssetClosureCheckOptions`, `Roblox.AssetClosureReference`, `Roblox.AssetClosureReport`, `Roblox.AssetClosureScan`, `Roblox.AssetClosureScanOptions`, `Roblox.AssetReadbackOptions`, `Roblox.AssetReadbackOwner`, `Roblox.AssetRecord`, `Roblox.CloudRequest`, `Roblox.CloudResponse`, `Roblox.CloudSend`, `Roblox.Destination`, `Roblox.DestinationDraft`.
- Delivery: `Roblox.DeliveryAttributeInstance`, `Roblox.DeliveryAttributeJson`, `Roblox.DeliveryAuthority`, `Roblox.DeliveryConfig`, `Roblox.DeliveryCreator`, `Roblox.DeliveryDuplicate`, `Roblox.DeliveryItem`, `Roblox.DeliveryJournal`, `Roblox.DeliveryJson`, `Roblox.DeliveryNativeEntry`, `Roblox.DeliveryNativeExport`, `Roblox.DeliveryNativeHost`, `Roblox.DeliveryNativeRequest`, `Roblox.DeliveryProvenance`, `Roblox.DeliveryQueueResult`, `Roblox.DeliveryReconcileOptions`, `Roblox.DeliveryReconcileResult`, `Roblox.DeliveryReconcileRow`, `Roblox.DeliveryReconcileState`, `Roblox.DeliveryRecord`, `Roblox.DeliveryReference`, `Roblox.DeliveryReply`, `Roblox.DeliveryRequest`, `Roblox.DeliveryResult`, `Roblox.DeliveryReview`, `Roblox.DeliveryRow`, `Roblox.DeliveryStore`, `Roblox.DeliveryStoreHost`, `Roblox.DeliveryUpload`.
- Permissions: `Roblox.GrantProof`, `Roblox.GrantProofCandidate`, `Roblox.PermissionAssignedRole`, `Roblox.PermissionAuthorityOptions`, `Roblox.PermissionAuthorityReceipt`, `Roblox.PermissionBatchChunk`, `Roblox.PermissionBatchHost`, `Roblox.PermissionChunkOutcome`, `Roblox.PermissionCredential`, `Roblox.PermissionFlowConfig`, `Roblox.PermissionFlowResolution`, `Roblox.PermissionFlowResult`, `Roblox.PermissionFlowStatus`, `Roblox.PermissionHoldsOptions`, `Roblox.PermissionHoldsRead`, `Roblox.PermissionHoldsReport`, `Roblox.PermissionJournalHost`, `Roblox.PermissionJournalPolicy`, `Roblox.PermissionJournalScope`, `Roblox.PermissionPatch`, `Roblox.PermissionRequest`, `Roblox.PermissionRequestResult`, `Roblox.PermissionStore`, `Roblox.PermissionStoreHost`, `Roblox.PermissionUniverse`.
- Projects & RBXM: `Roblox.ProjectFiles`, `Roblox.ProjectHost`, `Roblox.ProjectMemo`, `Roblox.RbxmClass`, `Roblox.RbxmDocument`, `Roblox.RbxmInstance`, `Roblox.RbxmReference`, `Roblox.RbxmScript`, `Roblox.RbxmSemantic`, `Roblox.RbxmTree`, `Roblox.RecordFileSystem`, `Roblox.SnapshotEvaluate`.

### Roblox destinations
`Roblox.destination(draft)` validates and normalizes a Roblox destination descriptor (`adapter = "roblox"`) for a brief. `Roblox.readDestination(destination)` decodes its typed fields and raises if unnormalized.

### Direct delivery
`Roblox.delivery` enforces single-attempt write-ahead journaling, explicit `creator` (`group` or `user`), private destination, exact review binding, and authenticated readback before returning `verdict = "approved"`.

#### Files
`Roblox.delivery.upload(config, request)` uploads one reviewed file (PNG, audio, model, etc. per [Open Cloud asset limits](https://create.roblox.com/docs/cloud/guides/usage-assets#supported-asset-types-and-limits)) under `Roblox.delivery.key(format, sha256, assetType)`. `Roblox.delivery.queue(config, items, options)` runs sequentially and stops at the first refusal. `Roblox.delivery.status(config, reference, assetType)` polls operation or asset readback.

#### Resolve an ambiguous upload
When an upload or native save ends ambiguously, `Roblox.delivery.attach(config, key, reference, host?)` binds the discovered operation/asset ID or explicit `absent = true` claim and resumes readback.

##### Two assets for one record
If duplicate uploads occur for one key, both references are recorded in `record.duplicates`; unsettled duplicates block approval until reconciled.

#### Delivery journal
`Roblox.deliveryStore.files(host)` stores append-only revisioned JSON records (`<key>.json`, `<key>.2.json`, ...) with `gen-fp2` integrity fingerprints (`generate.roblox.delivery-record.v1`), refusing silent overwrite or tampering.

#### Reconcile a journal
`Roblox.delivery.reconcile(config, options?)` walks every stored delivery key after interruption, checks proven approvals/rejections, polls pending operations, optionally invokes `options.resolve` on ambiguous records, and reports `settled`, `hold`, or `stop`.

#### Native objects
`Roblox.delivery.native.save(config, host, request)` wraps Studio's [`AssetService:CreateAssetAsync`](https://create.roblox.com/docs/reference/engine/classes/AssetService#CreateAssetAsync) with write-ahead journaling via `attributeStore`, followed by authenticated readback. `adopt` records externally published assets after readback; `records` exports plain data.

#### Provenance links
`Roblox.delivery.provenance(manifest, semanticId)` extracts the receipt, manifest, review, and derivation fingerprints linking a delivery record back to its approved manifest entry.

### Permission grants
`Roblox.permissionGrant` chunks asset IDs (`MAX_ASSETS_PER_REQUEST` = 50), validates credential subject authority (`subjectAuthority`, see [credentials.md](credentials.md#credential-records)), prepares requests to `ENDPOINT`, and verifies each `attempt` response confirms the exact requested asset set.

### Asset readback
`Roblox.assetReadback.readback(options, assetId)` and `census(options, rootAssetId, depIds)` query Open Cloud asset records and details, classifying owner match, moderation status, active state, and unobservable fields.

### Asset closure
`Roblox.assetClosure` verifies that every asset reference in a project is resolved, owned, approved, active, and permitted. `references(path, source, options?)` parses Luau, JSON/JSONC, XML (`.rbxmx`/`.rbxlx`), TOML/YAML, and CSV/TSV/TXT; `scan(files, options?)` scans text and binary (`.rbxm`/`.rbxl`) files; `check(options, scan)` and `run(snapshot, options)` verify coverage, readback census, and universe permission holds.

### Asset audit
`Roblox.assetAudit.referenceViolations(input)` validates manifest rows (field names in `Roblox.assetAudit.FIELDS`) against scanned project references and model records, returning sorted violation strings.

### Binary instance files
`Roblox.rbxm` decodes binary `.rbxm`/`.rbxl` files (LZ4 chunks, `SSTR`, `INST`, `PRNT`, `PROP` string/shared-string/int64/content) into `RbxmDocument` (`read`) or `RbxmTree` (`instances`, `instancePath`).

### Permission flow
`Roblox.permissionFlow.run(config, assetIds)` runs authority verification, retained-proof selection, chunked permission grants with write-ahead journaling, and final hold verification in one call.

#### Recover from a hold
When `permissionFlow.run` returns `hold`, inspect retained journal files and re-run with the same store and `assetIds` once the transient failure clears; completed chunks are reused without re-sending.

### Permission observation
`Roblox.permissionHolds.verify(options, universeId, assetIds)` observes whether each asset is `held` or `absent` for the target universe.

### Journal store
`Roblox.permissionStore.memory()` and `Roblox.permissionStore.files(host)` persist write-once permission attempt records.

### Permission batches
`Roblox.permissionBatch.run(chunks, outcomes, host)` executes prepared grant chunks through a write-ahead journal and checks chunk completion (`complete`).

### Permission journal
`Roblox.permissionJournal` names (`stem`), parses (`chunk`, `terminals`, `attempts`), and validates (`problem`) retained permission journal files.

### Retained grant proofs
`Roblox.grantProofs` selects valid retained grant proofs (`select`, `idSet`) and identifies still-pending asset IDs (`pending`, `pendingIds`).

### Project inputs
See [adapters.md](adapters.md#capture-asset-inputs-from-a-project). `Roblox.projectMounts` extracts mounted paths; `Roblox.projectSnapshot.capture` and `digest` snapshot and hash mounted trees; `Roblox.snapshotModules.loader` evaluates authored modules from captured files.

## Scenario grants and publication records
`Roblox.assetClosure.scenario(files, options)` follows the paths in the `entries` field of `Roblox.AssetScenario` through the caller's `dependencies` map (path to paths). Supply the complete graph, including dynamic edges. Cycles are safe. Optional `scan` rules and `resolved` semantic addresses work as in asset closure. The returned `Roblox.AssetSelection` contains the reachable `scan`, deduplicated `assetIds`, semantic `coverage`, `unverifiable` addresses and blocking `open` diagnostics including missing and skipped files. Use `assetClosure.check` for live ownership, moderation and permission checks.

```luau
local place = Roblox.assetClosure.scenario(files, {
    entries = roots, dependencies = imports, resolved = addresses,
})
local channels = { preview = { config = config, places = { place } } }
local plans = Roblox.permissionFlow.plan(channels)
```

Each named `Roblox.PermissionChannel` supplies a flow `config` and scenario selections in `places`. Use distinct universes and independent journal roots. `Roblox.permissionFlow.plan(channels)` validates all selections and unions IDs per channel without sending requests. It raises on open inputs, empty grant sets or overlapping namespaces. Each `Roblox.PermissionChannelPlan` has `name`, normalized `universeId`, ordered `assetIds`, initial `chunks`, `grantSetSha256` and `journal` namespace. `Roblox.permissionBatch.plan(ids, size?)` returns chunks and flattened IDs. `Roblox.permissionJournal.namespace(scope)` joins root and source.

After authorization, `Roblox.permissionFlow.runChannels(channels)` replans, runs in name order and returns results keyed by attempted name. It stops at the first status other than complete. Earlier grants persist. Supply hold readers for proof and retain the same scopes for recovery.

`Roblox.delivery.upload` accepts optional `quarantine` of type `Roblox.DeliveryQuarantine`. Supply source `path`, optional serialized `sidecar`, literal `markers` (including blocked binary asset IDs), held SHA-256 `digests` mapped to reasons and optional `directories` replacing quarantine and held-back. For binary models supply `readModel = Roblox.rbxm.read`. Missing readers fail closed. Upload stops before journal access on a match or unreadable binary. `Roblox.delivery.quarantineRefusal(policy, bytes, digest)` and `Roblox.delivery.reviewRefusal(review, digest)` return a reason or nil. Pass nil digest only for native reviews.

`Generate.parseRightsRecord(value, schema, acceptOwner)` validates a decoded record against an exact schema and a caller predicate over the ownership object. `Generate.RightsRecord` retains schema, id, basis, policy, statement, ownership and evidenceField. The nonempty covers array must have unique semanticId, evidence and evidencePath fields per row. Output covers and coverPaths map semantic IDs to quoted evidence and paths respectively. Verify those sources before asserting rights.

`Generate.bakeManifest(sections)` renders `Generate.ManifestSections` as strict Luau source returning frozen section tables. Supply section names mapped to semantic keys and string or finite numeric values of magnitude below 2^53. Keys and strings exclude control characters. Both levels sort lexically. Callers select approved rows and write the returned bytes.
