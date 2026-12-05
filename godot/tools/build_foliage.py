"""The forest, made in Blender from nothing: pine, maple, brush, grass, two kinds of flowers and rocks.

blender --background --python tools/build_foliage.py [-- id ...]

Every model is built here, geometry and textures alike (no downloaded assets). The palette is late summer
turning to autumn: muted olive greens, a share of yellow and rust leaves, dry blades in the grass.
  * textures are painted with numpy: bark (fBm noise with furrows), pine sprays (thousands of needle strokes
    along twigs), leaf clusters, grass blades, meadow flowers, lichen-spotted stone; one atlas per model, so
    each model is one material and one MultiMesh draw in the game;
  * trees are a real trunk (and limbs for the maple) carrying cards: crossed pine sprays in whorls, leaf
    clusters in a crown; brush, grass and flowers are crossed cards; rocks are displaced, box-mapped meshes;
  * cards have both sides as real faces (back faces culled) and "volume" normals: away from the trunk or the
    crown's centre and up, so a crown is lit like a round mass instead of flickering card by card.
The game draws them with their own materials (World.REAL_FOLIAGE, World.cut_out: alpha scissor).
Writes assets/models/<id>.glb and the same file to assets/models-optimized/ (all are well under 5000 triangles).
"""
import bpy, bmesh, math, os, sys, tempfile
import numpy as np
from mathutils import Vector, noise

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ONLY = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
WORK = tempfile.mkdtemp(prefix="foliage_")
UP = Vector((0, 0, 1))

def say(*parts):
    print("FOLIAGE", *parts, flush=True)

# ---------------------------------------------------------------- painting (arrays are top-down, sRGB 0..1)

def canvas(w, h):
    return np.zeros((h, w, 4), np.float32)

def _box(img, xs, ys, pad):
    h, w = img.shape[:2]
    x0, x1 = int(max(0, min(xs) - pad)), int(min(w, max(xs) + pad + 1))
    y0, y1 = int(max(0, min(ys) - pad)), int(min(h, max(ys) + pad + 1))
    return x0, x1, y0, y1

def _blend(img, x0, x1, y0, y1, cov, rgb):
    if x1 <= x0 or y1 <= y0:
        return
    region = img[y0:y1, x0:x1]
    c = cov[..., None]
    if np.ndim(rgb) == 1:
        rgb = np.asarray(rgb, np.float32)
    region[..., :3] = region[..., :3] * (1 - c) + rgb * c
    region[..., 3] = np.maximum(region[..., 3], cov)

def stroke(img, a, b, r0, r1, rgb, alpha=1.0):
    """A tapered round-ended segment from a to b, radius r0 to r1 pixels."""
    x0, x1, y0, y1 = _box(img, (a[0], b[0]), (a[1], b[1]), max(r0, r1) + 1)
    if x1 <= x0 or y1 <= y0:
        return
    ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float32) + 0.5
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = np.clip(((xs - a[0]) * dx + (ys - a[1]) * dy) / (dx * dx + dy * dy + 1e-6), 0, 1)
    d = np.hypot(xs - (a[0] + t * dx), ys - (a[1] + t * dy))
    cov = np.clip(r0 + (r1 - r0) * t - d + 0.5, 0, 1) * alpha
    _blend(img, x0, x1, y0, y1, cov, rgb)

def polyline(img, points, r0, r1, rgb):
    n = len(points) - 1
    for i in range(n):
        stroke(img, points[i], points[i + 1], r0 + (r1 - r0) * i / n, r0 + (r1 - r0) * (i + 1) / n, rgb)

