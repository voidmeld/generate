# Contributing to Generate

Thank you for helping improve Generate. Generate supplies reusable asset production tools for Luau.

## Setup

Install [Rokit](https://github.com/rojo-rbx/rokit), then install the pinned tools from the repository root:

```console
rokit install
lute setup
lute pkg install --vendor
```

Verify is pinned in `pkg.luau` and `pkg.lock.luau`. Its alias in `.config.luau` and its lint-rule path in `lint.config.luau` name the same revision.

## Rules

Apply the [agentic standard](https://github.com/voidmeld/execute/blob/main/docs/AGENTIC-STANDARD.md) to every instruction file, and run `lute run tools/check-agentic.luau` after editing one.

Consumers own art direction, tools, rights, credentials, destinations, acceptance and deployment.
Each fact has one owning document.

Find the affected area in [the API](docs/api.md), then read its linked test and current consumers.
Read only the next required contract. Read [architecture](docs/architecture.md) for a boundary change.
For a first use, follow the [quickstart](docs/quickstart.md).

- Write tools in Lute Luau. Start every maintained file with `--!strict`. Use no explicit `any`, type assertions or type-check suppressions.
- Core contains data and injected effects. Core has no providers, hosts, I/O, clocks, credentials, destinations or internals of another library. Sort canonical data. Use deterministic fixtures.
- Bind exactly one decision to exact candidate bytes, evidence and rubric. Independence defaults to required. An explicit optional contract lets a producer inspect intermediate inputs under consumer policy. A score cannot override a rejection. Unknown required rights or lineage block delivery.
- Declare mutation and recovery before execution. Use one granted attempt, authenticated readback and explicit uncertainty. A refusal grants no alternate route.
- Keep native originals before cleanup, as [native retention](docs/native-codegen.md) states. Preserve real rig, cage, animation and audio capabilities. A prompt or hash is not a model.
- Write every test, gate, benchmark and evidence record with the pinned Verify dependency: Verify cases, one declared gate and `Benchmark.case`. Do not write a second runner, matcher, verdict or report.
- Keep code that a current consumer, a rights obligation or a recovery obligation needs. Before you remove code, inspect its dynamic, CLI and native consumers.
- Remove superseded code, tests and references together. Never remove a known-defect test to obtain a pass.
- Keep consumer identity and comparisons with other products out of this repository. Keep exact dependency, API, tool and license identifiers.
- Add no explanatory source comments. Keep tool directives and required license notices.

## Check your change

- Change the owning contract together with the implementation.
- Test public consumers and meaningful refusal and recovery paths. Report the [evidence limits](docs/evidence.md).
- For record hot-path changes, follow [benchmarks](docs/benchmarks.md).
- During edits, use `lute run tools/gate.luau --file tests/core.verify.luau` or `--tier fast`. The gate owns all selectors.
- After adding or removing a specification, run `lute run tools/check-test-manifest.luau --write`. The gate does not find a specification that the manifest does not list.
- If the `bloat` check fails, shorten or split the file. When a file shrinks, lower its ratchet in the [bloat policy](tools/bloat.policy). Explain each raised number in the pull request.
- Run one producer of the gate, such as `format` or `types-src`, with `--only <producer>`.
- Document each new option field, record field and file format yourself. The public surface check compares names of exports and types only.
- Add each public change, with a migration note where behavior changes, to `Unreleased` in [CHANGELOG.md](CHANGELOG.md). The release commit moves the notes under its version.
- Commit the candidate. Run `lute run tools/gate.luau` on the clean HEAD, including its fresh-clone check.
- Do not change verified bytes before integration.
- Reuse evidence while its inputs stay unchanged. Use existing tools and batch independent work.
- Select cases by name with `--name <text>`.

## Pull requests

Changes to this library use a pull request to `main` and the required `Gate` check. Do not push directly to `main` or bypass a failing check.

Use author and committer `voidmeld <158495725+voidmeld@users.noreply.github.com>`. Add no attribution trailers.
Keep history append-only unless the repository owner authorizes a rewrite.
Keep each pull request to one coherent change.
Follow the [pull request template](.github/pull_request_template.md).
A list of changed files is not a description.

## Reporting issues

Open a GitHub issue with the steps to reproduce, the result you expected and the result you saw.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
