# Generation routes

Choose the route from the brief `kind` and the declared adapter. Open only its API section.

| Brief | Route | Returns |
| --- | --- | --- |
| `image`, `texture` from a provider | [`Image.provider.run`](../../../../docs/api.md#image-providers), then [`Image.deliver.run`](../../../../docs/api.md#image-delivery) at the declared size | Bytes, a measured artifact and a derivation |
| Multi-part PBR structure | [Headless Blender Python](../../../../docs/native-codegen.md#multi-part-glb-from-blender) | Reviewed GLB for Open Cloud |
| Native Model in a published place | [Cloud Studio GenerationService](../../../../docs/native-codegen.md#cloud-studio-native-generation) | Staged Model for NativeAssets save |
| Mesh from a recipe | [`Blender.run`](../../../../docs/api.md#blender) with the consumer's host | Binary glTF, a reading, an artifact and a derivation |
| Mesh, material, texture, animation or avatar made by Studio | [`Studio.call`, `Studio.readback` and `Studio.accept`](../../../../docs/api.md#studio) | An instance artifact and a derivation |
| `audio`, `voice`, `music` or `sound-effect` supplied as a file | [`Audio.measure`](../../../../docs/api.md#audio), then delivery as `wav`, `mp3` or `ogg` | A measured artifact. Generate makes no audio. |
| Runtime geometry without an upload | [`Mesh.glb.geometry` and `Mesh.data.emit`](../../../../docs/api.md#mesh) | A Luau data module |

For Studio MCP alone, make the one call that `Studio.call` returns, then run the readback script and pass its facts to `Studio.accept` unchanged.
For `Blender.run`, use only the declared recipe and its triangle and size budget.

A refusal names its `stage` and `reason`. Report it as `REFUSE`:

- `request`, `recipe` or `call`: the input is wrong. Correct the brief or the request; do not alter the call by hand.
- `budget`, `size` or `parts`: the result does not fit the brief. Keep the result staged and report the measured value.
- `tool`, `run` or `provider`: the tool did not answer. Report it as `HOLD` when the consumer can restore the tool.

Record the stage with its artifact, derivation, review packet and decisions, and pass it to `Generate.receipt`.
State the rights facts the owner supplied, under the [rights policy](../../../../docs/rights.md).
