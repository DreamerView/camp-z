"""Convert a Mixamo-rigged character FBX into a game GLB without changing its skeleton, skin or material.

blender --background --python tools/import_mixamo_character.py -- <character.fbx> <model_id> [height_m] [texture_px] [triangles] [tpose]

  model_id    name of the GLB in assets/models, or assets/staff for staff_* models
  height_m    standing height in metres (default: height of the model it replaces, see HEIGHTS)
  texture_px  longest side of the exported textures (default 2048; textures are never upscaled)
  triangles   optional triangle budget for crowds (e.g. zombies): the mesh is decimated by edge collapse,
              which keeps UVs and interpolates the vertex weights; bones and rest pose are untouched
  tpose       the character was rigged in an A-pose (arms down): straighten the arm, forearm and hand of both
              sides along the shoulder line, bake that pose into the mesh and make it the new rest pose, so the
              rest matches the T-pose Mixamo clips are recorded from. Bones, hierarchy and weights are kept.

What it does:
  * imports the FBX as is: Mixamo bone names, rest pose, bone hierarchy and all vertex weights are kept;
  * bakes the FBX centimetre scale and axis rotation into the armature, then scales the whole rig uniformly
    to the game height, stands it on the ground (feet at z=0) and centres the hips over the origin.
    Mixamo characters already face Blender -Y, the direction every model in Camp Z faces;
  * drops the 2-frame "mixamo.com" bind-pose action: the shared animation library supplies the motion;
  * keeps the material, resizes its images for the browser build and exports with all bone influences.
    The FBX importer turns Mixamo's reflection factor into Metallic = 1 without a metallic map, which renders
    the whole character as chrome; such constant, map-less metallic is reset to 0 and reported.
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
TPOSE = "tpose" in ARGS
ARGS = [a for a in ARGS if a != "tpose"]
SRC, MODEL = ARGS[0], ARGS[1]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "staff" if MODEL.startswith("staff_") else "models", MODEL + ".glb")
# Heights of the procedural heroes these characters replace, so camera, muzzle and HUD offsets still fit.
HEIGHTS = {"engineer": 1.828, "ranger": 1.805, "doctor": 1.79, "heavy": 1.9, "woman_heavy": 1.8, "woman_ranger": 1.72, "woman_doctor": 1.7, "woman_engineer": 1.74, "medic": 1.79, "scout": 1.76, "zombie": 1.74}
HEIGHT = float(ARGS[2]) if len(ARGS) > 2 and float(ARGS[2]) > 0 else HEIGHTS.get(MODEL, 1.8)
TEX = int(ARGS[3]) if len(ARGS) > 3 else 2048
TRIS = int(ARGS[4]) if len(ARGS) > 4 else 0

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=SRC)

rigs = [o for o in bpy.data.objects if o.type == "ARMATURE"]
assert len(rigs) == 1, "expected one armature, found %d" % len(rigs)
rig = rigs[0]
meshes = [o for o in bpy.data.objects if o.type == "MESH" and o.find_armature() == rig]
assert meshes, "no skinned mesh"
assert rig.data.bones.get("mixamorig:Hips"), "not a Mixamo skeleton"
for o in list(bpy.data.objects):
    if o is not rig and o not in meshes:
        bpy.data.objects.remove(o)
for action in list(bpy.data.actions):
    bpy.data.actions.remove(action)
rig.animation_data_clear()
rig.data.pose_position = "REST"
rig.name = MODEL
rig.data.name = MODEL + "_rig"
for i, m in enumerate(meshes):
    m.name = MODEL + "_mesh" if len(meshes) == 1 else "%s_mesh_%d" % (MODEL, i)

def world_box():
    pts = [m.matrix_world @ Vector(c) for m in meshes for c in m.bound_box]
    return Vector([min(p[i] for p in pts) for i in range(3)]), Vector([max(p[i] for p in pts) for i in range(3)])

def apply_all():
    bpy.ops.object.select_all(action="DESELECT")
    for o in [rig] + meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

apply_all()                       # FBX: 0.01 scale and +90 deg X live on the armature object
low, high = world_box()
scale = HEIGHT / (high.z - low.z)
hips = rig.matrix_world @ rig.data.bones["mixamorig:Hips"].head_local
rig.matrix_world = Matrix.Translation((-hips.x * scale, -hips.y * scale, -low.z * scale)) @ Matrix.Scale(scale, 4)
apply_all()
low, high = world_box()

def arm_angles():
    out = []
    for side in ("Left", "Right"):
        b = rig.data.bones["mixamorig:%sArm" % side]
        d = (b.tail_local - b.head_local).normalized()
        out.append(math.degrees(math.asin(max(-1.0, min(1.0, -d.z)))))
    return out

def to_tpose():
    """A-pose -> T-pose: rotate each arm bone about its head onto the horizontal side axis, then apply as rest."""
    for m in meshes:
        assert not (m.data.shape_keys and len(m.data.shape_keys.key_blocks) > 1), "shape keys block baking"
    before = arm_angles()
    rig.data.pose_position = "POSE"
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    for side, sign in (("Left", 1.0), ("Right", -1.0)):
        for part in ("Arm", "ForeArm", "Hand"):
            bpy.context.view_layer.update()
            pb = rig.pose.bones["mixamorig:%s%s" % (side, part)]
            current = (pb.tail - pb.head).normalized()       # armature space == world (transforms applied)
            turn = current.rotation_difference(Vector((sign, 0.0, 0.0))).to_matrix().to_4x4()
            pivot = pb.head.copy()
            pb.matrix = Matrix.Translation(pivot) @ turn @ Matrix.Translation(-pivot) @ pb.matrix
    bpy.context.view_layer.update()
    bpy.ops.object.mode_set(mode="OBJECT")
    for m in meshes:                                          # bake the posed shape into the mesh ...
        mods = [md for md in m.modifiers if md.type == "ARMATURE"]
        assert mods, "%s has no armature modifier" % m.name
        bpy.ops.object.select_all(action="DESELECT")
        m.select_set(True)
        bpy.context.view_layer.objects.active = m
        name = mods[0].name
        bpy.ops.object.modifier_apply(modifier=name)
        fresh = m.modifiers.new(name, "ARMATURE")             # ... and skin it again with the same weights
        fresh.object = rig
        bpy.ops.object.modifier_move_to_index(modifier=name, index=0)
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)               # ... then the pose becomes the rest pose
    bpy.ops.object.mode_set(mode="OBJECT")
    rig.data.pose_position = "REST"
    after = arm_angles()
    notes.append("A-pose -> T-pose: arms %.1f/%.1f -> %.1f/%.1f deg below horizontal" % (before[0], before[1], after[0], after[1]))

notes = []
if TPOSE:
    to_tpose()
    low, high = world_box()

# Facing check: toes must point to -Y (the game's forward axis for models).
toe = rig.data.bones.get("mixamorig:LeftToe_End") or rig.data.bones["mixamorig:LeftFoot"]
heel = rig.data.bones["mixamorig:LeftFoot"].head_local
facing = toe.tail_local.y - heel.y
assert facing < 0, "character faces +Y, expected -Y"

materials = {s.material for m in meshes for s in m.material_slots if s.material}
for mat in materials:
    if not mat.use_nodes:
        continue
    for node in mat.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            metallic = node.inputs["Metallic"]
            if not metallic.is_linked and metallic.default_value > 0.5:
                notes.append("%s: map-less Metallic %.2f -> 0" % (mat.name, metallic.default_value))
                metallic.default_value = 0.0
        if node.type == "NORMAL_MAP" and not node.inputs["Color"].is_linked:
            for link in list(node.outputs["Normal"].links):     # empty normal-map node: nothing to export
                mat.node_tree.links.remove(link)
# Resize, then write a real JPEG (opaque maps) or PNG (maps with alpha) and point the material at it, so the
# GLB carries a compact file whose bytes match its MIME type.
import tempfile, struct

def strip_jpeg_metadata(path):
    """Godot 4.7 refuses Blender's JPEGs because of their EXIF/ICC/comment segments; pixels are untouched."""
    data = open(path, "rb").read()
    out, i = bytearray(data[:2]), 2
    while i + 4 <= len(data):
        marker = data[i + 1]
        length = struct.unpack(">H", data[i + 2:i + 4])[0]
        if marker == 0xDA:               # start of scan: the rest is image data
            out += data[i:]
            break
        if marker not in (0xE1, 0xE2, 0xFE):
            out += data[i:i + 2 + length]
        i += 2 + length
    open(path, "wb").write(out)

