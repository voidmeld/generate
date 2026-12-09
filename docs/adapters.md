# Adapters

Consumers supply provider tools, execution, credentials, destinations, rights policy and final acceptance. Generate binds exact artifact bytes, invocations, provenance and review records.

The [Roblox adapter](api.md#roblox) owns reviewed file/native delivery, one granted attempt, durable recovery and authenticated readback. The [image package](api.md#image) supplies measurement, deterministic preparation and review sheets. An image generator plugs in through the [image provider contract](api.md#image-providers), which binds its output to a derivation and rights record. The [core package](api.md#generate) binds records without host effects.

Keep native originals under the [retention rules](native-codegen.md). A technical check or retained record does not grant acceptance.

### Capture asset inputs from a project

Use one snapshot for asset discovery and file digests. Supply checkout-relative file reads, rooted filesystem enumeration and a manifest decoder. A batch may share a memo across projects within the same frozen checkout. Start a fresh memo when the source or reader changes.

```luau
local Snapshot = require("@generate/src/roblox/project-snapshot")
local Modules = require("@generate/src/roblox/snapshot-modules")
local snapshot = Snapshot.capture("place.project.json", {"delivery.json"}, checkout, {
	read = readFrozenPath, exists = exists, list = listDirectory, decode = decodeManifest,
}, {read = {}, mounted = {}})
local load = Modules.loader(snapshot.files, "", evaluateAuthoredModule)
local catalog = load("content/catalog.luau")
```

The evaluator receives source bytes, source path and an import function. It owns the execution environment for trusted authored modules. Imports resolve within the supplied files, including directory initializers, sibling paths and root or self aliases. Empty mount directories are retained for reachability checks.
