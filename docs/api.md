# API reference
Import the packages from `src/core`, `src/image` and `src/roblox`. All record constructors are pure; effects are confined to injected Roblox adapters. Consumers own execution and provider tooling.
Briefs normalize review and provenance requirements before fingerprinting. Plans bind an unchanged brief, order declared dependencies and refuse unsafe mutation declarations. A plan describes work; the consumer executes it.
Review packets bind one candidate revision, exact digests, requested views, capture environment and rubric. Decisions bind that packet and actor. Resolution excludes stale or ineligible decisions and requires the declared independence. Scores cannot override rejection. Review staging refuses unblinding capture fields and missing requested evidence.
Receipts preserve schema-v2 stage, artifact, review, derivation, compensation, cost and checkpoint records. Receipt fingerprints cover their declared fields. Manifests require unchanged accepted receipts and exact approved artifact bindings. Canonical encoding, field selection and `gen-fp2` arithmetic are stable evidence formats.
Roblox delivery requires an explicit creator, private destination, exact review and granted authority. Each mutation retains one attempt and authenticated readback. Ambiguous, refused and unknown outcomes retain recovery state; they do not authorize another route. Destination descriptors remain opaque core data.
Image delivery is deterministic: identity at the declared size, area reduction and Lanczos enlargement. It records digests, dimensions, filter parameters and high-frequency screen measurements. PNG measurement reports actual saved dimensions and consumer-declared bounds. Metrics are observations; consumers choose acceptance thresholds.
## Generate