def leaf(img, base, angle, length, width, rgb, squash=1.0):
    """An ovate leaf (or petal) from its base along angle; lit on one side, a darker midrib."""
    tip = (base[0] + math.cos(angle) * length, base[1] + math.sin(angle) * length * squash)
    x0, x1, y0, y1 = _box(img, (base[0], tip[0]), (base[1], tip[1]), width)
    if x1 <= x0 or y1 <= y0:
        return
    ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float32) + 0.5
    ux, uy = math.cos(angle), math.sin(angle)
    px, py = xs - base[0], (ys - base[1]) / max(squash, 0.05)
    u = (px * ux + py * uy) / length
    v = -px * uy + py * ux
    half = width * 0.5 * np.clip(np.sin(np.pi * np.clip(u, 0, 1)), 0, 1) ** 0.75 * (1.05 - 0.25 * np.clip(u, 0, 1))
    inside = (u >= 0) & (u <= 1)
    cov = np.where(inside, np.clip(half - np.abs(v) + 0.5, 0, 1), 0)
    shade = 0.82 + 0.3 * np.clip(v / (width * 0.5 + 1e-3), -1, 1)
    shade = shade * np.where(np.abs(v) < 0.8, 0.8, 1.0)
    colour = np.clip(np.asarray(rgb, np.float32)[None, None, :] * shade[..., None], 0, 1)
    _blend(img, x0, x1, y0, y1, cov, colour)

def value_noise(h, w, cy, cx, rng):
    """Tileable value noise: a (cy x cx) random lattice, smoothly interpolated, wrapping on both axes."""
    grid = rng.random((cy, cx)).astype(np.float32)
    ys = np.arange(h, dtype=np.float32) * cy / h
    xs = np.arange(w, dtype=np.float32) * cx / w
    iy, ix = ys.astype(int), xs.astype(int)
    fy, fx = ys - iy, xs - ix
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    a = grid[iy % cy][:, ix % cx]
    b = grid[iy % cy][:, (ix + 1) % cx]
    c = grid[(iy + 1) % cy][:, ix % cx]
    d = grid[(iy + 1) % cy][:, (ix + 1) % cx]
    top = a + (b - a) * fx[None, :]
    bottom = c + (d - c) * fx[None, :]
    return top + (bottom - top) * fy[:, None]

def fbm(h, w, cy, cx, rng, octaves=4):
    total, amp, norm = np.zeros((h, w), np.float32), 1.0, 0.0
    for _ in range(octaves):
        total += value_noise(h, w, cy, cx, rng) * amp
        norm += amp
        amp *= 0.5
        cy, cx = cy * 2, cx * 2
    return total / norm

def bark(w, h, rgb, rng):
    """Vertical furrowed bark, tileable (wraps round the trunk and up it)."""
    tone = 0.55 + 0.6 * fbm(h, w, 6, 6, rng)
    streaks = fbm(h, w, 3, 14, rng, 3)
    furrow = np.clip((0.42 - streaks) * 6, 0, 1)
    tone = tone * (1 - 0.6 * furrow) * (0.9 + 0.2 * value_noise(h, w, 64, 32, rng))
    img = canvas(w, h)
    img[..., :3] = np.clip(np.asarray(rgb)[None, None, :] * tone[..., None], 0, 1)
    img[..., 3] = 1
    return img

def dilate(img, steps=10):
    """Fully transparent pixels take their neighbours' colour: no dark fringe once filtered and mip-mapped."""
    rgb, mask = img[..., :3].copy(), img[..., 3] > 0.02
    for _ in range(steps):
        weight = mask.astype(np.float32)
        acc = rgb * weight[..., None]
        cnt = weight.copy()
        for shift in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            acc += np.roll(rgb * weight[..., None], shift, axis=(0, 1))
            cnt += np.roll(weight, shift, axis=(0, 1))
        new = (~mask) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        mask = mask | new
    img[..., :3] = np.where(img[..., 3:4] > 0.02, img[..., :3], rgb)
    return img

# ---------------------------------------------------------------- textures

