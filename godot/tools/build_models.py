"""Create the Camp Z forest, salvage and rigged characters in Blender."""

import math
from pathlib import Path
from random import Random

import bpy
from mathutils import Euler, Vector


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "models"
OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)

MATERIAL = bpy.data.materials.new("Camp Z · surface colors")
MATERIAL.use_nodes = True
nodes = MATERIAL.node_tree.nodes
surface = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
surface.inputs["Roughness"].default_value = .88
palette_node = nodes.new("ShaderNodeVertexColor")
palette_node.layer_name = "Palette"
MATERIAL.node_tree.links.new(palette_node.outputs["Color"], surface.inputs["Base Color"])
PARTS = []
MODELS = []
BOOT = "443246"
STRAP = "56414B"
SHADOW = "322F48"
RUST = "BC6350"
STEEL = "527582"
WOOD = "B76F41"
PALE_WOOD = "DBA466"
STAIN = "93595B"
TURQUOISE = "369B9C"
CREAM = "FFE4AB"
CAMP_BERRY = "C85060"


def linear(hex_pair):
    value = int(hex_pair, 16) / 255
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


def paint(tint):
    obj = bpy.context.object
    rgb = [linear(tint[i:i+2]) for i in (0, 2, 4)]
    mesh = obj.data
    colors = mesh.color_attributes.new(name="Palette", type="FLOAT_COLOR", domain="CORNER")
    mesh.materials.append(MATERIAL)
    for face in mesh.polygons:
        for index in face.loop_indices:
            normal_z = mesh.vertices[mesh.loops[index].vertex_index].normal.z if face.use_smooth else face.normal.z
            shade = .88 + .12 * max(0, normal_z) + .045 * normal_z
            colors.data[index].color = (*(c * shade for c in rgb), 1)
    PARTS.append(obj)
    return obj


def box(at, size, tint, bevel=.012, yaw=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at)
    obj = bpy.context.object
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        edge = obj.modifiers.new("Worn edges", "BEVEL")
        edge.width = bevel
        edge.segments = 2 if bevel >= .022 else 1
        edge.harden_normals = True
        bpy.ops.object.modifier_apply(modifier=edge.name)
    obj.rotation_euler.z = yaw
    return paint(tint)


def oval(at, scale, tint, detail=2):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=1, location=at)
    obj = bpy.context.object
    obj.scale = scale
    if detail > 1:
        for polygon in obj.data.polygons:
            polygon.use_smooth = True
    return paint(tint)


def tube(start, end, base, tip, tint, sides=8):
    a, b = Vector(start), Vector(end)
    axis = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=sides, radius1=base, radius2=tip,
                                   depth=axis.length, location=(a + b) / 2)
    bpy.context.object.rotation_euler = axis.to_track_quat("Z", "Y").to_euler()
    for polygon in bpy.context.object.data.polygons:
        polygon.use_smooth = len(polygon.vertices) < sides
    return paint(tint)


