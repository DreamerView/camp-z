"""Turn a textured scenery GLB (a car, a crate, ...) into light, game-ready props for both model sets.

blender --background --python tools/import_prop.py -- <source.glb> <model_id> [length_m] [triangles] [texture_px] [optimized_triangles] [fit] [weld_m] [double_sided]

  length_m             the longest horizontal side in metres (default 4.4, a car); with fit "height", the height
  fit                  "length" (default): longest side along Z, centred on the bounding box - a still prop;
                       "height": scaled to the height, orientation kept (front along the source's +Y glTF / +Z
                       Godot), centred on the base (lowest 15 %) - for things that turn on the spot (a turret);
                       "keep": orientation kept as with "height", longest horizontal side scaled to length_m,
                       centred on the bounding box - camp props whose front matters (tent entrance, radio)
  triangles            triangle budget of assets/models/<id>.glb (default 16000)
  texture_px           longest side of the base-colour and normal textures (default 1024); metal/roughness get half
  optimized_triangles  budget of assets/models-optimized/<id>.glb (default 5000, the optimized set's limit)
  weld_m               corners closer than this are merged before decimation (default 0.00001). The generator
                       sometimes cuts a thin flat model into thousands of loose shards (the metal fence: 10 288,
                       the gate: 6 167), and the edge collapse cannot take a shard below one triangle; welding
                       them at a few centimetres (0.05) joins the shards so the budget is reached. UVs are kept
                       per face corner. Set 0 to preserve the source's split UV vertices.
  double_sided         set to "true" for thin props visible from both sides, such as open pavilions

The source stays where it is (tools/props/, not in git). What it does:
  * joins every mesh, applies the transforms, welds glTF's split seam vertices so the decimator collapses a
    closed surface, and collapses edges down to the budget (UVs kept);
  * stands the model on the ground: centred on the origin in the top view, lowest point at y = 0, longest side
    along the game's Z, scaled to length_m;
  * one material, single-sided (the generator marks it double-sided: twice the fragment work for nothing);
  * shrinks the textures and writes them as metadata-free JPEG (Godot 4.7 rejects Blender's EXIF/ICC JPEGs);
    the specular extension is dropped.
"""
import bpy, bmesh, os, sys, struct, tempfile
import numpy as np
from mathutils import Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, MODEL = ARGS[0], ARGS[1]
LENGTH = float(ARGS[2]) if len(ARGS) > 2 else 4.4
TRIS = int(ARGS[3]) if len(ARGS) > 3 else 16000
TEX = int(ARGS[4]) if len(ARGS) > 4 else 1024
LIGHT_TRIS = int(ARGS[5]) if len(ARGS) > 5 else 5000
FIT = ARGS[6] if len(ARGS) > 6 else "length"
WELD = float(ARGS[7]) if len(ARGS) > 7 else 1e-5
DOUBLE_SIDED = len(ARGS) > 8 and ARGS[8] == "true"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUTS = [(os.path.join(ROOT, "assets", "models", MODEL + ".glb"), TRIS),
        (os.path.join(ROOT, "assets", "models-optimized", MODEL + ".glb"), LIGHT_TRIS)]

def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)

def strip_jpeg_metadata(path):
    data = open(path, "rb").read()
    out, i = bytearray(data[:2]), 2
    while i + 4 <= len(data):
        marker = data[i + 1]
        length = struct.unpack(">H", data[i + 2:i + 4])[0]
        if marker == 0xDA:
            out += data[i:]
            break
        if marker not in (0xE1, 0xE2, 0xFE):
            out += data[i:i + 2 + length]
        i += 2 + length
    open(path, "wb").write(out)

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
obj = bpy.context.view_layer.objects.active
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
obj.name = MODEL
source_tris = triangles(obj)

if WELD > 0.0:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(obj.data)
    bm.free()

# Blender is Z-up: the longest horizontal side goes along Blender -Y (glTF / Godot +Z), the base to z = 0.
co = np.array([v.co[:] for v in obj.data.vertices])
low, high = co.min(0), co.max(0)
size = high - low
if FIT == "height":
    base = co[co[:, 2] < low[2] + size[2] * 0.15]
    turn = Matrix.Identity(4)
    centre = Matrix.Translation((-(base[:, 0].min() + base[:, 0].max()) / 2, -(base[:, 1].min() + base[:, 1].max()) / 2, -low[2]))
    scale = LENGTH / float(size[2])
else:
    turn = Matrix.Rotation(np.pi / 2, 4, "Z") if size[0] > size[1] and FIT != "keep" else Matrix.Identity(4)
    centre = Matrix.Translation((-(low[0] + high[0]) / 2, -(low[1] + high[1]) / 2, -low[2]))
    scale = LENGTH / float(max(size[0], size[1]))
obj.data.transform(Matrix.Scale(scale, 4) @ turn @ centre)
obj.data.update()
if WELD > 1e-5:
    # in metres, after scaling: join the loose shards (see weld_m above)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=WELD)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()

for material in bpy.data.materials:
    material.use_backface_culling = not DOUBLE_SIDED

work = tempfile.mkdtemp(prefix="prop_tex_")
scene = bpy.context.scene
for img in list(bpy.data.images):
    if img.size[0] == 0:
        continue
    # colour and normal at texture_px (2.10.0, ADR-0027: the normal map carries the fine detail), metal/roughness half;
    # the game's own limits per kind of texture are applied on import (tools/texture_budget.py)
    limit = TEX // 2 if ("metal" in img.name or "rough" in img.name) and "normal" not in img.name else TEX
    longest = max(img.size)
    if longest > limit:
        img.scale(max(1, img.size[0] * limit // longest), max(1, img.size[1] * limit // longest))
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.quality = 92
    path = os.path.join(work, bpy.path.clean_name(img.name) + ".jpg")
    img.save_render(path, scene=scene)
    strip_jpeg_metadata(path)
    fresh = bpy.data.images.load(path)
    fresh.colorspace_settings.name = img.colorspace_settings.name
    fresh.pack()
    fresh.name = img.name
    img.user_remap(fresh)
    bpy.data.images.remove(img)

# Largest budget first: each lighter copy is decimated from the previous one.
for out, budget in sorted(OUTS, key=lambda o: -o[1]):
    faces = triangles(obj)
    if faces > budget:
        dec = obj.modifiers.new("Decimate", "DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = budget / faces
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True,
                              export_image_format="AUTO", export_animations=False, export_tangents=False)
    co = np.array([v.co[:] for v in obj.data.vertices])
    print("PROP %s %d -> %d triangles, box %s..%s (Blender Z-up), %d KB -> %s" % (MODEL, source_tris, triangles(obj),
          np.round(co.min(0), 2), np.round(co.max(0), 2), os.path.getsize(out) // 1024, out))