def pine_spray(img, x0, y0, x1, y1, rng):
    """A flat fir spray seen from above: the twig runs left (trunk) to right (tip), side twigs swept forward,
    needles on every twig over a dark body that keeps the spray solid when the texture is mip-mapped."""
    w, h = x1 - x0, y1 - y0
    mid = y0 + h * 0.5
    def profile(t):
        return h * 0.47 * min(1.0, math.sin(math.pi * min(1.0, t * 1.1 + 0.05)) ** 0.55) * (1 - 0.3 * t)
    main = [(x0 + 4 + t * (w - 12), mid + math.sin(t * 3.0) * h * 0.02) for t in np.linspace(0, 1, 9)]
    twigs = []
    t, side = 0.05, 1
    while t < 0.93:
        start = (x0 + 4 + t * (w - 12), mid)
        sweep = math.radians(rng.uniform(42, 58))
        reach = profile(t) / math.sin(sweep) * rng.uniform(0.85, 1.0)
        end = (start[0] + math.cos(sweep) * reach, start[1] + side * math.sin(sweep) * reach)
        twigs.append((start, end, t))
        side = -side
        t += rng.uniform(0.032, 0.05)
    needle = max(5.0, h * 0.06)
    dark = (0.06, 0.12, 0.05)
    polyline(img, main, needle * 0.55, needle * 0.3, dark)
    for a, b, t in twigs:
        stroke(img, a, b, needle * 0.5, needle * 0.3, dark)
    polyline(img, main, 2.0, 1.0, (0.27, 0.18, 0.1))
    for a, b, t in twigs:
        stroke(img, a, b, 1.3, 0.7, (0.27, 0.18, 0.1))
    def needles(a, b, t0):
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        steps = max(2, int(length / 2.6))
        for i in range(steps):
            f = i / steps
            p = (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)
            fresh = max(0.0, (t0 + f * 0.15 - 0.72) / 0.28)
            for s in (-1, 1):
                spread = math.radians(rng.uniform(35, 60))
                n = needle * rng.uniform(0.8, 1.15) * (1 - 0.35 * f)
                e = (p[0] + math.cos(ang + s * spread) * n, p[1] + math.sin(ang + s * spread) * n)
                k = rng.uniform(0.75, 1.25)
                base = np.array((0.11, 0.18, 0.09)) * k
                tipc = np.array((0.25, 0.31, 0.14)) * k
                rgb = np.clip(base + (tipc - base) * fresh, 0, 1)
                stroke(img, p, e, 1.25, 0.6, rgb)
    for i in range(len(main) - 1):
        needles(main[i], main[i + 1], i / (len(main) - 1))
    for a, b, t in twigs:
        needles(a, b, t)

