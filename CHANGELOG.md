# Changelog

Generate follows [semantic versioning](https://semver.org). While the version is `0.x`, a minor
release may change a public contract.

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

## 0.1.1

- The package publishes the consumer skill (`.agents/skills/generate`).
- Verify, the development dependency, moves to 0.1.1.

## 0.1.0

- First versioned release. Generate is a `lute pkg` package: `pkg.luau` declares it, and
  consumers install it with `lute pkg install --vendor`.
- Verify is a development dependency pinned in `pkg.luau`; the custom dependency lock and sync
  script are gone.
- Requires Lute `1.0.1-nightly.20261120` or newer.
