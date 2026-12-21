# Adapters and Studio transport

Choose the route from the brief. Read only its section:

- Host tools, native calls and review: [adapters](../../../../docs/adapters.md), public `src/core` and `src/roblox`.
- Images, meshes, Blender and Studio generation: [generation routes](generation.md).
- Image checks: [image lane](../../../../docs/api.md#image), public `src/image`.
- Structured content and DCC tools: [process tools](../../../../docs/api.md#generate), the consumer's execution host.
- Delivery: [delivery reference](delivery.md), public `src/roblox`.
- Permission grants: [permissions](../../../../docs/permissions.md), with a key from [credentials](../../../../docs/credentials.md).

Open the corresponding API subsection only when you implement a call. You do not need the whole API to start.
For Studio MCP, bind the task to its granted Studio and tools.
Before cleanup, follow [native retention](../../../../docs/native-codegen.md).
A staged object, a prompt or a metadata digest alone does not preserve generated geometry.
