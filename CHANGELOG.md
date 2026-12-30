# Changelog

Generate follows [semantic versioning](https://semver.org). While the version is `0.x`, a minor release may change a public contract.

## 0.23.2

- Updated development dependency to Verify 0.35.0.

## 0.23.1

- Updated development dependency to Verify 0.34.0.

## 0.23.0

- **Migration for Studio mounts:** `src/roblox/delivery.luau` is now the Rojo folder module `src/roblox/delivery/`. Mount the folder `src/roblox/delivery` instead of the old file; its `init.luau` uses `@self/<module>` requires so it works under any mounted instance name and requires nothing outside itself. Lute callers keep `require("./delivery")` with the same functions and types.
- Added `Image.png.encodeImage(image)` and the optional `encodeImage` field of `Image.Codec`, which encode an RGBA image without sampling each pixel (byte-identical PNG bytes; existing callers need no changes). PNG checksums, decoding, encoding, image resizing and the `tileability`, `layout` and `highFrequencyScreen` metrics are faster with identical outputs. Split every oversized file, removed all bloat ratchets (no tree ceiling is higher than in 0.22.0), and updated development dependency to Verify 0.33.0.

## 0.22.0

- Reduced the source, tests, examples and tools by sharing validators, types, fixtures and check commands (`27,592 -> 23,251` lines), lowered `tools/bloat.policy` ceilings, and updated development dependency to Verify 0.32.0. Existing callers need no changes.

## 0.21.2

- The repository gate now runs a `bloat` check, which limits file and directory sizes and refuses dated entries in timeless documents; updated development dependency to Verify 0.27.0. Existing callers need no changes.

## 0.21.1

- Shared record validation, delivery and permission handling, and test fixtures. Existing callers need no changes.

## 0.21.0

- Added scenario closure, multi-channel permission planning and execution, optional upload quarantine, reusable review checks, rights record parsing and deterministic Luau manifest baking. Existing callers need no changes.

## 0.20.0

- The Generate skill now guides [unattended 3D production](docs/native-codegen.md#unattended-3d-production) through multi-part Blender GLB uploads or native Cloud Studio generation and group saves. Existing adapters and callers need no changes.

## 0.19.0

- `Roblox.deliveryStore.files` keeps each record file it has read or written and decodes it again only when its bytes change, so a read no longer decodes every earlier revision (the delivery journal specification runs in 1.2 s instead of 3.0 s). Each read still returns a fresh record and still refuses an edited or damaged file.
- PNG and Ogg checksums read four bytes per step (PNG CRC-32 2.2 times and Ogg CRC 2 times faster). `Image.png.decode` unfilters rows without per-byte edge checks, and `encodeRgba` writes the IDAT chunk into one buffer, which halves the copies of the pixel data. Lanczos and area resampling read flattened weights (1.3 times faster). Every output is byte-identical.
- `Generate.fingerprint` hashes the canonical parts without joining them into one string. Ordered JSON escapes strings and renders objects with fewer temporary tables. The closure scan lowers each file once.
- Updated development dependency to Verify 0.23.0.

## 0.18.0

- Optimized hot paths across canonical JSON serialization, PNG encode/decode/QA metrics (precomputed luma buffers, `buffer.copy` LZ77/filter paths), WAV/MP3/Ogg audio measurement, GLB geometry decoding, RBXM LZ4 decompression, asset reference scanning, project snapshot mounts, and delivery journal restoration (`simple-path` benchmark p50 28.65 µs → 23.90 µs).
- Compressed `docs/` by 55.6% lines / 56.9% bytes while preserving all documented public surfaces and links.
- Updated development dependency to Verify 0.22.0.

## 0.17.0

- `Roblox.deliveryStore.files { root, json, fs }` keeps delivery records in files, one new file for each change. Pass Lute's `@std/fs` as `fs`; Generate creates each file exclusively. An edited, damaged or missing file stops the delivery before anything is sent.
- `Roblox.delivery.reconcile(config, options?)` settles every record of `config.store` after a crash. It reads the service, asks `options.resolve` about an upload without a known outcome, never sends a create, and calls a record approved only when the record holds the complete evidence.
- `Roblox.delivery.attach` accepts `{ absent = "<how you know>" }`, which lets the next upload send again after you established that the service holds nothing. It also accepts the native host, which reads the asset of a native save back.
- Every change of a delivery record names the revision that it follows, so a slow process cannot overwrite an approval. When a wrong `absent` statement leads to a second asset, the record keeps both IDs, and `upload`, `save` and `reconcile` stop as `duplicate` until `attach` names the one to keep. When one of the two uploads failed, the record names the other.
- A retry of an unsent upload is claimed in the store before it is sent, so two flows that retry at once create one asset.
- Two permission flows on one grant set can no longer both send a chunk. `Roblox.permissionStore.files` creates the write-ahead file exclusively, and the second flow stops with a reason that names that file.
- A semantic ID may contain a colon on every route: closure scans, native record attributes and Blender recipe files. Existing IDs keep their fingerprints and paths, and stored records read the same.
- The closure scan passes over a file without asset text before it reads the file closely, and `options.include(path, bytes)` selects the files. A large tree scans many times faster.
- The closure scan reads or reports every value of a field, column or property that names an asset ID. A value that is not a whole ID, such as `"111;222"`, `111.0` or `1.40693E+14`, is listed in `computed`, so the closure stays open. That includes values nested below such a field. Elsewhere a decimal, a hash or a date is never taken for an ID.
- The closure scan reads calls inside interpolated strings, scripts and properties inside binary and XML models, `.jsonc`, `.toml`, `.yaml`, `.yml`, `.csv`, `.tsv` and `.txt` files, and lists, union types and attributes in Luau.
- `Audio.measure` verifies the checksum and order of every Ogg page and refuses a stream without its last page. It also refuses a WAV or MP3 file that holds less audio than it declares, and lists `length` in `unmeasured` when the file declares none or a streaming placeholder.
- `Image.png.decode` and `Image.measure.measure` verify the checksum of every PNG chunk and refuse a file without its end. `decode` also verifies the checksum of the pixel data.
- `Roblox.rbxm.read` returns the `scripts` and the `semantics` of a model and what it could not read in `unread`, and refuses a file that is cut short.
- A census reports assets that are not active in `inactive` and assets whose moderation it could not see in `moderationUnobserved`. A record that does not state whether the asset is active counts as not active.
- `Roblox.projectSnapshot.capture` reads optional mounts and every `*.project.json` and `*.project.jsonc` that a mounted folder mounts, and lists in `diagnostics` each mount, project or file that it could not read. `Roblox.assetClosure.run` stays open on each of them.
- The [delivery journal example](examples/delivery-journal.luau) recovers an upload from a crash, and the consumer skill routes that work.
- The repository checks itself with Verify 0.21.1, Lute `1.0.1-nightly.20261219`, luau-lsp 1.71.0 and StyLua 2.7.0. The oldest supported Lute stays `1.0.1-nightly.20261120`.

Migration notes:

- **Permission file host.** Call `Roblox.permissionStore.files { fs = fs }` with Lute's `@std/fs`, in place of a host with `list`, `read` and `write`. Create the root directory once; a missing one now raises. Existing journal files read the same.
- **Native attach.** `Roblox.delivery.native.attach(config, key, assetId)` is now `Roblox.delivery.attach(config, key, { assetId = assetId }, host)`. It reads the asset through `host.readback` before it records the ID, and returns the result that a second `save` returned before.
- **Delivery stores.** A delivery record can hold `retries`, `revision` and `duplicates`, and a store that copies records field by field must keep them. A store can hold a claim record under `<key>_retry_<n>`. Delivery reads a record again before each write.
- **Delivery results.** New reasons are `unrecorded`, `unreadable`, `unsent`, `concurrent` and `duplicate`. A failed read no longer replaces a recorded verdict. HTTP 408 on a create is now `ambiguous`. A store that raises returns a result instead of an error.
- **Authority.** `authorize` must return a table or `nil`. Another value stops as `not_authorized`; before, it raised an error.
- **Attach.** `Roblox.delivery.attach` records an operation or asset ID only after the service confirmed it. A reference that cannot be read leaves the record as it was; repeat the call later.
- **Native readback.** `host.readback` must return the `assetId` that it was asked for. Another ID, or none, stops as `identity`.
- **Closure results.** A closure that was closed can open, because the scan now reads more files, embedded scripts and snapshot diagnostics, and reports each value of an ID field that is not a whole ID. Exclude files with `options.include`, or name the ID fields with `options.field`. An ID that is only part of a longer value is reported as `computed` and no longer as an asset. A comment in a script of an XML model is no longer read.
- **Audio.** A damaged or shortened file that measured before is now refused. `skippedBytes` counts a partial WAV sample. A check that expects an empty `unmeasured` must allow `length`.
- **PNG.** A file with a wrong checksum, which some hand-written encoders produce, is now refused. Write it again with a standard encoder, or with `Image.png.encodeRgba`.
- **Census.** An asset whose state is not `Active`, or is missing from its record, leaves the census open. A record read from public details has the state `Roblox.assetReadback.UNOBSERVABLE.state` in place of `Active`. A malformed dependency ID is listed in `unresolved`, and a record that does not name its asset has a `diagnostic`.
- **Binary models.** `Roblox.rbxm.read` returns `ok = false` for a file without its end chunk or with a malformed chunk; before, it returned what it had read.
- **Project inputs.** `Roblox.projectMounts.mounts` returns optional mounts too. `capture` returns more files when a project mounts another project, so a cache key made with `digest` changes once.

## 0.16.0

- `Roblox.grantProofs`, `Roblox.permissionBatch`, `Roblox.permissionJournal`, `Roblox.projectMounts`, `Roblox.projectSnapshot` and `Roblox.snapshotModules` are exported from the Roblox root with their types. Their file paths stay supported.
- `Image.metrics` exports the tiling, seam, opacity, layout, lighting and resampling measurements for texture acceptance.
- `Generate.orderedJson` is exported from the core root. `Generate.orderedJson.value` renders any plain data value with sorted keys.
- `Roblox.assetClosure` finds the asset references in the Luau, JSON and model files of a project snapshot, then checks each asset's owner, moderation and universe permission and each semantic ID's resolved address. Its report lists every reason a closure stays open.
- `Roblox.permissionFlow.run` grants a universe the use of a set of assets in one call: it orders the set, checks earlier attempts, checks the key holder's authority, grants each chunk once through a write-ahead journal and checks an observation of the result.
- After a hold, `reconciled` and the optional `confirmed` let a plain rerun finish the set: the flow sends only the assets still pending as a new numbered attempt. `Roblox.permissionBatch` accepts `host.attempt`, and the journal accepts attempt numbers above `1`.
- `Roblox.permissionHolds.verify` checks a consumer-supplied read of what a universe may use, and closes only when every asset is observed as held.
- `Roblox.permissionStore` supplies an in-memory journal store and a create-once wrapper for a file host. The API reference documents the journal file names and row fields.
- `Roblox.assetAudit.referenceViolations` accepts `config.fields`, which maps each audited role to the field name in the consumer's manifest. `Roblox.assetAudit.FIELDS` lists the defaults, and a call without `fields` behaves as before.
- Delivery records link to their provenance. `Roblox.delivery.upload`, `native.save` and `native.adopt` accept a `provenance` link and keep it in the record, and `Roblox.delivery.provenance(manifest, semanticId)` builds one from a manifest entry.
- `src/audio` measures the audio files that delivery accepts. `Audio.measure` reads the sample rate, channels and duration of WAV, MP3 and Ogg Vorbis, and the peak and RMS level of PCM WAV. `Audio.artifact` records the measurement. Generate still generates no audio.
- The package metadata lists the `Audio`, `Mesh`, `Blender` and `Studio` exports, and the gate checks their documentation.
- The API reference describes every public call. New pages cover [credentials](docs/credentials.md), [rights policy](docs/rights.md), [permissions](docs/permissions.md) and [diagnosis](docs/lint.md).
- Eleven new examples run the image provider, texture metrics, audio, mesh, Blender, Studio, delivery, permission, asset closure and needs paths with fakes.
- The consumer skill routes image, mesh, Blender and Studio briefs.
- Verify, the development dependency, moves to 0.20.0.

Migration notes:

- No call changed its signature or default behaviour, so an existing consumer needs no change.
- `Roblox.delivery.upload` and `native.save` now validate a `provenance` field in the request. A request that already carried a field of that name with another shape stops as `invalid`; rename that field or pass a provenance link.
- `Roblox.permissionJournal.problem` now asks `host.reconciled` about a write-ahead file that has no terminal file, so a consumer can resolve an attempt whose result was never recorded. A `reconciled` that expects only terminal paths should return `false` for a write-ahead path it has not resolved.
- `Roblox.permissionJournal.problem` now accepts chunk rows with an attempt number above `1` at the matching `attempt-<A>` path. Before, any attempt but `1` was malformed.
- `Roblox.permissionJournal.problem` now refuses a row whose `pendingAssetIds` names an asset outside its `grantAssetIds`.
- The tables returned by `src/roblox/permission-journal.luau` and `src/roblox/permission-batch.luau` are now frozen. A consumer that added or replaced fields on either table now gets an error; keep such helpers in a table of your own.
- A delivery record can now hold a `provenance` table. A store that copies records field by field must keep it.
- The permission, project and ordered JSON recipes moved from the quickstart to [permissions](docs/permissions.md), [adapters](docs/adapters.md) and the [API reference](docs/api.md#generateorderedjson). Links to the old quickstart anchors no longer resolve.
- The lint rule's description moved from the API reference to [lint and diagnosis](docs/lint.md#consumer-lint-rule).
- To adopt the new flow, replace hand-written glue around `permissionBatch` with `Roblox.permissionFlow.run`. Keep your existing journal files in their own root: the flow's rows use its own contract name and refuse rows of another contract for the same source.

## 0.15.0

- Studio mesh briefs accept a reference image through `constraints.hintImage`. Studio acceptance rejects changes to any requested argument, including the reference and triangle budget.

## 0.14.0

- Resolve existing assets alongside reviewed deliveries with `Generate.needs.catalog`. Conflicting addresses for the same semantic ID fail before rendering.

## 0.13.2

- Studio accepts the `_geom` suffix on explicitly requested mesh parts and keeps the original readback names in artifact metadata.

## 0.13.1

- An accepted Studio artifact records each part's size as `size.<part>` beside its frame, so a consumer can rebuild a multi-part result at its own scale.

## 0.13.0

- Generate delivers Studio avatars. A `skinned-mesh` brief calls `generate_avatar`, `Studio.readbackAt` reads a result by its path, and each readback part records its frame relative to the root, which the accepted artifact names as `frame.<part>` beside each part's mesh and surface texture.

## 0.12.0

- Generate delivers Studio animations. `Studio.readback` reports a generated clip's length, looping and posed joints, `Studio.accept` checks the published animation against the brief's `seconds` and `joints`, and the accepted artifact names the animation as `content.clip.animation`.

## 0.11.1

- `Studio.call` asks for `segmentation = "none"` when a mesh brief names no parts. Before, Studio split such a model into parts automatically. `Studio.accept` refuses a readback that came back in several parts for a brief that names none.
- `Studio.accept` records the measured model size in the artifact metadata as `size`, so a consumer can fit a generated mesh to its own proportions.

## 0.11.0

- `Generate.receipt` assembles the receipt of one run from its plan stage records. It resolves each review packet against the brief's review contract and sets the run's status, so an approved Studio generation reaches `Generate.manifest`.
- `Studio.accept` records each part's content address in the artifact metadata as `content.<part>.<field>`, so `Generate.needs.lookup` can resolve a semantic ID to the delivered mesh.

## 0.10.0

- `src/checks/lint-rules/generate_boundaries` is a Lute lint rule for consumers that refuses literal delivery addresses in authored content; register it in the consumer's `lint.config.luau`.

## 0.9.0

- `src/studio` lets Generate run generation through Roblox Studio. `Studio.call` turns a brief into the Studio tool call, `Studio.readback` returns the script that reads back what Studio made, and `Studio.accept` checks the readback against the brief and records the artifact and its derivation.

## 0.8.0

- Generate owns asset generation end to end. `src/blender` runs Blender headless from a recipe through Generate's own modelling script, measures the exported model against a triangle and size budget, and records the artifact and a derivation naming Blender's version and the recipe fingerprint.
- `src/mesh` reads and measures binary glTF, decodes geometry, and emits Luau mesh data that a game builds at runtime without an upload.

## 0.7.0

- `Generate.needs` connects a scene's content needs to generation. `needs.briefs` turns a list of semantic asset needs, such as Compose's `Design.assets.needs`, into one brief per asset. `needs.lookup` maps a delivery manifest back to semantic IDs. `needs.coverage` reports needed assets that are not yet delivered and delivered assets that nothing needs.

## 0.6.3

- Verify, the development dependency, moves to 0.15.0. The repository loads its maintainer guide and exposes the consumer skill to agent sessions.

## 0.6.2

- Verify, the development dependency, moves to 0.11.0.

## 0.6.1

- `src/roblox/delivery.luau` requires nothing again, so the same file loads in Studio. `Roblox.delivery.attach` and `Roblox.delivery.queue` no longer share state with a single upload.

## 0.6.0

- `Image.provider.run` calls a consumer image provider once and binds its PNG to a measured artifact, a derivation and the stated rights.
- `Image.sheet` composes PNG panels into one review sheet and digests it.
- `Roblox.delivery.native.adopt` records an asset that was published outside `save` after a readback confirms it, and `Roblox.delivery.native.records` exports native records as plain data. `Animation` is documented as a native kind.
- The permission journal accepts a valid receipt kept in a secondary retention root.

## 0.5.0

- `project-mounts.productPaths` and `replaceMount` compare projects that mount different destination bindings.
- `project-snapshot.digest` derives an analysis cache key from captured files, directories and consumer bindings.
- `core/ordered-json` renders manifest fields in the author's order.

## 0.4.0

- `project-snapshot.capture` reads a project, its extra files and its mounts once, with a memo shared across projects.
- `snapshot-modules.loader` evaluates authored modules from the captured files.

## 0.3.0

- `permission-journal` names retained permission attempt files and checks earlier attempts across retention roots before a new batch.

## 0.2.0

- `permission-batch` runs prepared grant chunks through a write-ahead journal, one attempt per chunk.
- `grant-proofs` selects retained receipts and lists the assets still pending.
- `project-mounts.reachable` lists the files that a project mounts.

## 0.1.3

- The gate checks contributor navigation and the skill contracts.

## 0.1.2

- All maintained source is linted with the shared checks.

## 0.1.1

- The package publishes the consumer skill (`.agents/skills/generate`).
- Verify, the development dependency, moves to 0.1.1.

## 0.1.0

- First versioned release. Generate is a `lute pkg` package (`pkg.luau`, installed with `lute pkg install --vendor`) requiring Lute `1.0.1-nightly.20261120` or newer.
- Verify is a development dependency pinned in `pkg.luau`; the custom dependency lock and sync script are gone.
