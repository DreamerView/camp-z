"""Rig an unrigged four-legged model with the skeleton and clips of an animated quadruped asset.

blender --background --python tools/import_quadruped.py -- <animated.glb> <model.glb> <model_id> [height_m] [texture_px] [triangles] [yaw_deg]

  animated.glb  the animated asset: one armature, its skinned mesh and its actions (e.g. the Labrador
                asset's Labrador_AllAnimations.glb: 47 bones, 19 clips)
  model.glb     the static model to animate (no skeleton), standing on four legs
  model_id      output assets/models/<model_id>.glb
  height_m      height of the finished model, ground to the top (default: as the model comes)
  texture_px    longest side of the exported textures (default 1024)
  triangles     triangle budget of the model (default 8000)
  yaw_deg       turn applied to the model so its head points to Blender -Y like the asset (default -90:
                a model looking along +X)

No new skeleton and no new animation are made: the asset's own armature and actions are used.
  1. Fit: the asset is scaled uniformly and moved so its four paw bones stand on the model's four paws
     (scale = mean of the paw-to-paw length ratio and the shoulder-height ratio).
  2. The tail chain is laid along the model's tail (its centre line, found from the tail's cross-sections),
     the joints spaced evenly; bone rolls are kept. Other bones keep their place.
  3. The model gets the armature with automatic (heat) weights; any vertex the heat solver leaves without a
     weight takes the weights of the nearest weighted vertex. 4 influences per vertex, normalised.
  4. Everything is scaled to height_m and applied; bone location keys are scaled with it, so the clips
     keep their motion. The asset's mesh and its additive pose sheets (Look, Turn) are dropped.
  5. Textures are resized and written as metadata-free JPEG (Godot 4.7 rejects Blender's EXIF JPEGs);
     the GLB is exported with every remaining action as an animation.
Prints the in-place ground speed of the locomotion clips at the final scale (QUADRUPED_SPEED lines), measured
from the paws during stance, for the AnimationProfile.
"""
import bpy, os, sys, math, struct, tempfile
import numpy as np
from mathutils import Vector, Matrix, kdtree

ARGS = sys.argv[sys.argv.index("--") + 1:]
ANIMATED, SOURCE, MODEL = ARGS[0], ARGS[1], ARGS[2]
HEIGHT = float(ARGS[3]) if len(ARGS) > 3 and float(ARGS[3]) > 0 else 0.0
TEX = int(ARGS[4]) if len(ARGS) > 4 else 1024
TRIS = int(ARGS[5]) if len(ARGS) > 5 else 8000
YAW = float(ARGS[6]) if len(ARGS) > 6 else -90.0
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", MODEL + ".glb")
PAWS = ["frontpaw.L", "frontpaw.R", "hindpaw.L", "hindpaw.R"]
DROP_ACTIONS = {"Look", "Turn"}          # additive pose sheets, not clips
notes = []

def select_only(objs, active):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active

def action_fcurves(action):
    """F-curves of an action, slotted (Blender 4.4+) or legacy."""
    if hasattr(action, "layers") and action.layers:
        return [fc for layer in action.layers for strip in layer.strips for bag in strip.channelbags for fc in bag.fcurves]
    return list(getattr(action, "fcurves", []))

# --- the animated asset -------------------------------------------------------------------------------
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=ANIMATED)
rig = [o for o in bpy.data.objects if o.type == "ARMATURE"][0]
donor = [o for o in bpy.data.objects if o.type == "MESH" and o.find_armature() == rig]
for o in list(bpy.data.objects):
    if o is not rig and o not in donor:
        bpy.data.objects.remove(o)
for name in DROP_ACTIONS:
    if bpy.data.actions.get(name):
        bpy.data.actions.remove(bpy.data.actions[name])
actions = list(bpy.data.actions)
for a in actions:
    a.use_fake_user = True
if rig.animation_data:
    rig.animation_data.action = None
for pb in rig.pose.bones:
    pb.matrix_basis = Matrix.Identity(4)
for p in PAWS:
    assert rig.data.bones.get(p), "the asset has no %s bone" % p

# --- the model to animate ------------------------------------------------------------------------------
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=SOURCE)
parts = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
for o in [o for o in bpy.data.objects if o not in before and o.type != "MESH"]:
    bpy.data.objects.remove(o)
select_only(parts, parts[0])
if len(parts) > 1:
    bpy.ops.object.join()
body = bpy.context.view_layer.objects.active
body.name = MODEL + "_mesh"
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
body.matrix_world = Matrix.Rotation(math.radians(YAW), 4, "Z") @ body.matrix_world
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
faces = sum(len(p.vertices) - 2 for p in body.data.polygons)
if TRIS and faces > TRIS:                 # decimate first: heat weighting is faster and steadier on fewer verts
    dec = body.modifiers.new("Decimate", "DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = TRIS / faces
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=dec.name)
    notes.append("%s: %d -> %d triangles" % (body.name, faces, sum(len(p.vertices) - 2 for p in body.data.polygons)))
V = np.array([v.co for v in body.data.vertices])
body.location.z -= V[:, 2].min()
bpy.ops.object.transform_apply(location=True)
V = np.array([v.co for v in body.data.vertices])

