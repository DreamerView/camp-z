"""Turn a camp-level GLB into the game's level model plus its layout data (collision, spawns, fire).

blender --background --python tools/import_camp_level.py -- <source.glb> <level> [width_m] [triangles]

  source.glb  the supplied model (kept untouched in tools/camps; only an optimised copy goes into the game)
  level       1, 2, 3 ... -> assets/camp/level_<n>.glb and assets/camp/level_<n>.json
  width_m     metres the longest side of the model's ground plate spans in the game (default 9.2, the same
              for every level so all camps share one scale; pass it only for a level that is meant to be bigger)
  triangles   budget of the game's copy (default 50000): a denser source is collapsed down to it after the
              layout has been read off the full-detail mesh

What it does:
  * one uniform scale for every level (CAMP_WIDTH / reference plate of 0.835 units), the ground plate is
    centred on the origin and its walking surface lowered to y = 0, so levels swap in place;
  * casts a grid of rays down onto the model (CELL m apart) to get a top-view height map: cells whose surface
    rises more than BLOCK_HEIGHT above the floor are obstacles, merged into as few boxes as possible
    (the game's 2-D collision, the squad's path grid and the shot occlusion all use these boxes);
  * checks that the inside of the camp is connected to the outside for a hero-sized walker; if the walls are
    closed all round, the narrowest wall run on the south side (+Z, where the hero arrives) is opened as a gate
    and reported;
  * finds the camp fire by sampling the base-colour texture under each ray (bright orange) - the upgrade spot;
  * picks spawn points on open floor near the fire, apart from each other and clear of every obstacle;
  * a camp without a ground plate (props standing on bare ground): rays that miss count as ground, so the
    whole bounding rectangle is the camp's floor;
  * CAMP_FIRE="x,z" (environment, game metres) places the fire when the texture shows no embers;
  * shrinks the textures (base colour 2048 px, normal and metal/roughness 1024 px) for the browser build.
"""
import bpy, bmesh, json, math, os, sys
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, LEVEL = ARGS[0], int(ARGS[1])
CAMP_WIDTH = float(ARGS[2]) if len(ARGS) > 2 and float(ARGS[2]) > 0 else 9.2
TRIS = int(ARGS[3]) if len(ARGS) > 3 else 50000
REFERENCE_PLATE = 0.835          # plate size of the supplied models: every level gets the same scale
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "camp")
os.makedirs(OUT_DIR, exist_ok=True)
OUT_GLB = os.path.join(OUT_DIR, "level_%d.glb" % LEVEL)
OUT_JSON = os.path.join(OUT_DIR, "level_%d.json" % LEVEL)
CELL = 0.2                       # height-map resolution, m
BLOCK_HEIGHT = 0.45              # anything taller blocks walking
WALKER = 0.45                    # hero radius + a little: gap a walker needs
SPAWN_CLEAR = 0.75               # spawn point clearance from any obstacle or the plate edge
SPAWN_APART = 1.35
FIRE_KEEP_OUT = 1.25             # no spawn inside the fire ring
SPAWNS = 8
TEXTURES = {"normal": 1024, "metallic": 1024, "roughness": 1024}
BASE_TEXTURE = 2048

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
for o in list(bpy.data.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o)
bpy.ops.object.select_all(action="DESELECT")
for m in meshes:
    m.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
obj = bpy.context.view_layer.objects.active
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
obj.name = "camp_level_%d" % LEVEL
obj.data.name = obj.name

def box():
    pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    return Vector([min(p[i] for p in pts) for i in range(3)]), Vector([max(p[i] for p in pts) for i in range(3)])

low, high = box()
scale = CAMP_WIDTH / REFERENCE_PLATE
centre = (low + high) / 2
obj.location = (-centre.x * scale, -centre.y * scale, -low.z * scale)
obj.scale = (scale, scale, scale)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
low, high = box()

# --- height map -------------------------------------------------------------------------------------------
depsgraph = bpy.context.evaluated_depsgraph_get()
bm = bmesh.new()
bm.from_mesh(obj.data)
bm.faces.ensure_lookup_table()
uv_layer = bm.loops.layers.uv.active
tree = BVHTree.FromBMesh(bm)
nx = int(math.ceil((high.x - low.x) / CELL))
ny = int(math.ceil((high.y - low.y) / CELL))
heights = np.full((nx, ny), np.nan)
colors = np.zeros((nx, ny, 3))

material = obj.data.materials[0] if obj.data.materials else None
base_image = None
if material and material.use_nodes:
    for node in material.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED" and node.inputs["Base Color"].is_linked:
            source = node.inputs["Base Color"].links[0].from_node
            if source.type == "TEX_IMAGE":
                base_image = source.image
