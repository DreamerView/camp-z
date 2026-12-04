"""Build the shared animation library from a folder of Mixamo FBX clips in one step.

python tools/build_animations.py <folder_with_fbx> [--name mixamo] [--profile shooter]

  --name     library name: clips go to assets/animations/<name>_source, the library to
             assets/animations/<name>_library.res (default mixamo -> the heroes' library)
  --profile  built-in AnimationProfile for loop modes and the role report: shooter (default) or zombie

  python tools/build_animations.py "Scary Zombie Pack" --name zombie --profile zombie

1. Blender converts every FBX to an animation-only GLB in assets/animations/<name>_source.
2. Godot imports them and tools/apply_mixamo_retarget.gd gives each the humanoid BoneMap (two passes: clips
   without a mesh first switch to "import as skeleton bones").
3. tools/build_animation_library.gd writes assets/animations/<name>_library.res, shared by every character.

Blender comes from BLENDER or the default install path, Godot from GODOT, build/toolchain or PATH.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

PROJECT = Path(__file__).resolve().parents[1]


def blender_binary():
    if os.environ.get("BLENDER"):
        return os.environ["BLENDER"]
    for found in sorted(Path("C:/Program Files/Blender Foundation").glob("Blender */blender.exe")):
        return str(found)
    return shutil.which("blender") or sys.exit("Blender not found: set BLENDER.")


def godot_binary():
    if os.environ.get("GODOT"):
        return os.environ["GODOT"]
    bundled = sorted((PROJECT / "build" / "toolchain").glob("Godot_v*_console.exe"))
    if bundled:
        return str(bundled[-1])
    return shutil.which("godot") or sys.exit("Godot not found: set GODOT or put it on PATH.")


def run(*args, capture=False):
    print("+", " ".join(str(a) for a in args), flush=True)
    result = subprocess.run([str(a) for a in args], check=True, cwd=PROJECT, text=True,
                            stdout=subprocess.PIPE if capture else None, stderr=subprocess.STDOUT if capture else None)
    return result.stdout or ""


parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("folder")
parser.add_argument("--name", default="mixamo")
parser.add_argument("--profile", default="shooter")
options = parser.parse_args()
folder = Path(options.folder).resolve()
SOURCE = PROJECT / "assets" / "animations" / (options.name + "_source")
LIBRARY = "res://assets/animations/%s_library.res" % options.name
if SOURCE.exists():
    for old in SOURCE.glob("*.glb*"):      # a rebuild replaces the whole clip set
        old.unlink()
godot = godot_binary()
out = run(blender_binary(), "--background", "--factory-startup", "--python", "tools/import_mixamo_animations.py",
          "--", folder, SOURCE, capture=True)
print("\n".join(line for line in out.splitlines() if line.startswith("MIXAMO_")))
clips = ["res://assets/animations/%s/%s" % (SOURCE.name, p.name) for p in sorted(SOURCE.glob("*.glb"))]
for _ in range(2):
    run(godot, "--headless", "--path", ".", "--editor", "--import")
    out = run(godot, "--headless", "--path", ".", "--script", "res://tools/apply_mixamo_retarget.gd", "--", *clips, capture=True)
    print("\n".join(line for line in out.splitlines() if line.startswith(("RETARGET", "REIMPORT", "ERROR"))))
    if "REIMPORT" not in out:
        break
run(godot, "--headless", "--path", ".", "--editor", "--import")
out = run(godot, "--headless", "--path", ".", "--script", "res://tools/build_animation_library.gd", "--",
          "res://assets/animations/" + SOURCE.name, LIBRARY, options.profile, capture=True)
print("\n".join(line for line in out.splitlines() if line.startswith(("LIBRARY", "  ", "ERROR"))))
run(godot, "--headless", "--path", ".", "--editor", "--import")
