# Generate maintainer guide

Generate is an asset generation library for Luau. It owns briefs, generation, measurement, review records, delivery, readback and permissions.

## Where things are

| Task and owner | Search from the repository root |
| --- | --- |
| Produce and review candidates · [API](docs/api.md), [implementation](src/core/init.luau), [specification](tests/core.verify.luau) | `rg -n "briefFingerprint" src/core` |
| [Prepare image assets](docs/adapters.md) · [source](src/image/init.luau), [check](tests/image-lane.lute.verify.luau) | `rg -n "deliver" src/image/init.luau` |
| [Deliver engine assets](docs/native-codegen.md) · [source](src/roblox/init.luau), [check](tests/roblox-destination.verify.luau) | `rg -n "assetReadback" src/roblox` |
| Keep delivery records and recover uploads · [API](docs/api.md#delivery-journal), [source](src/roblox/delivery-journal.luau), [check](tests/delivery-journal.lute.verify.luau) | `rg -n "^local function" src/roblox/delivery-journal.luau` |
| Grant permissions and hold credentials · [permissions](docs/permissions.md), [credentials](docs/credentials.md), [rights](docs/rights.md), [source](src/roblox/permission-flow.luau), [check](tests/permission-flow.lute.verify.luau) | `rg -n "subjectAuthority" src/roblox` |
| Check the assets a project references · [API](docs/api.md#asset-closure), [source](src/roblox/asset-references.luau), [check](tests/asset-closure.verify.luau) | `rg -n "SYNTAX" src/roblox/asset-references.luau` |
| Measure audio files · [API](docs/api.md#audio), [source](src/audio/init.luau), [check](tests/audio.verify.luau) | `rg -n "durationSeconds" src/audio` |
| [Diagnose a request](docs/lint.md) · [rule](src/checks/lint-rules/generate_boundaries.luau), [check](tests/consumer-lint.lute.verify.luau) | `rg -n "secret-shaped" src/core` |
| Adopt the library · [quickstart](docs/quickstart.md), [consumer skill](.agents/skills/generate/SKILL.md), [task index](README.md) | `ls examples` |
| Change contributor instructions · [policy](tools/agentic.policy), [checker](tools/check-agentic.luau) | `lute run tools/check-agentic.luau tools/agentic.policy` |
| Validate a change · [Gate](tools/gate.luau) | `lute run tools/gate.luau` |

## Rules

Follow the [contribution rules](CONTRIBUTING.md#rules) before editing.

## Repository

Follow the [submission procedure](CONTRIBUTING.md#pull-requests).
