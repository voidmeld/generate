# Architecture

The [package index](../README.md#generate) maps each import to its [public contract](api.md). Consumers own art direction, authored briefs, credentials, rights policy and final acceptance.

- `src/core` binds records without providers, filesystems, engines or scene frameworks. `tools/check-boundary.luau` enforces that separation.
- `src/audio` and `src/mesh` read bytes without a filesystem or process. Audio checks Ogg checksums and declared lengths. It neither generates audio nor decodes compressed samples.
- `src/image` separates pixel codecs and deterministic processing from the injected provider.
- `src/blender` owns the modelling script and validates recipes. An injected host runs Blender. `src/studio` supplies calls and readback scripts for an agent to run.
- `src/roblox` handles engine destinations, project inputs, journals, delivery, readback, permissions and audits.

Canonical `gen-fp2` fingerprints bind records; SHA-256 digests bind artifact bytes. Neither establishes truth, rights or authority.

Receipts retain execution, compensation and checkpoint data without an executor implementation. A manifest is data selected from an unchanged accepted receipt. Consumers retain originals and verify their own runtime acceptance. [The API](api.md) owns public contracts.