def triangle(points, tint):
    mesh = bpy.data.meshes.new("Torn fabric")
    mesh.from_pydata(points, [], [(0, 1, 2)])
    obj = bpy.data.objects.new("Torn fabric", mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    return paint(tint)


def group_since(start, name):
    for part in PARTS[start:]:
        group = part.vertex_groups.new(name=name)
        group.add(range(len(part.data.vertices)), 1.0, "REPLACE")


def rig_model(mesh, name, joints):
    data = bpy.data.armatures.new(name + "_bones")
    rig = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    body = data.edit_bones.new("Body")
    body.head = (0, 0, 0)
    body.tail = (0, 0, 1)
    for label, head in joints.items():
        bone = data.edit_bones.new(label)
        bone.head = head
        bone.tail = (head[0], head[1], head[2] + .24)
        bone.parent = body
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh.parent = rig
    modifier = mesh.modifiers.new("Camp Z skeleton", "ARMATURE")
    modifier.object = rig
    return rig


def finish(name, joints=None, scale=(1, 1, 1), color_mask=False):
    bpy.ops.object.select_all(action="DESELECT")
    for part in PARTS:
        if joints is not None and not part.vertex_groups:
            body = part.vertex_groups.new(name="Body")
            body.add(range(len(part.data.vertices)), 1.0, "REPLACE")
        part.select_set(True)
    bpy.context.view_layer.objects.active = PARTS[0]
    if len(PARTS) > 1:
        bpy.ops.object.join()
    mesh = bpy.context.object
    mesh.name = name + "_mesh" if joints else name
    bpy.context.scene.cursor.location = (0, 0, 0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.ops.object.transform_apply(location=False, scale=True, rotation=True)
    root = rig_model(mesh, name, joints) if joints else mesh
    root.scale = scale
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB",
                              use_selection=True, export_cameras=False, export_lights=False,
                              export_vertex_color="NAME" if color_mask else "MATERIAL",
                              export_vertex_color_name="Palette" if color_mask else "")
    MODELS.append(root)
    PARTS.clear()


def face(at, skin, shade, iris):
    x, y, z = at
    oval((x, y, z), (.145, .126, .157), skin, 3)
    oval((x, y-.040, z-.072), (.114, .105, .081), skin, 3)
    for side in (-1, 1):
        oval((x+side*.138, y+.006, z-.013), (.034, .038, .052), skin)
        oval((x+side*.151, y-.02, z-.013), (.017, .013, .028), shade)
        oval((x+side*.058, y-.116, z+.025), (.036, .017, .024), "FFF0D3")
        oval((x+side*.057, y-.132, z+.024), (.015, .008, .018), iris)
        brow = oval((x+side*.062, y-.113, z+.067), (.051, .015, .013), SHADOW)
        brow.rotation_euler.y = side * .14
    oval((x, y-.139, z-.016), (.035, .036, .033), skin)
    oval((x, y-.135, z-.071), (.048, .009, .012), shade)


def legs(pants, knees, joints, ragged=False):
    for side, suffix in [(-1, "L"), (1, "R")]:
        start = len(PARTS)
        x = side*.127
        joints["Leg_" + suffix] = (x, .015, .825)
        offset = .065 * side if ragged else .015 * side
        tube((x, offset, .41), (x, .019, .866), .087, .117, pants, 9)
        tube((x, offset+.033, .147), (x, offset, .44), .071, .088, pants, 9)
        oval((x, offset-.051, .435), (.082, .063, .114), knees)
        box((x, offset-.080, .090), (.193, .318, .165), BOOT, .045)
        box((x, offset-.095, .028), (.203, .328, .054), SHADOW, .018)
        box((x, offset-.19, .078), (.157, .086, .036), knees, .014)
        for bar in (.104, .129, .155):
            box((x, offset-.141, bar), (.092, .024, .015), STRAP, .004)
        if ragged:
            triangle([(x-.043, offset-.082, .61), (x+.029, offset-.094, .596),
                      (x+.044, offset-.086, .49)], STAIN)
        group_since(start, "Leg_" + suffix)


def survivor(name, jacket, pants, vest, skin, accent):
    joints = {}
    legs(pants, vest, joints)
    tube((0, 0, .83), (0, .012, 1.027), .203, .182, pants, 10)
    oval((0, .015, 1.14), (.244, .159, .305), jacket, 3)
    oval((0, .021, 1.273), (.275, .167, .184), jacket, 3)
    box((0, -.094, 1.165), (.365, .118, .404), vest, .051)
    box((0, 0, .932), (.378, .267, .067), STRAP, .028)
    box((0, -.142, .926), (.080, .026, .045), STEEL)
    for i in range(3):
        x = (i-1)*.113
        box((x, -.175, 1.121), (.095, .056, .153), pants, .013)
        box((x, -.208, 1.164), (.08, .018, .025), vest, .006)
    box((0, .206, 1.14), (.39, .244, .47), vest, .064)
    box((0, .296, 1.13), (.332, .126, .316), jacket, .039)
    box((0, .365, 1.127), (.270, .029, .227), accent, .024)
    box((0, .384, 1.163), (.234, .019, .018), CREAM, .006)
    box((.072, .396, 1.145), (.022, .015, .045), STEEL, .006)
    triangle([(-.078, .385, 1.077), (0.043, .385, 1.077), (-.015, .385, 1.139)], CREAM)
    tube((-.204, .232, 1.365), (.214, .232, 1.365), .083, .083, accent, 10)
    for side in (-1, 1):
        x = side*.144
        tube((x, -.087, 1.024), (x, .155, 1.408), .031, .032, STRAP, 6)
        box((x, .353, 1.129), (.035, .018, .319), STRAP, .008)
        box((x, -.154, 1.302), (.047, .027, .065), STEEL, .007)
    tube((0, .005, 1.343), (0, .002, 1.551), .065, .061, skin)
    face((0, -.015, 1.601), skin, "A36058", "3A5269")
    if name == "engineer":
        oval((0, -.014, 1.716), (.169, .145, .112), accent, 3)
        box((0, -.102, 1.706), (.290, .19, .042), accent, .014)
        box((0, -.125, 1.742), (.070, .05, .036), STEEL, .012)
    elif name == "medic":
        oval((0, .002, 1.733), (.158, .134, .085), accent, 3)
        box((0, .410, 1.095), (.124, .022, .101), CREAM, .009)
        box((0, .426, 1.095), (.081, .009, .026), CAMP_BERRY, .003)
        box((0, .427, 1.095), (.026, .009, .077), CAMP_BERRY, .003)
    elif name in ("ally_breach", "ally_guard"):
        oval((0, .006, 1.727), (.170, .146, .109), accent, 3)
        box((0, -.091, 1.707), (.272, .161, .031), vest, .012)
        for side in (-1, 1):
            box((side*.133, .007, 1.665), (.047, .122, .104), vest, .014)
    elif name == "ally_marksman":
        oval((0, .036, 1.667), (.168, .158, .164), jacket, 3)
        oval((0, -.103, 1.546), (.119, .058, .061), accent)
    else:
        oval((0, .008, 1.721), (.159, .145, .085), accent, 3)
        oval((0, -.115, 1.703), (.143, .118, .031), accent, 3)
    if name in ("scout", "ally_scout"):
        oval((0, -.052, 1.549), (.122, .082, .053), accent if name == "ally_scout" else "57564C")
    for side in (-1, 1):
        start = len(PARTS)
        shoulder = (side*.239, .002, 1.336)
        elbow = (side*.296, -.106, 1.108 if side > 0 else 1.141)
        hand = (.234, -.409, 1.200) if side > 0 else (.125, -.463, 1.205)
        if name == "ally_guard":
            hand = (side*.293, -.19, 1.092)
        oval(shoulder, (.112, .126, .133), jacket, 3)
        tube(elbow, shoulder, .072, .082, jacket)
        tube(hand, elbow, .042, .065, jacket)
        oval(hand, (.045, .063, .045), skin)
        if side < 0:
            oval((side*.337, .004, 1.313), (.02, .060, .055), accent)
        # Both hands are posed around the weapon while the torso and legs move.
        if name == "ally_guard":
            suffix = "R" if side > 0 else "L"
            if side > 0:
                tube((.293, -.188, .996), (.306, -.289, 1.61), .028, .045, BOOT, 8)
                tube((.306, -.28, 1.52), (.316, -.317, 1.704), .064, .045, STEEL, 9)
            joints["Arm_" + suffix] = shoulder
            group_since(start, "Arm_" + suffix)
        elif side < 0:
            joints["Support"] = (0.0, 0.0, 1.20)
            group_since(start, "Support")
    finish(name, joints)


def weapon(name, length, finish_color):
    box((0, .025, -.073), (.100, .135, .193), BOOT, .022)
    box((0, -length*.23, .032), (.137, length*.61, .087), finish_color, .019)
    tube((0, -length*.41, .046), (0, -length*.99, .046), .036, .031, STEEL)
    box((0, -length*.24, .086), (.048, .128, .023), SHADOW, .005)
    if name != "pistol":
        box((0, .153, .012), (.093, .369, .145), WOOD if name == "shotgun" else BOOT, .025)
        box((0, -length*.58, .003), (.115, .252, .101), WOOD if name == "shotgun" else STEEL, .016)
    if name == "rifle":
        box((0, -length*.24, -.086), (.078, .114, .232), SHADOW, .013)
    finish(name)


def infected_head(name, skin, shade):
    x, y, z = .032, -.150, 1.550
    oval((x, y, z), (.188, .147, .167), skin, 3)
    oval((x, y-.070, z-.099), (.122, .137, .080), shade, 3)
    open_mouth = name in ("screamer", "normal_alt")
    mouth = oval((x+.011, y-.176, z-.082), (.090, .028, .066 if open_mouth else .033), SHADOW, 3)
    mouth.rotation_euler.y = .17
    for index, offset in enumerate((-.042, .007, .052)):
        if name != "screamer" or index != 1:
            box((x+offset, y-.200, z-.054 + abs(offset)*.23), (.028, .025, .024), CREAM, .008)
    for side in (-1, 1):
        px = x + side*.167
        oval((px, y+.014, z-.020), (.049, .038, .050), skin, 2)
        oval((px + side*.010, y-.015, z-.021), (.031, .018, .030), shade)
        eye_x = x + side * (.063 if side > 0 else .070)
        eye_z = z + (.032 if side > 0 else .052)
        eye_r = .043 if side > 0 else .049
        oval((eye_x, y-.126, eye_z), (.064, .050, .055), shade, 3)
        oval((eye_x, y-.170, eye_z), (eye_r, .032, eye_r*.87), "FBE8AE", 3)
        iris = oval((eye_x-.009, y-.201, eye_z-.002), (.023, .011, .021),
                    "75EAC8" if name == "acid" else "FFD27A", 2)
        iris["infection_glow"] = True
        oval((eye_x-.010, y-.210, eye_z+.001), (.009, .006, .012), "363347", 2)
        brow = oval((eye_x, y-.143, eye_z+.051), (.062, .030, .016), shade)
        brow.rotation_euler.y = .25 * side
    oval((x-.008, y-.169, z-.014), (.043, .047, .031), skin, 3)
    if name == "tank":
        oval((x, y+.008, z+.117), (.211, .169, .121), "DA8845", 3)
        box((x, y-.072, z+.119), (.365, .206, .048), "EDAE51", .019)
        box((x, y-.187, z+.116), (.101, .042, .053), CREAM, .011)
    elif name == "fast":
        oval((x, y+.033, z+.123), (.160, .134, .069), "824C6E", 3)
        for i in range(3):
            tube((x+.017, y-.093+i*.066, z+.159), (x+.027, y-.117+i*.084, z+.280-i*.039),
                 .033, .008, "CC6F87", 7)
    elif name == "acid":
        box((x, y-.073, z+.147), (.351, .141, .085), "43998E", .025)
        for side in (-1, 1):
            oval((x+side*.076, y-.159, z+.151), (.049, .035, .036), "6BD8BB")
    elif name == "normal_alt":
        oval((x, y+.029, z+.063), (.208, .162, .154), "62467D", 3)
        oval((x-.141, y+.021, z+.006), (.083, .129, .121), "62467D")
    elif name == "dasher":
        oval((x, y+.029, z+.100), (.198, .158, .108), "387D99", 3)
        box((x, y-.115, z+.112), (.321, .15, .032), "54B3BD", .010)
    else:
        for i in range(4):
            oval((x+(i-1.5)*.062, y+.039+i*.005, z+.129-i*.009),
                 (.061, .098, .059), "63715C" if i % 2 else "53644F")
    return (x, y+.032, z-.108)


def infected(name, top, pants, skin, shade, size):
    joints = {}
    legs(pants, shade, joints, ragged=True)
    oval((0, -.047, 1.070), (.225, .174, .290), top, 3)
    oval((0, -.065, 1.233), (.255, .168, .157), top, 3)
    tube((0, -.062, 1.237), (.032, -.150, 1.475), .080, .065, skin)
    box((0, -.213, 1.164), (.033, .024, .274), shade, .007)
    box((.078, -.208, 1.128), (.108, .038, .095), top, .015)
    if name in ("fast", "dasher"):
        for z in (1.17, 1.21):
            box((-.11, -.223, z), (.139, .016, .019), CREAM, .005)
    for x, y, z in [(-.08, -.19, 1.17), (.094, -.184, 1.029), (-.135, .03, 1.178)]:
        triangle([(x-.048, y, z+.062), (x+.014, y-.004, z+.039),
                  (x+.031, y+.006, z-.050)], STAIN)
    for side, suffix in [(-1, "L"), (1, "R")]:
        start = len(PARTS)
        shoulder = (side*.207, -.054, 1.243)
        elbow = (side*.265, -.196, .977 + side*.04)
        hand = (side*.233, -.417, .926 + side*.061)
        joints["Arm_" + suffix] = shoulder
        oval(shoulder, (.105, .124, .126), top, 3)
        tube(elbow, shoulder, .063, .080, top)
        tube(hand, elbow, .050, .071, skin)
        oval(hand, (.063, .092, .052), skin, 3)
        for digit in range(3):
            dx = (digit-1)*.035
            oval((hand[0]+dx, hand[1]-.067, hand[2]-.020),
                 (.021, .043, .020), shade)
        if name in ["fast", "dasher"]:
            box((side*.283, -.211, .999 + side*.04), (.046, .096, .092), RUST, .009)
        if name == "tank":
            box((side*.274, -.021, 1.257), (.211, .250, .184), "E19448", .045)
        group_since(start, "Arm_" + suffix)
    if name == "acid":
        for x in (-.105, .105):
            tube((x, .11, .969), (x, .151, 1.372), .105, .093, "3D7B80", 10)
            box((x, .248, 1.177), (.055, .03, .156), "7FF7B4", .008)
            oval((x, .151, 1.40), (.11, .11, .064), CREAM)
    elif name == "screamer":
        box((0, -.223, 1.291), (.333, .130, .100), "D89661", .026)
    elif name == "tank":
        box((0, -.209, 1.130), (.360, .077, .339), "526C7B", .049)
        for x in (-.119, .119):
            box((x, -.258, 1.121), (.068, .029, .272), "E19551", .016)
    head_start = len(PARTS)
    joints["Head"] = infected_head(name, skin, shade)
    group_since(head_start, "Head")
    for part in PARTS:
        glow = float(part.get("infection_glow", False))
        for sample in part.data.color_attributes["Palette"].data:
            sample.color = (*sample.color[:3], glow)
    finish(name, joints, size, color_mask=True)


def wall(level):
    box((0, 0, .076), (1.36, .94, .153), "586B77", .035)
    for i, tint in enumerate([WOOD, PALE_WOOD, "BF834F", "CD9459", WOOD]):
        x = (i-2)*.248
        h = [1.15, 1.28, 1.21, 1.34, 1.20][i]
        box((x, 0, h/2), (.24, .185, h), tint, .025, (i-2)*.025)
        box((x-.037, -.099, h*.62), (.015, .015, h*.43), "9D593B", .004)
    for y in (-.125, .125):
        for z in (.319, .89):
            box((0, y, z), (1.32, .119, .142), "8D5342" if level == 1 else TURQUOISE, .024)
            for x in (-.48, 0, .48):
                oval((x, y*1.55, z), (.030, .017, .034), CREAM, 2)
    if level == 3:
        for x in (-.5, -.25, 0, .25, .5):
            tube((x, 0, 1.1), (x, -.044, 1.53), .038, .014, STEEL, 6)
    finish(f"wall_{level}")


def gate(level):
    for side in (-1, 1):
        box((side*.558, 0, .785), (.193, .332, 1.55), WOOD if level == 1 else STEEL, .023)
        box((side*.557, 0, .136), (.295, .447, .272), SHADOW, .024)
    box((0, 0, 1.53), (1.33, .265, .18), WOOD if level < 3 else STEEL, .026)
    box((0, -.145, 1.492), (.38, .068, .086), RUST, .012)
    finish(f"gate_{level}")


def turret():
    tube((0, 0, .024), (0, 0, .205), .485, .403, STEEL, 10)
    for i in range(3):
        yaw = i*math.tau/3
        tube((0, 0, .62), (.59*math.cos(yaw), .59*math.sin(yaw), .08), .064, .045, SHADOW)
    tube((0, 0, .172), (0, 0, .773), .149, .142, TURQUOISE, 12)
    box((0, .043, .854), (.396, .50, .291), TURQUOISE, .057)
    box((.153, .082, .745), (.159, .236, .170), "F2B452", .035)
    tube((0, -.152, .881), (0, -.642, .881), .066, .046, STEEL)
    tube((0, -.598, .881), (0, -.724, .881), .076, .076, CAMP_BERRY, 12)
    finish("turret")


def medic():
    box((0, 0, .32), (1.147, .865, .638), "429C93", .075)
    box((0, 0, .676), (1.192, .896, .132), "79C9B0", .046)
    for x in (-.443, .443):
        box((x, -.44, .574), (.089, .037, .187), STEEL, .009)
    box((0, .007, .751), (.51, .36, .026), CREAM, .013)
    box((0, .007, .767), (.256, .058, .016), CAMP_BERRY, .003)
    box((0, .007, .768), (.058, .221, .016), CAMP_BERRY, .003)
    finish("medic_post")


def camp(rank):
    rng = Random(22)
    for i in range(12):
        angle = i * math.tau / 12
        x, y = .80*math.cos(angle), .80*math.sin(angle)
        oval((x, y, .146), (.26, .226, .157+rng.random()*.040),
             ["768397", "94A1A4", "6A7E91"][i % 3], 2)
    for i in range(4):
        angle = i * math.pi / 4
        x, y = .52*math.cos(angle), .52*math.sin(angle)
        tube((-x, -y, .18+(i*.037)), (x, y, .25+(i*.038)), .11, .10, WOOD, 7)
    for i, (x, y, h, tint) in enumerate([(-.11, .04, .88, "F4803B"), (.11, -.07, .67, "DF6132"),
                                             (.019, -.162, .58, "FFD06B"), (.098, .104, .56, "F39245")]):
        oval((x, y, .27+h*.32), (.198, .176, h*.35), tint)
        tube((x, y, h*.63), (x + .091, y+.03, h+.17), .115, .009, tint, 5)
    box((0, -.745, .27), (.695, .221, .393), TURQUOISE, .056)
    box((0, -.872, .274), (.50, .043, .250), "397480", .032)
    for side in (-1, 1):
        oval((side*.189, -.900, .273), (.037, .019, .037), CREAM)
    triangle([(-.106, -.903, .172), (.102, -.903, .172), (.002, -.903, .346)], CREAM)
    if rank >= 2:
        for side in (-1, 1):
            box((side*.663, .21, .34), (.316, .425, .325), "D18F55", .032, side*.19)
            box((side*.663, .21, .515), (.336, .439, .048), CREAM, .012, side*.19)
    if rank >= 3:
        for side in (-1, 1):
            box((side*.78, -.32, .29), (.103, .54, .45), STEEL, .028, side*.46)
    if rank >= 4:
        box((0, .72, .43), (.66, .34, .33), "575D49", .045)
        for x in (-.154, .154):
            box((x, .526, .47), (.066, .053, .084), STEEL, .012)
    if rank >= 5:
        for side in (-1, 1):
            box((side*.68, .16, .605), (.22, .24, .16), "B19A63", .039)
            box((side*.66, .011, .59), (.13, .043, .035), "D7BA82", .008)
    if rank >= 6:
        box((0, .79, .66), (.51, .22, .18), STEEL, .014)
        for x in (-.137, -.052, .031, .112):
            oval((x, .667, .677), (.021, .019, .019), "AAC284", 2)
    if rank >= 7:
        for side in (-1, 1):
            box((side*.71, .48, .37), (.20, .279, .68), "796B51", .024, side*.24)
            box((side*.71, .48, .68), (.214, .278, .069), STEEL, .012, side*.24)
    if rank >= 8:
        tube((.14, .80, .72), (.14, .80, 1.42), .029, .017, STEEL, 7)
        tube((-.041, .82, 1.21), (.315, .82, 1.21), .018, .016, STEEL, 6)
        oval((.14, .80, 1.44), (.051, .051, .049), "EBA35A", 2)
    finish("camp" if rank == 1 else f"camp_{rank}")


def pine(name, spruce):
    rng = Random(450 if spruce else 840)
    bark = "956041" if spruce else "865750"
    tube((0, 0, 0), (.035, .025, 2.88), .237, .114, bark, 10)
    tube((.035, .025, 2.88), (.154, .066, 4.79), .119, .033, bark, 10)
    for side in (-1, 1):
        tube((.16*side, -.13, .14), (.46*side, -.22, .037), .111, .035, bark, 7)
    if spruce:
        greens = ("2A7461", "358665", "439961", "56A460", "72B868")
        for layer, radius in enumerate((1.50, 1.23, 1.02, .82, .55)):
            z = 2.05 + layer*.60
            oval((.10, .03, z+.16), (radius*.74, radius*.72, .67), greens[layer], 2)
            for lobe in range(4):
                angle = lobe*math.tau/4 + layer*1.15
                spread = radius * .57
                oval((math.cos(angle)*spread+.10, math.sin(angle)*spread,
                      z-.13+rng.uniform(-.10, .10)),
                     (radius*.57, radius*.55, .36+layer*.012), greens[max(0,layer-1)], 2)
        oval((.182, .062, 4.96), (.49, .50, .69), greens[-1], 2)
    else:
        tube((0, 0, 2.15), (-.97, .08, 3.50), .115, .054, bark, 8)
        tube((0, .04, 2.59), (.95, .52, 3.48), .102, .056, bark, 8)
        greens = ("4E9150", "6EA850", "7AB456", "9CC45B")
        for i in range(10):
            angle = i*2.39
            r = rng.uniform(.52, 1.14)
            lobe = rng.uniform(.79, 1.10)
            oval((r*math.cos(angle), r*math.sin(angle), 3.62 + (1.1-r)*1.35),
                 (lobe, lobe*.88, lobe*.82), greens[i % 4], 2)
    finish(name)


def flowers(name, colors):
    for x, y, height, spread in [(-.15, .07, .32, .075), (.12, -.11, .29, .086), (.19, .15, .42, .059)]:
        tube((x*.86, y*.82, 0), (x, y, height), .017, .011, "4B9B57", 6)
        for side in (-1, 1):
            leaf = oval((x+side*.04, y, height*.42), (.061, .039, .013), "69B55F", 1)
            leaf.rotation_euler.y = -side * .32
        for petal in range(5):
            angle = petal*math.tau/5
            oval((x + math.cos(angle)*spread, y + math.sin(angle)*spread, height),
                 (spread*.76, spread*.76, .023), colors[petal % len(colors)], 1)
        oval((x, y, height+.021), (spread*.68, spread*.68, .024), "F5B854", 2)
    finish(name)


def vegetation():
    pine("pine", True)
    pine("maple", False)
    for i, (x, y, size) in enumerate([(0, .07, .53), (.46, -.14, .302), (-.36, -.21, .246)]):
        oval((x, y, size*.35), (size, size*.79, size*.71), ["838BA0", "A3AAB0", "667990"][i], 2)
    finish("rocks")
    rng = Random(582)
    for i in range(13):
        a = i * 2.398
        radius = rng.uniform(.06, .24)
        x, y = radius*math.cos(a), radius*math.sin(a)
        blade = rng.uniform(.15, .38)
        tint = ["85B54E", "579447", "68A44C", "9EBE60"][i % 4]
        triangle([(x-.027, y, 0), (x+.027, y-.012, 0),
                  (x*1.65, y*1.6, blade)], tint)
    finish("grass")
    flowers("flowers_cream", ("FFF0BA", "FFF8DB"))
    flowers("flowers_coral", ("FF9D80", "E96C82"))
    for spot, lobe in [((0, 0, .39), (.48, .40, .41)), ((-.40, .05, .25), (.43, .37, .32)),
                       ((.40, .05, .29), (.45, .42, .34))]:
        oval(spot, lobe, "5DA04D", 2)
    for i in range(7):
        angle = i*2.39
        oval((math.cos(angle)*.46, math.sin(angle)*.24, .43+i*.025),
             (.061, .064, .053), CAMP_BERRY, 2)
    finish("brush")
    tube((0, 0, .171), (0, 0, .236), .157, .157, "AE8B45", 10)
    tube((0, 0, .235), (0, 0, .25), .154, .142, "C5A75F", 10)
    finish("gold")


def landmarks():
    box((0, 0, .09), (3.32, 2.71, .18), "77869B", .035)
    for side in (-1, 1):
        box((side*1.523, .017, 1.106), (.19, 2.71, 2.04), TURQUOISE, .023)
        roof = box((side*.798, 0, 2.407), (1.86, 3.13, .214), CAMP_BERRY, .042)
        roof.rotation_euler.y = side*.35
        for i in range(7):
            y = (i-3)*.434
            rib = box((side*.80, y, 2.522), (1.93, .065, .073), "E17F71", .016)
            rib.rotation_euler.y = side*.35
        box((side*1.637, .258, 1.339), (.131, .914, .757), CREAM, .029)
        box((side*1.717, .258, 1.339), (.065, .716, .544), "4D7A9A", .019)
        box((side*1.754, .257, 1.339), (.048, .062, .553), CREAM, .008)
        box((side*1.748, .257, 1.339), (.048, .717, .050), CREAM, .008)
        box((side*1.765, .240, .941), (.250, 1.01, .123), WOOD, .024)
    box((0, 1.267, 1.108), (3.11, .186, 2.048), TURQUOISE, .023)
    for x in (-1.50, 1.50):
        for y in (-1.25, 1.25):
            box((x, y, 1.14), (.239, .29, 2.14), CREAM, .025)
    for i in range(11):
        x = (i-5)*.27
        for y in (-1.278, 1.337):
            if y < 0 and abs(x) < .61:
                continue
            box((x, y, 1.097), (.26, .124, 1.976), ["379B99", "46A8A1", "398990"][i % 3], .012)
    box((-.392, -1.253, 1.012), (.754, .172, 1.758), WOOD, .038, .11)
    box((.038, -1.365, 2.045), (1.78, .344, .254), "E89F59", .034)
    for x in (-.71, .74):
        oval((x, -1.550, 2.046), (.050, .031, .049), CREAM)
    triangle([(-.190, -1.557, 1.975), (.177, -1.557, 1.975), (-.009, -1.557, 2.159)], CREAM)
    box((.062, -.546, 2.681), (.237, .266, .554), "B75857", .021)
    box((.062, -.546, 2.958), (.326, .314, .119), PALE_WOOD, .029)
    finish("shed")
    for x in (-.81, .81):
        for y in (-1.31, 1.21):
            side = 1 if x > 0 else -1
            tube((x*.89, y, .36), (x+side*.129, y, .36), .349, .349, BOOT, 12)
            tube((x+side*.128, y, .36), (x+side*.142, y, .36), .235, .211, STEEL, 10)
    box((0, 0, .57), (1.71, 3.94, .407), TURQUOISE, .075)
    box((0, -.406, 1.032), (1.63, 1.51, .63), "56BAB5", .12)
    box((0, -.979, 1.114), (1.375, .116, .311), "597D9F", .049)
    box((0, -1.545, .854), (1.64, .872, .203), TURQUOISE, .061)
    box((0, -2.003, .504), (1.76, .26, .194), STEEL, .039)
    for x in (-.79, .79):
        box((x, 1.190, .842), (.126, 1.42, .393), TURQUOISE, .027)
        box((x*1.09, 1.190, .768), (.028, 1.40, .064), CREAM, .012)
        oval((x*.81, -2.134, .739), (.115, .047, .098), "FFE8A6", 2)
    finish("wreck")


person_specs = [
    ("ranger", "3D8E80", "4C5C73", "316977", "EBAC80", "E28855"),
    ("engineer", "C47850", "56546A", "87545B", "CF916F", "FFC56A"),
    ("medic", "9D5E78", "586481", "754E69", "E9AE94", "E88F9C"),
    ("scout", "477D9F", "555374", "3D647B", "BB7E61", "6EC7BD"),
]
for spec in person_specs:
    survivor(*spec)
for spec in [
    ("ally_scout", "528E82", "4D7181", "4F7B79", "E5A379", "9FCF71"),
    ("ally_breach", "B46A54", "644E68", "875560", "CF8D71", "DE794C"),
    ("ally_guard", "4A7798", "40526E", "4C657E", "E2AF90", "77B6D2"),
    ("ally_marksman", "645782", "57526E", "555677", "B3856C", "B19BCC"),
]:
    survivor(*spec)
weapon("pistol", .31, "40938E")
weapon("shotgun", .72, "A56F55")
weapon("rifle", .66, "527F99")
infected("normal", "9C685B", "6E5C77", "9CB769", "6B8B68", (1, 1, 1))
infected("normal_alt", "9371A5", "565A7D", "9EB778", "77886D", (.92, .96, .93))
infected("fast", "BD635D", "655475", "B0BD75", "7E916A", (.89, .91, .96))
infected("tank", "C88849", "56657D", "9CAE75", "728B6D", (1.45, 1.27, 1.18))
infected("acid", "4B9D88", "4C697C", "8FBA82", "659584", (1.04, 1.06, 1))
infected("screamer", "AC6380", "694963", "B3BD8E", "879478", (.98, 1.0, 1.05))
infected("dasher", "5788A0", "52587A", "88B39B", "698E8B", (.97, .94, 1.01))
for level in range(1, 4):
    wall(level)
    gate(level)
turret()
medic()
for rank in range(1, 9):
    camp(rank)
vegetation()
landmarks()

for index, root in enumerate(MODELS):
    root.location = ((index % 6 - 2.5) * 4.7, -(index // 6) * 4.4, 0)
bpy.ops.object.select_all(action="DESELECT")
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type != "VIEW_3D":
            continue
        view = area.spaces.active
        view.shading.color_type = "VERTEX"
        view.shading.show_cavity = True
        view.overlay.show_floor = False
        view.overlay.show_axis_x = False
        view.overlay.show_axis_y = False
        view.overlay.show_bones = False
        view.region_3d.view_distance = 34
        view.region_3d.view_location = (0, -9, 1.17)
        view.region_3d.view_rotation = Euler((math.radians(46), 0, math.radians(11))).to_quaternion()
        view.region_3d.view_perspective = "ORTHO"
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "tools" / "Camp Z Model Library.blend"), compress=True)