sample = None
if base_image is not None and base_image.size[0] > 0:
    small = base_image.copy()
    small.scale(256, 256)
    sample = np.array(small.pixels[:], dtype=np.float32).reshape(256, 256, 4)
    bpy.data.images.remove(small)

def colour_at(face_index, location):
    if sample is None or uv_layer is None:
        return (0.0, 0.0, 0.0)
    face = bm.faces[face_index]
    loops = face.loops
    a, b, c = (l.vert.co for l in loops[:3])
    ua, ub, uc = (l[uv_layer].uv for l in loops[:3])
    v0, v1, v2 = b - a, c - a, location - a
    d00, d01, d11 = v0.dot(v0), v0.dot(v1), v1.dot(v1)
    d20, d21 = v2.dot(v0), v2.dot(v1)
    den = d00 * d11 - d01 * d01
    if abs(den) < 1e-12:
        return (0.0, 0.0, 0.0)
    v = (d11 * d20 - d01 * d21) / den
    w = (d00 * d21 - d01 * d20) / den
    u = 1 - v - w
    uv = ua * u + ub * v + uc * w
    px = int((uv.x % 1.0) * 255)
    py = int((uv.y % 1.0) * 255)
    return tuple(sample[py, px, :3])

SUB = 3                          # rays per cell side: thin planks and posts must not slip between rays
for i in range(nx):
    for j in range(ny):
        for a in range(SUB):
            for b in range(SUB):
                x = low.x + (i + (a + 0.5) / SUB) * CELL
                y = low.y + (j + (b + 0.5) / SUB) * CELL
                hit = tree.ray_cast(Vector((x, y, high.z + 1.0)), Vector((0, 0, -1)))
                if hit[0] is None:
                    continue
                if np.isnan(heights[i, j]) or hit[0].z > heights[i, j]:
                    heights[i, j] = hit[0].z          # the cell is as tall as the tallest thing in it
                if a == SUB // 2 and b == SUB // 2:
                    colors[i, j] = colour_at(hit[2], hit[0])

if np.isnan(heights).mean() > 0.25:
    # no ground plate: the props stand on bare ground, so every ray that misses hits the ground
    heights = np.where(np.isnan(heights), low.z, heights)
    print("  note: no ground plate, the bare ground under the props is the camp's floor")
plate = ~np.isnan(heights)
values = heights[plate]
bins = np.round(values / 0.04)
floor_bin = np.bincount((bins - bins.min()).astype(int)).argmax() + bins.min()
floor = float(floor_bin * 0.04)
# lower the model so the floor of the camp is the game's ground (y = 0)
obj.location.z -= floor
bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
heights = heights - floor
low, high = box()

blocked = plate & (heights > BLOCK_HEIGHT)

def game_xy(i, j):
    """Cell centre in game coordinates: game x = Blender x, game z (2-D y) = -Blender y."""
    return (low.x + (i + 0.5) * CELL, -(low.y + (j + 0.5) * CELL))

# --- gate check: is the inside reachable from outside for a hero-sized walker? ------------------------------
reach = int(math.ceil(WALKER / CELL))

def dilate(mask, r):
    out = mask.copy()
    for di in range(-r, r + 1):
        for dj in range(-r, r + 1):
            if di * di + dj * dj > r * r:
                continue
            shifted = np.zeros_like(mask)
            si = slice(max(0, di), nx + min(0, di)); ti = slice(max(0, -di), nx + min(0, -di))
            sj = slice(max(0, dj), ny + min(0, dj)); tj = slice(max(0, -dj), ny + min(0, -dj))
            shifted[ti, tj] = mask[si, sj]
            out |= shifted
    return out

def reachable_from_outside(block):
    wall = dilate(block, reach)
    seen = np.zeros_like(block)
    stack = [(i, j) for i in range(nx) for j in (0, ny - 1)] + [(i, j) for i in (0, nx - 1) for j in range(ny)]
    stack = [(i, j) for i, j in stack if not wall[i, j]]
    for i, j in stack:
        seen[i, j] = True
    while stack:
        i, j = stack.pop()
        for a, b in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
            if 0 <= a < nx and 0 <= b < ny and not seen[a, b] and not wall[a, b]:
                seen[a, b] = True
                stack.append((a, b))
    return seen, wall

