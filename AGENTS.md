# Generate maintainer guide

Generate is a content generation library for Luau. It owns production plans, candidate records and review bindings.

## Where things are

| Task and owner | Search from the repository root |
| --- | --- |
| Produce and review candidates · [API](docs/api.md), [implementation](src/core/init.luau), [specification](tests/core.verify.luau) | `git ls-files 'src/core/init.luau' 'tests/core.verify.luau'` |
| [Prepare image assets](docs/adapters.md) · [source](src/image/init.luau), [check](tests/image-lane.lute.verify.luau) | `git ls-files 'src/image/init.luau' 'tests/image-lane.lute.verify.luau'` |
| [Deliver engine assets](docs/native-codegen.md) · [source](src/roblox/init.luau), [check](tests/roblox-destination.verify.luau) | `git ls-files 'src/roblox/init.luau' 'tests/roblox-destination.verify.luau'` |
| Adopt the library · [quickstart](docs/quickstart.md), [consumer skill](.agents/skills/generate/SKILL.md), [task index](README.md) | `git ls-files 'examples/*.luau'` |
| Change contributor instructions · [policy](tools/agentic.policy), [checker](tools/check-agentic.luau) | `rg -n 'missing-route' tools/check-agentic.luau` |
| Validate a change · [Gate](tools/gate.luau) | `rg -n 'agentic' tools/gate.luau` |

## Rules

Follow the [contribution rules](CONTRIBUTING.md#rules) before editing.

## Repository

Follow the [submission procedure](CONTRIBUTING.md#pull-requests).
