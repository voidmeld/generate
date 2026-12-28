# Quickstart

[Install Generate](../README.md#install) at an exact commit. The [package index](../README.md#generate) lists all seven roots and links each to its API.

## Run the examples

In a clone, run `rokit install`, `lute setup` and `lute pkg install --vendor`. The examples run offline with local hosts, providers and transports. Replace relative imports such as `../src/core` with `@generate/src/core` in your project. Consumers supply execution and authority.

| Task | Run |
| --- | --- |
| Print a brief-bound plan fingerprint | `lute run examples/quickstart.generate.luau` |
| Describe ordered stages with a publication and its rollback | `lute run examples/modular-wall.generate.luau` |
| Keep review-bound revision history | `lute run examples/candidate-revision.luau` |
| Measure an artifact and stage a blind review packet | `lute run examples/image-tools.luau` |
| Measure whether a texture tiles | `lute run examples/texture-metrics.luau` |
| Call an image provider, deliver its output and compose a review sheet | `lute run examples/image-provider.luau` |
| Measure an audio file before delivery | `lute run examples/audio-measure.luau` |
| Read a binary glTF and emit runtime mesh data | `lute run examples/mesh-data.luau` |
| Run a Blender recipe through a host | `lute run examples/blender-recipe.luau` |
| Take a Studio generation from call to accepted receipt | `lute run examples/studio-generation.luau` |
| Upload a reviewed file and save a native object | `lute run examples/roblox-delivery.luau` |
| Keep delivery records in files and recover from a crash | `lute run examples/delivery-journal.luau` |
| Find the assets a project references and check that they can ship | `lute run examples/asset-closure.luau` |
| Grant asset permissions from authority check to proof | `lute run examples/permission-flow.luau` |
| Write your own journaled grant host | `lute run examples/permission-batch.luau` |
| Turn content needs into briefs and check coverage | `lute run examples/needs-coverage.luau` |

## Next steps

- The [API](api.md) owns public calls and record contracts.
- [Adapters](adapters.md) explains how to connect your tools, and how to capture a project's files with `Roblox.projectSnapshot`.
- [Credentials](credentials.md) lists the Open Cloud key scopes, and [rights](rights.md) explains the rights facts a brief can require.
- [Permissions](permissions.md) walks through a journaled grant.
- Keep originals and delivery recovery records under the [retention rules](native-codegen.md).

Run `lute run tools/gate.luau --file tests/core.verify.luau` for focused record checks.