scene = bpy.context.scene
work = tempfile.mkdtemp(prefix="mixamo_tex_")
for img in list(bpy.data.images):
    if img.size[0] == 0:
        continue
    longest = max(img.size[0], img.size[1])
    if longest > TEX:
        img.scale(max(1, img.size[0] * TEX // longest), max(1, img.size[1] * TEX // longest))
        notes.append("%s: %d -> %d px" % (img.name, longest, TEX))
    opaque = img.alpha_mode == "NONE" or img.depth in (8, 24)
    if not opaque:
        rgba = np.empty(len(img.pixels), dtype=np.float32)
        img.pixels.foreach_get(rgba)
        opaque = float(rgba[3::4].min()) > 0.999
    scene.render.image_settings.file_format = "JPEG" if opaque else "PNG"
    scene.render.image_settings.color_mode = "RGB" if opaque else "RGBA"
    scene.render.image_settings.quality = 92
    path = os.path.join(work, bpy.path.clean_name(img.name) + (".jpg" if opaque else ".png"))
    img.save_render(path, scene=scene)
    if opaque:
        strip_jpeg_metadata(path)
    fresh = bpy.data.images.load(path)
    fresh.colorspace_settings.name = img.colorspace_settings.name
    fresh.pack()
    fresh.name = img.name
    img.user_remap(fresh)
    bpy.data.images.remove(img)

if TRIS:
    for m in meshes:
        faces = sum(len(p.vertices) - 2 for p in m.data.polygons)
        if faces <= TRIS:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        m.select_set(True)
        bpy.context.view_layer.objects.active = m
        dec = m.modifiers.new("Decimate", "DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = TRIS / faces
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_move_to_index(modifier=dec.name, index=0)
        bpy.ops.object.modifier_apply(modifier=dec.name)
        notes.append("%s: %d -> %d triangles" % (m.name, faces, sum(len(p.vertices) - 2 for p in m.data.polygons)))

# Godot skins with at most 8 influences per vertex; crowds get 4 (cheaper skinning). Weights are renormalised.
LIMIT = 4 if TRIS else 8
for m in meshes:
    if max(len([g for g in v.groups if g.weight > 1e-4]) for v in m.data.vertices) > LIMIT:
        bpy.ops.object.select_all(action="DESELECT")
        m.select_set(True)
        bpy.context.view_layer.objects.active = m
        bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=LIMIT)
        bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
        notes.append("%s: bone influences limited to %d per vertex" % (m.name, LIMIT))

weights = max(len([g for g in v.groups if g.weight > 1e-4]) for m in meshes for v in m.data.vertices)
tris = sum(len(p.vertices) - 2 for m in meshes for p in m.data.polygons)

bpy.ops.object.select_all(action="DESELECT")
for o in [rig] + meshes:
    o.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=OUT,
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_apply=False,
    export_skins=True,
    export_all_influences=True,     # keep every weight (Mixamo uses up to 8); Godot reads 8 influences
    export_animations=False,
    export_morph=False,
    export_image_format="AUTO",     # keeps the JPEG/PNG files written above
    export_texcoords=True,
    export_normals=True,
    export_tangents=False,          # Godot generates tangents on import (meshes/ensure_tangents)
)
print("MIXAMO_CHARACTER %s height=%.3f tris=%d bones=%d max_weights=%d materials=%d -> %s" % (
    MODEL, high.z - low.z, tris, len(rig.data.bones), weights, len(materials), OUT))
for note in notes:
    print("  note:", note)
