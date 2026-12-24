# Native tools and retention

Use an external process when Lute or the host lacks a required capability.
Examples include geometry processing, codecs, audio transforms and rigging.
Record the tool version, inputs, output digest, rights and security boundary.
Measure performance before you make a performance claim.
Keep brief validation, planning, lineage and recovery records in Luau.

## Unattended 3D production

Declare one route, its inputs, review authority and private destination before starting.
The consumer runs the generator and supplies the delivery host.

### Multi-part GLB from Blender

1. Pin Blender, the Python generator, source maps and seed. Run `blender --background --factory-startup --python-exit-code 1 --python build.py -- brief.json` with the consumer's input file. Keep the command and input digests for reproduction.
2. Split large structures into named mesh objects at natural seams. Give each part its own material and 1024×1024 PBR maps so distant surfaces do not share one texture budget. Check texel density at the intended viewing distance.
3. Apply transforms and modifiers. Reject non-manifold edges, inverted normals, degenerate faces and unintended UV overlaps. Check UV coverage and island padding on every part.
4. Export binary glTF with embedded maps, Y up and -Z forward. Reimport into an empty scene and compare orientation, world bounds, part names and material assignments.
5. Use [Mesh.glb.read](api.md#mesh) to count triangles across all primitives. Stop above 20,000 triangles total or 20 MB (20,000,000 GLB bytes). Enforce tighter brief limits first.
6. Render a turntable and greyscale silhouettes from the reimport. Record a self-critique of proportions, seams and readability against the brief. Submit those views and the GLB digest for [review](api.md#packets-and-decisions).
7. Store the CEO decision in a consumer-owned `<name>.review.json` sidecar. Record `by` (actual reviewer), `shows` (visual findings), `verdict` and `sha256` of the reviewed bytes. Self-critique cannot satisfy required independent review.
8. After acceptance, pass the matching `complies` record as `review` to [Roblox.delivery.upload](api.md#files) with `format = "glb"` and `assetType = "Model"`. Keep the Open Cloud operation, asset ID, version and authenticated moderation receipt. [Reconcile](api.md#reconcile-a-journal) pending records before further uploads.

### Cloud Studio native generation

Studio MCP `generate_mesh` has failed with `PLACE_NOT_PUBLISHED` on local files and image-fetch errors on cloud places.
Choose the native route up front for unattended generation in a published cloud place.

1. In the authorized Studio session, call [GenerationService:GenerateModelAsync(inputs, schema, options)](https://create.roblox.com/docs/reference/engine/classes/GenerationService#GenerateModelAsync) under `pcall`. Stage the returned Model and record the prompt, schema, options and part inventory.
2. For each MeshPart, pass opaque `MeshContent` directly to `AssetService:CreateEditableMeshAsync` and each populated `TextureContent` to `AssetService:CreateEditableImageAsync`. Inspect faces, bounds, image dimensions and pixels. An empty URI says nothing about opaque Content. Hold on unreadable dependencies.
3. Capture views and bind review to the staged object and inspected content. In the consumer's NativeAssets host, implement `inspect` to refuse changes before [Roblox.delivery.native.save](api.md#native-objects).
4. With group authorization and `asset:write`, have the host's `create` call `AssetService:CreateAssetAsync(model, Enum.AssetType.Model, parameters)` once. Set `CreatorType = Enum.AssetCreatorType.Group`, numeric `CreatorId` and `Name` from the granted request.
5. Check the result and warnings. Read back the group, Model type, asset ID, version and moderation through the host. Reload the saved version and compare every mesh and texture before cleanup under the retention rules below.

## Roblox instance serialization

Select the retention route for the content and destination:

| Need | Route | Required readback |
| --- | --- | --- |
| Local bytes for authored Instances | Engine serialization | Exact file bytes. Use an engine round trip when supported. |
| Durable generated Model with Opaque references | [Direct native save](api.md#native-objects) | Returned asset and version, loaded Model and complete dependency closure. |
| Local recovery of generated geometry and textures | Export a source bundle through supported engine operations | Rebuild from retained geometry and texture bytes. Compare the result. |

A serialized Instance can keep its shell, size and properties but lose Opaque mesh or texture content.
A file that parses or has unchanged size does not prove geometry retention.

Direct native Model saves are supported. A native create does not need a local geometry export first.
Bind the exact approved object. Complete inspection and readback under the [delivery contract](api.md#native-objects).
The adapter does not enforce a byte binding.

Keep the live original until you verify retention.
If retention fails, keep the candidate staged. Report the missing proof.
A prompt, recipe or metadata digest cannot preserve the exact candidate.
Do not generate again to repair a missing export.

## Retain local authored Instances

Use the engine operations in a context that the consumer authorizes:

1. Serialize original Instances with [SerializeInstancesAsync](https://create.roblox.com/docs/reference/engine/classes/SerializationService#SerializeInstancesAsync).
2. Encode the buffer for transport with [Base64Encode](https://create.roblox.com/docs/reference/engine/classes/EncodingService#Base64Encode).
3. Decode the buffer to disk.
4. Hash the file.
5. Read the file again.
6. Verify that the file bytes match the decoded output before you release originals.
7. If context and transport limits permit, deserialize the buffer with [DeserializeInstancesAsync](https://create.roblox.com/docs/reference/engine/classes/SerializationService#DeserializeInstancesAsync).
8. Compare hierarchy, child order, readable properties, attributes, tags and numeric values.
9. Destroy only the temporary readback Instances.

Record the input identity and engine and host versions.
Record the encoded and disk digests, byte count, comparison result and cleanup.
List fields that you cannot observe.
Retain the consumer's original tool requests, results and captures alongside the exported bytes.
Call records preserve geometry only when their calls export it.

If authorized serialization is unavailable, a local serializer can reconstruct observed properties for later verification.
Record omitted fields. Require an engine reimport and readback before you claim an equivalent result.
A denial or an ambiguous capability stops the attempt. It grants no alternate route around the refusal.

Local retention does not prove animation playback, publication, permissions, moderation or acceptance.
For those claims, use [direct delivery](api.md#roblox).
