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

Any module exported by a root is also supported at its own file path (e.g. `@generate/src/roblox/permission-journal`). `src/roblox/delivery` is a self-contained Rojo folder module: Lute loads it with `require("./delivery")`, and Studio loads it when a Rojo project mounts the folder as an instance named `delivery`. Its files require only each other. Other files under `src` are internal.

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
| `Image.codec` | Pixel helpers: `Image.codec.copy`, `Image.codec.encode`, `Image.codec.fromHueSaturation`, `Image.codec.hueSaturation`, `Image.codec.luma`, `Image.codec.rgba`, `Image.codec.rounded`, `Image.codec.setLuma`. `encode` calls the codec's optional `encodeImage(image)` for RGBA images, and otherwise samples through `encodeRgba`. |
| `Image.png` | 8-bit RGB/RGBA PNG codec: `Image.png.decode(bytes)`, `Image.png.encodeRgba(width, height, sample)`, `Image.png.encodeImage(image)` for RGBA pixels, `Image.png.sample(image, x, y, channel)`. |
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

[Roblox API reference](roblox-api.md)

- <a id="roblox-destinations"></a>[Roblox destinations](roblox-api.md#roblox-destinations)
- <a id="direct-delivery"></a>[Direct delivery](roblox-api.md#direct-delivery)
- <a id="files"></a>[Files](roblox-api.md#files)
- <a id="resolve-an-ambiguous-upload"></a>[Resolve an ambiguous upload](roblox-api.md#resolve-an-ambiguous-upload)
- <a id="two-assets-for-one-record"></a>[Two assets for one record](roblox-api.md#two-assets-for-one-record)
- <a id="delivery-journal"></a>[Delivery journal](roblox-api.md#delivery-journal)
- <a id="reconcile-a-journal"></a>[Reconcile a journal](roblox-api.md#reconcile-a-journal)
- <a id="native-objects"></a>[Native objects](roblox-api.md#native-objects)
- <a id="provenance-links"></a>[Provenance links](roblox-api.md#provenance-links)
- <a id="permission-grants"></a>[Permission grants](roblox-api.md#permission-grants)
- <a id="asset-readback"></a>[Asset readback](roblox-api.md#asset-readback)
- <a id="asset-closure"></a>[Asset closure](roblox-api.md#asset-closure)
- <a id="asset-audit"></a>[Asset audit](roblox-api.md#asset-audit)
- <a id="binary-instance-files"></a>[Binary instance files](roblox-api.md#binary-instance-files)
- <a id="permission-flow"></a>[Permission flow](roblox-api.md#permission-flow)
- <a id="recover-from-a-hold"></a>[Recover from a hold](roblox-api.md#recover-from-a-hold)
- <a id="permission-observation"></a>[Permission observation](roblox-api.md#permission-observation)
- <a id="journal-store"></a>[Journal store](roblox-api.md#journal-store)
- <a id="permission-batches"></a>[Permission batches](roblox-api.md#permission-batches)
- <a id="permission-journal"></a>[Permission journal](roblox-api.md#permission-journal)
- <a id="retained-grant-proofs"></a>[Retained grant proofs](roblox-api.md#retained-grant-proofs)
- <a id="project-inputs"></a>[Project inputs](roblox-api.md#project-inputs)
- <a id="scenario-grants-and-publication-records"></a>[Scenario grants and publication records](roblox-api.md#scenario-grants-and-publication-records)

## Optional consumer lint

See [lint.md](lint.md#consumer-lint-rule) for enforcing Generate boundary rules in consumer repositories.