def leaf_cluster(img, x0, y0, x1, y1, rng, green, size, count, light=1.0, autumn=0.0):
    """A cluster of broad leaves on a few twigs, darker inside, lit leaves on top."""
    w, h = x1 - x0, y1 - y0
    cx, cy = x0 + w * 0.5, y0 + h * 0.48
    for _ in range(5):
        end = (cx + rng.uniform(-0.38, 0.38) * w, cy + rng.uniform(-0.38, 0.2) * h)
        stroke(img, (cx, y1 - 4), end, 2.4, 1.0, (0.24, 0.17, 0.11))
    green = np.asarray(green)
    for layer, (k0, k1) in enumerate(((0.45, 0.7), (0.7, 1.0), (0.95, 1.3))):
        for _ in range(count // 3):
            r = math.sqrt(rng.random()) * 0.93
            a = rng.uniform(0, math.tau)
            px, py = cx + math.cos(a) * r * w * 0.42, cy + math.sin(a) * r * h * 0.42
            out = math.atan2(py - (y1 - 4), px - cx)
            angle = out + rng.normal(0, 0.7)
            length = size * rng.uniform(0.75, 1.2) * (1 - 0.25 * (layer == 0))
            tint = green * rng.uniform(k0, k1) * light
            roll = rng.random()
            if roll < autumn:                      # turning leaves: yellow, ochre, rust
                hue = AUTUMN[int(rng.integers(0, len(AUTUMN)))]
                tint = np.array(hue) * rng.uniform(k0, k1) * light
            elif roll < autumn + 0.15:
                tint = tint * np.array((1.22, 1.12, 0.8))
            leaf(img, (px, py), angle, length, length * rng.uniform(0.48, 0.6), np.clip(tint, 0, 1))

AUTUMN = [(0.58, 0.48, 0.17), (0.55, 0.38, 0.14), (0.47, 0.27, 0.12), (0.46, 0.43, 0.17)]

def grass_tuft(img, x0, y0, x1, y1, rng, blades, dry=0.35, green=(0.34, 0.37, 0.15)):
    w, h = x1 - x0, y1 - y0
    for _ in range(blades):
        bx = x0 + w * float(np.clip(rng.normal(0.5, 0.17), 0.04, 0.96))
        height = h * rng.uniform(0.4, 0.97)
        lean = rng.normal(0, 0.28) + (bx - (x0 + w / 2)) / w * 0.6
        pts = []
        for i in range(6):
            f = i / 5
            pts.append((bx + math.sin(lean * f * 1.4) * height * f * 0.8, y1 - 1 - math.cos(lean * f) * height * f))
        k = rng.uniform(0.7, 1.25)
        rgb = np.array((0.60, 0.52, 0.30)) * k if rng.random() < dry else np.array(green) * k
        width = rng.uniform(2.2, 3.6) * w / 512
        n = len(pts) - 1
        for i in range(n):
            shade = 0.55 + 0.45 * (i + 1) / n
            stroke(img, pts[i], pts[i + 1], width * (1 - i / n * 0.85), width * (1 - (i + 1) / n * 0.85),
                   np.clip(rgb * shade, 0, 1))

def meadow(img, x0, y0, x1, y1, rng, kind):
    """A clump of meadow flowers: grass and leaves at the foot, stems, heads at the top."""
    w, h = x1 - x0, y1 - y0
    grass_tuft(img, x0, y0 + h * 0.45, x1, y1, rng, 45, 0.3)
    heads = []
    for _ in range(9):
        bx = x0 + w * float(np.clip(rng.normal(0.5, 0.2), 0.08, 0.92))
        top = y1 - h * rng.uniform(0.5, 0.92)
        hx = bx + rng.normal(0, w * 0.05)
        pts = [(bx + (hx - bx) * f + math.sin(f * 3) * 3, y1 - 1 + (top - y1) * f) for f in np.linspace(0, 1, 5)]
        polyline(img, pts, 2.0, 1.4, (0.25, 0.31, 0.12))
        for f in (0.3, 0.55):
            p = pts[int(f * 4)]
            leaf(img, p, -math.pi / 2 + rng.choice((-1, 1)) * rng.uniform(0.6, 1.1), h * 0.09, h * 0.035, (0.27, 0.33, 0.13))
        heads.append((hx, top))
    for hx, top in heads:
        if kind == "cream":
            for i in range(13):
                a = i / 13 * math.tau + rng.uniform(-0.1, 0.1)
                k = rng.uniform(0.92, 1.0)
                leaf(img, (hx, top), a, h * 0.065, h * 0.024, (0.98 * k, 0.95 * k, 0.84 * k), 0.55)
            stroke(img, (hx, top), (hx, top), h * 0.022, h * 0.022, (0.93, 0.72, 0.18))
        else:
            for i in range(5):
                a = i / 5 * math.tau + rng.uniform(-0.2, 0.2) - math.pi / 2
                k = rng.uniform(0.85, 1.05)
                leaf(img, (hx, top), a, h * 0.062, h * 0.06, (0.92 * k, 0.36 * k, 0.28 * k), 0.6)
            stroke(img, (hx, top), (hx, top), h * 0.016, h * 0.016, (0.18, 0.12, 0.08))

def stone(w, h, rng):
    tone = 0.62 + 0.55 * fbm(h, w, 5, 5, rng, 5)
    img = canvas(w, h)
    rgb = np.array((0.36, 0.35, 0.33))[None, None, :] * tone[..., None]
    grain = value_noise(h, w, 128, 128, rng)[..., None]
    rgb = rgb * (0.88 + 0.24 * grain)
    moss = np.clip((fbm(h, w, 4, 4, rng) - 0.5) * 4, 0, 1)[..., None]
    rgb = rgb * (1 - moss) + np.array((0.29, 0.31, 0.15)) * (0.8 + 0.4 * grain) * moss
    lichen = np.clip((value_noise(h, w, 24, 24, rng) - 0.8) * 8, 0, 1)[..., None]
    rgb = rgb * (1 - lichen * 0.6) + np.array((0.66, 0.66, 0.55)) * lichen * 0.6
    img[..., :3] = np.clip(rgb, 0, 1)
    img[..., 3] = 1
    return img

def to_image(name, atlas, alpha=True):
    if alpha:
        atlas = dilate(atlas)
    h, w = atlas.shape[:2]
    img = bpy.data.images.new(name, width=w, height=h, alpha=alpha)
    img.pixels.foreach_set(np.flipud(atlas).astype(np.float32).ravel())
    path = os.path.join(WORK, name + ".png")
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    img = bpy.data.images.load(path)
    img.pack()
    img.name = name
    return img

# ---------------------------------------------------------------- geometry

class Builder:
    """Faces with their own UVs and normals per corner."""
    def __init__(self, atlas_w, atlas_h):
        self.v, self.f, self.uv, self.n = [], [], [], []
        self.W, self.H = atlas_w, atlas_h

    def uv_of(self, px, py):                       # pixel (top-down) to UV
        return (px / self.W, 1 - py / self.H)

    def face(self, points, uvs, normals):
        start = len(self.v)
        self.v += [tuple(p) for p in points]
        self.f.append(list(range(start, start + len(points))))
        self.uv.append(uvs)
        self.n.append([tuple(Vector(n).normalized()) for n in normals])

    def card(self, points, uvs, normals):
        """Both sides: the reversed copy has its own vertices (Blender would merge a duplicate face)."""
        self.face(points, uvs, normals)
        self.face(points[::-1], uvs[::-1], normals[::-1])

    def tube(self, path, radii, tile, sides, period, sway=None):
        """A tapered tube along path (points), bark UVs from the strip tile = (x0, y0, x1, y1) pixels."""
        x0, y0, x1, y1 = tile
        rings, along = [], 0.0
        for i, p in enumerate(path):
            d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            side = d.cross(UP if abs(d.z) < 0.95 else Vector((1, 0, 0))).normalized()
            other = d.cross(side).normalized()
            if i:
                along += (p - path[i - 1]).length
            ring = []
            for k in range(sides + 1):
                a = k / sides * math.tau
                n = side * math.cos(a) + other * math.sin(a)
                ring.append((p + n * radii[i], n, k / sides, along / period))
            rings.append(ring)
        for i in range(len(rings) - 1):
            for k in range(sides):
                corners = [rings[i][k], rings[i][k + 1], rings[i + 1][k + 1], rings[i + 1][k]]
                self.face([c[0] for c in corners],
                          [((x0 + c[2] * (x1 - x0)) / self.W, 1 - y1 / self.H + c[3] * (y1 - y0) / self.H)
                           for c in corners],
                          [c[1] for c in corners])

    def build(self, name, material):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.v, [], self.f)
        layer = mesh.uv_layers.new(name="UVMap")
        normals = [None] * len(mesh.loops)
        for poly in mesh.polygons:
            for k, li in enumerate(poly.loop_indices):
                layer.data[li].uv = self.uv[poly.index][k]
                normals[li] = self.n[poly.index][k]
        mesh.normals_split_custom_set(normals)
        mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj

