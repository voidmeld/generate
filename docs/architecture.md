# Architecture

Generate owns asset generation end to end: records, generation through its own tools, measurement, delivery and readback. Consumers own art direction, authored-brief policy, credentials, rights policy and final acceptance.

| Boundary | Responsibility |
| --- | --- |
| `src/core` | Briefs, plans, review and provenance bindings, receipts, manifests, destinations and revision records. |
| `src/image` | The PNG codec, the pixel codec interface, measurement, deterministic resizing, metrics, review sheets, blind review staging and the image provider contract. |
| `src/audio` | WAV, MP3 and Ogg Vorbis measurement: rate, channels, duration and PCM loudness. It verifies Ogg checksums and declared lengths. Pure data; no decoder for compressed samples and no generator. |
| `src/mesh` | Binary glTF reading, measurement, geometry decoding and runtime mesh data. Pure data; no filesystem or process. |
| `src/blender` | The owned Blender modelling script, recipe validation and the headless run through an injected host, with measured artifacts and derivations. |
| `src/studio` | The Roblox Studio generation call a brief makes, the readback script and the acceptance of what Studio made. Pure data; the agent runs the calls. |
| `src/roblox` | Reviewed file/native delivery with its file journal, destinations, readback, journaled permission grants, project inputs, asset closure checks, auditing and binary model reading. |

Core imports no provider, filesystem, engine or scene framework. `tools/check-boundary.luau` enforces this rule.
Canonical `gen-fp2` fingerprints bind records; SHA-256 digests bind artifact bytes. Neither establishes truth, rights or authority.

Receipts retain execution, compensation and checkpoint data without an executor implementation. A manifest is data selected from an unchanged accepted receipt. Consumers retain originals and verify their own runtime acceptance. [The API](api.md) owns public contracts.
