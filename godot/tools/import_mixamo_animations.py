"""Convert a folder of Mixamo animation FBX files into animation-only GLBs, one clip per file.

blender --background --python tools/import_mixamo_animations.py -- <folder_with_fbx> [out_dir]

  out_dir  default assets/animations/mixamo_source (excluded from game exports; only the built library ships)

Each FBX ("With Skin" or "Without Skin", any frame rate) is imported unchanged: the Mixamo skeleton and the
keyframes are kept as they are, the mesh (if any) is dropped and the action is exported under the file name,
e.g. "Pistol Walk.fbx" -> pistol_walk.glb with clip "pistol_walk". Scale, axis conversion and differences
between characters are handled in Godot by the humanoid BoneMap and rest fixer (tools/apply_mixamo_retarget.gd),
then tools/build_animation_library.gd collects all clips into one AnimationLibrary.
"""
import bpy, os, re, sys

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC = ARGS[0]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = ARGS[1] if len(ARGS) > 1 else os.path.join(ROOT, "assets", "animations", "mixamo_source")
os.makedirs(OUT, exist_ok=True)


def clip_name(path):
    stem = os.path.splitext(os.path.basename(path))[0].lower()
    return re.sub(r"[^a-z0-9]+", "_", stem).strip("_") or "clip"


files = sorted(f for f in os.listdir(SRC) if f.lower().endswith(".fbx"))
assert files, "no .fbx files in %s" % SRC
done, skipped = [], []
for name in files:
    path = os.path.join(SRC, name)
    clip = clip_name(path)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    try:
        bpy.ops.import_scene.fbx(filepath=path)
    except RuntimeError as error:
        skipped.append("%s: %s" % (name, error))
        continue
    rigs = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    if len(rigs) != 1 or not rigs[0].data.bones.get("mixamorig:Hips"):
        skipped.append("%s: no single Mixamo armature" % name)
        continue
    rig = rigs[0]
    action = rig.animation_data.action if rig.animation_data else None
    if action is None:
        skipped.append("%s: no animation" % name)
        continue
    for o in list(bpy.data.objects):
        if o is not rig:
            bpy.data.objects.remove(o)
    for other in list(bpy.data.actions):
        if other is not action:
            bpy.data.actions.remove(other)
    if action.frame_range[1] - action.frame_range[0] < 2:
        skipped.append("%s: bind pose only (character file, not an animation)" % name)
        continue
    action.name = clip
    rig.name = "Armature"
    start, end = action.frame_range
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = int(start), int(end)
    fps = scene.render.fps / scene.render.fps_base
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    out = os.path.join(OUT, clip + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_skins=False,
        export_animations=True,
        export_animation_mode="ACTIVE_ACTIONS",
        export_force_sampling=True,
        export_frame_step=1,
        export_optimize_animation_size=True,
        export_anim_single_armature=True,
        export_reset_pose_bones=True,
    )
    done.append("%s -> %s.glb (%d frames, %.0f fps)" % (name, clip, end - start + 1, fps))

for line in done:
    print("MIXAMO_CLIP", line)
for line in skipped:
    print("MIXAMO_SKIP", line)
print("MIXAMO_ANIMATIONS %d converted, %d skipped -> %s" % (len(done), len(skipped), OUT))