def material(name, image, cut):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = True
    nodes = m.node_tree.nodes
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.92
    for key in ("Specular IOR Level", "Specular"):
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = 0.15
            break
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image
    m.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if cut:
        m.node_tree.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    return m

def card_quad(b, centre, along, across, length, width, tile, normal_of, start=0.0):
    """A card from centre along `along` (u of the tile from left to right) and across (v, centred)."""
    x0, y0, x1, y1 = tile
    a = centre + along * (length * start)
    e = centre + along * (length * (1 - start) if start else length)
    pts = [a - across * width / 2, e - across * width / 2, e + across * width / 2, a + across * width / 2]
    uvs = [b.uv_of(x0, y1), b.uv_of(x1, y1), b.uv_of(x1, y0), b.uv_of(x0, y0)]
    b.card(pts, uvs, [normal_of(p) for p in pts])

def export(obj, model):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    for folder in ("models", "models-optimized"):
        out = os.path.join(ROOT, "assets", folder, model + ".glb")
        bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True,
                                  export_image_format="AUTO", export_animations=False, export_tangents=False,
                                  export_normals=True)
    co = np.array([v.co[:] for v in obj.data.vertices])
    say(model, tris, "triangles, box", np.round(co.min(0), 2), np.round(co.max(0), 2), "(Z-up),",
        os.path.getsize(out) // 1024, "KB")

# ---------------------------------------------------------------- models

def pine():
    rng = np.random.default_rng(11)
    W = H = 1024
    atlas = canvas(W, H)
    atlas[:, :128] = bark(128, H, (0.31, 0.24, 0.19), rng)
    sprays = [(136, 8, 1016, 504), (136, 520, 1016, 1016)]
    for tile in sprays:
        pine_spray(atlas, *tile, rng)
    image = to_image("pine_atlas", atlas)
    b = Builder(W, H)
    height = 7.0
    zs = [0, 0.25, 1.5, 3.0, 4.5, 6.0, height * 0.99]
    radii = [0.27, 0.19, 0.16, 0.12, 0.085, 0.05, 0.012]
    b.tube([Vector((0, 0, z)) for z in zs], radii, (0, 0, 128, H), 7, 2.2)
    whorls = 19
    turn = 0.0
    for i in range(whorls):
        t = i / (whorls - 1)
        z = 1.35 + t * (height - 1.75) + rng.uniform(-0.08, 0.08)
        length = 2.05 * (1 - t) ** 0.95 + 0.38
        count = int(rng.integers(6, 8)) if t < 0.85 else 5
        turn += 2.4
        for k in range(count):
            a = turn + k / count * math.tau + rng.uniform(-0.25, 0.25)
            d = Vector((math.cos(a), math.sin(a), 0))
            droop = 0.22 * (1 - t) - 0.06
            rise = 0.10 + 0.1 * t
            p0 = Vector((0, 0, z)) + d * 0.08
            p1 = p0 + d * length * 0.55 + UP * length * rise
            p2 = p1 + d * length * 0.45 - UP * length * droop
            side = Vector((-d.y, d.x, 0))
            tilted = (side * 0.45 + UP * 0.9).normalized()
            def normal_of(p, d=d):
                radial = Vector((p.x, p.y, 0))
                return radial.normalized() * 0.65 + d * 0.15 + UP * 0.75 if radial.length > 1e-3 else UP
            tile = sprays[int(rng.integers(0, 2))]
            x0, y0, x1, y1 = tile
            xm = x0 + (x1 - x0) * 0.55
            width = length * 0.72
            for across in (side.copy(), tilted):
                across = across.normalized()
                # two segments (rise, then droop), sharing the middle edge
                for (pa, pb, ua, ub) in ((p0, p1, x0, xm), (p1, p2, xm, x1)):
                    pts = [pa - across * width / 2, pb - across * width / 2, pb + across * width / 2, pa + across * width / 2]
                    uvs = [b.uv_of(ua, y1), b.uv_of(ub, y1), b.uv_of(ub, y0), b.uv_of(ua, y0)]
                    b.card(pts, uvs, [normal_of(p) for p in pts])
    # the leader: two small upright sprays at the top
    for a in (0.0, math.pi / 2):
        across = Vector((math.cos(a), math.sin(a), 0))
        x0, y0, x1, y1 = sprays[0]
        base, top = Vector((0, 0, height - 0.95)), Vector((0, 0, height + 0.05))
        pts = [base - across * 0.32, top - across * 0.32, top + across * 0.32, base + across * 0.32]
        b.card(pts, [b.uv_of(x0, y1), b.uv_of(x1, y1), b.uv_of(x1, y0), b.uv_of(x0, y0)], [UP + across * 0.3] * 2 + [UP - across * 0.3] * 2)
    export(b.build("pine", material("pine", image, True)), "pine")

def maple():
    rng = np.random.default_rng(23)
    W = H = 1024
    atlas = canvas(W, H)
    atlas[:, :128] = bark(128, H, (0.42, 0.39, 0.34), rng)
    tiles = [(136, 8, 572, 504), (580, 8, 1016, 504), (136, 520, 572, 1016), (580, 520, 1016, 1016)]
    for i, tile in enumerate(tiles):
        leaf_cluster(atlas, *tile, rng, (0.29, 0.33, 0.12), 33, 165, 1.0 if i % 2 == 0 else 0.85, 0.22 if i < 3 else 0.5)
    image = to_image("maple_atlas", atlas)
    b = Builder(W, H)
    bark_tile = (0, 0, 128, H)
    crown = Vector((0, 0, 4.0))
    b.tube([Vector((0, 0, 0)), Vector((0, 0, 0.3)), Vector((0.05, 0.02, 1.6)), Vector((0.02, 0.08, 2.6))],
           [0.26, 0.19, 0.16, 0.14], bark_tile, 7, 2.0)
    tips = []
    for k in range(4):
        a = k / 4 * math.tau + rng.uniform(-0.3, 0.3)
        d = Vector((math.cos(a), math.sin(a), 0))
        start = Vector((0.02, 0.08, 2.5))
        mid = start + d * 0.75 + UP * 1.0
        end = mid + d * 0.75 + UP * 1.1
        b.tube([start, mid, end], [0.12, 0.08, 0.035], bark_tile, 6, 2.0)
        tips.append(end)
        for s in (-1, 1):
            side = Vector((-d.y, d.x, 0)) * s
            twig = mid + d * 0.35 + side * 0.5 + UP * 0.4
            b.tube([mid, twig], [0.06, 0.025], bark_tile, 5, 2.0)
            tips.append(twig)
    def normal_of(p):
        return (p - crown).normalized() + UP * 0.35
    spots = list(tips)
    while len(spots) < 62:
        a, z = rng.uniform(0, math.tau), rng.uniform(-0.75, 1.0)
        r = rng.uniform(0.6, 1.0)
        spot = crown + Vector((math.cos(a) * math.sqrt(1 - z * z) * 2.1 * r, math.sin(a) * math.sqrt(1 - z * z) * 2.1 * r, z * 1.55 * r))
        spots.append(spot)
    for spot in spots:
        size = rng.uniform(1.15, 1.6)
        tile = tiles[int(rng.integers(0, 4))]
        for c in range(3):
            yaw = rng.uniform(0, math.pi) + c * math.pi / 3
            pitch = rng.uniform(-0.5, 0.5)
            along = Vector((math.cos(yaw), math.sin(yaw), 0))
            up = (UP * math.cos(pitch) + Vector((-along.y, along.x, 0)) * math.sin(pitch)).normalized()
            card_quad(b, spot - along * size / 2, along, up, size, size * (496 / 436), tile, normal_of)
    export(b.build("maple", material("maple", image, True)), "maple")

def brush():
    rng = np.random.default_rng(31)
    W = H = 512
    atlas = canvas(W, H)
    tiles = [(4, 4, 252, 252), (260, 4, 508, 252), (4, 260, 252, 508), (260, 260, 508, 508)]
    for i, tile in enumerate(tiles):
        leaf_cluster(atlas, *tile, rng, (0.25, 0.29, 0.11), 20, 90, 1.0 if i < 2 else 0.8, 0.18)
    image = to_image("brush_atlas", atlas)
    b = Builder(W, H)
    centre = Vector((0, 0, 0.15))
    def normal_of(p):
        return (p - centre).normalized() + UP * 0.4
    for i in range(26):
        a = rng.uniform(0, math.tau)
        r = math.sqrt(rng.random())
        spot = Vector((math.cos(a) * r * 0.62, math.sin(a) * r * 0.42, 0.22 + (1 - r * r) * 0.38 + rng.uniform(-0.05, 0.05)))
        size = rng.uniform(0.45, 0.62)
        tile = tiles[int(rng.integers(0, 4))]
        yaw = rng.uniform(0, math.pi)
        along = Vector((math.cos(yaw), math.sin(yaw), 0))
        tilt = rng.uniform(-0.4, 0.4)
        up = (UP * math.cos(tilt) + Vector((-along.y, along.x, 0)) * math.sin(tilt)).normalized()
        card_quad(b, spot - along * size / 2, along, up, size, size, tile, normal_of)
    export(b.build("brush", material("brush", image, True)), "brush")

def tuft_model(model, paint, height, width, cards, seed):
    rng = np.random.default_rng(seed)
    W = H = 512
    atlas = canvas(W, H)
    tile = (4, 4, 508, 508)
    paint(atlas, *tile, rng)
    image = to_image(model + "_atlas", atlas)
    b = Builder(W, H)
    x0, y0, x1, y1 = tile
    for c in range(cards):
        yaw = c / cards * math.pi + rng.uniform(-0.15, 0.15)
        across = Vector((math.cos(yaw), math.sin(yaw), 0))
        lean = Vector((-across.y, across.x, 0)) * rng.uniform(-0.08, 0.08)
        offset = Vector((rng.uniform(-0.04, 0.04), rng.uniform(-0.04, 0.04), 0))
        base_l, base_r = offset - across * width / 2, offset + across * width / 2
        top = UP * height + lean
        pts = [base_l, base_r, base_r + top, base_l + top]
        uvs = [b.uv_of(x0, y1), b.uv_of(x1, y1), b.uv_of(x1, y0), b.uv_of(x0, y0)]
        normals = [UP * 0.6 - across * 0.3, UP * 0.6 + across * 0.3, UP + across * 0.35, UP - across * 0.35]
        b.card(pts, uvs, normals)
    export(b.build(model, material(model, image, True)), model)

def grass():
    tuft_model("grass", lambda img, *t: grass_tuft(img, *t, 110), 0.42, 0.62, 4, 41)

def flowers_cream():
    tuft_model("flowers_cream", lambda img, *t: meadow(img, *t, "cream"), 0.5, 0.55, 3, 43)

def flowers_coral():
    tuft_model("flowers_coral", lambda img, *t: meadow(img, *t, "coral"), 0.48, 0.55, 3, 47)

def rocks():
    rng = np.random.default_rng(53)
    image = to_image("rocks_atlas", stone(512, 512, rng), alpha=False)
    bm = bmesh.new()
    for centre, radius, scale, subdiv, seed in (((0.0, 0.0, 0.0), 0.5, (1.3, 1.0, 0.72), 4, 1.7),
                                                 ((0.62, -0.3, 0.0), 0.24, (1.1, 1.0, 0.8), 3, 5.3)):
        made = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
        for v in made["verts"]:
            p = v.co.copy()
            n = p.normalized()
            bump = 0.22 * noise.noise(n * 1.6 + Vector((seed, 0, 0))) + 0.07 * noise.noise(n * 4.5 + Vector((0, seed, 0)))
            p = n * radius * (1 + bump)
            p = Vector((p.x * scale[0], p.y * scale[1], p.z * scale[2]))
            p.z = max(p.z, -radius * 0.25) + radius * 0.25 * 0.6
            v.co = p + Vector(centre)
    uv = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        n = face.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        a, c = [i for i in range(3) if i != axis]
        for loop in face.loops:
            loop[uv].uv = (loop.vert.co[a] * 0.9 + axis * 0.31, loop.vert.co[c] * 0.9 + axis * 0.17)
    for face in bm.faces:
        face.smooth = True
    mesh = bpy.data.meshes.new("rocks")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("rocks", mesh)
    bpy.context.scene.collection.objects.link(obj)
    mesh.materials.append(material("rocks", image, False))
    bpy.context.view_layer.objects.active = obj
    dec = obj.modifiers.new("Decimate", "DECIMATE")
    dec.ratio = 0.5
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.object.modifier_apply(modifier=dec.name)
    export(obj, "rocks")

bpy.ops.wm.read_factory_settings(use_empty=True)
for name, make in (("pine", pine), ("maple", maple), ("brush", brush), ("grass", grass),
                   ("flowers_cream", flowers_cream), ("flowers_coral", flowers_coral), ("rocks", rocks)):
    if ONLY and name not in ONLY:
        continue
    make()
