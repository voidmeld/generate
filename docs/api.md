# API reference
Generate has seven package roots. Require the ones you use:

```luau
local Generate = require "@generate/src/core"
local Image = require "@generate/src/image"
local Audio = require "@generate/src/audio"
local Mesh = require "@generate/src/mesh"
local Blender = require "@generate/src/blender"
local Studio = require "@generate/src/studio"
local Roblox = require "@generate/src/roblox"
```

A module that a root exports is also supported at its own file path, such as `@generate/src/roblox/permission-journal`. `src/roblox/delivery.luau` requires nothing, so the same file loads in Studio. Any other file under `src`, such as `src/core/secret.luau` or `src/roblox/wire.luau`, is internal and may change in any release.
All record constructors are pure; effects are confined to injected hosts and transports. Consumers own execution and provider tooling.
Briefs normalize review and provenance requirements before fingerprinting. Plans bind an unchanged brief, order declared dependencies and refuse unsafe mutation declarations. A plan describes work; the consumer executes it.
Review packets bind one candidate revision, exact digests, requested views, capture environment and rubric. Decisions bind that packet and actor. Resolution excludes stale or ineligible decisions and requires the declared independence. Scores cannot override rejection. Review staging refuses unblinding capture fields and missing requested evidence.
Receipts preserve schema-v2 stage, artifact, review, derivation, compensation, cost and checkpoint records. Receipt fingerprints cover their declared fields. Manifests require unchanged accepted receipts and exact approved artifact bindings. Canonical encoding, field selection and `gen-fp2` arithmetic are stable evidence formats.
Roblox delivery requires an explicit creator, private destination, exact review and granted authority. Each mutation retains one attempt and authenticated readback. Ambiguous, refused and unknown outcomes retain recovery state; they do not authorize another route. Destination descriptors remain opaque core data.
Image delivery is deterministic: identity at the declared size, area reduction and Lanczos enlargement. It records digests, dimensions, filter parameters and high-frequency screen measurements. PNG measurement reports actual saved dimensions and consumer-declared bounds. Metrics are observations; consumers choose acceptance thresholds.
## Generate

