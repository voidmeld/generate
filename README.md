# Generate

Generate owns asset generation end to end for Luau: briefs, generation, measurement, review records, provenance, delivery and readback. It runs Blender itself and records every step. Consumers own art direction, rights policy, credentials and final acceptance.

| Family | Tools | Package root and API |
| --- | --- | --- |
| Records | Briefs, plans, reviews, provenance, receipts, manifests and revisions | [`@generate/src/core`](docs/api.md#generate) |
| Images | Codecs, measurements, deterministic delivery, metrics, provider calls and review staging | [`@generate/src/image`](docs/api.md#image) |
| Audio | Sample rate, channels, duration and PCM loudness of WAV, MP3 and Ogg files | [`@generate/src/audio`](docs/api.md#audio) |
| Meshes | Binary glTF measurement, geometry decoding and runtime mesh data | [`@generate/src/mesh`](docs/api.md#mesh) |
| Blender | Headless mesh generation from a recipe with recorded provenance | [`@generate/src/blender`](docs/api.md#blender) |
| Studio | Roblox Studio generation calls, readback and acceptance with recorded provenance | [`@generate/src/studio`](docs/api.md#studio) |
| Roblox | Reviewed file/native delivery with a crash-safe journal, destinations, readback, journaled permission grants, project inputs, asset closure checks, auditing and binary model reading | [`@generate/src/roblox`](docs/api.md#roblox) |

## Example

Describe an image and order its generation and review steps:

```luau
local Generate = require "@generate/src/core"

local brief = Generate.brief {
    id = "sample.icon.v1",
    kind = "image",
    intent = { role = "A clear folder icon" },
    review = {
        rubric = "icon",
        rubricFingerprint = "icon-rubric-v1",
        views = { "normal", "32px" },
        blindness = "required",
        independence = "required",
    },
    delivery = { semanticId = "sample.icon", target = "local" },
}

local plan = Generate.plan(brief, {
    { id = "candidate", operation = "generate" },
    { id = "review", operation = "review", dependsOn = { "candidate" } },
})
assert(plan.briefId == brief.id)
```

The plan binds ordered stages to the brief. The consumer supplies execution and authority.
The [API reference](docs/api.md) covers record construction and delivery.

## Install

Generate installs with Lute's package manager and needs Lute `1.0.1-nightly.20261120` or newer.
Pin an exact commit in your `pkg.luau`:

```luau
return {
	package = {
		dependencies = {
			generate = { sourceKind = "github", source = "https://github.com/voidmeld/generate", rev = "<commit>" },
		},
	},
}
```

Run `lute pkg install --vendor`, ignore `.lpm/`, and alias the vendored copy in `.config.luau`:

```luau
return { luau = { aliases = { generate = "./.lpm/generate@<commit>" } } }
```

The consumer skill installs with the package at
`.lpm/generate@<commit>/.agents/skills/generate/SKILL.md`. The [quickstart](docs/quickstart.md) covers the first run; [adapters](docs/adapters.md)
explains how to connect tools.

## Documentation

| Task | Document |
| --- | --- |
| Run the first fixture | [Quickstart](docs/quickstart.md) |
| Find public calls, returns and failures | [API reference](docs/api.md) |
| Connect tools and Roblox operations | [Adapters](docs/adapters.md) |
| Create an Open Cloud key and map its headers | [Credentials](docs/credentials.md) |
| Decide which rights facts a brief requires | [Rights policy](docs/rights.md) |
| Grant a universe the use of assets | [Permissions](docs/permissions.md) |
| Upload files once and recover after a crash | [Delivery journal](docs/api.md#delivery-journal) |
| Understand package boundaries | [Architecture](docs/architecture.md) |
| Look up record terminology | [Terms](docs/terms.md) |
| Understand what checks establish | [Check coverage and limits](docs/evidence.md) |
| Diagnose a refused asset request or a literal asset address | [Lint and diagnosis](docs/lint.md) |
| Preserve editable source and native capabilities | [Native retention](docs/native-codegen.md) |
| Measure record processing time | [Benchmarks](docs/benchmarks.md) |
| Change this repository or run its gate | [Maintainer guide](AGENTS.md) |
| Check source and dependency ownership | [Provenance](PROVENANCE.md) |

## Compatibility

The supported unit is an exact commit. The version follows [semantic versioning](https://semver.org) at `0.x`,
so a minor release may change a contract; [CHANGELOG.md](CHANGELOG.md) records releases and
[rokit.toml](rokit.toml) pins the tools of the gate. Public exports, record schemas and documented failure behavior
are contracts; internal helpers and fixtures are not. Update affected consumers with a contract change.
External tools and Roblox services have their own requirements.

## License

Generate is [MIT licensed](LICENSE). Its only development dependency, Verify, is pinned in
[pkg.luau](pkg.luau) and [pkg.lock.luau](pkg.lock.luau).
