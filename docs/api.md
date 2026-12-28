# API reference

Require only the package roots you use:

```luau
local Generate = require "@generate/src/core"
local Image = require "@generate/src/image"
local Audio = require "@generate/src/audio"
local Mesh = require "@generate/src/mesh"
local Blender = require "@generate/src/blender"
local Studio = require "@generate/src/studio"
local Roblox = require "@generate/src/roblox"
```

Any module exported by a root is also supported at its own file path (e.g. `@generate/src/roblox/permission-journal`). `src/roblox/delivery.luau` has zero requires and loads in Studio. Other files under `src` are internal.

All record constructors are pure; effects live in injected hosts and transports. Briefs normalize review and provenance contracts before fingerprinting. Plans bind an unchanged brief and order stages. Review packets bind one candidate revision, digests, views, capture environment, and rubric; scores cannot override rejection. Receipts preserve schema-v2 records and fingerprints; manifests require accepted receipts and exact approved bindings. Roblox delivery requires an explicit creator, private destination, exact review, and granted authority, keeping one attempt and readback per mutation.

## Generate

`Generate.RIGHTS_FACT_NAMES` lists the supported rights facts (`source`, `license`, `owner`, `consent`).

| Call / value | Contract |
| --- | --- |
| [`Generate.brief(draft)`](#generatebrief) | Normalize and validate a schema-v1 `Brief`; raises on invalid drafts. |
| `Generate.briefFingerprint(brief)` | Recompute a brief's `gen-fp2` fingerprint. |
| [`Generate.canonical(value)`](#canonical-encoding-and-fingerprints) | Canonical sorted-key text encoding. |
| [`Generate.fingerprint(value)`](#canonical-encoding-and-fingerprints) | `gen-fp2-` + 32 hex digits over canonical encoding. |
| [`Generate.orderedJson`](#generateorderedjson) | Deterministic JSON helpers: `Generate.orderedJson.string`, `Generate.orderedJson.number`, `Generate.orderedJson.strings`, `Generate.orderedJson.object`, `Generate.orderedJson.array`, `Generate.orderedJson.value`. |
| [`Generate.needs`](#generateneeds) | Content-need helpers: `Generate.needs.briefs`, `Generate.needs.catalog`, `Generate.needs.coverage`, `Generate.needs.lookup`. |
| [`Generate.plan(brief, stages)`](#generateplan) | Order stages and bind them to the brief fingerprint. |
| [`Generate.reviewPacket(draft, binding)`](#packets-and-decisions) | Bind candidate revision, artifacts, evidence, and rubric to a stage. |
| [`Generate.reviewDecision(draft)`](#packets-and-decisions) | Record reviewer identity, context, verdict, and reasons. |
| [`Generate.resolveReview(packet, contract, decisions, staleness?)`](#packets-and-decisions) | Resolve the single eligible decision under the declared contract. |
| `Generate.reviewBinds(review, artifactId, digest)` | Check whether a resolved review binds an artifact digest. |
| [`Generate.rights(draft)`](#revisions-and-provenance) | Normalize provenance rights facts. |
| [`Generate.derivation(draft)`](#revisions-and-provenance) | Normalize and validate candidate derivation lineage. |
| `Generate.provenanceFaults(derivation, contract, byArtifactId, artifactId)` | List lineage and rights faults blocking delivery. |
| [`Generate.revisionLedger(candidateId, entries)`](#revisions-and-provenance) | Build a candidate's revision ledger. |
| [`Generate.rollCandidate(ledger, draft)`](#revisions-and-provenance) | Draft the next candidate revision from a ledger. |
| [`Generate.receipt`](#generatereceipt) | Assemble a schema-v2 `Receipt` from plan stage records. |
| `Generate.receiptFingerprint(receipt)` | Recompute a receipt fingerprint over all fields except `fingerprint`. |
| [`Generate.manifest(receipt, artifactIds)`](#generatemanifest) | Build a `DeliveryManifest` from an accepted receipt. |

Public types ([src/core/init.luau](../src/core/init.luau)):
- Core: `Generate.Artifact`, `Generate.ArtifactRef`, `Generate.AssetKind`, `Generate.Authority`, `Generate.Brief`, `Generate.BriefDraft`, `Generate.DeliveryContract`, `Generate.DeliveryEntry`, `Generate.DeliveryManifest`, `Generate.Destination`, `Generate.Host`, `Generate.Invocation`, `Generate.Metadata`, `Generate.Need`, `Generate.NeedCoverage`, `Generate.NeedStyle`, `Generate.Plan`, `Generate.RunContext`, `Generate.Stage`, `Generate.StageDraft`, `Generate.StageOutcome`, `Generate.StageRecord`.
- Review & provenance: `Generate.CandidateDisposition`, `Generate.CandidateRevision`, `Generate.CandidateRevisionDraft`, `Generate.Certainty`, `Generate.Derivation`, `Generate.DerivationDraft`, `Generate.DerivationOrigin`, `Generate.EvidenceRef`, `Generate.ExcludedDecision`, `Generate.PacketBinding`, `Generate.ParentRef`, `Generate.ProvenanceContract`, `Generate.ResolvedReview`, `Generate.ReviewContract`, `Generate.ReviewDecision`, `Generate.ReviewDecisionDraft`, `Generate.ReviewDisposition`, `Generate.ReviewPacket`, `Generate.ReviewPacketDraft`, `Generate.ReviewRequirement`, `Generate.RevisionEntry`, `Generate.RevisionEntryDraft`, `Generate.RevisionLedger`, `Generate.RevisionOutcome`, `Generate.RevisionRollDraft`, `Generate.RightsFact`, `Generate.RightsFactName`, `Generate.RightsFacts`, `Generate.RollbackOutcome`, `Generate.RubricIdentity`, `Generate.Verdict`.
- Receipts & economics: `Generate.ProviderCallEconomics`, `Generate.PublicationAttemptEconomics`, `Generate.Receipt`, `Generate.ReceiptDraft`, `Generate.ReceiptStatus`, `Generate.ReviewerEconomics`, `Generate.StageEconomics`.

### `Generate.brief`

Creates a schema-v1 `Brief` with `id`, `kind`, `intent`, `review`, `provenance`, `delivery`, and open `metadata`. Rejects executable values, cycles, non-finite numbers, and secret-shaped keys at any depth. Review declares `rubric`, `rubricFingerprint`, `views`, `blindness` (`"optional"` default), and `independence` (`"required"` default). Any contract change alters `Generate.briefFingerprint(brief)` and invalidates earlier receipts.

### Canonical encoding and fingerprints

`Generate.canonical(value)` produces deterministic sorted-key JSON-like text. `Generate.fingerprint(value)` hashes canonical bytes into `gen-fp2-<32 hex>`. Both reject cycles, non-finite numbers, and non-data values.

### `Generate.orderedJson`

Renders deterministic human-reviewable JSON in caller key order: `string`, `number`, `strings`, `object`, `array`, and `value` (recursive sorted-key rendering).

### `Generate.needs`

Turns declarative content needs into briefs and resolves delivered semantic IDs: `briefs(needs, style?)`, `catalog(briefs)`, `coverage(needs, resolved)`, and `lookup(manifest, semanticId)`.

### `Generate.plan`

Validates and topologically orders declared stage drafts into a `Plan` bound to `briefFingerprint`. Refuses cycles, unknown dependencies, duplicate IDs, and unsafe mutation declarations.

### Packets and decisions

`Generate.reviewPacket(draft, binding)` binds candidate revision, artifact digests, evidence, capture environment, and rubric. `Generate.reviewDecision(draft)` normalizes one reviewer's verdict and reasons. `Generate.resolveReview(packet, contract, decisions, staleness?)` excludes stale/ineligible decisions, enforces `independence` and `blindness`, and requires exactly one eligible decision; scores never override rejection.

### Revisions and provenance

`Generate.rights(draft)` normalizes rights facts (`source`, `license`, `owner`, `consent`); see [rights.md](rights.md). `Generate.derivation(draft)` validates origin, invocation, parents, and rights. `Generate.revisionLedger(candidateId, entries)` and `Generate.rollCandidate(ledger, draft)` track sequential candidate revisions.

### `Generate.receipt`

Assembles a schema-v2 `Receipt` from a `Plan`, `RunContext`, and `StageRecord` list, recording artifacts, reviews, derivations, economics, checkpoints, and `fingerprint`.

### `Generate.manifest`

Builds a `DeliveryManifest` from an accepted `Receipt` whose fingerprint still matches and whose approved artifacts pass review binding and provenance checks.

## Image

| Call / value | Contract |
| --- | --- |
| `Image.codec` | Pixel helpers: `Image.codec.copy`, `Image.codec.encode`, `Image.codec.fromHueSaturation`, `Image.codec.hueSaturation`, `Image.codec.luma`, `Image.codec.rgba`, `Image.codec.rounded`, `Image.codec.setLuma`. |
| `Image.png` | 8-bit RGB/RGBA PNG codec: `Image.png.decode(bytes)`, `Image.png.encodeRgba(width, height, sample)`, `Image.png.sample(image, x, y, channel)`. |
| [`Image.deliver`](#image-delivery) | Deterministic resampler: `Image.deliver.run(config, bytes, declaredWidth, declaredHeight)`. |
| [`Image.measure`](#image-measurement) | `Image.measure.MEDIA_TYPE` (`image/png`), `Image.measure.pngDimensions(bytes)`, `Image.measure.measure(config, bytes)`, `Image.measure.artifact(...)`, `Image.measure.runStage(...)`. |
| [`Image.review`](#image-review-staging) | `Image.review.DEFAULT_CONFIG`, `Image.review.stage(config, request, artifacts)`, `Image.review.runStage(config, request, artifacts)`. |
| [`Image.metrics`](#image-metrics) | 11 pixel-QA metrics: `Image.metrics.tileability`, `Image.metrics.interiorSeams`, `Image.metrics.opacityCensus`, `Image.metrics.layout`, `Image.metrics.register`, `Image.metrics.brightMaxima`, `Image.metrics.chroma`, `Image.metrics.edgeBlur`, `Image.metrics.edgeCopies`, `Image.metrics.edgeMirror`, `Image.metrics.highFrequencyScreen`. |
| [`Image.provider`](#image-providers) | `Image.provider.MEDIA_TYPE` (`image/png`), `Image.provider.run(config, job)`. |
| [`Image.sheet(config, panels)`](#review-sheets) | Compose PNG panels into one review strip and digest it. |

Public types ([src/image/init.luau](../src/image/init.luau)): `Image.Codec`, `Image.Decoded`, `Image.DeliverConfig`, `Image.DeliverFacts`, `Image.DeliverResult`, `Image.DeliverSuccess`, `Image.Digest`, `Image.Image`, `Image.MeasureBounds`, `Image.MeasureConfig`, `Image.MeasureEvidence`, `Image.MeasureOutcome`, `Image.Measurement`, `Image.MetricHueBand`, `Image.MetricThresholds`, `Image.ProviderConfig`, `Image.ProviderFailure`, `Image.ProviderInput`, `Image.ProviderInputRecord`, `Image.ProviderJob`, `Image.ProviderParameters`, `Image.ProviderReply`, `Image.ProviderRequest`, `Image.ProviderResult`, `Image.ProviderSuccess`, `Image.ReviewConfig`, `Image.ReviewOutcome`, `Image.ReviewRequest`, `Image.Rgba`, `Image.SheetConfig`, `Image.SheetPanel`, `Image.SheetPlacement`, `Image.SheetResult`, `Image.SheetSuccess`.

### Image measurement

`Image.measure.measure(config, bytes)` validates PNG signature, chunks, and IDAT presence, checks `bounds` (`minShortSide`, `maxLongSide`), and digests bytes. `artifact` and `runStage` convert measurements into `Generate.Artifact` records.

### Image review staging

`Image.review.stage(config, request, artifacts)` builds a blind `ReviewPacketDraft`, refusing missing requested views or unblinding capture metadata keys (`Image.review.DEFAULT_CONFIG`).

### Image delivery

`Image.deliver.run(config, bytes, declaredWidth, declaredHeight)` is deterministic: identity at declared size, area averaging on reduction, Lanczos on enlargement. Records digests, dimensions, filter parameters, and high-frequency screen metrics.

### Image metrics

`Image.metrics` observes tiling (`tileability`), interior/fractional seams (`interiorSeams`), alpha/halo/key-residue (`opacityCensus`), panels/gutters (`layout`), vignette/gradient/luma histogram (`register`), specular peaks (`brightMaxima`), hue/saturation (`chroma`), edge softness (`edgeBlur`), edge duplication/mirroring (`edgeCopies`, `edgeMirror`), and resampling screen patterns (`highFrequencyScreen`). Metrics are observations; consumers set thresholds.

### Image providers

`Image.provider.run(config, job)` calls an injected provider once, verifies `image/png` bytes, measures dimensions and digests, and returns the measured `Artifact` and `Derivation`.

### Review sheets

`Image.sheet(config, panels)` arranges decoded PNG panels into a single horizontal contact sheet with placement metadata and SHA-256 digest.

## Audio

`require "@generate/src/audio"` measures WAV, MP3, and Ogg Vorbis files without transcoding or normalizing.

- `Audio.measure(config, bytes)` detects container format from header bytes and returns `{ ok = true, measurement }` or `{ ok = false, reason }`. `config.digest` returns lowercase hex SHA-256.
- WAV reads `fmt ` (including extensible) and all 8/16/24/32-bit PCM or 32/64-bit float samples, reporting `bitDepth` and `loudness` (`peak`, `rms`, `peakDbfs`, `rmsDbfs`, `fullScaleSamples`; silence = `Audio.SILENCE_DBFS` = `-120`).
- MP3 scans MPEG-1/2/2.5 layer I-III headers past ID3 tags and checks `Xing`/`Info`/`VBRI` frame counts (`loudness` unmeasured).
- Ogg verifies every page CRC, sequence, and Vorbis header up to EOS (`loudness` unmeasured; Opus and chained streams refused).
- `Audio.artifact(id, locator, measurement, semanticId?)` produces a `Generate.Artifact`. `Audio.MEDIA_TYPES` maps `wav`, `mp3`, `ogg`.

Public types ([src/audio/init.luau](../src/audio/init.luau)): `Audio.Config`, `Audio.Digest`, `Audio.Format`, `Audio.Loudness`, `Audio.Measurement`, `Audio.Result`.

## Mesh

`require "@generate/src/mesh"` reads glTF 2.0 binary (`.glb`) exports and emits runtime Luau geometry modules.

- `Mesh.glb.read(bytes, decode)` parses a `.glb` triangle-list mesh into `primitives`, `materials`, `triangles`, `vertices`, and `bounds`.
- `Mesh.glb.geometry(bytes, decode)` decodes primitive `positions`, `indices`, `material`, and `color` from the binary chunk.
- `Mesh.data.emit(primitives)` emits a deterministic `--!strict` Luau module (4-decimal rounding) for runtime mesh construction without asset upload.

Public types ([src/mesh/init.luau](../src/mesh/init.luau)): `Mesh.Bounds`, `Mesh.Decode`, `Mesh.Geometry`, `Mesh.GeometryResult`, `Mesh.Material`, `Mesh.Primitive`, `Mesh.Reading`, `Mesh.Result`, `Mesh.Vector`.

## Blender

`require "@generate/src/blender"` runs headless Blender via an injected `Host`.

- `Blender.script` is Generate's built-in modelling script for recipes (`block`, `cylinder`, `wedge`). `Blender.MEDIA_TYPE` is `model/gltf-binary`.
- `Blender.validate(recipe)` returns the first validation problem or `nil`. `Blender.encode(recipe)` serializes recipe JSON.
- `Blender.run(config, job)` validates the recipe, queries Blender's version, writes script/recipe to `config.scratch`, invokes Blender, reads and measures the `.glb`, enforces `job.budget` (`triangles`, `size`), and returns `{ ok, bytes, reading, artifact, derivation }` or `{ ok = false, stage, reason }`.

Public types ([src/blender/init.luau](../src/blender/init.luau)): `Blender.Budget`, `Blender.Config`, `Blender.Host`, `Blender.Job`, `Blender.Part`, `Blender.Ran`, `Blender.Recipe`, `Blender.Result`, `Blender.Shape`, `Blender.Stage`.

## Studio

`require "@generate/src/studio"` plans Roblox Studio generation tool calls and validates readbacks.

- `Studio.call(brief)` maps a brief to `{ tool, arguments }` (`generate_mesh`, `generate_avatar`, `generate_material`, `generate_texture`, `generate_animation`) or `nil, reason`. Supports `constraints.hintImage` (`IMAGEID_...`), explicit `parts` segmentation (up to 8), and animation `seconds` (1-30).
- `Studio.readback(tag)` and `Studio.readbackAt(path)` return Luau snippets to inspect the generated instance, part sizes/frames/content IDs, triangle counts, or `KeyframeSequence` clip data in Studio.
- `Studio.accept(brief, call, facts, job)` validates readback parts, content, segmentation (`_geom` suffix allowed on mesh parts, exact names on avatar/joints), `sizeTolerance` (default 10%), and triangle budget, returning an `Artifact` (`Studio.MEDIA_TYPE` = `application/x-roblox-instance`) and `Derivation`.

Public types ([src/studio/init.luau](../src/studio/init.luau)): `Studio.Arguments`, `Studio.Call`, `Studio.Clip`, `Studio.Facts`, `Studio.Job`, `Studio.Part`, `Studio.Result`, `Studio.Stage`.

## Roblox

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

## Optional consumer lint

See [lint.md](lint.md#consumer-lint-rule) for enforcing Generate boundary rules in consumer repositories.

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
