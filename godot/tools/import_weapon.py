"""Turn a textured weapon GLB/FBX into a game-ready weapon model.

blender --background --python tools/import_weapon.py -- <weapon.glb|fbx> <model_id> [length_m] [texture_px] [triangles] [grip_along] [grip_height]

  length_m     barrel-to-back length in metres (default 0.22, a handgun)
  texture_px   longest side of every texture (default 512)
  triangles    triangle budget (default 3000)
  grip_along   where the firing hand closes, as a fraction of the length from the back end (default: the
               centre of the lowest third of the model, right for handguns; long guns need it, e.g. the wrist
               of a shotgun stock just behind the trigger guard is about 0.34)
  grip_height  the same point as a fraction of the height from the bottom (default 0.45)

The model is reoriented to the game's weapon convention, checked against the hand socket in world.gd:
barrel (muzzle) along Blender -Y, grip pointing down (-Z), origin in the middle of the grip where the palm
closes. The muzzle end is found automatically: the grip hangs below the back of the gun, so the end whose
lowest vertices sit lower is the back. Materials keep their base colour, normal and metal/roughness maps;
images are resized and written as metadata-free JPEG (Godot 4.7 rejects Blender's EXIF/ICC JPEGs).
"""
import bpy, bmesh, os, sys, struct, tempfile
import numpy as np
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, MODEL = ARGS[0], ARGS[1]
LENGTH = float(ARGS[2]) if len(ARGS) > 2 else 0.22
TEX = int(ARGS[3]) if len(ARGS) > 3 else 512
TRIS = int(ARGS[4]) if len(ARGS) > 4 else 3000
GRIP_ALONG = float(ARGS[5]) if len(ARGS) > 5 else None
GRIP_HEIGHT = float(ARGS[6]) if len(ARGS) > 6 else 0.45
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", MODEL + ".glb")

bpy.ops.wm.read_factory_settings(use_empty=True)
if SRC.lower().endswith(".fbx"):
    bpy.ops.import_scene.fbx(filepath=SRC)
else:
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
notes = []

# Weld glTF's split seam vertices so the decimator collapses a closed surface (UVs live on loops).
bm = bmesh.new()
bm.from_mesh(obj.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bm.to_mesh(obj.data)
bm.free()
faces = sum(len(p.vertices) - 2 for p in obj.data.polygons)
if faces > TRIS:
    dec = obj.modifiers.new("Decimate", "DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = TRIS / faces
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=dec.name)
    notes.append("%d -> %d triangles" % (faces, sum(len(p.vertices) - 2 for p in obj.data.polygons)))

co = np.array([v.co[:] for v in obj.data.vertices])
low, high = co.min(0), co.max(0)
size = high - low
axis = int(np.argmax(size[:2]))             # longest horizontal axis = barrel
up = 2
mid = (low[axis] + high[axis]) / 2
height = size[up]
bottom = co[:, up] < low[up] + height * 0.35  # grip region: the lowest third of the gun
grip_side = np.sign(co[bottom, axis].mean() - mid) or 1.0
muzzle_dir = -grip_side                      # muzzle is the end opposite the grip
grip = co[bottom]
grip_center = Vector((0.0, 0.0, 0.0))
grip_center[axis] = float(grip[:, axis].mean())
if GRIP_ALONG is not None:
    back_end = high[axis] if grip_side > 0 else low[axis]
    grip_center[axis] = float(back_end - grip_side * size[axis] * GRIP_ALONG)
grip_center[1 - axis] = float((low[1 - axis] + high[1 - axis]) / 2)
grip_center[up] = float(low[up] + height * GRIP_HEIGHT)   # where the palm closes (handgun: just under the slide)

# Rotate so the muzzle points to -Y, then scale to LENGTH and move the grip to the origin.
forward = Vector((0, 0, 0))
forward[axis] = muzzle_dir
rotation = forward.to_track_quat("-Y", "Z").to_matrix().inverted().to_4x4()   # maps the muzzle onto -Y
scale = LENGTH / float(size[axis])
obj.data.transform(Matrix.Scale(scale, 4) @ rotation @ Matrix.Translation(-grip_center))
obj.data.update()

work = tempfile.mkdtemp(prefix="weapon_tex_")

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

scene = bpy.context.scene
for img in list(bpy.data.images):
    if img.size[0] == 0:
        continue
    longest = max(img.size)
    if longest > TEX:
        img.scale(max(1, img.size[0] * TEX // longest), max(1, img.size[1] * TEX // longest))
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.quality = 90
    path = os.path.join(work, bpy.path.clean_name(img.name) + ".jpg")
    img.save_render(path, scene=scene)
    strip_jpeg_metadata(path)
    fresh = bpy.data.images.load(path)
    fresh.colorspace_settings.name = img.colorspace_settings.name
    fresh.pack()
    fresh.name = img.name
    img.user_remap(fresh)
    bpy.data.images.remove(img)
notes.append("textures -> %d px JPEG" % TEX)

bpy.ops.object.select_all(action="DESELECT")
obj.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_yup=True,
                          export_image_format="AUTO", export_animations=False, export_tangents=False)
co = np.array([v.co[:] for v in obj.data.vertices])
print("WEAPON %s length=%.3f box=%s..%s tris=%d -> %s" % (MODEL, LENGTH, np.round(co.min(0), 3), np.round(co.max(0), 3),
      sum(len(p.vertices) - 2 for p in obj.data.polygons), OUT))
for note in notes:
    print("  note:", note)
