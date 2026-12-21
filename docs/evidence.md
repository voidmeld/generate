# Evidence and limits

Run the consumer procedures after a public boundary changes. Record commits, commands and exit codes.

| Contract | Executable evidence | Limit |
| --- | --- | --- |
| Briefs, plans, provenance, revisions and exact review bindings | [Core](../tests/core.verify.luau) | Records cannot prove rights, actor independence or provider output. |
| Roblox destination validation | [Destinations](../tests/roblox-destination.verify.luau) | No uploads or native loading. |
| One attempt, refusal, recovery, readback, native resume, adoption, record export and provenance links | [Delivery](../tests/delivery.lute.verify.luau) | Scripted transports and hosts do not prove live moderation, ownership or that the engine accepts a kind. |
| Literal, field, semantic and binary asset references; coverage, census and permission composition | [Asset closure](../tests/asset-closure.verify.luau) | A lexical scan. Computed addresses are reported, not resolved. A scripted cloud and reader. |
| Asset census, creator authority and binary readback | [Asset lane](../tests/asset-lane.lute.verify.luau) | Metadata does not prove effective native loading. |
| Bounded retries, permission IDs and malformed replies | [Cloud contracts](../tests/cloud-contracts.lute.verify.luau) | No remote mutation. |
| PNG measurement and blind review staging | [Image records](../tests/image-lane.lute.verify.luau) | Byte facts do not establish perceptual quality. |
| Deterministic resampling, delivery facts and review sheets | [Transforms](../tests/image-transforms.lute.verify.luau) | Fixture codecs do not prove all formats. A sheet does not prove that a reviewer looked at it. |
| One provider call, request refusals, derivation and rights binding | [Image providers](../tests/image-provider.lute.verify.luau) | A fixture provider does not prove any real provider's output, terms or cost. |
| Tiling, seam, opacity, hue, bright-texel and screen-pattern measurements | [Image metrics](../tests/image-metrics.verify.luau) | Synthetic images. A number is an observation; the consumer sets every limit, and no metric judges a rendered scene. |
| PNG decoding and encoding of 8-bit RGB and RGBA | [PNG codec](../tests/image-png.lute.verify.luau) | Other bit depths, palettes and interlacing are refused, not decoded. |
| WAV, MP3 and Ogg Vorbis rate, channels, duration, PCM loudness and refusals | [Audio](../tests/audio.verify.luau) | Synthetic files. Compressed samples are not decoded, so MP3 and Ogg loudness is unmeasured. Ogg checksums are not verified. No audio is generated. |
| Binary glTF measurement, geometry decoding and mesh data output | [Meshes](../tests/mesh.lute.verify.luau) | One fixture model. Only triangle lists are read; skins, animations and textures are not. |
| Recipe validation, the headless command line, budgets and the recorded derivation | [Blender](../tests/blender.lute.verify.luau) | A fake host. No Blender process runs, so the modelling script's output is not proven here. |
| Studio tool calls per brief kind, readback acceptance, size and triangle budgets | [Studio](../tests/studio.verify.luau) | Typed readback facts. No Studio runs, so the tools' real output and the readback script's execution are not proven here. |
| Needs to briefs, lookup, catalog and coverage | [Needs](../tests/needs.verify.luau) | An address in a lookup or catalog is not checked against the service. |
| Ordered JSON rendering | [Ordered JSON](../tests/ordered-json.verify.luau) | Values arrive pre-encoded; the renderer does not validate them. |
| The consumer lint rule's findings and its accepted forms | [Consumer lint](../tests/consumer-lint.lute.verify.luau) | Literal forms only. Computed addresses need the consumer's own check. |
| The whole grant flow: authority, journal rows, one send per chunk, resume, hold, reconciliation, proof and the two stores | [Permission flow](../tests/permission-flow.lute.verify.luau) | A scripted cloud and reader. No request leaves the process, and no live universe is observed. The file store does not lock. |
| Ordered journaled grants, refusal before a send and one attempt per chunk | [Permission batches](../tests/permission-batch.lute.verify.luau) | A scripted host. No request leaves the process. |
| Journal file names, status and path agreement, retained roots | [Permission journal](../tests/permission-journal.verify.luau) | The host's reads and reconciliation checks are trusted. |
| Disjoint retained proofs and pending IDs | [Grant proofs](../tests/grant-proofs.verify.luau) | The receipt reader decides what a receipt proves. |
| Reachable project files, missing mounts and mount rewrites | [Project mounts](../tests/project-mounts.verify.luau) | Mount resolution only; no project is built. |
| One-pass project capture, shared memos, module loading and cache keys | [Project snapshots](../tests/project-snapshot.verify.luau) | The injected filesystem is trusted to be frozen. |

[The API](api.md) owns record and recovery contracts. [Native retention](native-codegen.md) owns preservation. [Benchmarks](benchmarks.md) measure record processing only. Consumers verify their own execution, providers and runtime acceptance.
