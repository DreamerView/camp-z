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
# Everything of the game itself goes to content.pck, which the still start menu (boot.tscn, scripts/start_menu.gd)
# downloads behind itself (scripts/content_pack.gd): index.pck keeps only scripts, shaders, the ground textures,
# the menu picture and the night settings, so the menu shows as soon as the engine is up.
DEFERRED = ["assets/models/*", "assets/camp/*", "assets/animations/*", "assets/audio/*"]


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
