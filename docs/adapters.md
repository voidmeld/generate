# Adapters

Consumers supply provider tools, execution, credentials, destinations, rights policy and final acceptance. Generate binds exact artifact bytes, invocations, provenance and review records.

The [Roblox adapter](api.md#roblox) owns reviewed file/native delivery, one granted attempt, durable recovery and authenticated readback. The [image package](api.md#image) supplies measurement, deterministic preparation and review sheets. An image generator plugs in through the [image provider contract](api.md#image-providers), which binds its output to a derivation and rights record. The [core package](api.md#generate) binds records without host effects.

Keep native originals under the [retention rules](native-codegen.md). A technical check or retained record does not grant acceptance.

### Capture asset inputs from a project

Use one snapshot for asset discovery and file digests. Supply checkout-relative file reads, rooted filesystem enumeration and a manifest decoder. A batch may share a memo across projects within the same frozen checkout. Start a fresh memo when the source or reader changes.

```luau
local Roblox = require "@generate/src/roblox"
local Snapshot, Modules = Roblox.projectSnapshot, Roblox.snapshotModules
local snapshot = Snapshot.capture("place.project.json", {"delivery.json"}, checkout, {
	read = readFrozenPath, exists = exists, list = listDirectory, decode = decodeManifest,
}, {read = {}, mounted = {}})
local load = Modules.loader(snapshot.files, "", evaluateAuthoredModule)
local catalog = load("content/catalog.luau")
```

Pass the snapshot to [`Roblox.assetClosure.run`](api.md#asset-closure) to find and check the assets those files reference. Read `snapshot.diagnostics` before you rely on the capture: it names each mount, file and project that was not read.

The evaluator receives source bytes, source path and an import function. It owns the execution environment for trusted authored modules. Imports resolve within the supplied files, including directory initializers, sibling paths and root or self aliases. Empty mount directories are retained for reachability checks.

For a process-local analysis cache, derive a key from the captured paths, their bytes, empty directories and the consumer inputs that affect the result.

```luau
local key = Snapshot.digest(snapshot.files, snapshot.directories, { rulesVersion }, sha256, {})
```

Reuse the final hash map within a batch to hash identical file contents once. Supply fixed-format, newline-free binding values or encode compound inputs first.

### Compare projects with different destination bindings

Two exports can share product files while mounting different destination metadata. Compare the sorted product paths and normalize each decoded tree before comparing its structure.

```luau
local Mounts = Roblox.projectMounts
local paths = Mounts.productPaths(reachablePaths, projectPath, destinationModule)
local tree, count = Mounts.replaceMount(project.tree, destinationModule, "shared-binding")
assert(count > 0)
```

Choose a replacement reserved by the consumer. The rewrite returns a fresh tree. The returned count lets a caller refuse a project missing its expected binding.
