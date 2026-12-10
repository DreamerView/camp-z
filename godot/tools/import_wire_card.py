"""Turn a generated see-through wire prop (chain-link fence panel, chain-link gate) into a game-ready card for both
model sets: a flat double-sided quad whose texture is the source model baked from the front, with alpha where the
bake looked through the wire.

blender --background --python tools/import_wire_card.py -- <source.glb> <model_id> [length_m] [texture_px]

  length_m    the longest horizontal side in metres (orientation kept, as import_prop.py "keep": the panel's
              front along the game's +Z, centred on its bounding box, base at y = 0)
  texture_px  width of the baked texture (default 1024; the height follows the panel's aspect)

Why a card: the generator models chain link and barbed wire as ~10 000 loose shards 4 mm thick (the fence: 1.48
million triangles). Edge collapse cannot take a shard below one triangle, and welding the shards and collapsing
them leaves a scatter of confetti instead of a mesh (2.5.x, tried). The wire reads as wire only through holes, so the
honest light version is the same picture on 2 triangles: the source is baked by Cycles onto a quad through the
panel (colour only, selected-to-active, rays from both sides of its thickness), pixels the rays miss stay
transparent. The material is the glTF metallic-roughness one with alphaMode MASK (alpha scissor) and doubleSided,
no normal or ORM maps. Both assets/models/<id>.glb and assets/models-optimized/<id>.glb get the card.

The source stays where it is (tools/props/, not in git); the PNG keeps its alpha (tools/texture_budget.py limit).
"""
import bpy, bmesh, os, sys, json, struct
import numpy as np
from mathutils import Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, MODEL = ARGS[0], ARGS[1]
LENGTH = float(ARGS[2]) if len(ARGS) > 2 else 2.4
TEX = int(ARGS[3]) if len(ARGS) > 3 else 1024
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUTS = [os.path.join(ROOT, "assets", "models", MODEL + ".glb"), os.path.join(ROOT, "assets", "models-optimized", MODEL + ".glb")]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
for o in list(bpy.data.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o)
bpy.ops.object.select_all(action="DESELECT")
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
source = bpy.context.view_layer.objects.active
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
source_tris = sum(len(p.vertices) - 2 for p in source.data.polygons)

# as import_prop.py "keep": Blender is Z-up, the front along Blender -Y (glTF / Godot +Z), base at z = 0
co = np.array([v.co[:] for v in source.data.vertices])
low, high = co.min(0), co.max(0)
size = high - low
scale = LENGTH / float(max(size[0], size[1]))
source.data.transform(Matrix.Scale(scale, 4) @ Matrix.Translation((-(low[0] + high[0]) / 2, -(low[1] + high[1]) / 2, -low[2])))
source.data.update()
co = np.array([v.co[:] for v in source.data.vertices])
low, high = co.min(0), co.max(0)
depth = float(high[1] - low[1])

# the card: a quad through the middle of the panel's thickness, UV 0..1
width, height = float(high[0] - low[0]), float(high[2] - low[2])
mid_y = float(low[1] + high[1]) / 2
card_mesh = bpy.data.meshes.new(MODEL)
bm = bmesh.new()
corners = [(low[0], mid_y, low[2]), (high[0], mid_y, low[2]), (high[0], mid_y, high[2]), (low[0], mid_y, high[2])]
verts = [bm.verts.new(c) for c in corners]
face = bm.faces.new(verts)
uv = bm.loops.layers.uv.new("UVMap")
for loop, value in zip(face.loops, [(0, 0), (1, 0), (1, 1), (0, 1)]):
    loop[uv].uv = value
bm.normal_update()
bm.to_mesh(card_mesh)
bm.free()
card = bpy.data.objects.new(MODEL, card_mesh)
bpy.context.collection.objects.link(card)