ci, cj = nx // 2, ny // 2
seen, wall = reachable_from_outside(blocked)
gate = None
if not seen[ci, cj]:
    # Open the south wall (+Z in game = -Y in Blender = low j) on the column band nearest the middle.
    width = int(math.ceil((2 * WALKER + 1.0) / CELL))
    best = None
    for start in range(1, nx - width - 1):
        band = slice(start, start + width)
        # only the wall itself: from the south rim inwards, the blocked rows up to the first open one
        rows = []
        j = 0
        while j < cj and not blocked[band, j].any():
            j += 1
        while j < cj and blocked[band, j].any():
            rows.append(j)
            j += 1
        if not rows:
            continue
        cost = len(rows) + abs(start + width / 2 - ci) * 0.15
        if best is None or cost < best[0]:
            best = (cost, start, rows)
    assert best is not None, "no south wall to open"
    _, start, rows = best
    for j in rows:
        blocked[start:start + width, j] = False
    # Cut the same opening out of the model, so the gate is seen where it can be walked through: faces above
    # ankle height whose centre lies in the opened band go (the floor under them stays).
    x_lo = low.x + start * CELL
    x_hi = low.x + (start + width) * CELL
    y_lo = low.y + min(rows) * CELL - 0.05
    y_hi = low.y + (max(rows) + 1) * CELL
    cut = bmesh.new()
    cut.from_mesh(obj.data)
    doomed = [f for f in cut.faces if x_lo <= f.calc_center_median().x <= x_hi
              and y_lo <= f.calc_center_median().y <= y_hi and f.calc_center_median().z > 0.12]
    bmesh.ops.delete(cut, geom=doomed, context="FACES")
    cut.to_mesh(obj.data)
    cut.free()
    print("  note: walls closed all round: opened a %.1f m gate in the south wall (%d faces cut)" % (width * CELL, len(doomed)))
    seen, wall = reachable_from_outside(blocked)
    gx0, _ = game_xy(start, 0)
    gx1, _ = game_xy(start + width - 1, 0)
    gate = [round((gx0 + gx1) / 2, 3), round((gx1 - gx0) + CELL, 3)]
    assert seen[ci, cj], "could not open a gate"

# --- obstacle boxes: greedy merge of blocked cells ---------------------------------------------------------
boxes = []
used = np.zeros_like(blocked)
for i in range(nx):
    for j in range(ny):
        if not blocked[i, j] or used[i, j]:
            continue
        w = 1
        while i + w < nx and blocked[i + w, j] and not used[i + w, j]:
            w += 1
        h = 1
        while j + h < ny and blocked[i:i + w, j + h].all() and not used[i:i + w, j + h].any():
            h += 1
        used[i:i + w, j:j + h] = True
        x0, z0 = game_xy(i, j)
        x1, z1 = game_xy(i + w - 1, j + h - 1)
        top = float(np.nanmax(heights[i:i + w, j:j + h]))
        boxes.append([round((x0 + x1) / 2, 3), round((z0 + z1) / 2, 3),
                      round((x1 - x0 + CELL) / 2, 3), round(abs(z1 - z0) / 2 + CELL / 2, 3), round(top, 2)])

# --- fire: bright orange texels under the rays -------------------------------------------------------------
r, g, b = colors[..., 0], colors[..., 1], colors[..., 2]
# embers and flames: warm (red well above blue, green in between), on low ground, not on the plate's rim
warmth = np.where(plate & (heights < BLOCK_HEIGHT) & (g < 0.82 * r) & (b < 0.65 * r), r - b, 0.0)
margin = int(1.0 / CELL)
warmth[:margin, :] = 0; warmth[-margin:, :] = 0; warmth[:, :margin] = 0; warmth[:, -margin:] = 0
ti, tj = np.unravel_index(np.argmax(warmth), warmth.shape)
if warmth[ti, tj] > 0.2:
    near = np.zeros_like(plate)
    span = int(1.0 / CELL)
    near[max(0, ti - span):ti + span + 1, max(0, tj - span):tj + span + 1] = True
    ii, jj = np.nonzero(near & (warmth > warmth[ti, tj] - 0.09))
    fx, fz = game_xy(float(ii.mean()), float(jj.mean()))
else:
    fx, fz = game_xy((nx - 1) / 2.0, (ny - 1) / 2.0)
    print("  note: no fire found, using the middle of the plate")
if os.environ.get("CAMP_FIRE"):
    # a fire pit of grey stones and ash has no orange to find: CAMP_FIRE="x,z" (game metres) places it
    fx, fz = (float(v) for v in os.environ["CAMP_FIRE"].split(","))
    print("  note: fire placed by CAMP_FIRE at %.2f, %.2f" % (fx, fz))
