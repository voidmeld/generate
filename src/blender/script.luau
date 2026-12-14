--!strict

local SOURCE = [==[
import bpy, bmesh, json, math, sys

arguments = sys.argv[sys.argv.index("--") + 1:]
recipe = json.load(open(arguments[0]))
output = arguments[1]
bpy.ops.wm.read_factory_settings(use_empty=True)

def wedge(mesh):
    built = bmesh.new()
    points = [(-0.5, -0.5, -0.5), (0.5, -0.5, -0.5), (0.5, 0.5, -0.5), (-0.5, 0.5, -0.5), (-0.5, -0.5, 0.5), (0.5, -0.5, 0.5)]
    verts = [built.verts.new(point) for point in points]
    for face in ((0, 1, 2, 3), (0, 4, 5, 1), (3, 2, 5, 4), (0, 3, 4), (1, 5, 2)):
        built.faces.new([verts[index] for index in face])
    built.to_mesh(mesh)
    built.free()

for part in recipe["parts"]:
    shape = part["shape"]
    if shape == "block":
        bpy.ops.mesh.primitive_cube_add(size=1)
        item = bpy.context.active_object
    elif shape == "cylinder":
        bpy.ops.mesh.primitive_cylinder_add(vertices=part.get("sides", 12), radius=0.5, depth=1)
        item = bpy.context.active_object
    elif shape == "wedge":
        mesh = bpy.data.meshes.new(part["name"])
        wedge(mesh)
        item = bpy.data.objects.new(part["name"], mesh)
        bpy.context.collection.objects.link(item)
    else:
        raise SystemExit("unknown shape " + shape)
    item.name = part["name"]
    item.scale = part["size"]
    item.rotation_euler = [math.radians(value) for value in part.get("rotation", [0, 0, 0])]
    item.location = part["position"]
    bpy.context.view_layer.objects.active = item
    item.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bevel = part.get("bevel", 0)
    if bevel > 0:
        modifier = item.modifiers.new("Bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 1
    material = bpy.data.materials.new(part["name"] + "Material")
    shader = next(node for node in material.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*part["color"], 1)
    shader.inputs["Roughness"].default_value = part.get("roughness", 0.8)
    item.data.materials.append(material)
    item.select_set(False)

bpy.ops.export_scene.gltf(filepath=output, export_format="GLB", export_apply=True)
print("generate-blender: exported " + output)
]==]

return SOURCE
