"""Turn a high-poly textured character GLB into the game's ranger model.

blender --background --python tools/import_ranger_skin.py -- <source.glb> [preview_dir]

Steps: decimate to a web-friendly triangle count, scale to the old ranger's height (1.805 m), stand it at
the origin facing -Y, bend the A-pose arms forward onto the weapon grip the game uses, add the same bones
the procedural ranger had (Body, Leg_L, Leg_R, Support), shrink the textures and export
assets/models/ranger.glb. world.gd keeps the GLB's own material for this model.
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Vector, Quaternion

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC = ARGS[0]
PREVIEW = ARGS[1] if len(ARGS) > 1 else None
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", "ranger.glb")
TRIS = 32000
HEIGHT = 1.805
TEX = 1024


def sstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
for o in bpy.data.objects:
    o.select_set(o.type == "MESH")
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
obj = bpy.context.view_layer.objects.active
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for o in list(bpy.data.objects):
    if o is not obj:
        bpy.data.objects.remove(o)
obj.name = "ranger_mesh"

import bmesh

# glTF splits vertices along UV seams; weld them so the decimator sees one surface and does not fold
# triangles at the seams (folded triangles render as dark specks). UVs live on loops and survive.
if obj.data.has_custom_normals:
    with bpy.context.temp_override(object=obj, active_object=obj):
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
bm = bmesh.new()
bm.from_mesh(obj.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bm.to_mesh(obj.data)
bm.free()

faces = sum(len(p.vertices) - 2 for p in obj.data.polygons)
if faces > TRIS:
    dec = obj.modifiers.new("Decimate", "DECIMATE")
    dec.ratio = TRIS / faces
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=dec.name)

# drop slivers and triangles folded back against their neighbours, then rebuild smooth normals
bm = bmesh.new()
bm.from_mesh(obj.data)
bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
bm.normal_update()
folded = [f for f in bm.faces
          if (ns := [g.normal for e in f.edges for g in e.link_faces if g is not f])
          and sum(f.normal.dot(n) for n in ns) / len(ns) < -0.3]
bmesh.ops.delete(bm, geom=folded, context="FACES")
holes = bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=8)
bmesh.ops.triangulate(bm, faces=holes["faces"])
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
for f in bm.faces:
    f.smooth = True
bm.to_mesh(obj.data)
bm.free()
print("triangles", faces, "->", sum(len(p.vertices) - 2 for p in obj.data.polygons), "folded removed", len(folded))

me = obj.data
co = np.empty(len(me.vertices) * 3)
me.vertices.foreach_get("co", co)
co = co.reshape(-1, 3)
lo, hi = co.min(0), co.max(0)
k = HEIGHT / (hi[2] - lo[2])
co -= np.array([(lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]])
co *= k

# ---- arm pose: source joints measured on the A-pose model (unscaled metres, x of the +X arm)
J = {"S": (0.119, 0.01, 0.917), "E": (0.205, 0.02, 0.76), "W": (0.262, -0.015, 0.63), "H": (0.284, -0.042, 0.49)}
PALM = 0.045  # wrist to palm centre along the forearm
# targets: palm centres of the old procedural ranger, around the weapon the game attaches
TARGET = {1: Vector((0.234, -0.409, 1.200)), -1: Vector((0.125, -0.463, 1.205))}
x, y, z = co[:, 0], co[:, 1], co[:, 2]
support = np.zeros(len(co))
for s in (1, -1):
    S, E, W = (Vector((p[0] * s * k, p[1] * k, p[2] * k)) for p in (J["S"], J["E"], J["W"]))
    l1 = (E - S).length
    l2 = (W - E).length + PALM * k
    H = Vector((J["H"][0] * s * k, J["H"][1] * k, J["H"][2] * k))
    near = np.zeros(len(co))
    for a0, a1, r0, r1 in ((S, E, 0.105, 0.08), (E, W, 0.08, 0.06), (W, H, 0.095, 0.07)):
        a0n, dvec = np.array(a0), np.array(a1 - a0)
        tt = np.clip(((co - a0n) @ dvec) / dvec.dot(dvec), 0, 1)
        dd = np.linalg.norm(co - (a0n + tt[:, None] * dvec), axis=1)
        near = np.maximum(near, sstep(r0 * k, r1 * k, dd))
    arm = sstep(0.112 * k, 0.135 * k, x * s) * near
    seg = np.array(E - S)
    t = ((co - np.array(S)) @ seg) / seg.dot(seg)
    fore = arm * sstep(0.8, 1.05, t)
    # two-bone IK for the new elbow
    tgt = TARGET[s]
    d = tgt - S
    dist = min(d.length, (l1 + l2) * 0.985)
    dn = d.normalized()
    a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    h = math.sqrt(max(0.0, l1 * l1 - a * a))
    pole = Vector((0.7 * s, 0.0, -1.0))
    pole = (pole - dn * pole.dot(dn)).normalized()
    E2 = S + dn * a + pole * h
    P2 = S + dn * dist
    r1 = (E - S).normalized().rotation_difference((E2 - S).normalized())
    m1 = np.array(r1.to_matrix())
    rel = co - np.array(S)
    co = co + arm[:, None] * (rel @ m1.T - rel)
    fdir = r1 @ (W - E).normalized()
    r2 = fdir.rotation_difference((P2 - E2).normalized())
    m2 = np.array(r2.to_matrix())
    rel = co - np.array(E2)
    co = co + fore[:, None] * (rel @ m2.T - rel)
    if s < 0:
        support = arm
    x, y, z = co[:, 0], co[:, 1], co[:, 2]
me.vertices.foreach_set("co", co.ravel())
me.update()

# ---- skeleton matching the procedural ranger
hip_z = 0.57 * k
legs = sstep(hip_z + 0.03, hip_z - 0.09, co[:, 2]) * (1 - support)
left = sstep(0.02, -0.02, co[:, 0])  # Leg_L sits on -X like the old model
w_leg_l = legs * left
w_leg_r = legs * (1 - left)
w_support = support * (1 - legs)
w_body = np.clip(1 - w_leg_l - w_leg_r - w_support, 0, 1)

arm_data = bpy.data.armatures.new("ranger_bones")
rig = bpy.data.objects.new("ranger", arm_data)
bpy.context.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
body = arm_data.edit_bones.new("Body")
body.head, body.tail = (0, 0, 0), (0, 0, 1)
heads = {"Leg_L": (-0.085, 0.0, hip_z), "Leg_R": (0.085, 0.0, hip_z), "Support": (0.0, 0.0, 1.20)}
for name, head in heads.items():
    b = arm_data.edit_bones.new(name)
    b.head = head
    b.tail = (head[0], head[1], head[2] + 0.24)
    b.parent = body
bpy.ops.object.mode_set(mode="OBJECT")
for name, w in (("Body", w_body), ("Leg_L", w_leg_l), ("Leg_R", w_leg_r), ("Support", w_support)):
    g = obj.vertex_groups.new(name=name)
    for val in np.unique(np.round(w, 3)):
        if val <= 0:
            continue
        idx = np.nonzero(np.round(w, 3) == val)[0].tolist()
        g.add(idx, float(val), "REPLACE")
obj.parent = rig
mod = obj.modifiers.new("Camp Z skeleton", "ARMATURE")
mod.object = rig

# ---- textures
for img in bpy.data.images:
    if img.size[0] > TEX:
        size = TEX // 2 if "metallic" in img.name or "rough" in img.name else TEX
        img.scale(size, size)

if PREVIEW:
    sc = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.1
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sc.collection.objects.link(sun)
    sun.rotation_euler = (0.8, 0.2, -0.5)
    sun.data.energy = 3
    sc.world = bpy.data.worlds.new("w")
    sc.world.color = (0.5, 0.5, 0.5)
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = 600, 640
    sc.eevee.taa_render_samples = 8
    gun = bpy.data.objects.new("gun_marker", None)
    for nm, loc, rot in (("front", (0, -5, 0.95), (math.pi / 2, 0, 0)), ("side", (5, 0, 0.95), (math.pi / 2, 0, math.pi / 2)),
                         ("three", (3.5, -3.5, 1.6), (1.35, 0, math.pi / 4))):
        cam.location, cam.rotation_euler = loc, rot
        sc.render.filepath = os.path.join(PREVIEW, f"skin_{nm}.png")
        bpy.ops.render.render(write_still=True)

bpy.ops.object.select_all(action="DESELECT")
rig.select_set(True)
obj.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_cameras=False,
                          export_lights=False, export_image_format="JPEG", export_jpeg_quality=85,
                          export_animations=False)


def strip_jpeg_icc(path):
    """Godot's JPEG loader rejects Blender's embedded ICC (APP2) segment: drop it from every image."""
    import json, struct
    data = open(path, "rb").read()
    jlen = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + jlen])
    blob = data[20 + jlen + 8:]
    images = {im["bufferView"] for im in gltf.get("images", []) if im.get("mimeType") == "image/jpeg"}
    out = bytearray()
    for i, view in enumerate(gltf["bufferViews"]):
        chunk = blob[view.get("byteOffset", 0):view.get("byteOffset", 0) + view["byteLength"]]
        if i in images:
            p, keep = 2, bytearray(chunk[:2])
            while p < len(chunk) and chunk[p] == 0xFF and chunk[p + 1] != 0xDA:
                seg_len = struct.unpack(">H", chunk[p + 2:p + 4])[0]
                if chunk[p + 1] != 0xE2:
                    keep += chunk[p:p + 2 + seg_len]
                p += 2 + seg_len
            chunk = bytes(keep + chunk[p:])
        while len(out) % 4:
            out.append(0)
        view["byteOffset"] = len(out)
        view["byteLength"] = len(chunk)
        out += chunk
    while len(out) % 4:
        out.append(0)
    gltf["buffers"][0]["byteLength"] = len(out)
    js = json.dumps(gltf, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    total = 12 + 8 + len(js) + 8 + len(out)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(out), 0x004E4942) + bytes(out))


strip_jpeg_icc(OUT)
print("SKIN DONE", OUT, os.path.getsize(OUT) // 1024, "KB")