px_w = TEX
px_h = max(8, int(round(TEX * height / width / 4.0)) * 4)
image = bpy.data.images.new(MODEL + "_card", px_w, px_h, alpha=True, float_buffer=False)
image.generated_color = (0.0, 0.0, 0.0, 0.0)
material = bpy.data.materials.new(MODEL + "_card")
material.use_nodes = True
nodes = material.node_tree.nodes
shader = nodes.get("Principled BSDF")
texture = nodes.new("ShaderNodeTexImage")
texture.image = image
nodes.active = texture
card.data.materials.append(material)

scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 4
bake = scene.render.bake
bake.use_selected_to_active = True
bake.use_cage = False
bake.margin = 0
bake.use_clear = False

def bake_from(side):
    """Rays start `side` of the card (+1: the front, game +Z) and look through the panel's thickness."""
    card.data.polygons[0].flip() if side < 0 else None
    card.data.update()
    bake.cage_extrusion = depth
    bake.max_ray_distance = depth * 2.0 + 0.02
    bpy.ops.object.select_all(action="DESELECT")
    source.select_set(True)
    card.select_set(True)
    bpy.context.view_layer.objects.active = card
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, use_selected_to_active=True, margin=0, use_clear=False)
    card.data.polygons[0].flip() if side < 0 else None
    card.data.update()

# the face's normal points along Blender -Y (front): bake the front, then fill what the front missed from the back
bake_from(1)
front = np.array(image.pixels[:]).reshape(px_h, px_w, 4)
image.pixels[:] = np.zeros(px_w * px_h * 4)
bake_from(-1)
back = np.array(image.pixels[:]).reshape(px_h, px_w, 4)
pixels = np.where(front[:, :, 3:4] > 0.5, front, back)
pixels[:, :, 3] = np.where(pixels[:, :, 3] > 0.5, 1.0, 0.0)
# The wire is ~1.5 px wide at 1024 px a panel: its mip levels average it away and alpha scissor drops it, so the
# chain link vanished a few metres off (2.5.x). Thicken the covered pixels by DILATE px, each new pixel taking the
# colour of a covered neighbour.
DILATE = 2
for step in range(DILATE):
    alpha = pixels[:, :, 3]
    grown = pixels.copy()
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        neighbour = np.roll(np.roll(pixels, dy, axis=0), dx, axis=1)
        take = (grown[:, :, 3] < 0.5) & (neighbour[:, :, 3] > 0.5)
        grown[take] = neighbour[take]
    pixels = grown
image.pixels[:] = pixels.ravel()
covered = float(pixels[:, :, 3].mean())

work = os.path.join(bpy.app.tempdir, MODEL + "_card.png")
image.filepath_raw = work
image.file_format = "PNG"
image.save()
fresh = bpy.data.images.load(work)
fresh.pack()
texture.image = fresh
material.node_tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])
material.node_tree.links.new(texture.outputs["Alpha"], shader.inputs["Alpha"])
shader.inputs["Metallic"].default_value = 0.35
shader.inputs["Roughness"].default_value = 0.7
material.use_backface_culling = False

bpy.data.objects.remove(source)
bpy.ops.object.select_all(action="DESELECT")
card.select_set(True)
bpy.context.view_layer.objects.active = card

def mark_mask(path):
    """glTF material: alpha scissor and both sides (the exporter's own guess depends on the node setup)."""
    data = open(path, "rb").read()
    length = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + length])
    for item in doc.get("materials", []):
        item["alphaMode"] = "MASK"
        item["alphaCutoff"] = 0.5
        item["doubleSided"] = True
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * ((4 - len(text) % 4) % 4)
    rest = data[20 + length:]
    out = struct.pack("<III", 0x46546C67, 2, 20 + len(text) + len(rest)) + struct.pack("<II", len(text), 0x4E4F534A) + text + rest
    open(path, "wb").write(out)

for out in OUTS:
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True,
                              export_image_format="AUTO", export_animations=False, export_tangents=False)
    mark_mask(out)
    print("CARD %s %d -> 2 triangles, %.2f x %.2f m, texture %d x %d (%.0f%% covered), %d KB -> %s" % (
        MODEL, source_tris, width, height, px_w, px_h, covered * 100.0, os.path.getsize(out) // 1024, out))