`Generate.RIGHTS_FACT_NAMES` lists the supported provenance rights facts.
| Public call or value | Contract |
| --- | --- |
| `Generate.brief` | Public record value; see the package source. |
| `Generate.briefFingerprint` | Public record value; see the package source. |
| `Generate.canonical` | Public record value; see the package source. |
| Normalize and validate where a candidate came from | `Generate.derivation(draft)` |
| `Generate.fingerprint` | Public record value; see the package source. |
| `Generate.manifest` | Public record value; see the package source. |
| Turn content needs into briefs and map deliveries back to semantic IDs | [`Generate.needs`](#generateneeds) |
| `Generate.plan` | Public record value; see the package source. |
| List the lineage and rights faults that block delivery | `Generate.provenanceFaults(derivation, contract, byArtifactId)` |
| Assemble the receipt of one run from its plan stage records | [`Generate.receipt`](#generatereceipt) |
| `Generate.receiptFingerprint` | Public record value; see the package source. |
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
| Decode an 8-bit RGB or RGBA PNG | `Image.png.decode(bytes)` |
| Encode RGBA pixels as a PNG | `Image.png.encodeRgba(width, height, sample)` |
| Read one channel of a decoded pixel | `Image.png.sample(image, x, y, channel)` |
| `Image.deliver.run` | Public record value; see the package source. |
| `Image.measure.MEDIA_TYPE` | Public record value; see the package source. |
| `Image.measure.artifact` | Public record value; see the package source. |
| `Image.measure.measure` | Public record value; see the package source. |
| `Image.measure.pngDimensions` | Public record value; see the package source. |
| `Image.measure.runStage` | Public record value; see the package source. |
| `Image.review.DEFAULT_CONFIG` | Stable record constants; see the package source. |
| `Image.review.runStage` | Public record value; see the package source. |
| `Image.review.stage` | Public record value; see the package source. |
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
## Mesh

`require "@generate/src/mesh"` reads what a modelling tool exported.

- `Mesh.glb.read(bytes, decode)` reads a version 2 binary glTF. `decode` is the consumer's JSON decoder, such as `json.deserialize`. It returns `{ ok, reading }` with `primitives`, `materials`, `triangles`, `vertices` and `bounds`, or `{ ok = false, reason }`. Only triangle lists are accepted.
- `Mesh.glb.geometry(bytes, decode)` also decodes each primitive's `positions` and `indices` from the binary chunk, with its material name and base `color`.
- `Mesh.data.emit(primitives)` writes a strict Luau module that returns those primitives, with numbers rounded to four decimals. A game builds a mesh from the module at runtime, so the geometry needs no asset upload. The output is byte-stable for the same input.

## Blender

`require "@generate/src/blender"` generates a mesh with Blender running headless.

- `Blender.script` is Generate's own modelling script. A recipe is `{ parts }`; each part has a `name`, a `shape` (`block`, `cylinder` or `wedge`), `size`, `position`, optional `rotation` in degrees, a `color` from 0 to 1, and optional `sides`, `bevel` and `roughness`.
- `Blender.validate(recipe)` returns the first problem, or `nil`. `Blender.encode(recipe)` writes the recipe JSON the script reads.
- `Blender.run(config, job)` validates the recipe, reads the Blender version, writes the script and recipe under `config.scratch`, runs `config.binary --background --factory-startup --python <script> -- <recipe> <locator>`, reads the exported file and measures it. It refuses a model over `job.budget.triangles` or wider than `job.budget.size` on any axis. A success returns `bytes`, `reading`, an `artifact` with media type `model/gltf-binary` and a `derivation` that names `blender`, its version and the recipe fingerprint as a deterministic invocation. A failure returns `stage` (`recipe`, `tool`, `run`, `measure`, `budget` or `record`) and `reason`.
- `config.host` supplies `run`, `write`, `read`, `digest` and `decode`. Generate holds no process or filesystem of its own, so tests run the same code with a fake host.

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

## Roblox
| Public call or value | Contract |
| --- | --- |
| `Roblox.assetAudit.referenceViolations` | Public record value; see the package source. |
| `Roblox.assetReadback.SOURCES` | Stable record constants; see the package source. |
| `Roblox.assetReadback.UNOBSERVABLE` | Stable record constants; see the package source. |
| Read a root asset and the dependencies that you name | `Roblox.assetReadback.census(options, rootAssetId, dependencyAssetIds)` returns a `Census`. |
| Read one asset | `Roblox.assetReadback.readback(options, assetId)` returns a `Record`. |
| Record an operation or asset ID after an ambiguous upload | `Roblox.delivery.attach(config, key, reference)` |
| Get the store key of an upload | `Roblox.delivery.key(format, sha256, assetType)` |
| Record an asset that was published outside `save`, after a readback confirms it | `Roblox.delivery.native.adopt(config, host, key, assetId, review, kind)` |
| Record an asset ID after an ambiguous native save | `Roblox.delivery.native.attach(config, key, assetId)` |
| Keep native records on a Studio Instance | `Roblox.delivery.native.attributeStore(instance, httpService)` |
| Export the native records that you name as plain data | `Roblox.delivery.native.records(store, keys)` returns a `DeliveryNativeExport`. |
| Save one native object | `Roblox.delivery.native.save(config, host, request)` |
| Upload several files, stopping at the first refusal | `Roblox.delivery.queue(config, items, options)` |
| Read an operation or an asset | `Roblox.delivery.status(config, reference, assetType)` |
| Upload one reviewed file | `Roblox.delivery.upload(config, request)` |
| `Roblox.destination` | Public record value; see the package source. |
| `Roblox.permissionGrant.CREDENTIAL_DECISION` | Public record value; see the package source. |
| `Roblox.permissionGrant.DECISIONS` | Stable record constants; see the package source. |
| `Roblox.permissionGrant.ENDPOINT` | Public record value; see the package source. |
| `Roblox.permissionGrant.MAX_ASSETS_PER_REQUEST` | Public record value; see the package source. |
| `Roblox.permissionGrant.REASONS` | Stable record constants; see the package source. |
| Send one request and check that the response confirms exactly the requested assets | `Roblox.permissionGrant.attempt(send, decode, prepared)` |
| Split asset IDs into groups of one request | `Roblox.permissionGrant.chunks(assetIds, size)` |
| Build the request for one group | `Roblox.permissionGrant.prepare(encode, universeId, assetIds)` |
| Read the group membership and roles of the credential owner and record them as facts | `Roblox.permissionGrant.subjectAuthority(options, credential, universeId, groupId)` |
| Get the path of one instance | `Roblox.rbxm.instancePath(tree, referent)` |
| Read the instance tree | `Roblox.rbxm.instances(bytes)` |
| Test whether bytes are a binary instance file | `Roblox.rbxm.isBinary(bytes)` |
| Read the classes, the asset references and the asset IDs | `Roblox.rbxm.read(bytes)` |
| `Roblox.readDestination` | Public record value; see the package source. |
Public types (definitions in [package source](../src/roblox/init.luau)):
- `Roblox.AssetAuditFiles`
- `Roblox.AssetAuditConfig`
- `Roblox.AssetAuditInput`
- `Roblox.AssetAuditReference`
- `Roblox.AssetAuditModel`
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
- `Roblox.DeliveryStore`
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
- `Roblox.RbxmTree`
- `Roblox.PermissionRequest`
- `Roblox.PermissionRequestResult`
- `Roblox.CloudRequest`
- `Roblox.CloudResponse`
- `Roblox.CloudSend`
- `Roblox.Destination`
- `Roblox.DestinationDraft`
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
| List the lineage and rights faults that block delivery | `Generate.provenanceFaults(derivation, contract, byArtifactId)` |

An open head cannot roll. To replace an approved head, declare that replacement.
Derivations and rights do not invent rights facts.

### `Generate.receipt`

`receipt(draft) -> Receipt` records one run of a plan. The draft names `id`, the `brief`, the `plan` compiled from it, the `host`, its `environment`, `startedMicros`, `durationMicros` and one `StageRecord` per plan stage in plan order, with optional `compensations` and `limitations`. Record a stage that did not run as `not_run`.

The receipt collects the stages' artifacts, review packets, decisions and derivations, and resolves each packet against the brief's review contract with the decisions submitted for it. Its cost is the sum of the stage costs. A stage that did not return sets the status: `faulted` and `not_run` fail the run, and `rejected`, `unsupported` and `cancelled` carry over. Otherwise a rejected review rejects the run. A run is `accepted` when every artifact with a semantic ID has an approved review bound to its digest and no provenance faults under the brief's contract; otherwise it is `produced`. It refuses a plan from another brief, a stage out of plan order and a review packet bound to another stage. Pass an accepted receipt to `Generate.manifest`.

### `Generate.manifest`

`manifest(receipt, artifactIds) -> DeliveryManifest`

`Generate.manifest` lists the approved artifacts for delivery. It selects the exact approved semantic delivery with the required provenance. Its entries name `reviewId` and `reviewFingerprint`.
The consumer owns registry adoption and runtime acceptance.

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
| Audit the reference rows of a manifest | [`Roblox.assetAudit`](#asset-audit) |
| Read a binary instance file | [`Roblox.rbxm`](#binary-instance-files) |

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
- `authorize(key)`: optional for file uploads. It runs before a fresh send, including an unsent retry. It returns evidence to record, or `nil, reason` to refuse. Native saves do not call it. The consumer must authorize them before it calls `save`.

Every function returns a `DeliveryResult`:

- `verdict` (`approved`, `hold` or `stop`), `reason` and `retry` (`safe`, `poll` or `never`)
- optionally `detail`, `assetId`, `version`, `moderation`, `operation` and the stored `record`

Only `approved` permits the next action.

| Reason | Verdict | Meaning |
| --- | --- | --- |
| `approved` | approved | The creator and type match and moderation is approved. A file readback also requires a version. |
| `malformed` | hold, `poll` | The readback identity or field shapes do not match the declared schema. |
| `pending` | hold, `poll` | The operation or moderation is unfinished. Read again. Never create again. |
| `remote_unreachable`, `rate_limited` | hold | File creates marked `safe` were unsent or got HTTP 429. Read failures use `poll`. Consumer policy bounds retries. |
| `ambiguous` | stop | The request may have been sent and has no recorded outcome. |
| `rejected` | stop | Moderation rejected the asset. |
| `refused` | stop | HTTP 401 or 403, or refusal text. The record keeps a refused file create. The adapter does not send it again. |
| `identity`, `invalid`, `unreviewed`, `not_authorized`, `failed`, `warning`, `inspection`, `concurrent` | stop | The input, record, creator or host result is unacceptable. |

The consumer owns rights, review authenticity, native-object identity and authorized scope.
This adapter checks the supplied records. It does not establish independent review and does not enforce the destination of the brief.
Use a durable store with atomic `create`. Complete record writes before effects.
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

The record under the SHA-256 of the bytes holds the source label, hash, size, reviewer, creator, privacy, authority evidence, operation, asset ID, version and moderation.
A repeated call resumes from the record.

A record is kept per bytes and asset type. The default type of a format keeps the bare SHA-256 as its key. Another type uses `<sha256>_<assetType>`. `Roblox.delivery.key(format, sha256, assetType)` returns the key, or `nil` for an unsupported type. Pass that key to `attach`.

- `status(config, reference, assetType)` reads an operation path or an asset ID. It does not update a stored attempt.
- `queue(config, items, options)` uploads one item at a time. It stops at the first result that is not approved and reports each `Row` through `options.log`. Each item prepares its request when the queue reaches it.

A failure after the request left is `ambiguous`.
To resolve it, find the operation or asset ID outside Generate. Then call `Roblox.delivery.attach(config, key, { operation | assetId })`, which reads it back.
Nothing is sent again before that.

#### Native objects

Use `Roblox.delivery.native.save` to save one native object once.

`Roblox.delivery.native.save(config, host, request)` saves one native object once.
It uses `AssetService:CreateAssetAsync` through `host.create`.

- `request` carries `key`, `object`, `kind`, `name`, `review` and an optional `identity`.
- Use a stable key that binds to the exact object. A resume checks the kind and the creator. It does not check the object bytes, the review hash or `identity`.
- `host.inspect` can refuse the object before any save.
- A throw, a result that is not `Success`, a missing ID or a warning stops the action and keeps the record.
- `host.readback(assetId)` resumes a recorded asset ID. It returns `assetId`, `creator`, `assetType`, `version` and `moderation`. The object is never saved twice.
- If a call never returned an ID, call `Roblox.delivery.native.attach(config, key, assetId)`. It records the ID and returns `hold`. Then call `save` again to read it back without a create.
- `Roblox.delivery.native.attributeStore(instance, httpService)` keeps the records as JSON attributes on a Studio Instance, so that a session can resume. Keep that Instance durably.
- Native approval does not require a version. It does not require the readback ID to match the requested ID. The host must supply a trustworthy readback.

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

`Roblox.delivery.native.adopt(config, host, key, assetId, review, kind)` records an asset that was created outside `save`, for example by a manual `CreateAssetAsync` call.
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

| Task | Call |
| --- | --- |
| Upload one reviewed file | `Roblox.delivery.upload(config, request)` |
| Read an operation or an asset | `Roblox.delivery.status(config, reference, assetType)` |
| Upload several files, stopping at the first refusal | `Roblox.delivery.queue(config, items, options)` |
| Get the store key of an upload | `Roblox.delivery.key(format, sha256, assetType)` |
| Record an operation or asset ID after an ambiguous upload | `Roblox.delivery.attach(config, key, reference)` |
| Save one native object | `Roblox.delivery.native.save(config, host, request)` |
| Record an asset that was published outside `save`, after a readback confirms it | `Roblox.delivery.native.adopt(config, host, key, assetId, review, kind)` |
| Record an asset ID after an ambiguous native save | `Roblox.delivery.native.attach(config, key, assetId)` |
| Export the native records that you name as plain data | `Roblox.delivery.native.records(store, keys)` returns a `DeliveryNativeExport`. |
| Keep native records on a Studio Instance | `Roblox.delivery.native.attributeStore(instance, httpService)` |


### Permission grants

`Roblox.permissionGrant` checks the credential subject, prepares ordered asset requests and sends one request per call. The consumer owns authorization, write-ahead records, recovery and destination proof.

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
| Match an unobservable field | `Roblox.assetReadback.UNOBSERVABLE` has `privacy` and `moderation`. |

A `Record` has the creator, type, moderation state, privacy, revision, `source` and a `diagnostic`. A field that the reply does not carry is `unknown` and never a passing value.
A `Census` reports foreign owners, unapproved moderation, unresolved IDs and whether the census is closed. It reads exactly the IDs that you name.

Readback retries only HTTP 429 and 503, within `maxRetries`. A rate-limit reset is capped at 60 seconds. HTTP 401 stops immediately. The optional public-details read after HTTP 403 remains an observation; missing moderation stays unknown.
`options` has `send`, `decode` and `owner`. Optional fields are `sendPublic`, `sleep`, `clock`, `paced`, `baseUrl`, `detailsBaseUrl`, `maxRetries` (default `5`) and `minIntervalSeconds` (default `0.55`).

### Asset audit

`Roblox.assetAudit.referenceViolations(input)` lists the violations of a manifest. It checks that each reference row carries the required fields, a committed original with the recorded digest, a recorded readback and one reviewer verdict.
It also checks that each model row resolves to exactly one reference by SHA-256 and image asset ID.
The `config` may name `requiredReferenceFields` and `receiptFields`. Without them, the audit requires these reference fields:

- `committed_source_path`, `source_sha256` and `prompt_sha256`
- `lineage_path`, `reviewer_verdict_receipt` and `reviewer_verdict_anchor`
- `image_readback_receipt`, `subject`, `family` and `group`
- `rights_basis` and `disposition`

It checks receipt fields `lineage_path`, `reviewer_verdict_receipt` and `image_readback_receipt`.

### Binary instance files

`Roblox.rbxm` reads binary Roblox instance files.

The instance tree retains both `TexturePack` and `TexturePackContent` slots, including empty values.
An empty slot is distinct from an omitted property; neither proves rendering or asset permissions.

| Task | Call |
| --- | --- |
| Test whether bytes are a binary instance file | `Roblox.rbxm.isBinary(bytes)` |
| Read the classes, the asset references and the asset IDs | `Roblox.rbxm.read(bytes)` |
| Read the instance tree | `Roblox.rbxm.instances(bytes)` |
| Get the path of one instance | `Roblox.rbxm.instancePath(tree, referent)` |


### Retained grant proofs

To resume a partially proven permission batch, supply the wanted asset IDs and a reader that checks each retained receipt's digest and destination. The result preserves request order and rejects overlapping, missing or out-of-scope evidence.

```luau
local Proofs = require("@generate/src/roblox/grant-proofs")
local pending, reason = Proofs.pending(receipts, wantedIds, readVerifiedReceipt)
assert(pending, reason)
```

### Enumerate project inputs for an asset audit

Resolve a project against a frozen file map before scanning for asset references. Directory mounts include descendants, duplicate references collapse and missing mounts produce diagnostics. The caller supplies its path exclusion rule.

```luau
local Mounts = require("@generate/src/roblox/project-mounts")
local paths, problems = Mounts.reachable(projectPath, project, files, directories, excluded)
```

Use `Proofs.select(wantedIds, paths, open, onVisit, onError)` to choose disjoint receipts in path order.
Each opened candidate supplies claimed IDs, its digest and a reader that verifies the underlying receipt.
An optional witness callback can end a search once all outstanding IDs have observations. Witness-only IDs stay in the pending grant list.

### Run a journaled permission batch

Prepare the grant chunks, bind the host to one authorized destination, and supply the project's immutable receipt store. The runner inspects every prior chunk before sending anything. For each new chunk it checks the exact prepared request, rechecks source policy, records intent and attempts one PATCH. A missing terminal record or incomplete response stops the batch.

```luau
local Batch = require("@generate/src/roblox/permission-batch")
local outcomes = {}
local ok, terminal, reason = Batch.run(chunks, outcomes, host)
if not ok then
	reportHold(terminal, reason)
end
```

The permission journal discovers terminal and chunk attempt files and checks prior attempts across retained roots before a new batch. Its [quickstart](quickstart.md#inspect-retained-permission-attempts) shows the injected reads, snapshot bindings and reconciliation check.

Grant proof consumers can index verified IDs with `grant-proofs.idSet(ids)` and obtain the ordered remainder with `grant-proofs.pendingIds(wanted, verifiedSet)`. Both operations are shared with the retained-proof selector.

The project mount module also exposes `productPaths(paths, project, binding)`, which returns a sorted copy excluding those two paths, and `replaceMount(tree, path, replacement)`, which returns a fresh tree with every matching `$path` rewritten and the number of matches. See [project comparison](quickstart.md#compare-projects-with-different-destination-bindings).

`project-snapshot.digest(files, directories, bindings, hash, hashes?)` derives an analysis cache key. The optional memo maps file bytes to their digest and must be scoped to one hash function.

The [ordered JSON quickstart](quickstart.md#render-ordered-manifest-fields) shows how to render deterministic manifest text. `string` escapes text, `number` renders a finite number, `strings` renders inline string arrays, and `object(entries, depth)` and `array(values, depth)` compose already encoded fragments.

## Optional consumer lint

Add the installed `src/checks/lint-rules/generate_boundaries.luau` to Lute's `rulepaths` for authored code and designs. Keep provider records, delivery manifests and native adapter fixtures outside that scope. The `asset` category reports literal numeric asset URIs and numeric constants or properties ending in asset, mesh, model, cage, texture, animation, sound or image ID. It recognizes direct entries in maps such as `ASSET_IDS` and `modelByKey`. For ambiguous fields such as `color`, `mesh` and `texture`, it checks only integers with at least nine digits. It permits a runtime address assembled from delivered data. Computed strings and manifest coverage require a separate check.

Write `asset:inventory.map` in the design. Pass the result of `Generate.needs.lookup(manifest, address)` to the renderer through a resolver and run `Generate.needs.coverage` on the requested IDs.
