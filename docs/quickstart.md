# Quickstart

Add Generate to your `pkg.luau` at one exact commit of `https://github.com/voidmeld/generate`, run `lute pkg install --vendor` and alias `generate = "./.lpm/generate@<commit>"` in `.config.luau`. Import `@generate/src/core`, `@generate/src/image` or `@generate/src/roblox`.

In a clone of this repository, after `rokit install`, `lute setup` and `lute pkg install --vendor`, run `lute run examples/quickstart.generate.luau` to print a brief-bound plan fingerprint. The [modular wall](../examples/modular-wall.generate.luau) also describes ordered stages. Both are records; consumers supply execution and authority.

Run `lute run examples/image-tools.luau` to measure an artifact and stage a byte-bound review packet, including an unblinding refusal. [Candidate revisions](../examples/candidate-revision.luau) demonstrate review-bound revision history.

The [API](api.md) owns public calls and record contracts. Run `lute run tools/gate.luau --file tests/core.verify.luau` for focused record checks. Keep originals and delivery recovery records under the [retention rules](native-codegen.md).

### Inspect retained permission attempts

Use the permission journal before starting a batch. A source can have receipts in several retention directories. The scan checks their canonical paths, dispositions and write-ahead partners. Supply both binding checks to also verify the recorded ordered chunks.

```luau
local Journal = require("@generate/src/roblox/permission-journal")
local scope = { root = outputDirectory, source = commit, closure = closureDigest }
local problem = Journal.problem(scope, { outputDirectory, retainedDirectory }, {
	contract = "grants.v1", completed = "COMPLETE", chunkSize = 50,
}, {
	list = listPaths, read = readBytes, decode = decodeReceipt,
	sourceMatches = matchesFrozenSource, grantMatches = matchesGrantSet,
	reconciled = hasVerifiedReconciliation,
})
assert(problem == nil, problem)
local firstChunk = Journal.chunk(scope, grantSetDigest, 1)
```

### Compare projects with different destination bindings

Two exports can share product files while mounting different destination metadata. Compare the sorted product paths and normalize each decoded tree before comparing its structure.

```luau
local Mounts = require("@generate/src/roblox/project-mounts")
local paths = Mounts.productPaths(reachablePaths, projectPath, destinationModule)
local tree, count = Mounts.replaceMount(project.tree, destinationModule, "shared-binding")
assert(count > 0)
```

Choose a replacement reserved by the consumer. The rewrite returns a fresh tree. The returned count lets a caller refuse a project missing its expected binding.

For a process-local analysis cache, derive a key from the captured paths, their bytes, empty directories and the consumer inputs that affect the result.

```luau
local key = Snapshot.digest(snapshot.files, snapshot.directories, { rulesVersion }, sha256, {})
```

Reuse the final hash map within a batch to hash identical file contents once. Supply fixed-format, newline-free binding values or encode compound inputs first.

### Render ordered manifest fields

Use pre-encoded values to preserve the author's field order and nested indentation in a reviewable generated document.

```luau
local Json = require("@generate/src/core/ordered-json")
local document = Json.object({
	{ "label", Json.string(label) },
	{ "sources", Json.strings(sourceNames) },
	{ "count", Json.number(#sourceNames) },
}, 0)
```

Pass depth one to a nested block inside the root object. Supply pre-encoded values from trusted builders and unique object keys. This renderer uses fourteen significant digits for non-integral numbers.