# --- 1. fit the asset onto the model ---------------------------------------------------------------------
bpy.context.view_layer.update()
low = V[V[:, 2] < 0.03 * V[:, 2].max()]
cy, cx = low[:, 1].mean(), low[:, 0].mean()
front, left = low[:, 1] < cy, low[:, 0] > cx
model_paws = {"frontpaw.L": low[front & left].mean(0), "frontpaw.R": low[front & ~left].mean(0),
              "hindpaw.L": low[~front & left].mean(0), "hindpaw.R": low[~front & ~left].mean(0)}
asset_paws = {p: np.array(rig.matrix_world @ rig.data.bones[p].head_local) for p in PAWS}
mf = (model_paws["frontpaw.L"] + model_paws["frontpaw.R"]) / 2
mh = (model_paws["hindpaw.L"] + model_paws["hindpaw.R"]) / 2
af = (asset_paws["frontpaw.L"] + asset_paws["frontpaw.R"]) / 2
ah = (asset_paws["hindpaw.L"] + asset_paws["hindpaw.R"]) / 2
D = np.array([m.matrix_world @ v.co for m in donor for v in m.data.vertices])

def back_height(points, y):
    band = points[np.abs(points[:, 1] - y) < 0.03 * (points[:, 1].max() - points[:, 1].min())]
    return band[:, 2].max()

s_len = np.linalg.norm((mf - mh)[:2]) / np.linalg.norm((af - ah)[:2])
s_height = back_height(V, mf[1]) / back_height(D, af[1])
fit = (s_len + s_height) / 2
mc, ac = (mf + mh) / 2, (af + ah) / 2
rig.matrix_world = Matrix.Translation((mc[0] - ac[0] * fit, mc[1] - ac[1] * fit, 0.0)) @ Matrix.Scale(fit, 4) @ rig.matrix_world
notes.append("fit: paw length x%.3f, shoulder height x%.3f -> x%.4f" % (s_len, s_height, fit))

# Final size: model and fitted asset together, then everything applied. Bone location keys are in bone space,
# so they scale with the rig.
final = HEIGHT / V[:, 2].max() if HEIGHT else 1.0
for o in [rig, body] + donor:
    o.matrix_world = Matrix.Scale(final, 4) @ o.matrix_world
bpy.context.view_layer.update()
key_scale = rig.matrix_world.to_scale().x
select_only([rig, body] + donor, rig)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for a in actions:
    for fc in action_fcurves(a):
        if fc.data_path.endswith(".location"):
            for kp in fc.keyframe_points:
                kp.co[1] *= key_scale
                kp.handle_left[1] *= key_scale
                kp.handle_right[1] *= key_scale
V = np.array([v.co for v in body.data.vertices])

# --- 2. lay the tail chain along the model's tail ---------------------------------------------------------
tail_bones = [b.name for b in rig.data.bones if b.name.startswith("tail")]
tail_bones.sort()
if tail_bones:
    base = Vector(rig.data.bones[tail_bones[0]].head_local)
    width = V[:, 0].max() - V[:, 0].min()
    middle = np.abs(V[:, 0] - base.x) < 0.2 * width
    tip = V[middle][np.argmax(V[middle][:, 1])]
    start = base.y + 0.35 * (tip[1] - base.y)
    line = [np.array(base)]
    for y in np.linspace(start, tip[1] - 0.02 * (tip[1] - base.y), 12):
        ring = V[middle & (np.abs(V[:, 1] - y) < 0.03 * (tip[1] - base.y))]
        if len(ring):
            line.append(np.array([base.x, y, np.median(ring[:, 2])]))
    line.append(np.array([base.x, tip[1], tip[2]]))
    line = np.array(line)
    seg = np.linalg.norm(np.diff(line, axis=0), axis=1)
    arc = np.concatenate([[0], np.cumsum(seg)])
    joints = [line[0]]
    for k in range(1, len(tail_bones) + 1):
        t = arc[-1] * k / len(tail_bones)
        i = min(np.searchsorted(arc, t) - 1, len(seg) - 1)
        f = (t - arc[i]) / max(seg[i], 1e-6)
        joints.append(line[i] + (line[i + 1] - line[i]) * f)
    select_only([rig], rig)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = rig.data.edit_bones
    for k, name in enumerate(tail_bones):
        bone = eb[name]
        z_axis = bone.z_axis.copy()
        bone.use_connect = False
        bone.head = Vector(joints[k])
        bone.tail = Vector(joints[k + 1])
        bone.align_roll(z_axis)
    for k, name in enumerate(tail_bones[1:]):
        eb[name].use_connect = True
    bpy.ops.object.mode_set(mode="OBJECT")
    notes.append("tail: %d bones laid along %.3f m of tail" % (len(tail_bones), arc[-1]))

# --- 3. weights -----------------------------------------------------------------------------------------
# Heat weighting needs a closed surface; generated models rarely are. The weights are solved on a watertight
# voxel copy of the model and transferred onto the model by nearest surface (interpolated).
for o in donor:
    bpy.data.objects.remove(o)
