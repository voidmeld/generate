# Generate maintainer guide

Generate is a content generation library for Luau. It owns production plans, candidate records and review bindings.

## Where things are

| Task and owner | Search from the repository root |
| --- | --- |
| Produce and review candidates · [API](docs/api.md), [implementation](src/core/init.luau), [specification](tests/core.verify.luau) | `rg -n "briefFingerprint" src/core` |
| [Prepare image assets](docs/adapters.md) · [source](src/image/init.luau), [check](tests/image-lane.lute.verify.luau) | `rg -n "deliver" src/image/init.luau` |
| [Deliver engine assets](docs/native-codegen.md) · [source](src/roblox/init.luau), [check](tests/roblox-destination.verify.luau) | `rg -n "assetReadback" src/roblox` |
| Grant permissions and hold credentials · [permissions](docs/permissions.md), [credentials](docs/credentials.md), [rights](docs/rights.md), [check](tests/permission-batch.lute.verify.luau) | `rg -n "subjectAuthority" src/roblox` |
| [Diagnose a request](docs/lint.md) · [rule](src/checks/lint-rules/generate_boundaries.luau), [check](tests/consumer-lint.lute.verify.luau) | `rg -n "secret-shaped" src/core` |
| Adopt the library · [quickstart](docs/quickstart.md), [consumer skill](.agents/skills/generate/SKILL.md), [task index](README.md) | `ls examples` |
| Change contributor instructions · [policy](tools/agentic.policy), [checker](tools/check-agentic.luau) | `lute run tools/check-agentic.luau tools/agentic.policy` |
| Validate a change · [Gate](tools/gate.luau) | `lute run tools/gate.luau` |

## Rules

Follow the [contribution rules](CONTRIBUTING.md#rules) before editing.

## Repository

Follow the [submission procedure](CONTRIBUTING.md#pull-requests).
