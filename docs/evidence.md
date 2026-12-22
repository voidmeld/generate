# Evidence and limits

Run the consumer procedures after a public boundary changes. Record commits, commands and exit codes.

| Contract | Executable evidence | Limit |
| --- | --- | --- |
| Briefs, plans, provenance, revisions and exact review bindings | [Core](../tests/core.verify.luau) | Records cannot prove rights, actor independence or provider output. |
| Roblox destination validation | [Destinations](../tests/roblox-destination.verify.luau) | No uploads or native loading. |
| One attempt, refusal, recovery, readback, retry claims, native resume, adoption, record export and provenance links | [Delivery](../tests/delivery.lute.verify.luau) | Scripted transports and hosts do not prove live moderation, ownership or that the engine accepts a kind. |
| The delivery journal, edited, damaged and lost files, a crash at every step of an upload and a retry, 240 interleavings of two uploads, 900 interleavings that add statements, reconciliation and a lost file, and duplicate assets | [Delivery journal](../tests/delivery-journal.lute.verify.luau) | A scripted cloud. One case uses real files on the machine that runs the check; no other file system is proven. |
| Semantic IDs with a colon through briefs, plans, receipts, manifests, needs, delivery and Blender, and the records of earlier IDs | [Semantic IDs](../tests/semantic-id.lute.verify.luau) | Pinned fingerprints cover one earlier ID. |
| Literal, field, call, semantic and binary asset references; coverage, census and permission composition | [Asset closure](../tests/asset-closure.verify.luau) | A lexical scan. Computed addresses are reported, not resolved. A scripted cloud and reader. |
| What the scan finds in 262 small files, compared with a recorded run of release 0.16.0 | [Scan history](../tests/asset-closure-history.verify.luau) | The files are written for the comparison. Every difference has a name, and no ID is dropped without a report. |
| Asset census, creator authority, and references and scripts in binary models | [Asset lane](../tests/asset-lane.lute.verify.luau) | Metadata does not prove effective native loading. |
| Bounded retries, permission IDs and malformed replies | [Cloud contracts](../tests/cloud-contracts.lute.verify.luau) | No remote mutation. |
| PNG measurement, damaged files and blind review staging | [Image records](../tests/image-lane.lute.verify.luau) | Byte facts do not establish perceptual quality. |
| Deterministic resampling, delivery facts and review sheets | [Transforms](../tests/image-transforms.lute.verify.luau) | Fixture codecs do not prove all formats. A sheet does not prove that a reviewer looked at it. |
| One provider call, request refusals, derivation and rights binding | [Image providers](../tests/image-provider.lute.verify.luau) | A fixture provider does not prove any real provider's output, terms or cost. |
| Tiling, seam, opacity, hue, bright-texel and screen-pattern measurements | [Image metrics](../tests/image-metrics.verify.luau) | Synthetic images. A number is an observation; the consumer sets every limit, and no metric judges a rendered scene. |
| PNG decoding with checksums, and encoding, of 8-bit RGB and RGBA | [PNG codec](../tests/image-png.lute.verify.luau) | Other bit depths, palettes and interlacing are refused, not decoded. |
| WAV, MP3 and Ogg Vorbis rate, channels, duration, PCM loudness, damaged and shortened files | [Audio](../tests/audio.verify.luau) | Synthetic files. Compressed samples are not decoded, so MP3 and Ogg loudness is unmeasured. A changed byte inside an MP3 frame or a PCM sample is not detected. No audio is generated. |
| Binary glTF measurement, geometry decoding and mesh data output | [Meshes](../tests/mesh.lute.verify.luau) | One fixture model. Only triangle lists are read; skins, animations and textures are not. |
| Recipe validation, the headless command line, budgets and the recorded derivation | [Blender](../tests/blender.lute.verify.luau) | A fake host. No Blender process runs, so the modelling script's output is not proven here. |
| Studio tool calls per brief kind, readback acceptance, size and triangle budgets | [Studio](../tests/studio.verify.luau) | Typed readback facts. No Studio runs, so the tools' real output and the readback script's execution are not proven here. |
| Needs to briefs, lookup, catalog and coverage | [Needs](../tests/needs.verify.luau) | An address in a lookup or catalog is not checked against the service. |
| Ordered JSON rendering | [Ordered JSON](../tests/ordered-json.verify.luau) | Values arrive pre-encoded; the renderer does not validate them. |
| The consumer lint rule's findings and its accepted forms | [Consumer lint](../tests/consumer-lint.lute.verify.luau) | Literal forms only. Computed addresses need the consumer's own check. |
| The whole grant flow: authority, journal rows, one send per chunk, resume, hold, reconciliation, proof, two interleaved flows and the two stores | [Permission flow](../tests/permission-flow.lute.verify.luau) | A scripted cloud and reader. No request leaves the process, and no live universe is observed. |
| One creator for each record file | [Record files](../tests/record-files.lute.verify.luau) | Three processes race on the file system of the machine that runs the check. No other file system is proven. |
| Ordered journaled grants, refusal before a send and one attempt per chunk | [Permission batches](../tests/permission-batch.lute.verify.luau) | A scripted host. No request leaves the process. |
| Journal file names, status and path agreement, retained roots | [Permission journal](../tests/permission-journal.verify.luau) | The host's reads and reconciliation checks are trusted. |
| Disjoint retained proofs and pending IDs | [Grant proofs](../tests/grant-proofs.verify.luau) | The receipt reader decides what a receipt proves. |
| Reachable project files, missing and optional mounts and mount rewrites | [Project mounts](../tests/project-mounts.verify.luau) | Mount resolution only; no project is built. |
| One-pass project capture, nested projects, unread inputs, shared memos, module loading and cache keys | [Project snapshots](../tests/project-snapshot.verify.luau) | The injected filesystem is trusted to be frozen. |

[The API](api.md) owns record and recovery contracts. [Native retention](native-codegen.md) owns preservation. [Benchmarks](benchmarks.md) measure record processing only. Consumers verify their own execution, providers and runtime acceptance.
