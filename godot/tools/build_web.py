"""Build and publish the Web version for camp-z.local in one step.

python tools/build_web.py            # import assets, export Web, pack, add Open Server caching rules
python tools/build_web.py --output DIR/index.html --ci   # GitHub Pages: same pack, no Open Server rules or zip

The Godot binary is taken from the GODOT environment variable, then build/toolchain, then PATH.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

PROJECT = Path(__file__).resolve().parents[1]
WEB = PROJECT / "build" / "web"
# What the start menu does not show: it goes to content.pck, which the game fetches behind the menu
# (scripts/content_pack.gd), so index.pck stays small and the menu opens sooner. The menu itself needs the
# first camp, the heroes, the pistol, the forest, houses, the pickup, the turret, medic post and first wall.
DEFERRED = [
    "assets/camp/level_2*", "assets/camp/level_3*", "assets/camp/level_4*",
    "assets/animations/zombie_library.res", "assets/animations/tank_library.res", "assets/animations/dog_library.res",
    "assets/animations/zombie_dog_*", "assets/animations/hunter_library.res",
    "assets/animations/rifle_library.res", "assets/animations/assault_library.res",
    "assets/models/zombie*", "assets/models/gromila*", "assets/models/tank*", "assets/models/follower_*",
    "assets/models/shotgun*", "assets/models/m4*", "assets/models/ak47*", "assets/models/m14*",
    "assets/models/wall_2*", "assets/models/wall_3*", "assets/models/gate_*", "assets/models/gold*",
    # older models no script loads
    "assets/models/ally_*", "assets/models/scout*", "assets/models/medic.glb*", "assets/models/rifle*", "assets/models/camp*",
]


def godot_binary():
    if os.environ.get("GODOT"):
        return os.environ["GODOT"]
    bundled = sorted((PROJECT / "build" / "toolchain").glob("Godot_v*_console.exe"))
    if bundled:
        return str(bundled[-1])
    found = shutil.which("godot")
    if not found:
        sys.exit("Godot not found: set GODOT or put it on PATH.")
    return found


def run(*args):
    print("+", " ".join(str(a) for a in args), flush=True)
    subprocess.run([str(a) for a in args], check=True, cwd=PROJECT)


parser = argparse.ArgumentParser()
parser.add_argument("--output", default=str(WEB / "index.html"), help="where index.html goes")
parser.add_argument("--ci", action="store_true", help="skip the Open Server rules and the zip archive")
options = parser.parse_args()
html = Path(options.output).resolve()

godot = godot_binary()
html.parent.mkdir(parents=True, exist_ok=True)
for old in [*html.parent.glob("index.*"), html.with_name("content.pck")]:
    if old.exists():
        old.unlink()
run(godot, "--headless", "--path", ".", "--editor", "--import")
# Only the model set the game loads goes into the pack (scripts/model_set.gd, ModelSet.OPTIMIZED).
optimized = "const OPTIMIZED := true" in (PROJECT / "scripts" / "model_set.gd").read_text(encoding="utf-8")
unused = "assets/models/*, assets/camp/*" if optimized else "assets/models-optimized/*, assets/camp-optimized/*"
models = "assets/models-optimized/" if optimized else "assets/models/"
camp = "assets/camp-optimized/" if optimized else "assets/camp/"
deferred = ", ".join(d.replace("assets/models/", models).replace("assets/camp/", camp) for d in DEFERRED)
presets = PROJECT / "export_presets.cfg"
original_presets = presets.read_bytes().decode("utf-8")
web_start = original_presets.index('name="Web"')
web_filter = original_presets.index('exclude_filter="', web_start) + len('exclude_filter="')


def exclude(extra):
    presets.write_bytes((original_presets[:web_filter] + extra + ", " + original_presets[web_filter:]).encode("utf-8"))


try:
    # index.pck: the menu; content.pck: only what differs from it, i.e. the deferred files
    exclude(unused + ", " + deferred)
    run(godot, "--headless", "--path", ".", "--export-release", "Web", html)
    exclude(unused)
    run(godot, "--headless", "--path", ".", "--export-patch", "Web", html.with_name("content.pck"),
        "--patches", html.with_suffix(".pck"))
finally:
    presets.write_bytes(original_presets.encode("utf-8"))
if options.ci:
    run(sys.executable, "tools/pack_web.py", html)
else:
    run(sys.executable, "tools/pack_web.py", html, "--open-server", "--archive", "build/Camp-Z-Web.zip")