`Generate.RIGHTS_FACT_NAMES` lists the supported provenance rights facts.
| Public call or value | Contract |
| --- | --- |
| Declare one asset and normalize its review, provenance and delivery contracts | [`Generate.brief(draft)`](#generatebrief) returns a `Brief` and raises on an invalid draft. |
| Recompute the fingerprint of a brief | `Generate.briefFingerprint(brief)` returns its `gen-fp2` string. A changed brief no longer matches earlier receipts. |
| Encode data in the canonical form that fingerprints cover | [`Generate.canonical(value)`](#canonical-encoding-and-fingerprints) returns text with sorted keys. |
| Normalize and validate where a candidate came from | `Generate.derivation(draft)` |
| Fingerprint any data value | [`Generate.fingerprint(value)`](#canonical-encoding-and-fingerprints) returns `gen-fp2-` and 32 hex digits. |
| List the approved artifacts of an accepted receipt for delivery | [`Generate.manifest(receipt, artifactIds)`](#generatemanifest) returns a `DeliveryManifest`. |
| Turn content needs into briefs and map deliveries back to semantic IDs | [`Generate.needs`](#generateneeds) |
| Render reviewable JSON text in the author's field order | [`Generate.orderedJson`](#generateorderedjson) has `string`, `number`, `strings`, `object`, `array` and `value`. |
| Order the stages that a brief needs | [`Generate.plan(brief, stages)`](#generateplan) returns a `Plan` bound to the brief fingerprint. |
| List the lineage and rights faults that block delivery | `Generate.provenanceFaults(derivation, contract, byArtifactId, artifactId)` |
| Assemble the receipt of one run from its plan stage records | [`Generate.receipt`](#generatereceipt) |
| Recompute the fingerprint of a receipt | `Generate.receiptFingerprint(receipt)` covers every receipt field except `fingerprint`. `Generate.manifest` refuses a receipt that no longer matches. |
| Resolve the single eligible decision under the declared contract | `Generate.resolveReview(packet, contract, decisions, staleness?)` returns a `ResolvedReview`. |
| Check that a resolved review binds an artifact digest | `Generate.reviewBinds(review, artifactId, digest)` does not claim that the reviewer is truthful. |
| Record the identity, context, verdict and reasons of the reviewer | `Generate.reviewDecision(draft)` |
| Bind the candidate revision, artifacts, evidence and rubric to a stage | `Generate.reviewPacket(draft, binding)` |
| Build the ledger of one candidate from its revision entries | `Generate.revisionLedger(candidateId, entries)` |
| Normalize the rights facts of a candidate | `Generate.rights(draft)` |
| Draft the next candidate revision from a ledger | `Generate.rollCandidate(ledger, draft)` |
Public types (definitions in [package source](../src/core/init.luau)):
- `Generate.ArtifactRef`
- `Generate.ReceiptDraft`
- `Generate.Need`
- `Generate.NeedStyle`
- `Generate.NeedCoverage`
- `Generate.CandidateDisposition`
- `Generate.CandidateRevision`
- `Generate.Certainty`
- `Generate.Verdict`
- `Generate.RightsFactName`
- `Generate.ReviewRequirement`
- `Generate.PacketBinding`
- `Generate.Derivation`
- `Generate.DerivationDraft`
- `Generate.EvidenceRef`
- `Generate.ExcludedDecision`
- `Generate.ReviewDisposition`
- `Generate.ParentRef`
- `Generate.ProvenanceContract`
- `Generate.ResolvedReview`
- `Generate.ReceiptStatus`
- `Generate.ReviewContract`
- `Generate.Metadata`
- `Generate.DerivationOrigin`
- `Generate.ReviewDecision`
- `Generate.ReviewDecisionDraft`
- `Generate.ReviewPacket`
- `Generate.ReviewPacketDraft`
- `Generate.RightsFact`
- `Generate.RightsFacts`
- `Generate.RubricIdentity`
- `Generate.RevisionEntry`
- `Generate.RevisionEntryDraft`
- `Generate.RevisionLedger`
- `Generate.RevisionOutcome`
- `Generate.RevisionRollDraft`
- `Generate.CandidateRevisionDraft`
- `Generate.Artifact`
- `Generate.AssetKind`
- `Generate.Authority`
- `Generate.Brief`
- `Generate.BriefDraft`
- `Generate.Host`
- `Generate.Invocation`
- `Generate.Destination`
- `Generate.DeliveryContract`
- `Generate.PublicationAttemptEconomics`
- `Generate.DeliveryEntry`
- `Generate.DeliveryManifest`
- `Generate.Plan`
- `Generate.Receipt`
- `Generate.ProviderCallEconomics`
- `Generate.ReviewerEconomics`
- `Generate.StageEconomics`
- `Generate.RunContext`
- `Generate.RollbackOutcome`
- `Generate.Stage`
- `Generate.StageDraft`
- `Generate.StageOutcome`
- `Generate.StageRecord`
## Image
| Public call or value | Contract |
| --- | --- |
| Copy an image as RGBA | `Image.codec.copy(image)` |
| Encode an image through the consumer codec | `Image.codec.encode(codec, image)` |
| Get an RGB value from a hue, a saturation and a lightness | `Image.codec.fromHueSaturation(hue, saturation, lightness)` |
| Get the hue, saturation and lightness of an RGB value | `Image.codec.hueSaturation(r, g, b)` |
| Get the luminance of an RGB value | `Image.codec.luma(r, g, b)` |
| Convert an RGB or RGBA image to an RGBA copy | `Image.codec.rgba(image)` |
| Round a measurement to four decimals | `Image.codec.rounded(value)` |
| Set the luminance of one pixel in a buffer | `Image.codec.setLuma(pixels, base, wanted)` |
| Decode an 8-bit RGB or RGBA PNG and verify its checksums | `Image.png.decode(bytes)` |
| Encode RGBA pixels as a PNG | `Image.png.encodeRgba(width, height, sample)` |
| Read one channel of a decoded pixel | `Image.png.sample(image, x, y, channel)` |
| Resample a PNG to its declared size and record both sides | [`Image.deliver.run(config, bytes, declaredWidth, declaredHeight)`](#image-delivery) returns a `DeliverResult`. |
| Match the media type of a measured image | `Image.measure.MEDIA_TYPE` is `image/png`. |
| Read the saved size of a PNG from its header | `Image.measure.pngDimensions(bytes)` returns `width, height, reason`. Both numbers are `nil` when the bytes are not a PNG. |
| Check a PNG against declared bounds and digest it | [`Image.measure.measure(config, bytes)`](#image-measurement) returns a `MeasureOutcome`. |
| Turn a measurement into an artifact record | `Image.measure.artifact(config, id, locator, measurement, semanticId?)` returns a `Generate.Artifact`. |
| Measure evidence files as one plan stage | `Image.measure.runStage(config, deps, evidence)` returns a `Generate.StageOutcome`. |
| Use the default blind-review staging rules | `Image.review.DEFAULT_CONFIG` names the staging adapter and the capture keys that unblind a reviewer. |
| Stage one candidate and its evidence as a review packet draft | [`Image.review.stage(config, request, artifacts)`](#image-review-staging) returns a `ReviewOutcome`. |
| Stage a review packet as one plan stage | `Image.review.runStage(config, request, artifacts)` returns a `Generate.StageOutcome`. |
| Observe tiling, seams, opacity, layout, lighting and resampling artefacts in decoded pixels | [`Image.metrics`](#image-metrics) has eleven measurements. |
| Call a consumer image provider once and bind its PNG to a measured artifact and a derivation | `Image.provider.run(config, job)` returns a `ProviderResult`. See [image providers](#image-providers). |
| Match the media type that a provider reply must carry | `Image.provider.MEDIA_TYPE` is `image/png`. |
| Compose PNG panels into one row for review and digest the result | `Image.sheet(config, panels)` returns a `SheetResult`. See [review sheets](#review-sheets). |
Public types (definitions in [package source](../src/image/init.luau)):
- `Image.Codec`
- `Image.Digest`
- `Image.Decoded`
- `Image.Image`
- `Image.Rgba`
- `Image.DeliverConfig`
- `Image.DeliverFacts`
- `Image.DeliverResult`
- `Image.DeliverSuccess`
- `Image.MeasureBounds`
- `Image.MeasureConfig`
- `Image.MeasureOutcome`
- `Image.MeasureEvidence`
- `Image.Measurement`
- `Image.ReviewConfig`
- `Image.ReviewOutcome`
- `Image.ReviewRequest`
- `Image.MetricThresholds`
- `Image.MetricHueBand`
- `Image.ProviderConfig`
- `Image.ProviderFailure`
- `Image.ProviderInput`
- `Image.ProviderInputRecord`
- `Image.ProviderJob`
- `Image.ProviderParameters`
- `Image.ProviderReply`
- `Image.ProviderRequest`
- `Image.ProviderResult`
- `Image.ProviderSuccess`
- `Image.SheetConfig`
- `Image.SheetPanel`
- `Image.SheetPlacement`
- `Image.SheetResult`
- `Image.SheetSuccess`
## Audio

`require "@generate/src/audio"` measures an audio file before review and delivery.

A brief may declare the kinds `audio`, `voice`, `music` and `sound-effect`. Generate does not generate, transcode or normalize audio: the consumer supplies the file. Generate measures it, binds it to review and provenance records, and [uploads](#files) it as `wav`, `mp3` or `ogg`.

- `Audio.measure(config, bytes)` detects the container from its first bytes and returns `{ ok = true, measurement }` or `{ ok = false, reason }`. The `config` has `digest`, which returns the lowercase hex SHA-256 of bytes.
- The `Audio.Measurement` has `format`, `mediaType`, `digest`, `byteCount`, `sampleRate`, `channels`, `frames` (samples per channel), `durationSeconds`, `skippedBytes` and `unmeasured`. WAV adds `bitDepth` and `loudness`.
- `Audio.Loudness` has `peak` and `rms` as a fraction of full scale, `peakDbfs` and `rmsDbfs` in decibels relative to full scale, and `fullScaleSamples`. That count holds the samples at either rail: an integer sample whose magnitude reaches the largest positive code, or a float sample of magnitude one or more. Silence reports `Audio.SILENCE_DBFS`, which is `-120`.
- `Audio.artifact(id, locator, measurement, semanticId?)` returns a `Generate.Artifact` whose metadata records the measurement as strings.
- `Audio.MEDIA_TYPES` maps `wav`, `mp3` and `ogg` to `audio/wav`, `audio/mpeg` and `audio/ogg`.
- The types are `Audio.Config`, `Audio.Digest`, `Audio.Format`, `Audio.Loudness`, `Audio.Measurement` and `Audio.Result`.

| Format | Read | Not read |
| --- | --- | --- |
| WAV | The format chunk, including the extensible form, and every sample of 8, 16, 24 or 32-bit PCM and 32 or 64-bit float | Compressed WAV codecs, a float sample that is not a finite number and a data chunk that declares more bytes than the file holds are refused. |
| MP3 | MPEG-1, 2 and 2.5 frame headers in layers I to III, past ID3 tags, and the frame count of an `Xing`, `Info` or `VBRI` header frame | Samples are not decoded, so `loudness` is absent and `unmeasured` lists it. A file with fewer frames than its header frame declares is refused. Encoder delay and padding are not subtracted, so the duration can run long by under 0.1 seconds. |
| Ogg | The Vorbis identification header, the last granule position, and the checksum and order of every page | Samples are not decoded. A page that fails its checksum, a missing page, and a stream without its last page are refused. So are Opus and chained streams. |

`skippedBytes` counts bytes that belong to no MP3 frame or to no whole WAV sample; a large count means a damaged file. `unmeasured` lists `length` when the file does not declare its own length: a streamed WAV, whose data chunk holds a placeholder of `0x7FFFF000` or more, or an MP3 without a header frame that counts its frames. Such a file can be cut short without a sign. MP3 frames carry no checksum that Generate reads, so a changed byte inside a frame is not detected. The peak and RMS are sample levels. They are not a perceptual loudness in LUFS and not a true-peak estimate.

Generate sets no limit. Compare the measurement with your own length, rate and headroom rules, and with the destination's rules:

```luau
local measured = Audio.measure({ digest = sha256 }, bytes)
assert(measured.ok, "the file is not WAV, MP3 or Ogg audio")
local fits = measured.measurement.durationSeconds <= consumerLimits.maxSeconds
```

## Mesh

`require "@generate/src/mesh"` reads what a modelling tool exported.

- `Mesh.glb.read(bytes, decode)` reads a version 2 binary glTF. `decode` is the consumer's JSON decoder, such as `json.deserialize`. It returns `{ ok, reading }` with `primitives`, `materials`, `triangles`, `vertices` and `bounds`, or `{ ok = false, reason }`. Only triangle lists are accepted.
- `Mesh.glb.geometry(bytes, decode)` also decodes each primitive's `positions` and `indices` from the binary chunk, with its material name and base `color`.
- The reading types are `Mesh.Reading`, `Mesh.Primitive`, `Mesh.Material`, `Mesh.Bounds` and `Mesh.Vector`. `Mesh.Result` and `Mesh.GeometryResult` are the two return unions, `Mesh.Geometry` is one decoded primitive and `Mesh.Decode` is the JSON decoder signature.
- `Mesh.data.emit(primitives)` writes a strict Luau module that returns those primitives, with numbers rounded to four decimals. A game builds a mesh from the module at runtime, so the geometry needs no asset upload. The output is byte-stable for the same input.

## Blender

`require "@generate/src/blender"` generates a mesh with Blender running headless.

- `Blender.script` is Generate's own modelling script. A recipe is `{ parts }`; each part has a `name`, a `shape` (`block`, `cylinder` or `wedge`), `size`, `position`, optional `rotation` in degrees, a `color` from 0 to 1, and optional `sides`, `bevel` and `roughness`.
- `Blender.validate(recipe)` returns the first problem, or `nil`. `Blender.encode(recipe)` writes the recipe JSON the script reads.
- `Blender.run(config, job)` validates the recipe, reads the Blender version, writes the script and `<artifact id>.recipe.json` under `config.scratch`, runs `config.binary --background --factory-startup --python <script> -- <recipe> <locator>`, reads the exported file and measures it. It refuses a model over `job.budget.triangles` or wider than `job.budget.size` on any axis. A success returns `bytes`, `reading`, an `artifact` with media type `model/gltf-binary` and a `derivation` that names `blender`, its version and the recipe fingerprint as a deterministic invocation. A failure returns `stage` (`recipe`, `tool`, `run`, `measure`, `budget` or `record`) and `reason`.
- `config.host` supplies `run`, `write`, `read`, `digest` and `decode`. Generate holds no process or filesystem of its own, so tests run the same code with a fake host.
- `Blender.MEDIA_TYPE` is `model/gltf-binary`.
- The types are `Blender.Recipe`, `Blender.Part` and `Blender.Shape` for the recipe, `Blender.Config`, `Blender.Host` and `Blender.Ran` for the injected host, `Blender.Job` and `Blender.Budget` for one run, and `Blender.Result` with its `Blender.Stage` for the outcome.

## Studio

`require "@generate/src/studio"` runs generation through Roblox Studio's tools.
A Lute tool cannot call an MCP server, so the agent makes each call. Generate decides the call and checks what came back.

- `Studio.call(brief)` returns the call a brief asks for: `{ tool, arguments }`, or `nil` and a reason. Mesh briefs map to `generate_mesh`, with `textPrompt` from the intent, `size`, `maxTriangles` (12 to 20000) and up to 8 named `parts` as explicit segmentation; a mesh brief with no parts asks for one mesh with `segmentation = "none"`. Material, texture and animation briefs map to `generate_material`, `generate_texture` and `generate_animation`; an animation lasts 1 to 30 `seconds`.
- `Studio.readback(tag)` returns Luau that the agent runs in Studio's edit data model after a generation. It finds the result by the tag the tool returned, and reports Studio's version, the result's path, class and size, each mesh part's name, size and mesh and texture content, and the total triangle count read through an editable mesh.
- `Studio.readbackAt(path)` returns the same readback for a result found by its dotted path from `game`, such as the avatar path the avatar tool returns. Each part in a readback carries `frame`, its twelve CFrame components relative to the root (a `HumanoidRootPart` when there is one, else the model pivot), and the accepted artifact names it as `frame.<part>` beside the part's size as `size.<part>`. A `skinned-mesh` brief maps to `generate_avatar` with `pipelineName` from `constraints.pipeline` (default `npc`), `r15Plus` unless `constraints.r15Plus` is false, and a static head; name the body parts it must have in `constraints.parts`.
- A mesh brief can set `constraints.hintImage` to a Studio image handle such as `IMAGEID_field-42`. Use letters, digits, underscores or hyphens after the prefix. The consumer retains the source image and its rights record. The handle identifies the input within Studio and does not preserve its bytes. Acceptance compares all tool arguments with the brief.
- For an animation, the readback reports the generated `KeyframeSequence` as `clip`: its `length` in seconds, whether it loops, and the sorted names of the joints it poses. The agent adds `published`, the animation asset the tool returned, before calling `Studio.accept`. Acceptance refuses a clip without a published animation, a clip whose length differs from the brief's `seconds` by more than the tolerance, and a clip that does not pose every joint in the brief's `joints`. The accepted artifact's metadata names the animation as `content.clip.animation`, with its `length` and `loop`.
- `Studio.accept(brief, call, facts, job)` checks the readback against the brief. It refuses a call that is not the one the brief makes, and a readback without parts or a Studio version. It also refuses a part without content, a missing named part, and a mesh brief that names no parts but came back in several. For explicit mesh segmentation, each requested part matches one distinct readback name, either the exact name or that name with Studio’s `_geom` suffix. Metadata keeps the readback names. Avatar joints still require exact names. It refuses a size over the brief's size by more than `job.sizeTolerance` (default 10%), and more triangles than the budget. A success returns an `artifact` with media type `application/x-roblox-instance` located at the instance path, and a `derivation` naming `roblox-studio`, its version and the tool, with an argument fingerprint. The artifact's metadata names the content IDs that Studio created; deliver them to another owner with the Roblox family.
- The accepted artifact's metadata names each part's content as `content.<part>.<field>`, such as `content.body_geom.mesh`, so a consumer reads the delivered address from its manifest entry. Its `size` is the measured model size in studs as three numbers, so a consumer can fit the mesh without distorting it. A run that ends in Studio is one plan stage: record it with the artifact, derivation, review packet and decisions, and pass it to `Generate.receipt`.

- `Studio.MEDIA_TYPE` is `application/x-roblox-instance`.
- The types are `Studio.Call` and `Studio.Arguments` for the tool call, `Studio.Facts`, `Studio.Part` and `Studio.Clip` for the readback, `Studio.Job` for one acceptance, and `Studio.Result` with its `Studio.Stage` for the outcome.

## Roblox
| Public call or value | Contract |
| --- | --- |
| List the violations of a manifest of reference and model rows | [`Roblox.assetAudit.referenceViolations(input)`](#asset-audit) returns sorted violation strings. |
| Find the asset references in one text source | [`Roblox.assetClosure.references(path, source, options?)`](#asset-closure) returns the references, the places of computed addresses and the diagnostics. |
| Find the asset references in a captured file map | `Roblox.assetClosure.scan(files, options?)` returns an `AssetClosureScan`. |
| Check scanned references for owner, moderation, coverage and permission | `Roblox.assetClosure.check(options, scan)` returns an `AssetClosureReport`. |
| Scan a snapshot and check it in one call | `Roblox.assetClosure.run(snapshot, options)` returns an `AssetClosureReport`. |
| Match a closure report | `Roblox.assetClosure.CONTRACT` names the report contract. |
| Match the source of a record | `Roblox.assetReadback.SOURCES` has `record` and `details`. |
| Match an unobservable field | `Roblox.assetReadback.UNOBSERVABLE` has `privacy`, `moderation` and `state`. |
| Read a root asset and the dependencies that you name | `Roblox.assetReadback.census(options, rootAssetId, dependencyAssetIds)` returns a `Census`. |
| Read one asset | `Roblox.assetReadback.readback(options, assetId)` returns a `Record`. |
| Record what the service did with an ambiguous upload or native save | [`Roblox.delivery.attach(config, key, reference, host?)`](#resolve-an-ambiguous-upload) |
| Keep delivery records in files | [`Roblox.deliveryStore.files(host)`](#delivery-journal) returns a `DeliveryJournal`. |
| Settle every recorded delivery after a crash | [`Roblox.delivery.reconcile(config, options?)`](#reconcile-a-journal) returns a `DeliveryReconcileResult`. |
| Get the store key of an upload | `Roblox.delivery.key(format, sha256, assetType)` |
| Link a delivery record to the manifest entry it delivers | [`Roblox.delivery.provenance(manifest, semanticId)`](#provenance-links) returns a `DeliveryProvenance`, or `nil` and a reason. |
| Record an asset that was published outside `save`, after a readback confirms it | `Roblox.delivery.native.adopt(config, host, key, assetId, review, kind, provenance?)` |
| Keep native records on a Studio Instance | `Roblox.delivery.native.attributeStore(instance, httpService)` |
| Export the native records that you name as plain data | `Roblox.delivery.native.records(store, keys)` returns a `DeliveryNativeExport`. |
| Save one native object | `Roblox.delivery.native.save(config, host, request)` |
| Upload several files, stopping at the first refusal | `Roblox.delivery.queue(config, items, options)` |
| Read an operation or an asset | `Roblox.delivery.status(config, reference, assetType)` |
| Upload one reviewed file | `Roblox.delivery.upload(config, request)` |
| Validate and normalize a Roblox destination for a brief | [`Roblox.destination(draft)`](#roblox-destinations) returns a `Generate.Destination` with the adapter `roblox`. |
| Choose retained receipts that prove grants | [`Roblox.grantProofs`](#retained-grant-proofs) has `select`, `pending`, `idSet` and `pendingIds`. |
| Run prepared grant chunks through a write-ahead journal | [`Roblox.permissionBatch.run(chunks, outcomes, host)`](#permission-batches) returns `ok, terminal, reason`. |
| Grant a set of assets from authority check to proof in one call | [`Roblox.permissionFlow.run(config, assetIds)`](#permission-flow) returns a `PermissionFlowResult`. |
| Digest an ordered grant set as the flow names it | `Roblox.permissionFlow.grantSet(sha256, assetIds)` |
| Match the flow's journal rows | `Roblox.permissionFlow.CONTRACT` is the default row contract and `Roblox.permissionFlow.COMPLETED` is the batch terminal status. |
| Check an observation of what a universe may use | [`Roblox.permissionHolds.verify(options, universeId, assetIds)`](#permission-observation) returns a `PermissionHoldsReport`. |
| Name an observed state | `Roblox.permissionHolds.STATES` has `held` and `absent`. |
| Keep journal records once each | [`Roblox.permissionStore`](#journal-store) has `memory` and `files`. |
| Test whether a recorded patch confirms exactly its chunk | `Roblox.permissionBatch.complete(patch, assetIds)` returns a boolean. |
| Set the decision of a credential record | `Roblox.permissionGrant.CREDENTIAL_DECISION` is `CREDENTIAL_SCOPE_BOUND`. |
| Match an authority decision | `Roblox.permissionGrant.DECISIONS` has `bound` and `refused`. |
| Compare a prepared request with a stored one | `Roblox.permissionGrant.ENDPOINT` is the asset permissions URL that every prepared request names. |
| Bound one request | `Roblox.permissionGrant.MAX_ASSETS_PER_REQUEST` is `50`. |
| Match an authority reason | `Roblox.permissionGrant.REASONS` has `membershipAbsent` and `scopesUncovered`. |
| Send one request and check that the response confirms exactly the requested assets | `Roblox.permissionGrant.attempt(send, decode, prepared)` |
| Split asset IDs into groups of one request | `Roblox.permissionGrant.chunks(assetIds, size)` |
| Build the request for one group | `Roblox.permissionGrant.prepare(encode, universeId, assetIds)` |
| Read the group membership and roles of the credential owner and record them as facts | `Roblox.permissionGrant.subjectAuthority(options, credential, universeId, groupId)` |
| Name and check retained permission attempt files | [`Roblox.permissionJournal`](#permission-journal) has `stem`, `chunk`, `terminals`, `attempts` and `problem`. |
| Resolve the files that a project mounts | [`Roblox.projectMounts`](#project-inputs) has `mounts`, `reachable`, `productPaths` and `replaceMount`. |
| Capture a project and its mounted files once | [`Roblox.projectSnapshot.capture(project, extra, root, host, memo?)`](#project-inputs) returns a `ProjectFiles`. |
| Derive a cache key from a captured project | `Roblox.projectSnapshot.digest(files, directories, bindings, hash, hashes?)` returns the hash of the sorted inputs. |
| Evaluate authored modules from captured files | [`Roblox.snapshotModules.loader(files, sourceRoot, evaluate)`](#project-inputs) returns `load(path)`. |
| Get the path of one instance | `Roblox.rbxm.instancePath(tree, referent)` |
| Read the instance tree | `Roblox.rbxm.instances(bytes)` |
| Test whether bytes are a binary instance file | `Roblox.rbxm.isBinary(bytes)` |
| Read the classes, the asset references, the asset IDs and the scripts | `Roblox.rbxm.read(bytes)` returns an `RbxmDocument`. |
| Read the typed fields of a normalized destination | [`Roblox.readDestination(destination)`](#roblox-destinations) returns a `Roblox.Destination` and raises on a descriptor that is not normalized. |
Public types (definitions in [package source](../src/roblox/init.luau)):
- `Roblox.AssetAuditFiles`
- `Roblox.AssetAuditConfig`
- `Roblox.AssetAuditFields`
- `Roblox.AssetAuditInput`
- `Roblox.AssetAuditReference`
- `Roblox.AssetAuditModel`
- `Roblox.AssetClosureCheckOptions`
- `Roblox.AssetClosureReference`
- `Roblox.AssetClosureReport`
- `Roblox.AssetClosureScan`
- `Roblox.AssetClosureScanOptions`
- `Roblox.AssetReadbackOptions`
- `Roblox.AssetReadbackOwner`
- `Roblox.AssetRecord`
- `Roblox.AssetCensus`
- `Roblox.DeliveryAuthority`
- `Roblox.DeliveryAttributeInstance`
- `Roblox.DeliveryAttributeJson`
- `Roblox.DeliveryConfig`
- `Roblox.DeliveryResult`
- `Roblox.DeliveryRecord`
- `Roblox.DeliveryProvenance`
- `Roblox.DeliveryStore`
- `Roblox.DeliveryReference`
- `Roblox.DeliveryDuplicate`
- `Roblox.DeliveryJson`
- `Roblox.DeliveryJournal`
- `Roblox.DeliveryStoreHost`
- `Roblox.DeliveryReconcileOptions`
- `Roblox.DeliveryReconcileRow`
- `Roblox.DeliveryReconcileState`
- `Roblox.DeliveryReconcileResult`
- `Roblox.DeliveryReview`
- `Roblox.DeliveryCreator`
- `Roblox.DeliveryRequest`
- `Roblox.DeliveryReply`
- `Roblox.DeliveryUpload`
- `Roblox.DeliveryItem`
- `Roblox.DeliveryRow`
- `Roblox.DeliveryQueueResult`
- `Roblox.DeliveryNativeHost`
- `Roblox.DeliveryNativeRequest`
- `Roblox.DeliveryNativeEntry`
- `Roblox.DeliveryNativeExport`
- `Roblox.PermissionAuthorityOptions`
- `Roblox.PermissionCredential`
- `Roblox.PermissionAssignedRole`
- `Roblox.PermissionChunkOutcome`
- `Roblox.PermissionAuthorityReceipt`
- `Roblox.PermissionPatch`
- `Roblox.RbxmClass`
- `Roblox.RbxmDocument`
- `Roblox.RbxmInstance`
- `Roblox.RbxmReference`
- `Roblox.RbxmScript`
- `Roblox.RbxmSemantic`
- `Roblox.RbxmTree`
- `Roblox.PermissionRequest`
- `Roblox.PermissionRequestResult`
- `Roblox.CloudRequest`
- `Roblox.CloudResponse`
- `Roblox.CloudSend`
- `Roblox.Destination`
- `Roblox.DestinationDraft`
- `Roblox.GrantProof`
- `Roblox.GrantProofCandidate`
- `Roblox.PermissionBatchChunk`
- `Roblox.PermissionBatchHost`
- `Roblox.PermissionFlowConfig`
- `Roblox.PermissionFlowResult`
- `Roblox.PermissionFlowResolution`
- `Roblox.PermissionFlowStatus`
- `Roblox.PermissionHoldsOptions`
- `Roblox.PermissionUniverse`
- `Roblox.PermissionHoldsRead`
- `Roblox.PermissionHoldsReport`
- `Roblox.PermissionStore`
- `Roblox.PermissionStoreHost`
- `Roblox.PermissionJournalScope`
- `Roblox.PermissionJournalHost`
- `Roblox.PermissionJournalPolicy`
- `Roblox.ProjectFiles`
- `Roblox.ProjectMemo`
- `Roblox.ProjectHost`
- `Roblox.RecordFileSystem`
- `Roblox.SnapshotEvaluate`
## Record construction

### `Generate.brief`

`brief(draft) -> Brief`

`Generate.brief` declares one asset. It makes a schema-v1 record with identity, kind, intent, delivery, review and provenance.
Brief metadata uses the open `Metadata` data map and contributes to its fingerprint. Validation rejects executable values, cycles, non-finite numbers and secret-shaped keys at every depth.

- Every contract requires exactly one decision. One decision covers the entire rubric.
- The contract has no decision count and no rule. The default for `independence` is `required`.
- Review declares the rubric identity and fingerprint, the canonical views and the blindness.
- `independence = "optional"` permits a producer inspection in a shared context. Record the real actor. Set `blind = false`. Consumer policy decides which intermediate inputs allow this mode. Finished assets usually require independence.
- A change to the contract changes the brief fingerprint. It invalidates earlier receipt bindings. Earlier receipts fail verification when the review fields change.
- The rights facts are `source`, `license`, `owner` and `consent`. `Generate.RIGHTS_FACT_NAMES` lists them. An unknown fact that the brief requires blocks publication and manifest promotion.
- Scores and structural refusals remain review data. They cannot override a rejected or unresolved review.
- `Generate.briefFingerprint(brief)` recomputes the fingerprint of a brief.

A brief declares the asset and the evidence that review needs. The `schemaVersion` of a brief is `1`:

```luau
local brief = Generate.brief {
    id = "inventory.icon.v1",
    kind = "image",
    intent = { role = "A legible inventory icon" },
    review = {
        rubric = "icon",
        rubricFingerprint = "icon-rubric-v1",
        views = { "normal", "32px" },
        blindness = "required",
        independence = "required",
    },
    delivery = { semanticId = "inventory.icon", target = "local" },
}
```


### Canonical encoding and fingerprints

`Generate.canonical(value)` encodes plain data as text. Object keys are sorted, arrays keep their order, strings are quoted and `nil` is `null`. It raises on a function, a cycle, a non-finite number or a key that is not a string.

`Generate.fingerprint(value)` hashes that text into `gen-fp2-` and 32 hex digits. Two values with the same canonical text share one fingerprint. A fingerprint detects a changed record. It is not a cryptographic digest, so bind artifact bytes with SHA-256.

```luau
assert(Generate.canonical({ b = 1, a = { "x" } }) == '{"a":["x"],"b":1}')
assert(Generate.fingerprint({ a = 1 }) == Generate.fingerprint({ a = 1 }))
```

### `Generate.orderedJson`

`Generate.orderedJson` renders JSON text that keeps the author's field order and nested indentation, for a generated document that people review.

| Task | Call |
| --- | --- |
| Quote and escape text | `Generate.orderedJson.string(value)` |
| Render a finite number | `Generate.orderedJson.number(value)` uses fourteen significant digits for a number that is not whole. |
| Render an inline array of strings | `Generate.orderedJson.strings(values)` |
| Compose encoded fields into an object block | `Generate.orderedJson.object(entries, depth)` takes `{ key, encoded }` pairs. |
| Compose encoded values into an array block | `Generate.orderedJson.array(values, depth)` |
| Render any plain data value, with object keys sorted | `Generate.orderedJson.value(value, depth?)` raises on a function, a cycle, a sparse array, a table that mixes items and named fields, or a non-finite number. An empty table renders as `[]`. |

```luau
local Json = Generate.orderedJson
local document = Json.object({
	{ "label", Json.string(label) },
	{ "sources", Json.strings(sourceNames) },
	{ "count", Json.number(#sourceNames) },
}, 0)
```

Pass depth one to a nested block inside the root object. Supply pre-encoded values from trusted builders and unique object keys.

### `Generate.needs`

A scene or design lists the content it needs by semantic ID, for example with Compose's `Design.assets.needs`. A `Need` is `{ id, kind, field?, node?, size? }`. Generate turns the list into briefs and maps delivered entries back to the IDs.

- `Generate.needs.briefs(needs, style)` returns `{ ok, briefs }`, with one `BriefDraft` per semantic ID in sorted order. Repeated needs merge: the brief keeps the largest size on each axis and every user, sorted, in `constraints`. The `style` names the brief `version`, the intent `role` and `style`, the delivery `target`, the review contract, and `kinds`, which maps each need kind to an asset kind. A kind the style does not map, or one ID needed as two kinds, refuses with a reason.
- `Generate.needs.lookup(manifest, address)` returns `{ [semanticId]: string }`. `address(entry)` names where the consumer reads each delivered entry, such as an asset URI from its delivery records. A `nil` result leaves the ID out.
- `Generate.needs.catalog(entries, delivered?)` copies an optional lookup from `Generate.needs.lookup` and adds existing assets. Each entry has a `semanticId` and an `address` string. Blank fields and conflicting addresses for the same ID raise an error. Repeat entries with identical addresses are safe. Use the result for coverage and rendering. An imported address carries no review decision and creates no delivery receipt.
- `Generate.needs.coverage(needs, resolved)` returns sorted `missing` IDs, which are needed but not resolved, and `unused` IDs, which are resolved but not needed.

### `Generate.plan`

`plan(brief, stages) -> Plan`

`Generate.plan` turns a brief into ordered stages. It orders the declared `generate`, `import`, `transform`, `verify`, `review`, `publish` and `custom` operations.
A dependency must refer backward. Every mutation declares rollback.
Plans copy dependency and requirement lists. Plans sort requirements. Parameter maps are shallow copies.

```luau
local plan = Generate.plan(brief, {
    { id = "candidate", operation = "generate" },
    { id = "technical", operation = "verify", dependsOn = { "candidate" } },
    { id = "review", operation = "review", dependsOn = { "technical" } },
})
```

Planning describes work. It does not invoke a generator and does not publish an asset.
The [modular asset example](../examples/modular-wall.generate.luau) shows a plan with an explicit publication stage and rollback.

## Review and delivery

Review binds one decision to exact candidate bytes. Delivery selects the approved bytes.
Production and acceptance are separate outcomes.
A produced candidate needs one decision that binds to its exact bytes under [the review contract of the brief](#generatebrief).

### Packets and decisions

A packet holds the exact candidate, evidence and rubric that a reviewer sees. A decision is the verdict of one reviewer about one packet.

| Task | Call |
| --- | --- |
| Bind the candidate revision, artifacts, evidence and rubric to a stage | `Generate.reviewPacket(draft, binding)` |
| Record the identity, context, verdict and reasons of the reviewer | `Generate.reviewDecision(draft)` |
| Resolve the single eligible decision under the declared contract | `Generate.resolveReview(packet, contract, decisions, staleness?)` returns a `ResolvedReview`. |
| Check that a resolved review binds an artifact digest | `Generate.reviewBinds(review, artifactId, digest)` does not claim that the reviewer is truthful. |

- The packet includes the producer, the requested views and the capture environment.
- A decision includes the actor, the role, the context and the certainty. A decision that is not an approval needs reasons.
- A resolved review has `decisions` (the eligible decisions), `excluded`, `disposition` (`approved`, `rejected`, `unresolved`, `incomplete` or `stale`) and `resolution`. It excludes self-review, duplicate actors, changed bindings, and unmet blindness or independence. Each excluded decision names its actor and reason.
- An extra submission for the same packet leaves review unresolved. This includes a duplicate.
- Changed output makes the prior approval stale. Technical production alone returns `produced`.

### Revisions and provenance

Revisions keep consecutive candidate revisions. Provenance records lineage and rights.

| Task | Call |
| --- | --- |
| Build the ledger of one candidate from its revision entries | `Generate.revisionLedger(candidateId, entries)` |
| Draft the next candidate revision from a ledger | `Generate.rollCandidate(ledger, draft)` |
| Normalize and validate where a candidate came from | `Generate.derivation(draft)` |
| Normalize the rights facts of a candidate | `Generate.rights(draft)` |
| List the lineage and rights faults that block delivery | `Generate.provenanceFaults(derivation, contract, byArtifactId, artifactId)` |

An open head cannot roll. To replace an approved head, declare that replacement.
Derivations and rights do not invent rights facts.
`provenanceFaults` takes the derivation of one artifact, or `nil` when it has none, the brief's provenance contract, the run's derivations by artifact ID and the artifact ID. It returns fault texts; an empty list permits delivery. [Rights policy](rights.md) explains the facts, the parent rules and each fault.

### `Generate.receipt`

`receipt(draft) -> Receipt` records one run of a plan. The draft names `id`, the `brief`, the `plan` compiled from it, the `host`, its `environment`, `startedMicros`, `durationMicros` and one `StageRecord` per plan stage in plan order, with optional `compensations` and `limitations`. Record a stage that did not run as `not_run`.

The receipt collects the stages' artifacts, review packets, decisions and derivations, and resolves each packet against the brief's review contract with the decisions submitted for it. Its cost is the sum of the stage costs. A stage that did not return sets the status: `faulted` and `not_run` fail the run, and `rejected`, `unsupported` and `cancelled` carry over. Otherwise a rejected review rejects the run. A run is `accepted` when every artifact with a semantic ID has an approved review bound to its digest and no provenance faults under the brief's contract; otherwise it is `produced`. It refuses a plan from another brief, a stage out of plan order and a review packet bound to another stage. Pass an accepted receipt to `Generate.manifest`.

### `Generate.manifest`

`manifest(receipt, artifactIds) -> DeliveryManifest`

`Generate.manifest` lists the approved artifacts for delivery. It selects the exact approved semantic delivery with the required provenance. Its entries name `reviewId` and `reviewFingerprint`.
The consumer owns registry adoption and runtime acceptance.

## Image measurement, delivery and metrics

### Image measurement

`Image.measure.measure(config, bytes)` reads the PNG header, checks the saved size, verifies the checksum of every chunk and digests the bytes. The `config` has `digest` and `bounds`, a `MeasureBounds` of `{ minShortSide, maxLongSide }`.

- A success returns `{ ok = true, measurement }`. The `Measurement` has `digest`, `byteCount`, `width`, `height`, `shortSide` and `longSide`.
- A refusal returns `{ ok = false, diagnostic }`. It covers bytes without a PNG signature or header chunk, a size outside the bounds, and a damaged file: a chunk that fails its checksum or is cut short, or a file without image data or its `IEND` chunk.
- `Image.measure.artifact` copies the measurement into an artifact with media type `image/png`. Its metadata records the size and the bounds it was judged against, as strings.
- `Image.measure.runStage(config, deps, evidence)` measures each `MeasureEvidence` of `{ id, view, role, path }` through `deps.exists` and `deps.read`. It returns `returned` with one artifact per file, or `rejected` with the first missing or refused file.

### Image review staging

`Image.review.stage(config, request, artifacts)` builds the packet draft that one blind reviewer receives. The `ReviewRequest` names `packetId`, `candidateId`, `revision`, `producer`, `candidateArtifactId`, `evidence`, `rubric`, `requestedViews` and `captureEnvironment`.

- A success returns `{ ok = true, draft }`. Pass the draft to `Generate.reviewPacket`. The draft binds the candidate and each evidence artifact by digest, and adds the staging adapter to the capture environment.
- A refusal returns `{ ok = false, diagnostic }`. It covers a missing candidate or evidence artifact, no evidence, no requested view, an empty rubric fingerprint, evidence for a view that was not requested and a requested view without evidence.
- It also refuses a capture environment key listed in `config.unblindingKeys`. The defaults are `producer`, `prompt`, `promptPath`, `brief`, `briefId`, `verdict` and `reviewer`.
- `Image.review.runStage` returns `returned` with the packet draft and no decisions, or `rejected` with the diagnostic.

### Image delivery

`Image.deliver.run(config, bytes, declaredWidth, declaredHeight)` prepares a PNG at its declared size. It is the main image path from an approved original to the file that ships. The `config` has a `codec` and a `digest`; `Image.png` is a codec for 8-bit RGB and RGBA.

It runs these steps:

1. It refuses a declared width or height that is not a whole positive number.
2. It decodes the bytes and refuses an image that is not RGB or RGBA.
3. It resamples each axis on its own: `identity` at the declared size, `area` when reducing and `lanczos3` when enlarging.
4. It encodes the result and decodes its own output again.

A success returns `bytes`, `resampled`, `preFacts`, `postFacts`, `sha256` with the `pre` and `post` digests, and `parameters` with the two filter names and the declared size. Each `DeliverFacts` has `width`, `height` and `hfScreenPatternPeakRatio`, the screen-pattern observation before and after the resample. A refusal returns `{ ok = false, reason }`.

```luau
local delivered = Image.deliver.run({ codec = Image.png, digest = sha256 }, originalBytes, 512, 512)
assert(delivered.ok, "the original did not decode")
assert(delivered.postFacts.width == 512)
```

The same input, size and codec give the same output bytes. Deliver the `bytes` that this call returned, under a review of those bytes.

### Image metrics

`Image.metrics` measures decoded pixels for texture and sprite acceptance. Each function takes an `Image.Image` from a codec and returns a table of named numbers. Generate supplies no pass line: `MetricThresholds` carries the consumer's measurement parameters, and the consumer compares each result with its own limit.

| Task | Call | Main results |
| --- | --- | --- |
| Compare the wrap seam with interior neighbours, for a tiling texture | `Image.metrics.tileability(image)` | `wrapSeamRatioX`, `wrapSeamRatioY`, `wrapSeamRatio` |
| Find a visible straight seam inside the image | `Image.metrics.interiorSeams(image)` | `maxInteriorColumnRatio`, `maxInteriorRowRatio`, `fractionalColumnRatio`, `fractionalRowRatio` and their positions |
| Count opaque, transparent and partly transparent texels, key-colour residue and edge halo | `Image.metrics.opacityCensus(image, limits)` | `hasOpacityChannel`, `opaqueFraction`, `transparentFraction`, `semiTransparentFraction`, `keyResidueFraction`, `haloRatio` |
| Count panels separated by flat gutters, for a sheet | `Image.metrics.layout(image, limits)` | `rowPanels`, `columnPanels`, `panelCount`, `borderBandRows`, `borderBandColumns` |
| Measure baked lighting: vignette, gradient and luminance spread | `Image.metrics.register(image, limits)` | `vignetteRatio`, `lightingGradient`, `luma5`, `luma50`, `luma95`, `lumaSpread` |
| Count texels at or above a bright limit | `Image.metrics.brightMaxima(image, limits)` | `brightMaximaTexels`, `brightMaximaFraction` |
| Measure mean hue and saturation, and the share of texels in a hue band | `Image.metrics.chroma(image, limits, band?)` | `meanHue`, `meanSaturation`, and `hueBandFraction` with a `MetricHueBand` |
| Compare detail near the edge with the interior | `Image.metrics.edgeBlur(image)` | `edgeBlurRatio`, `edgeLocalStd`, `interiorLocalStd` |
| Count edge rows and columns copied or mirrored from a neighbour | `Image.metrics.edgeCopies(image)` | `duplicatedEdgeRows`, `mirroredEdgeRows`, `duplicatedEdgeColumns`, `mirroredEdgeColumns` |
| Correlate each edge band with its mirror | `Image.metrics.edgeMirror(image)` | `edgeMirrorCorrelation` and its row and column parts |
| Find a periodic screen pattern from resampling | `Image.metrics.highFrequencyScreen(image)` | `hfScreenPatternPeakRatio`, `hfScreenPatternPeak`, `hfScreenPatternMedian` |

```luau
local decoded = Image.png.decode(textureBytes)
assert(decoded.ok, "the texture did not decode")
local seam = Image.metrics.tileability(decoded.image)
local tiles = seam.wrapSeamRatio <= consumerLimits.maxWrapSeamRatio
```

These are byte observations of one image. They do not judge a frame or a clip of a running scene; score those with Verify.

## Image providers and review sheets

### Image providers

`Image.provider.run(config, job)` is the contract between Generate and an image generator that the consumer supplies. Generate has no provider, vendor, transport or credential of its own.

The consumer supplies `config`:

- `generate(request)`: the adapter. It receives a copy of the request and returns `{ bytes, mediaType, provider, model, seed?, costMicros? }`. It owns its transport, credentials and retries.
- `digest`: a function that returns the lowercase hex SHA-256 of bytes. Derivations accept only SHA-256.
- `bounds`: the `MeasureBounds` that the returned PNG must fit.
- `tool` and `toolVersion`: the identity of the adapter, recorded in the invocation.

The `job` names `artifactId`, the `locator` where the consumer keeps the bytes, an optional `semanticId`, the `request`, optional `parents`, optional `rights` facts and an optional `attempt` ordinal.
The `request` carries `provider`, `model`, `prompt`, whole `width` and `height`, an optional `seed`, optional `inputs` (`{ role, bytes }` input images with unique roles) and optional string `parameters`.

The call runs these steps:

1. It checks the request and refuses secret-shaped parameter keys. Credentials belong in the adapter, never in the request.
2. It fingerprints the request parameters, with each input image reduced to its role, SHA-256 and size.
3. It calls `generate` once. It never retries. A throw ends the call.
4. It requires PNG bytes, the requested provider and a named model. The reply may name a more exact model; the record keeps the requested one as `requestedModel`.
5. It measures the PNG against `bounds` and builds the artifact.
6. It builds a `Generate.derivation` with the reply's provider, model, seed and cost, the parameter fingerprint, the input image digests and the given rights. Origin is `derived` when `parents` are given and `original` otherwise. Rights that the job does not state stay unknown.

A success returns `bytes`, `parameters`, `measurement`, `artifact` and `derivation`.
A failure returns `stage` (`request`, `provider`, `reply`, `measure` or `record`) and `reason`. After the provider returned bytes, a failure also returns them, so the consumer can keep what it paid for.

Pass the artifact to `Image.review.stage` for blind review. The derivation names the provider and the prompt fingerprint, so keep it out of the reviewer's packet.

```luau
local result = Image.provider.run({
	generate = consumerAdapter,
	digest = sha256,
	bounds = { minShortSide = 896, maxLongSide = 2048 },
	tool = "consumer-image-adapter",
	toolVersion = "1.0.0",
}, {
	artifactId = "crate.reference.v1",
	locator = "art/crate-reference.png",
	request = { provider = "provider-name", model = "model-name", prompt = prompt, width = 1024, height = 1024 },
})
```

### Review sheets

`Image.sheet(config, panels)` composes PNG panels into one row, so that a reviewer sees them together in one frame. It returns the sheet bytes and their digest, ready for a review record.

- `config` has `codec`, `digest` and optional `height`, `gap` (default `8` pixels) and `background` (default opaque black).
- `panels` is an ordered list of `{ role, bytes? }`. Roles are unique and not empty. A panel without `bytes` is an empty square, for example when no current asset exists.
- Without `height`, panels keep their size and centre vertically in a row as tall as the tallest panel. With `height`, every panel is resampled to that height with the `Image.deliver` filters, keeping its aspect ratio.
- Translucent pixels are composited over the background.
- A success returns `bytes`, `sha256`, `width`, `height` and `panels`. Each placement has its `role`, position, size, `empty`, source size and the `sha256` of its source bytes.
- A refusal returns `reason`. It covers an empty panel list, a missing or repeated role, empty or undecodable bytes, a sheet with no image and no height, and an invalid height, gap or background.

The consumer decides which roles a review needs. For example, a gate can refuse a decision unless the sheet's placements include a candidate, the current asset and a reference, each bound by its `sha256`.

---

## Delivery destinations

A destination records the intended delivery target. Delivery outcomes belong to the transport journal and consumer verification.

### Declare the destination

A brief can declare an optional destination in its `delivery` contract:

- `delivery.destination` has an `adapter` name in lowercase and a `descriptor` data table.
- `delivery.hostVerification` is a boolean. It defaults to `false`. It needs a destination.

Core does not read the descriptor. The named adapter owns and checks it.
Core refuses a descriptor with a secret-shaped key or a value that is not data.
Credentials are never brief values. A descriptor can carry only the name of a credential.
The destination is a record. Generate does not perform the publication.

## Roblox adapter

The Roblox adapter binds Generate to Roblox: it saves, publishes, grants, reads back and audits assets.
It validates Roblox facts and records them. The consumer supplies every transport, credential and file operation.
Each module does one job.

| Task | Module |
| --- | --- |
| Save a reviewed file or native object without a brief | [`Roblox.delivery`](#direct-delivery) |
| Describe a Roblox destination | `Roblox.destination` and `Roblox.readDestination` |
| Let a universe use assets that your creator owns | [`Roblox.permissionGrant`](#permission-grants) |
| Read an asset, its owner and its moderation state | [`Roblox.assetReadback`](#asset-readback) |
| Find every asset a project references and check that it can ship | [`Roblox.assetClosure`](#asset-closure) |
| Audit the reference rows of a manifest | [`Roblox.assetAudit`](#asset-audit) |
| Read a binary instance file | [`Roblox.rbxm`](#binary-instance-files) |
| Grant a universe the use of a set of assets, end to end | [`Roblox.permissionFlow`](#permission-flow) |
| Build your own grant flow from its parts | [`Roblox.permissionBatch`](#permission-batches), [`Roblox.permissionJournal`](#permission-journal), [`Roblox.permissionStore`](#journal-store), [`Roblox.permissionHolds`](#permission-observation) and [`Roblox.grantProofs`](#retained-grant-proofs) |
| Capture the files a project mounts | [`Roblox.projectMounts`, `Roblox.projectSnapshot` and `Roblox.snapshotModules`](#project-inputs) |

`Roblox.delivery` owns reviewed file uploads and native-object saves, with one-attempt journals, moderation readback and recovery. It needs no brief.

The transport types are `Roblox.CloudRequest`, `Roblox.CloudResponse` and `Roblox.CloudSend`.
`send(request)` receives a `CloudRequest` and returns a `CloudResponse` with `ok`, `status` and `body`.

### Roblox destinations

`Roblox.destination(draft)` validates and normalizes a Roblox destination as a `Generate.Destination`.
`Roblox.readDestination(destination)` reads the typed fields and refuses a descriptor that is not normalized.
Both preserve the declared creator, asset type, restricted visibility and optional universe requirements.
The destination descriptor requires `creator`, `assetType`, `visibility` and `credentialName`.
The `creator` is `group` or `user`. The `visibility` is `private` or `restricted`.
Optional fields are `assetId`, `displayName`, `description`, `grantUniverses` and `verifyDependencies`.
Public visibility is refused. `verifyDependencies` needs `grantUniverses`.

### Direct delivery

`Roblox.delivery` saves a reviewed file or a native Studio object and returns a usable asset ID and an optional version.
It has no brief, plan, receipt or transcript.
It uses plain Luau with no `require`. The same source file can load in Studio.
The consumer injects every effect through `Roblox.DeliveryConfig`:

- `creator`: `{ kind = "group" | "user", id }`. It is required. Generate requires it. Generate does not read it from the environment or replace a group with a user.
- `privacy` (default `restricted`), `store`, `json`, `sha256`, `now`, `wait`, `polls`, `interval`.
- `send(request)` and `headers(purpose)`: the transport and the authentication headers. Generate never reads or stores credentials. It redacts the header values from transport error text.
- `authorize(key)`: optional for file uploads. It runs before a fresh send, including an unsent retry. It returns a table of evidence to record, or `nil, reason` to refuse. Annotate it as `(key: string): (Roblox.DeliveryAuthority?, string?)`. Native saves do not call it. The consumer must authorize them before it calls `save`.

Every function returns a `DeliveryResult`:

- `verdict` (`approved`, `hold` or `stop`), `reason` and `retry` (`safe`, `poll` or `never`)
- optionally `detail`, `assetId`, `version`, `moderation`, `operation` and the stored `record`

Only `approved` permits the next action.

| Reason | Verdict | Meaning |
| --- | --- | --- |
| `approved` | approved | The creator and type match and moderation is approved. A file readback also requires a version. |
| `malformed` | hold, `poll` | The readback identity or field shapes do not match the declared schema. |
| `pending` | hold, `poll` | The operation or moderation is unfinished. Read again. Never create again. |
| `remote_unreachable`, `rate_limited` | hold | `safe` marks a create that did not happen: the request was not sent, or the service answered HTTP 429. A read that failed, or that answered HTTP 408, 429 or 5xx, uses `poll`. Consumer policy bounds retries. |
| `unsent` | hold, `safe` | Nothing was created for this record. The next upload may send it. |
| `unrecorded` | hold or stop | The store refused a write. With `safe`, nothing was sent. With `poll`, the service answered and the next read finds the same answer. A stop names what the service created, so attach it. |
| `unreadable` | stop | The store could not read the record. Nothing was sent. |
| `ambiguous` | stop | The request may have been sent and has no recorded outcome. HTTP 408 and 5xx on a create count as sent. |
| `rejected` | stop | Moderation rejected the asset. |
| `refused` | stop | HTTP 401 or 403, or refusal text. The record keeps a refused file create. The adapter does not send it again. |
| `concurrent` | stop | Another invocation owns this record or its retry, or changed the record during this call. |
| `duplicate` | stop | The service holds more than one asset for this record. `detail` names each one. [Choose the one to keep](#two-assets-for-one-record). |
| `identity`, `invalid`, `unreviewed`, `not_authorized`, `failed`, `warning`, `inspection` | stop | The input, record, creator or host result is unacceptable. |

The consumer owns rights, review authenticity, native-object identity and authorized scope.
This adapter checks the supplied records. It does not establish independent review and does not enforce the destination of the brief.
Use a durable store whose `create` is atomic and returns `false` for an existing key, such as the [delivery journal](#delivery-journal). The store must keep every field of a `Roblox.DeliveryRecord`. A store that raises stops the action before a send.
A record is recovery data. It is not an accepted core receipt.
`stop` ends the assigned action. Recovery needs reconciled evidence.

#### Files

Use `Roblox.delivery.upload` to save one reviewed file.

`Roblox.delivery.upload(config, request)` takes these fields:

- `label`, `bytes`, `name`, `description`
- `format`: `png`, `wav`, `mp3`, `ogg`, `rbxm`, `rbxmx`, `fbx`, `gltf` or `glb`. The binary and XML instance formats request `Animation` unless `assetType` is `Model`; FBX and glTF formats request `Model`, following the [Assets API file formats](https://create.roblox.com/docs/cloud/guides/usage-assets#supported-asset-types-and-limits). The consumer supplies a complete model payload, including its required resources.
- `assetType` (optional): `Animation` or `Model` for `rbxm` and `rbxmx`, where `Animation` is the default. Every other format accepts only its own type. Any other value stops as `invalid` before a send.
- `review`: `by`, `verdict = "complies"`, `shows`, and the `sha256` of those exact bytes

The function runs these steps:

1. It checks the review.
2. It writes the record before it sends.
3. It sends one Open Cloud create.
4. It polls the operation.
5. It reads the asset back for creator, type, version and moderation.

The record under the SHA-256 of the bytes holds the source label, hash, size, reviewer, creator, privacy, authority evidence, [provenance link](#provenance-links), operation, asset ID, version and moderation.
A repeated call resumes from the record. A record that ended as `unsent` is sent again only by the invocation that first creates its retry claim, `<key>_retry_<n>`, so two retries never send twice. A failed read never replaces a recorded verdict.

A record is kept per bytes and asset type. The default type of a format keeps the bare SHA-256 as its key. Another type uses `<sha256>_<assetType>`. `Roblox.delivery.key(format, sha256, assetType)` returns the key, or `nil` for an unsupported type. Pass that key to `attach`.

- `status(config, reference, assetType)` reads an operation path or an asset ID. It does not update a stored attempt.
- `queue(config, items, options)` uploads one item at a time. It stops at the first result that is not approved and reports each `Row` through `options.log`. Each item prepares its request when the queue reaches it.

#### Resolve an ambiguous upload

A failure after the request left is `ambiguous`, and nothing is sent again until you resolve it.
Find out what the service holds outside Generate. Then call `Roblox.delivery.attach(config, key, reference, host?)` with one field of a `DeliveryReference`:

| Reference | Use it when | Effect |
| --- | --- | --- |
| `{ operation }` or `{ assetId }` | The service holds the upload. | Reads it back and records it only after the service answered and the creator and type match. |
| `{ absent = "<how you know>" }` | The service holds nothing. | Records the statement, of at least 8 bytes, and returns `unsent`, so the next upload may send again. |

- `attach` also accepts an `assetId` for an accepted upload whose operation expired, and a corrected reference while the attached ID is unconfirmed. A corrected reference drops the first one, so the record no longer names it.
- The transport of `config` reads the reference back. For a [native save](#native-objects), pass the native `host` as well, and its `readback` reads the asset.
- An `absent` reference also reopens a create that was refused or failed, once you fixed its cause. It is refused while the record names an asset, or an operation that has not failed.
- An `absent` statement is your word, and it is the only way to send again. A record cannot show whether its sender crashed or is still waiting, so make sure that no other process is uploading before you state it.
- A search by display name shows neither presence nor absence: names repeat, and the service can list a new asset late. Mark each upload, for example with its SHA-256 in `description`, and check once that the service returns the mark unchanged. Search for the mark, and state `absent` only when a wait that you chose has passed since `record.startedAt`.

##### Two assets for one record

After a wrong `absent` statement, the service can hold two assets for one record. The record then keeps the later one in `duplicates`, a list of `Roblox.DeliveryDuplicate` with an `operation` or `assetId`.
Each later `upload`, `save` and `reconcile` stops as `duplicate` and sends nothing. Call `attach` with the `assetId` that you keep. The record then names that asset, and lists every other one as `settled`, so you can archive it in the service.
When the upload that the record names turns out to have failed, the record names the next one in `duplicates` instead.

#### Delivery journal

`Roblox.deliveryStore.files(host)` keeps delivery records in files, so an upload survives a crash without journal code of your own. It returns a `DeliveryJournal`: `read`, `create` and `write` as `config.store` uses them, and `list()`, which returns the recorded keys.

```luau
local store = Roblox.deliveryStore.files {
	root = "records/deliveries",
	json = { encode = Generate.orderedJson.value, decode = json.deserialize },
	fs = require "@std/fs",
}
```

The `DeliveryStoreHost` names an existing directory as `root`. Its `fs` is the file system module of the runtime; in Lute, pass `@std/fs` itself. The same `fs` serves the [permission store](#journal-store).
Another runtime supplies the functions of a `Roblox.RecordFileSystem`: `exists`, `listDirectory`, `readFileToString`, `open`, `write`, `close`, `link` and `remove`. There, `open(path, "x")` and `link(from, to)` must raise when the file exists.

Generate creates each file under a temporary name and gives it its own name with a hard link. The link fails when that name exists, so one of several processes wins, and no reader sees half a file. A file system without hard links stops the delivery before a send. A crash can leave a file that ends in `.tmp`. The store ignores it.

- Each change of a record is a new file: `<key>.json`, then `<key>.2.json` and so on. No file is changed or removed. Every byte of a key outside letters, digits, `_` and `-` is written as `%XX`, so a key may contain a colon.
- A file holds `contract`, `key`, `revision`, `record` and the `fingerprint` of that record, so a later edit is found. A `<key>.json` that holds only a record, as another store may have written it, is read as revision 1.
- A record that is read carries its `revision`, and `write` takes only a record with the revision that follows the newest one. When another process wrote first, `write` raises, and the delivery reads the newest record before it goes on.
- An edited or damaged file, a missing revision or a foreign `.json` file under `root` raises, and delivery then stops as `unreadable`. The store remembers the newest revision of each key, so it also notices a file that is lost while it runs.
- To repair an unreadable record, restore its file from a copy. If only the last revision is damaged and no copy exists, move that file out of `root` and make a new store. The record then stands at the revision before it, and the next call reads the service again or stops until you attach a reference. If the first revision is lost, do not upload that file again until you know that the service does not hold it.
- Keep `root` in durable storage and in one place for every process that delivers for the same creator. Lute has no call that forces a file to disk, so a power cut can lose the newest revision.

The [delivery journal example](../examples/delivery-journal.luau) runs a crash and its recovery.

#### Reconcile a journal

`Roblox.delivery.reconcile(config, options?)` settles every record of `config.store`, for example at the start of each run. The store must have `list`, as a [delivery journal](#delivery-journal) has. It never sends a create, so it is safe to repeat.
Without `config.send` it reports from the files alone.

| `state` of a `DeliveryReconcileRow` | Meaning | Next step |
| --- | --- | --- |
| `approved` | The record holds the approval of the service: creator, asset ID, moderation and, for a file, the version and the digest that is its key. | None. |
| `rejected` | Moderation rejected the asset. | Correct the asset. |
| `failed` | The service refused or failed the create. | Fix the cause, then attach an `absent` statement. |
| `unsent` | Nothing was created. | Upload again. |
| `pending` | The service has not finished, or it was not read. | Reconcile again later. |
| `unresolved` | Something may exist that the journal cannot prove, the service holds two assets, or the record cannot be read. | Supply `options.resolve`, or attach a reference. For `unreadable`, repair the [journal](#delivery-journal) first. |

- The `status` is `settled` when no row is `pending` or `unresolved`, `hold` when one is `pending`, and `stop` when one is `unresolved` or the call cannot run. `reason` names the first open key. `counts` has one number per state.
- A row keeps the `reason` of the [reason table](#direct-delivery). `unproven` is its own: the record claims an approval without the complete evidence.
- `options.resolve(key, record)` runs for a record without a known outcome. It returns a `DeliveryReference`, which passes through `attach` and its checks, or `nil`. Return `absent` only while no other process delivers from this journal.
- `options.spacing` waits that many seconds between records through `config.wait`.
- After the first rate limit, unreachable service or refused credential, the remaining records are not read and stay `pending`.
- An approved row states what was recorded. To learn the moderation state now, use the [census](#asset-readback).

```luau
local config = {
	creator = creator, store = Roblox.deliveryStore.files(host), json = host.json,
	sha256 = sha256, send = send, headers = headers, now = now,
}
local settled = Roblox.delivery.reconcile(config, { resolve = findByMark })
assert(settled.status == "settled", settled.reason)
for _, request in requests do
	report(Roblox.delivery.upload(config, request))
end
```

#### Native objects

`Roblox.delivery.native.save(config, host, request)` saves one native object once.
It uses `AssetService:CreateAssetAsync` through `host.create`.

- `request` carries `key`, `object`, `kind`, `name`, `review` and an optional `identity`.
- Use a stable key that binds to the exact object. A resume checks the kind and the creator. It does not check the object bytes, the review hash or `identity`.
- `host.inspect` can refuse the object before any save.
- A throw, a result that is not `Success`, a missing ID or a warning stops the action and keeps the record.
- `host.readback(assetId)` resumes a recorded asset ID. It returns `assetId`, `creator`, `assetType`, `version` and `moderation`. The object is never saved twice.
- If a call never returned an ID, [attach](#resolve-an-ambiguous-upload) the asset with `Roblox.delivery.attach(config, key, { assetId = assetId }, host)`. It records the ID after `host.readback` confirmed it. An `absent` reference lets the next `save` create once more.
- If the save succeeds and its record cannot be written, the result is `unrecorded` and names the asset ID to attach.
- `Roblox.delivery.native.attributeStore(instance, httpService)` keeps the records as JSON attributes on a Studio Instance, so that a session can resume. Keep that Instance durably. The attribute is `<key>Record`; a key that is not a valid attribute name, such as one with a colon, is written with `/XX` for each other byte and the ending `RecordKey`.
- Native approval does not require a version. The readback must name the asset ID that was asked for; another ID or none stops as `identity`. The host must supply a trustworthy readback.

The `kind` is the `Enum.AssetType` name that `host.create` passes to the engine. The adapter passes any kind through, and the readback must report the same type.

| Object | `kind` | Source |
| --- | --- | --- |
| EditableMesh | `Mesh` | [CreateAssetAsync](https://create.roblox.com/docs/reference/engine/classes/AssetService#CreateAssetAsync) |
| EditableImage | `Image` | CreateAssetAsync |
| Instance root, such as a Model | `Model` | CreateAssetAsync |
| KeyframeSequence | `Animation` | Not in the CreateAssetAsync list. Prove each save by its readback before you rely on it. |

A clip saved as `Animation` is a native object like any other: the readback must report `Animation`, and a readback of another type stops as `identity`.

##### Moderation readback

`approved` is only as true as the moderation state that `host.readback` returns.
Read that state from the service, for example with `Roblox.delivery.status(config, assetId, kind)`, which reads the asset through Open Cloud.
Never return a moderation state that an operator typed or set by hand. A typed state turns `approved` into a claim nobody checked.
If the host cannot read moderation, return `moderation = nil`. The result then holds as `pending`.

##### Adopt an asset published by hand

`Roblox.delivery.native.adopt(config, host, key, assetId, review, kind, provenance?)` records an asset that was created outside `save`, for example by a manual `CreateAssetAsync` call.
Use it when no record exists, so `attach` cannot help.

- It refuses an unreviewed adoption, an empty key or kind and an ID that is not numeric before any readback.
- It reads the asset back first. The readback must name the same asset ID, the configured creator and `kind`. Otherwise it stops as `identity` and writes no record.
- A readback that throws holds as `remote_unreachable` and writes no record.
- Otherwise it creates the record with `attempt = "adopted"`, the review, the version and the moderation state, and returns the readback result. A rejected asset is recorded as rejected.
- A later `save` or `adopt` with the same key, asset ID, kind and creator reads the asset back again. It never creates. Any other asset ID, kind or creator under that key stops as `identity`.

##### Export native records

`Roblox.delivery.native.records(store, keys)` returns `{ records, missing }`.
`records` lists `{ key, record }` for each named key that has a record, in the order of `keys`. `missing` lists the named keys that have none. A repeated key appears once.
Each record is a copy that holds only data, so the host can encode it to a file before the store goes away. The store has no listing, so name every key that you saved.
An exported record is recovery data. It proves moderation only when the host read moderation from the service.

#### Provenance links

A delivery record and a Generate receipt describe the same asset from two sides. A `DeliveryProvenance` joins them: put it in `request.provenance` and the record keeps it from the write-ahead onward, so a reader can go from an asset ID to the receipt, review and derivation that produced it.

- `Roblox.delivery.provenance(manifest, semanticId)` builds the link from one entry of a `Generate.manifest`. It names the `artifactId`, `semanticId`, `sha256`, the receipt and manifest IDs and fingerprints, the `reviewId` and `reviewFingerprint`, and the `derivationFingerprint` when the entry has one.
- A link made by hand needs `artifactId` and at least one of `receiptFingerprint` and `derivationFingerprint`. Use the derivation alone for an asset that has no receipt.
- `upload` stops as `invalid` before any send when the link is malformed, carries an unknown field, or names a `sha256` other than the bytes'.
- `native.save` takes the link in its request and `native.adopt` takes it as an optional last argument. A native record has no bytes to compare.
- A resumed call keeps the link written by the first attempt. Compare `result.record.provenance` when a later run delivers the same bytes.

```luau
local manifest = Generate.manifest(receipt, { artifact.id })
local link, reason = Roblox.delivery.provenance(manifest, "inventory.icon")
assert(link, reason)
local result = Roblox.delivery.upload(config, {
	label = "art/icon.png", bytes = bytes, name = "inventory_icon", format = "png",
	review = review, provenance = link,
})
```

The link is the consumer's statement. The adapter checks its shape and the byte digest. It does not read the receipt or prove that the review happened.

| Task | Call |
| --- | --- |
| Upload one reviewed file | `Roblox.delivery.upload(config, request)` |
| Read an operation or an asset | `Roblox.delivery.status(config, reference, assetType)` |
| Upload several files, stopping at the first refusal | `Roblox.delivery.queue(config, items, options)` |
| Get the store key of an upload | `Roblox.delivery.key(format, sha256, assetType)` |
| Link a delivery record to the manifest entry it delivers | [`Roblox.delivery.provenance(manifest, semanticId)`](#provenance-links) returns a `DeliveryProvenance`, or `nil` and a reason. |
| Record what the service did with an ambiguous upload or native save | [`Roblox.delivery.attach(config, key, reference, host?)`](#resolve-an-ambiguous-upload) |
| Keep delivery records in files | [`Roblox.deliveryStore.files(host)`](#delivery-journal) returns a `DeliveryJournal`. |
| Settle every recorded delivery after a crash | [`Roblox.delivery.reconcile(config, options?)`](#reconcile-a-journal) returns a `DeliveryReconcileResult`. |
| Save one native object | `Roblox.delivery.native.save(config, host, request)` |
| Record an asset that was published outside `save`, after a readback confirms it | `Roblox.delivery.native.adopt(config, host, key, assetId, review, kind, provenance?)` |
| Export the native records that you name as plain data | `Roblox.delivery.native.records(store, keys)` returns a `DeliveryNativeExport`. |
| Keep native records on a Studio Instance | `Roblox.delivery.native.attributeStore(instance, httpService)` |


### Permission grants

`Roblox.permissionGrant` checks the credential subject, prepares ordered asset requests and sends one request per call. The consumer owns authorization and the credential; [credentials](credentials.md) lists the key scopes.

| Task | Call |
| --- | --- |
| Read the group membership and roles of the credential owner and record them as facts | `Roblox.permissionGrant.subjectAuthority(options, credential, universeId, groupId)` |
| Split asset IDs into groups of one request | `Roblox.permissionGrant.chunks(assetIds, size)` |
| Build the request for one group | `Roblox.permissionGrant.prepare(encode, universeId, assetIds)` |
| Send one request and check that the response confirms exactly the requested assets | `Roblox.permissionGrant.attempt(send, decode, prepared)` |
| Compare a prepared request with a stored one | `Roblox.permissionGrant.ENDPOINT` and `Roblox.permissionGrant.MAX_ASSETS_PER_REQUEST` |
| Set the decision of a credential record | `Roblox.permissionGrant.CREDENTIAL_DECISION` |
| Match an authority decision | `Roblox.permissionGrant.DECISIONS` has `bound` and `refused`. |
| Match an authority reason | `Roblox.permissionGrant.REASONS` has `membershipAbsent` and `scopesUncovered`. |

- `chunks` orders the IDs, refuses duplicates and IDs that cannot be represented exactly as positive integers below 2^53, and allows at most `MAX_ASSETS_PER_REQUEST` IDs in a group.
- `prepare` builds one `PATCH` request with the action `Use`. It carries the header names and the sorted asset IDs.
- `attempt` never retries. Malformed JSON, response errors and mismatched confirmations refuse the result while retaining the HTTP status and bounded response body. An unconfirmed result does not authorize another attempt.
- `subjectAuthority` needs a credential record with `decision = Roblox.permissionGrant.CREDENTIAL_DECISION`, an `authorizedUserId` and permission operations that include `write`.

### Asset readback

`Roblox.assetReadback` reads an asset and its dependencies through a consumer-supplied transport.
Every request is a `GET`. A readback proves ownership and state. It authorizes no change.

| Task | Call |
| --- | --- |
| Read one asset | `Roblox.assetReadback.readback(options, assetId)` returns a `Record`. |
| Read a root asset and the dependencies that you name | `Roblox.assetReadback.census(options, rootAssetId, dependencyAssetIds)` returns a `Census`. |
| Match the source of a record | `Roblox.assetReadback.SOURCES` has `record` and `details`. |
| Match an unobservable field | `Roblox.assetReadback.UNOBSERVABLE` has `privacy`, `moderation` and `state`. |

A `Record` has the creator, type, moderation state, privacy, revision, `source` and a `diagnostic`. A field that the reply does not carry is `unknown` and never a passing value. A reply that does not name the asset, or names another, has a `diagnostic`.
A `Census` reports foreign owners, unapproved moderation, assets that are not active, unresolved IDs and whether the census is closed. It reads exactly the IDs that you name, and an ID that is not a positive integer is unresolved.
`moderationUnobserved` lists each asset whose moderation the public details do not carry. Such an asset does not open the census, so check that list when you rely on moderation.

Readback retries only HTTP 429 and 503, within `maxRetries`. A rate-limit reset is capped at 60 seconds. HTTP 401 stops immediately. The optional public-details read after HTTP 403 remains an observation; missing moderation stays unknown.
`options` has `send`, `decode` and `owner`. Optional fields are `sendPublic`, `sleep`, `clock`, `paced`, `baseUrl`, `detailsBaseUrl`, `maxRetries` (default `5`) and `minIntervalSeconds` (default `0.55`).

### Asset closure

`Roblox.assetClosure` answers one question about a project: which assets do its sources reference, and can a universe ship with them? It scans a captured file map, then checks each asset for owner, moderation and permission, and each semantic ID for a resolved address.

#### Scan

`Roblox.assetClosure.scan(files, options?)` reads a map of path to bytes, such as `snapshot.files` from `Roblox.projectSnapshot.capture`. It chooses a reader by file extension:

| Files | Reader |
| --- | --- |
| `.luau`, `.lua` | Text, with line and block comments removed first. Strings, including long strings, are kept. |
| `.json`, `.jsonc` | Text as written, including JSON held in a string. |
| `.rbxmx`, `.rbxlx` | Text as written. A property is a field with the name of the property, and each script is read as Luau. |
| `.toml`, `.yaml`, `.yml`, `.txt` | Text as written, where a field and a semantic ID may stand without quotes. |
| `.csv`, `.tsv` | Text as written. Each cell under a heading that names an ID is a field. The heading is the first line that is not blank, a `sep=` line or a comment that starts with `#`. |
| `.rbxm`, `.rbxl` | `Roblox.rbxm.read`; a file it cannot read adds a diagnostic. Each script inside is read as Luau and named `<model path>/<script name>.luau`. |
| Anything else | Listed in `skipped`. |

A text file that never names an asset, a mesh, a sound or the like is passed over before it is read closely, and it still counts as `scanned`. That test only skips a file in which no rule below could match, so it cannot hide a reference.

It reports five kinds of `AssetClosureReference`, each with `path`, `line`, `kind` and `text`:

- `uri`: a literal asset URI, an `asset/?id=` web address, or a thumbnail address whose `type` is `Asset`. A thumbnail of a user, group or other type is not an asset reference.
- `field`: a whole number in a field that names an ID. Such a name ends in asset, mesh, texture, animation, sound, image, model or cage ID; a plural, a trailing number and separators such as `-` are allowed. The value may be typed, quoted, or a list of whole numbers.
- `call`: a whole number passed as the only argument of a function whose name ends in `Asset`, `AssetAsync` or `AssetId`, such as `LoadAsset(123)`. Luau only. A call inside the braces of an interpolated string is read; a function declaration and the text of any string are not.
- `semantic`: a whole string `asset:<semantic-id>`. A semantic ID starts with a letter or digit and continues with letters, digits, `.`, `_`, `-` and `:`. It does not end in a colon.
- `instance`: a content or ID property of a binary model, with `line` zero. `SourceAssetId` records where an instance came from, so it is not a reference.

The scan reads a value or reports it. Where a field, a column or a property names an ID, a value that is not a whole ID goes to `computed`:

- a decimal, an exponent such as `1.40693E+14`, a hexadecimal or negative number, a date, a hash, a word, or several numbers in one string;
- an expression or a table with a number that the scan cannot place, such as `given or 123` or `{ hit = 123 }`;
- the web page of an asset, such as `https://create.roblox.com/store/asset/123`.

The same holds for what stands below such a name: a YAML block, a TOML table, a list, or a Luau table inside `table.freeze`.

Zero, `nil`, an empty value, an engine file and the name of another ID field hold no asset. A variable or a call is not reported; the literal behind it is read where it is written, if that place names an ID. A `.txt` file is prose, so a field there is reported only when its value starts with a number; `assetId: id=123` is passed over. A key without quotes, which JSON5 allows, is not read in a JSON file. Elsewhere a number is only a number, and the scan never takes an ID from part of a longer value.

The `AssetClosureScan` has sorted unique `assetIds` and `semanticIds`, every reference, `computed`, `diagnostics`, `scanned` and `skipped`. `computed` lists each `path:line`, and each `path: Class.Property` of a binary model, where the scan found an asset but could not name it. Besides the values above, that is an address or an `asset:` text which is assembled at run time or malformed, and an asset call with a number among several arguments. `diagnostics` lists each unreadable model and each `path:line` whose ID is 2^53 or more, which no record can hold exactly.

`options.include(path, bytes)` selects the files to read, for example the paths from `Roblox.projectMounts.reachable`. A refused file is listed in `skipped`. `options.field(name)` replaces the rule that decides which field names hold IDs, and `options.call(name)` the rule for function names. `Roblox.assetClosure.references` returns the references, the computed places and the diagnostics of one source.

#### Check

`Roblox.assetClosure.check(options, scan)` composes the existing readers:

1. `Generate.needs.coverage` compares the scanned semantic IDs with `options.resolved`, a map from `Generate.needs.lookup` or `Generate.needs.catalog`.
2. The asset ID of each resolved address joins the scanned IDs. An address without an asset ID is `unverifiable`.
3. `Roblox.assetReadback.census` reads every asset through `options.readback`.
4. With `options.holds` and `options.universeId`, `Roblox.permissionHolds.verify` checks what the universe may use. An unusable reader or universe raises before any read, and so does a `universeId` given without a reader that is not a positive whole number below 2^53.

The `AssetClosureReport` has `assetIds`, the `scan`, `coverage`, `unverifiable`, the `census` and `permissions` when assets exist, `open` and `closed`. An asset in `census.moderationUnobserved` does not open the closure, so check that list too. `closed` is `true` only when `open` is empty. A closure with assets never closes without `options.holds`, because nothing then shows that the universe may use them. `open` lists every reason the closure is not proven, sorted:

- a scan that read no file, a scan diagnostic, a diagnostic of the captured snapshot or a computed address;
- an unresolved semantic ID or an address without an asset ID;
- a foreign owner, a moderation state that is not approved, an asset that is not active or an unresolved asset;
- an absent or unknown universe permission, a permission read diagnostic, or assets with no permission reader supplied.

```luau
local snapshot = Roblox.projectSnapshot.capture("place.project.json", {}, checkout, files)
local report = Roblox.assetClosure.run(snapshot, {
	readback = { send = sendWithKey, decode = json.deserialize, owner = owner },
	resolved = Generate.needs.lookup(manifest, address),
	universeId = universeId,
	holds = { source = "studio-load-probe", read = readUniversePermissions },
})
assert(report.closed, table.concat(report.open, "\n"))
local unseen = if report.census then report.census.moderationUnobserved else {}
assert(#unseen == 0, "nobody saw the moderation of " .. table.concat(unseen, ", "))
```

`run` also reads `snapshot.diagnostics`, so a mount that the capture could not read keeps the closure open; `check` with a scan of `snapshot.files` does not.

The scan is lexical. It does not evaluate code. It does not find an ID that arrives from a remote value or a model loaded at run time. Nor does it find a number whose variable, field, property or function has a name that says nothing about an asset ID, unless `options.field` or `options.call` accepts that name. A closed report covers the references the scan can read; it does not prove that the running universe loads nothing else.

### Asset audit

`Roblox.assetAudit.referenceViolations(input)` lists the violations of a manifest that links generated reference images to the models conditioned on them. It returns sorted text, one line per violation, and an empty list for a closed manifest.

The `input` has `config`, `files` with `read` and `exists`, a `digest` function, and the `references` and `models` rows by name. The audit checks that:

- each reference row carries the required fields, an image asset ID and a list of reviewer verdict IDs;
- its committed original exists and matches the recorded digest, and no two rows share an original or an image;
- its prompt, a file or inline text, matches the recorded prompt digest;
- each receipt field names an existing path that is not hidden;
- a row that sets an eligibility field has the terminal disposition and the owned rights basis;
- each model row resolves to exactly one reference by digest and image asset ID, names a prompt digest, an existing comparison receipt and a UUID or asset ID, and shares no identity with another model;
- each reference with the terminal disposition has a model that links back to it.

The `config` names `referenceSection` and `modelSection`, the labels used in violation text, plus `terminalDisposition`, `ownedProvenance` and `eligibilityFields`.

#### Manifest field names

`config.fields` maps each role the audit reads to the field name in your manifest. `Roblox.assetAudit.FIELDS` holds the default names. An `AssetAuditFields` may name any subset; an unknown role, an empty name or two roles of one row on the same field raises.

| Role | Default field | Row |
| --- | --- | --- |
| `sourcePath`, `sourceDigest` | `committed_source_path`, `source_sha256` | Reference |
| `promptPath`, `prompt`, `promptDigest` | `prompt_path`, `prompt`, `prompt_sha256` | Reference |
| `verdictIds`, `imageAssetId` | `reviewer_verdict_ids`, `image_asset_id` | Reference |
| `rightsBasis`, `disposition` | `rights_basis`, `disposition` | Reference |
| `referenceDigest`, `referenceImageAssetId` | `reference_sha256`, `reference_image_asset_id` | Model |
| `modelPromptDigest`, `comparisonReceipt` | `model_prompt_sha256`, `comparison_verdict_receipt` | Model |
| `modelUuid`, `modelAssetId` | `model_uuid`, `durable_model_asset_id` | Model |

`config.requiredReferenceFields` lists the text fields every reference must carry, and `config.receiptFields` lists the fields that hold receipt paths.

- With `fields`, the required fields default to the mapped source path, source digest, prompt digest, rights basis and disposition, and no receipt field is checked unless you list it.
- Without `fields`, the audit keeps its original defaults. It requires `committed_source_path`, `source_sha256`, `prompt_sha256`, `lineage_path`, `reviewer_verdict_receipt`, `reviewer_verdict_anchor`, `image_readback_receipt`, `subject`, `family`, `group`, `rights_basis` and `disposition`. It checks the receipt fields `lineage_path`, `reviewer_verdict_receipt` and `image_readback_receipt`.

```luau
local violations = Roblox.assetAudit.referenceViolations {
	config = {
		referenceSection = "images", modelSection = "meshes",
		terminalDisposition = "shipped", ownedProvenance = "ours", eligibilityFields = { "usable" },
		fields = { sourcePath = "originalPath", sourceDigest = "originalSha256", imageAssetId = "imageId" },
		receiptFields = { "readbackReceipt" },
	},
	files = files, digest = sha256, references = manifest.images, models = manifest.meshes,
}
```

A violation names its section, row and field with the configured names.

### Binary instance files

`Roblox.rbxm` reads binary Roblox instance files.

The instance tree retains both `TexturePack` and `TexturePackContent` slots, including empty values.
An empty slot is distinct from an omitted property; neither proves rendering or asset permissions.

An `RbxmDocument` also has `scripts`, the class, name and source of each script, and `semantics`, each property that holds a whole `asset:<semantic-id>`. `unread` lists each `Class.Property` that names an asset but holds no whole ID.
A file that ends before its `END` chunk, or a property that points at text the file does not hold, sets `ok` to `false` and adds a diagnostic. An asset ID stored as a number in an attribute or a value object is not found.

| Task | Call |
| --- | --- |
| Test whether bytes are a binary instance file | `Roblox.rbxm.isBinary(bytes)` |
| Read the classes, the asset references, the asset IDs and the scripts | `Roblox.rbxm.read(bytes)` returns an `RbxmDocument`. |
| Read the instance tree | `Roblox.rbxm.instances(bytes)` |
| Get the path of one instance | `Roblox.rbxm.instancePath(tree, referent)` |


### Permission flow

`Roblox.permissionFlow.run(config, assetIds)` grants one universe the use of a set of assets. It joins the steps that every adopter otherwise wires by hand: order the set, check earlier attempts, check the key holder's authority, grant each chunk once through a write-ahead journal, and check an observation of the result.

The `PermissionFlowConfig` has:

| Field | Contract |
| --- | --- |
| `universeId`, `groupId` | The universe that receives the grant and the group that owns it. The universe is a positive whole number below 2^53 or its decimal string. |
| `credential` | The [credential record](credentials.md#credential-records) the consumer wrote after it checked the key's scopes. |
| `send`, `decode`, `encode` | The authorized transport and the JSON codec. `encode` must be deterministic; `Generate.orderedJson.value` is. |
| `sha256` | Returns 64 lowercase hex digits. |
| `store` | A [`PermissionStore`](#journal-store) that keeps each record once. |
| `scope` | The [`PermissionJournalScope`](#permission-journal): retention root, source revision and closure digest. The source is one path segment of letters, digits, underscores and hyphens. A dot is refused, because journal files are found by the prefix `<source>.` and a dotted source would read the files of a shorter one. |
| `retained` | Optional. Other retention roots whose earlier attempts also count. |
| `chunkSize` | Optional, at most `50`, the default. Keep it constant for one source, because earlier rows are checked against it. |
| `holds` | Optional. The [observation](#permission-observation) to check once the grant is recorded. A reader without `read` or `source` refuses the call before any send. |
| `check()` | Optional. Called before each chunk; a returned text stops the flow before that chunk is sent. |
| `reconciled(path, bytes)` | Optional. Returns `true` for the journal file of a held chunk that the consumer has resolved outside Generate. See [recover from a hold](#recover-from-a-hold). |
| `confirmed(path, bytes)` | Optional. Returns the asset IDs of that held chunk which the consumer confirmed the service granted. It must return a list of unique IDs from that chunk, and the same list on every call. |
| `contract`, `progress`, `baseUrl`, `allowedVisibilities` | Optional. The row contract name, a progress line per chunk, and the options of `subjectAuthority`. |

The call runs these steps and stops at the first that refuses:

1. It validates the configuration and orders the IDs with `Roblox.permissionGrant.chunks`. The grant set digest is the SHA-256 of the sorted IDs joined by newlines.
2. If the batch terminal of this grant set exists, it sends nothing. It requires that row, every chunk receipt and every reconciled file to carry this contract, source, closure, universe and asset set, and to cover every asset exactly once. If a chunk of this set was attempted without a confirmed result and `reconciled` does not accept it, it returns `hold`.
3. It scans the journal with `Roblox.permissionJournal.problem` across `scope.root` and `retained`.
4. When a chunk is still to be sent, it calls `Roblox.permissionGrant.subjectAuthority` and requires a bound decision.
5. It runs `Roblox.permissionBatch.run`. Each chunk gets a write-ahead row, one PATCH and a terminal row.
6. It writes the batch terminal row with the chunk receipts and the authority receipt.
7. With `holds`, it calls `Roblox.permissionHolds.verify` for the whole set.

The `PermissionFlowResult` has `status`, `reason`, `contract`, `universeId`, the ordered `assetIds`, `grantSetSha256`, the `chunks` outcomes, `reconciled`, `attempt`, `sent` (the PATCH requests this call made), and when reached `authority`, `terminalPath`, `terminalSha256` and `proof`.

| `status` | Meaning | Next step |
| --- | --- | --- |
| `complete` | Every asset is covered: by a recorded chunk grant in `chunks`, or by the consumer's own confirmation in `reconciled`. With `holds`, the universe was also observed to hold every asset. | None. A repeated call returns `complete` and sends nothing. |
| `unproven` | The grant is recorded, but the observation did not show every asset as held. | Read `proof`. Observe again later, or investigate the absent assets. Do not grant again. |
| `refused` | The call stopped with no unconfirmed send of its own: malformed input, an earlier attempt that forbids a batch, authority that is not bound, a `check` refusal, or another flow that started the same chunk first. | Fix the cause in `reason` and call again. Chunks already granted are kept. |
| `hold` | A PATCH of this grant set was sent and has no confirmed, recorded result, or another flow is still sending it. A repeated call returns `hold` again and sends nothing until the chunk is reconciled. | [Recover from a hold](#recover-from-a-hold). |

A chunk file is written once, and an attempt is never repeated: a retry is a new attempt with its own files, and only after a reconciliation.

The journal of one root binds a source to one closure, one universe, one contract and one chunk size. These changes refuse instead of granting, and each has one exit:

| Change | Result | Do this instead |
| --- | --- | --- |
| The same asset set for another universe or under another contract, after `complete` | `refused`: the batch terminal is not a record of this universe or contract | Use another root for the other universe or contract. |
| Another universe, contract or closure for a source that has journal files | `refused` for every set of that source | Use another root. |
| A changed `chunkSize` | `refused` for every set of that source that is not already complete, because earlier chunk rows no longer match | Restore the earlier chunk size, or start a new source revision or root. |

One source revision has one closure digest per root: a row of the same source with another closure refuses a new batch, so give a second closure its own root.

#### Recover from a hold

A held chunk has a write-ahead file and either a terminal file with status `HOLD` or no terminal file at all. While it is unresolved, the flow returns `hold` for that grant set and `refused` for every other set of the same source.

1. Make sure that no other flow is still running this set. Then find out what the service did with the held chunk. Generate cannot tell. Fix the cause, such as a key without the write scope.
2. Return `true` from `reconciled(path, bytes)` for that chunk's file: its terminal file, or its write-ahead file when no terminal file was written.
3. If the service did grant some assets of that chunk, return their IDs from `confirmed(path, bytes)`. Without `confirmed`, every asset of the chunk counts as still pending.
4. Run the flow again with the same asset IDs.

The rerun starts the next attempt. It collects the assets still pending, the held chunk's minus the confirmed ones plus any chunk that was never sent, orders them into new chunks and sends each once as attempt `2`. Its rows carry `pendingAssetIds`. A held chunk of attempt `2` is resolved the same way and leads to attempt `3`.

- `result.chunks` holds the grants that a service reply confirmed. `result.reconciled` holds one `PermissionFlowResolution` per resolved file, and its `grantedAssetIds` rest on the consumer's word alone. Pass `holds` whenever you use `confirmed`, so an observation checks those assets.
- `confirmed` must give the same answer for a file on every call, so save the answer the first time and return the saved one. A live observation can change between calls. The assets pending in an attempt are computed from it, and a call whose answer no longer matches that attempt's files is refused; nothing is sent.
- Only a `HOLD` terminal or a write-ahead without a terminal is offered to `reconciled`. A journal file of this set that carries another contract, source, closure, universe, asset set, chunk size or pending list refuses the call. So does a file of a later attempt that the answers of this call no longer lead to.
- A grant set stops at 20 attempts: a set held on attempt 20 with assets still pending is refused, while one that `confirmed` settles in full completes. Each attempt needs a reconciliation by a person, so a set that reaches the limit needs a new source revision and a look at why it keeps failing.
- Keep returning `true` for a resolved file on every later call. A call without it refuses the whole source again, because the held file is still in the journal.
- When nothing is left pending, the rerun sends nothing and reads no authority. It writes the batch terminal row and returns `complete`.
- The batch terminal row lists each resolved file under `reconciled`, with its attempt, chunk index, path, digest and `grantedAssetIds`. Those IDs are the consumer's statement; no chunk receipt backs them.
- `result.attempt` is the attempt the call ended on.

Each journal row is one JSON object with `contract`, `status`, `source`, `closure`, `universeId`, `grantSetSha256`, `grantAssetIds` and `patch`. A chunk row adds `chunk`; a write-ahead row adds `request` with the endpoint, method, header names and body digest; a chunk terminal adds the write-ahead path and digest; the batch terminal adds `chunks`, `reconciled` and `authority`. No row holds a header value.

```luau
local result = Roblox.permissionFlow.run({
	universeId = universeId, groupId = groupId, credential = credential,
	send = sendWithKey, decode = json.deserialize, encode = Generate.orderedJson.value, sha256 = sha256,
	store = Roblox.permissionStore.files { fs = fs },
	scope = { root = "ops/grants", source = commit, closure = closureDigest },
	holds = { source = "studio-load-probe", read = readUniversePermissions },
}, assetIds)
```

### Permission observation

`Roblox.permissionHolds.verify(options, universeId, assetIds)` checks a read of what a universe may currently use. A confirmed PATCH proves that the service accepted a grant; this check asks whether the grant holds now.

Open Cloud documents no endpoint that reads asset permissions, so Generate ships no transport for this read. The consumer supplies `options.read(universeId, assetIds)` from a source it trusts, such as a probe that loads each asset inside the universe, and names it in `options.source`.

- `universeId` is a positive whole number below 2^53 or its decimal string; the report and the reader receive the string. A larger ID is refused, because a number cannot carry it exactly into the grant request.
- `read` returns a map from asset ID to state. `Roblox.permissionHolds.STATES` names the two states, `held` and `absent`.
- The `PermissionHoldsReport` lists `held`, `absent` and `unknown` IDs, `diagnostics`, the `source` and `closed`.
- An asset the map leaves out, or gives any other state, is `unknown`. An ID outside the request is a diagnostic. A throw or a result that is not a table makes every asset `unknown`.
- `closed` is `true` only when every requested asset is `held` and there is no diagnostic.
- The call raises on an empty or duplicated ID list, an ID or universe that is not a positive numeric string, a missing reader or an empty source.

`Roblox.permissionHolds.problem(options)` returns the reason a reader is unusable, or `nil`, and `Roblox.permissionHolds.universe(value)` returns the normalized universe string, or `nil`. The flow and the closure check call both before any request.

The report is as true as the reader. It sends nothing, grants nothing and authorizes nothing.

### Journal store

A `PermissionStore` keeps journal records. It has `list(root)`, which returns the sorted paths directly under a root, `read(path)`, and `create(path, bytes)`, which returns `true`, or `false` and a reason. A record is written once and never changed.

- `Roblox.permissionStore.memory(seed?)` keeps records in memory, for tests and dry runs.
- `Roblox.permissionStore.files { fs = fs }` keeps records in files under an existing directory. A `PermissionStoreHost` holds only the `fs` that the [delivery journal](#delivery-journal) describes. The store creates each file exclusively, reads it back and refuses bytes that differ. `list` ignores nested directories.

Two flows may start the same set at once: one creates the write-ahead file of a chunk and sends it, and the other stops with a reason that names the file. Two different sets of one source have different files and may run together. Keep the root in durable, versioned storage.

### Permission batches

`Roblox.permissionBatch.run(chunks, outcomes, host)` grants prepared chunks in order through a write-ahead journal. It reads every prior chunk before it sends anything, and it never sends a chunk twice. [`Roblox.permissionFlow`](#permission-flow) supplies this host; write your own only when the flow does not fit.

The `PermissionBatchHost` supplies every effect:

| Field | Contract |
| --- | --- |
| `read(index, assetIds)` | Returns the retained `PermissionChunkOutcome` of a granted chunk, or `nil` and a reason. Only the reason `chunk unattempted` lets the chunk run; any other reason stops the batch before a send. |
| `prepare(assetIds)`, `universeId`, `encode` | The runner rebuilds the request from `universeId` and `encode`, and refuses a prepared request whose endpoint, method, header names, asset IDs or body differ. |
| `check()` | Returns a refusal text when the source or authority changed since the batch began, or `nil`. |
| `paths(index)` | Returns the write-ahead path and the terminal path of the chunk. |
| `intent(chunk, request, path)` | Writes the write-ahead record and returns `true` and its digest, or `false` and a reason. |
| `send(request)` | Sends one PATCH, for example through `Roblox.permissionGrant.attempt`. |
| `terminal(chunk, outcome, path, granted?)` | Writes the terminal record and returns a value and its digest, or `nil` and a reason. A failed chunk also receives the chunks granted so far. |
| `progress(text)` | Optional. Receives one line per chunk that runs. |
| `attempt` | Optional. The attempt number recorded in each chunk and outcome; the default is `1`. |

The call appends one outcome per chunk to `outcomes`. It returns `true` when every chunk is granted. Otherwise it returns `false`, the terminal value of a failed chunk when one was written, and the reason. A throw from `send`, a response that does not confirm exactly the chunk, and a terminal record that cannot be written all end the batch; none permits a retry.

### Permission journal

`Roblox.permissionJournal` names the retained files of a batch and checks earlier attempts before a new one starts. A `PermissionJournalScope` is `{ root, source, closure }`: the retention directory, the source revision and the SHA-256 that identifies the asset closure. Use the same computation for every run, such as `sha256(Generate.canonical(report.assetIds))` of an [asset closure](#asset-closure) report.

Every path starts with the stem `<root>/<source>.<first 16 hex digits of closure>`. A grant set adds the first 16 hex digits of its SHA-256.

| File | Path | Written |
| --- | --- | --- |
| Chunk write-ahead | `<stem>.<grantSet>.chunk-<NNN>.attempt-<A>.write-ahead.json` | Before the PATCH of chunk `NNN`, with status `WRITE_AHEAD`. |
| Chunk terminal | `<stem>.<grantSet>.chunk-<NNN>.attempt-<A>.terminal.json` | After the PATCH, with status `CHUNK_GRANTED` or `HOLD`. |
| Batch terminal | `<stem>.<grantSet>.terminal.json` | Once every chunk is granted, with the consumer's completed status and no `chunk`. |

`NNN` is the chunk index, padded to three digits. `A` is the attempt, a whole number from `1`. A row may carry `pendingAssetIds` only as a subset of its `grantAssetIds`. `Roblox.permissionBatch.run` writes attempt `1` unless its host sets `attempt`; a later attempt numbers the chunks of the row's `pendingAssetIds`, as the [permission flow](#recover-from-a-hold) does after a reconciliation.

| Task | Call |
| --- | --- |
| Get the stem of a scope, or of one grant set | `Roblox.permissionJournal.stem(scope, grantSet?)` |
| Get the path prefix of one chunk | `Roblox.permissionJournal.chunk(scope, grantSet, index)` |
| Select the batch terminals of a scope from listed paths | `Roblox.permissionJournal.terminals(scope, paths)` |
| Select the write-ahead and terminal files of one chunk | `Roblox.permissionJournal.attempts(chunkStem, paths)` returns two sorted lists. |
| Find the first reason that forbids a new batch | `Roblox.permissionJournal.problem(scope, roots, policy, host)` returns a reason, or `nil`. |

`problem` reads every journal file of the source under each root. It selects them by the prefix `<root>/<source>.`, so keep a dot out of a source name: source `v1` would read the files of source `v1.5`. A row must carry the policy's `contract`, a 64-digit `grantSetSha256`, a `patch` table and the status that matches its file name, at the exact path its content implies. A write-ahead file needs its terminal file. A `HOLD` terminal refuses a new batch until `host.reconciled(path, bytes)` accepts it. The `PermissionJournalPolicy` is `{ contract, completed, chunkSize }`.

The `PermissionJournalHost` supplies `list(root)`, `read(path)`, `decode(bytes)`, `reconciled(path, bytes)` and `sourceMatches(row)`. With the optional `grantMatches(row)`, the scan also recomputes the ordered chunks from the row's `pendingAssetIds` or `grantAssetIds` and compares them with the recorded chunk.

### Retained grant proofs

`Roblox.grantProofs` resumes a partially proven batch from retained receipts, so that proven assets are not granted again.

| Task | Call |
| --- | --- |
| Choose disjoint receipts in path order | `Roblox.grantProofs.select(wantedIds, paths, open, onVisit?, onError?)` returns the proofs, the pending IDs and the rejected paths with reasons. |
| Check chosen proofs and list what is still pending | `Roblox.grantProofs.pending(proofs, wantedIds, readVerified)` returns the pending IDs in request order, or `nil` and a reason. |
| Index IDs | `Roblox.grantProofs.idSet(ids)` |
| Keep the wanted IDs that an index lacks, in order | `Roblox.grantProofs.pendingIds(wantedIds, verifiedSet)` |

- `open(path)` returns a `GrantProofCandidate`, or `nil` to skip the path. The candidate has `claimed` IDs, `digest()`, `readVerified(proof)` and an optional `witnessed()`.
- `readVerified` checks the receipt's digest and destination and returns the IDs it proves, or `nil`. A throw rejects the path and calls `onError`.
- A `GrantProof` is `{ path, sha256, assetIds }`. Each wanted ID is proven by at most one receipt.
- `witnessed()` names IDs that the receipt observed without granting. They end the search early but stay in the pending list.
- `pending` rejects a list that is not dense, a repeated path, an asset outside the wanted IDs, an asset proven twice and a receipt that `readVerified` refuses.

```luau
local proofs, pendingIds, rejected = Roblox.grantProofs.select(wantedIds, receiptPaths, openReceipt)
local stillPending, reason = Roblox.grantProofs.pending(proofs, wantedIds, readVerifiedReceipt)
assert(stillPending, reason)
```

### Project inputs

These modules resolve which files a Rojo-style project mounts, so that a check reads one frozen set of inputs. The [adapters guide](adapters.md#capture-asset-inputs-from-a-project) shows a capture.

| Task | Call |
| --- | --- |
| Collect every `$path` of a decoded project | `Roblox.projectMounts.mounts(project, out, optional?)` appends to `out`. It sets `optional[path]` to `true` for a path that every mount allows to be absent. |
| List the files a project reaches | `Roblox.projectMounts.reachable(projectPath, project, files, directories, excluded)` returns sorted paths and diagnostics. |
| Drop the project file and one binding file from a path list | `Roblox.projectMounts.productPaths(paths, project, binding)` returns a sorted copy. |
| Rewrite one mount in a decoded tree | `Roblox.projectMounts.replaceMount(tree, path, replacement)` returns a fresh tree and the number of matches. |
| Read a project, its extra files and its mounts | `Roblox.projectSnapshot.capture(project, extra, root, host, memo?)` |
| Hash a captured set with consumer bindings | `Roblox.projectSnapshot.digest(files, directories, bindings, hash, hashes?)` |
| Load authored modules from the captured files | `Roblox.snapshotModules.loader(files, sourceRoot, evaluate)` |

- `reachable` includes the descendants of a directory mount, collapses duplicate references and reports `missing project mount: <path>` for a required mount with no file or directory. A mount written as `{ "optional": "<path>" }` may be absent. The caller supplies the `excluded(path)` rule.
- A project whose tree mounts `.` behind the ignore pair `*` and `!*/*` contributes only its nested mounts.
- `capture` returns a `ProjectFiles` of `{ files, directories, diagnostics }`. The `ProjectHost` supplies `read`, `exists`, `list` and `decode`. `root` is a directory that prefixes the paths passed to `exists` and `list`; `read` receives the paths without it. `list(path)` returns an array of new `{ name, type }` tables, where `type` is `file` or `dir`, and raises for a file. An unreadable mounted file raises. A `ProjectMemo` of `{ read = {}, mounted = {} }` shares reads across projects in one frozen checkout.
- `capture` also follows each project file inside a mount: a `default.project.json`, or a mount that is itself a project file. Their paths are relative to that file.
- `diagnostics` lists what was not read: an absent or malformed project, a missing mount, a mount outside the checkout, and an entry that is neither a file nor a directory, such as a symbolic link. An absent file of `extra` is not listed.
- `digest` hashes the sorted file paths with their content hashes, the directories and then the bindings in the order given. The optional `hashes` memo maps file bytes to their digest and must stay with one hash function.
- `loader` returns `load(path)`. The `SnapshotEvaluate` function receives the source bytes, the source path and an import function, and owns the execution environment. Imports resolve relative paths, directory initializers and the `@root/` and `@self/` aliases within the supplied files. A cyclic import or any other alias raises.

## Optional consumer lint

The package ships a Lute lint rule that reports literal delivery addresses in authored code. [Lint and diagnosis](lint.md#consumer-lint-rule) owns its setup, its findings and their fix.