select_only([body], body)
bpy.ops.object.duplicate()
proxy = bpy.context.view_layer.objects.active
proxy.name = MODEL + "_proxy"
proxy.data.materials.clear()
size = max(proxy.dimensions)
remesh = proxy.modifiers.new("Remesh", "REMESH")
remesh.mode = "VOXEL"
remesh.voxel_size = size / 140.0
bpy.ops.object.modifier_apply(modifier=remesh.name)
select_only([proxy, rig], rig)
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
empty = sum(1 for v in proxy.data.vertices if not any(g.weight > 1e-4 for g in v.groups))
if empty:
    notes.append("heat weighting left %d of %d proxy vertices empty" % (empty, len(proxy.data.vertices)))
select_only([body], body)
transfer = body.modifiers.new("Weights", "DATA_TRANSFER")
transfer.object = proxy
transfer.use_vert_data = True
transfer.data_types_verts = {"VGROUP_WEIGHTS"}
transfer.vert_mapping = "POLYINTERP_NEAREST"
bpy.ops.object.datalayout_transfer(modifier=transfer.name)
bpy.ops.object.modifier_apply(modifier=transfer.name)
bpy.data.objects.remove(proxy)
select_only([body, rig], rig)
bpy.ops.object.parent_set(type="ARMATURE_NAME")      # armature modifier, keeps the transferred groups
weighted = [any(g.weight > 1e-4 for g in v.groups) for v in body.data.vertices]
missing = weighted.count(False)
if missing and weighted.count(True):
    tree = kdtree.KDTree(weighted.count(True))
    for v, ok in zip(body.data.vertices, weighted):
        if ok:
            tree.insert(v.co, v.index)
    tree.balance()
    groups = body.vertex_groups
    for v, ok in zip(body.data.vertices, weighted):
        if not ok:
            _, near, _ = tree.find(v.co)
            for g in body.data.vertices[near].groups:
                groups[g.group].add([v.index], g.weight, "REPLACE")
    notes.append("%d vertices without weights copy their nearest neighbour" % missing)
select_only([body], body)
bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)

# --- 4. locomotion speeds at the final scale ---------------------------------------------------------------
rig.name = MODEL
rig.data.name = MODEL + "_rig"
if not rig.animation_data:
    rig.animation_data_create()
scene = bpy.context.scene
for clip in ("Walk", "Trot", "Gallop", "Sniff"):
    action = bpy.data.actions.get(clip)
    if action is None:
        continue
    rig.animation_data.action = action
    if hasattr(rig.animation_data, "action_slot") and action.slots:
        rig.animation_data.action_slot = action.slots[0]
    first, last = int(action.frame_range[0]), int(action.frame_range[1])
    fps = scene.render.fps / scene.render.fps_base
    speeds = []
    for paw in PAWS:
        track = []
        for frame in range(first, last + 1):
            scene.frame_set(frame)
            track.append(np.array(rig.matrix_world @ rig.pose.bones[paw].head))
        track = np.array(track)
        ground = track[:, 2] < track[:, 2].min() + 0.15 * (track[:, 2].max() - track[:, 2].min()) + 1e-4
        vy = np.diff(track[:, 1]) * fps
        stance = vy[ground[:-1] & ground[1:]]
        if len(stance):
            speeds.append(np.median(np.abs(stance)))
    print("QUADRUPED_SPEED %s %.3f m/s" % (clip, float(np.median(speeds)) if speeds else 0.0))
rig.animation_data.action = None
for pb in rig.pose.bones:
    pb.matrix_basis = Matrix.Identity(4)
scene.frame_set(0)

# --- 5. materials, textures, export ------------------------------------------------------------------------
materials = {s.material for s in body.material_slots if s.material}
for mat in materials:
    if not mat.use_nodes:
        continue
    for node in mat.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            metallic = node.inputs["Metallic"]
            if not metallic.is_linked and metallic.default_value > 0.5:
                metallic.default_value = 0.0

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

used = {n.image for m in materials if m.use_nodes for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image}
work = tempfile.mkdtemp(prefix="quadruped_tex_")
for img in list(bpy.data.images):
    if img not in used:
        bpy.data.images.remove(img)
        continue
    longest = max(img.size[0], img.size[1])
    if longest > TEX:
        img.scale(max(1, img.size[0] * TEX // longest), max(1, img.size[1] * TEX // longest))
        notes.append("%s: %d -> %d px" % (img.name, longest, TEX))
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

select_only([rig, body], rig)
bpy.ops.export_scene.gltf(
    filepath=OUT, export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
    export_skins=True, export_all_influences=False, export_morph=False,
    export_animations=True, export_animation_mode="ACTIONS", export_force_sampling=True,
    export_image_format="AUTO", export_texcoords=True, export_normals=True, export_tangents=False,
)
tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
print("QUADRUPED %s height=%.3f tris=%d bones=%d clips=%d -> %s" % (
    MODEL, max(v.co.z for v in body.data.vertices), tris, len(rig.data.bones), len(actions), OUT))
for note in notes:
    print("  note:", note)