fire = [round(fx, 3), round(fz, 3)]

# --- spawn points ------------------------------------------------------------------------------------------
clear_cells = int(math.ceil(SPAWN_CLEAR / CELL))
unsafe = dilate(blocked | ~plate, clear_cells)
interior_seen = seen & ~unsafe
candidates = []
for i in range(nx):
    for j in range(ny):
        if not interior_seen[i, j]:
            continue
        x, z = game_xy(i, j)
        d = math.hypot(x - fire[0], z - fire[1])
        if d < FIRE_KEEP_OUT:
            continue
        candidates.append((d, x, z))
candidates.sort()
spawns = []
for d, x, z in candidates:
    if all(math.hypot(x - sx, z - sz) >= SPAWN_APART for sx, sz in spawns):
        spawns.append((round(x, 3), round(z, 3)))
    if len(spawns) == SPAWNS:
        break
assert len(spawns) >= 4, "only %d spawn points fit inside level %d" % (len(spawns), LEVEL)

# plate footprint in game coordinates (x, z of the min corner, size)
footprint = [round(low.x, 3), round(-high.y, 3), round(high.x - low.x, 3), round(high.y - low.y, 3)]

# --- textures ----------------------------------------------------------------------------------------------
# Resize, then write real JPEGs without metadata and pack them back: Godot 4.7 refuses Blender's JPEGs
# because of their EXIF/ICC/comment segments (same as tools/import_mixamo_character.py).
import struct, tempfile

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

notes = []
scene = bpy.context.scene
work = tempfile.mkdtemp(prefix="camp_tex_")
for img in list(bpy.data.images):
    if img.size[0] == 0:
        continue
    name = img.name.lower()
    limit = BASE_TEXTURE
    for key, px in TEXTURES.items():
        if key in name:
            limit = px
    longest = max(img.size)
    if longest > limit:
        img.scale(img.size[0] * limit // longest, img.size[1] * limit // longest)
        notes.append("%s: %d -> %d px" % (img.name, longest, limit))
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.quality = 88
    path = os.path.join(work, bpy.path.clean_name(img.name) + ".jpg")
    img.save_render(path, scene=scene)
    strip_jpeg_metadata(path)
    fresh = bpy.data.images.load(path)
    fresh.colorspace_settings.name = img.colorspace_settings.name
    fresh.pack()
    fresh.name = img.name
    img.user_remap(fresh)
    bpy.data.images.remove(img)

tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
if tris > TRIS * 1.1:
    # weld the generator's split seam vertices first, so the collapse works on closed surfaces
    weld = bmesh.new()
    weld.from_mesh(obj.data)
    bmesh.ops.remove_doubles(weld, verts=weld.verts, dist=1e-5)
    weld.to_mesh(obj.data)
    weld.free()
    bpy.context.view_layer.objects.active = obj
    dec = obj.modifiers.new("Decimate", "DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = TRIS / sum(len(p.vertices) - 2 for p in obj.data.polygons)
    dec.use_collapse_triangulate = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.object.modifier_apply(modifier=dec.name)
    notes.append("%d -> %d triangles" % (tris, sum(len(p.vertices) - 2 for p in obj.data.polygons)))
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
bpy.ops.object.select_all(action="DESELECT")
obj.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True, export_yup=True,
                          export_apply=True, export_animations=False, export_image_format="AUTO", export_texcoords=True, export_normals=True)
layout = {
    "level": LEVEL,
    "source": os.path.basename(SRC),
    "model": "res://assets/camp/level_%d.glb" % LEVEL,
    "scale": round(scale, 4),
    "footprint": footprint,
    "fire": fire,
    "spawns": spawns,
    "boxes": boxes,
    "gate": gate,
    "cell": CELL,
}
json.dump(layout, open(OUT_JSON, "w"), indent=1)
if os.environ.get("CAMP_DEBUG"):
    np.save(os.path.join(os.environ["CAMP_DEBUG"], "level_%d_colors.npy" % LEVEL), colors)
    np.save(os.path.join(os.environ["CAMP_DEBUG"], "level_%d_blocked.npy" % LEVEL), blocked)
    np.save(os.path.join(os.environ["CAMP_DEBUG"], "level_%d_heights.npy" % LEVEL), heights)
print("CAMP_LEVEL %d tris=%d size=%.2fx%.2f m height=%.2f m boxes=%d spawns=%d fire=%s gate=%s -> %s" % (
    LEVEL, tris, footprint[2], footprint[3], high.z, len(boxes), len(spawns), fire, gate, OUT_GLB))
for note in notes:
    print("  note:", note)
