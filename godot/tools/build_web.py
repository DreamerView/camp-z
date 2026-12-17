"""Build and publish the Web version for camp-z.local in one step.

python tools/build_web.py            # import assets, export Web, pack, add Open Server caching rules
python tools/build_web.py --output DIR/index.html --ci   # GitHub Pages: same pack, no Open Server rules or zip

The Godot binary is taken from the GODOT environment variable, then build/toolchain, then PATH.
"""
import argparse
import re
import os
from pathlib import Path
import shutil
import subprocess
import sys
from zipfile import ZipFile, ZIP_STORED

from import_radio import stage_radio

PROJECT = Path(__file__).resolve().parents[1]
WEB = PROJECT / "build" / "web"
# The web build comes in three packs, fetched in this order (scripts/content_pack.gd, tools/web_shell.html):
#   index.pck   - scripts, shaders, ground textures, the menu picture: the still start menu shows at once;
#   menu.pck    - what the live 3D menu shows: the camp (assets/camp/Camp.tscn and its props), the heroes,
#                 the pistol, the forest (houses and vehicles only with the town, ADR-0019), the hero's pistol clips, the sounds and the menu music; once it is in, the
#                 picture turns into the live camp (scripts/start_menu.gd);
#   content.pck - the rest of a run: zombies, dogs, the tank, the hunter, rifles, the squad, walls and gates,
#                 their clips and the day and night music;
#   story.pck   - the hero intros (ADR-0022): frames, voice lines and the story music, fetched last and not
#                 waited for (story.json stays in index.pck so the menu knows which heroes have a story).
# NOT_IN_START: what index.pck leaves out (menu.pck and content.pck); NOT_IN_MENU: what menu.pck leaves out.
STORY = ["assets/story/*.webp", "assets/story/*.ogg", "assets/music/story*"]
LEGACY_CAMPS = ["assets/models/camp.glb*", *(f"assets/models/camp_{level}.glb*" for level in range(2, 9))]
NOT_IN_START = STORY + ["assets/models/*", "assets/camp/*", "assets/animations/*", "assets/audio/*", "assets/music/*", "assets/staff/*", "assets/buildings/*"]
NOT_IN_MENU = STORY + [
    "assets/animations/zombie_library.res", "assets/animations/tank_library.res", "assets/animations/dog_library.res",
    "assets/animations/zombie_dog_*", "assets/animations/hunter_library.res",
    "assets/animations/rifle_library.res", "assets/animations/assault_library.res",
    "assets/models/zombie*", "assets/models/gromila*", "assets/models/tank*", "assets/models/follower_*",
    "assets/staff/*",
    "assets/music/day*", "assets/music/night*",
    "assets/models/shotgun*", "assets/models/m4*", "assets/models/ak47*", "assets/models/m14*",
    "assets/models/wall_2*", "assets/models/wall_3*", "assets/models/gate_*", "assets/models/gold*",
    # older models no script loads (also never shipped, see NOT_SHIPPED)
    "assets/models/ally_*", "assets/models/scout*", "assets/models/medic.glb*", "assets/models/rifle*", *LEGACY_CAMPS,
]
# In no pack at all: models no script loads since 2.0.0 (walls, gates, turret, the old cars and camps, the old
# allies) and, while the town is off (scripts/rules.gd TOWN_ENABLED, ADR-0019), everything of the town: houses,
# stations, parked vehicles, the buildings' atlases and the settlement's guards.
NOT_SHIPPED = [
    # The HTML loader needs these before index.pck can be mounted. pack_web.py copies them beside the page.
    "assets/loading/*",
    "assets/models/ally_*", "assets/models/scout*", "assets/models/medic.glb*", "assets/models/rifle*", *LEGACY_CAMPS,
    "assets/models/wall_*", "assets/models/gate_*", "assets/models/turret*", "assets/models/car.*", "assets/models/car_*",
    # gold: ground coins left the field in 1.18; only the warm-up queue still staged the model (entry removed)
    "assets/models/gold*",
    # a shader no script, scene or material uses (WEB_FIRST_AUDIT #18)
    "shaders/painted_boards*",
]
TOWN_ONLY = [
    "assets/models/house*", "assets/models/electro_station*", "assets/models/police_station*",
    "assets/models/med_station.glb*", "assets/models/med_station_texture*",
    "assets/models/vehicle_*", "assets/buildings/*",
    # the town's road mask and its picture on the map (scripts/world.gd, scripts/hud.gd load them only with the town)
    "assets/textures/settlement_tracks*", "assets/ui/radar_map*",
    # the settlement's guards (the camp's medic, gunsmith and engineer are staff_doctor_1, staff_electric_1 and
    # staff_electric_2; the outpost's commander is staff_guard_2)
    "assets/staff/staff_cop*", "assets/staff/staff_doctor_2*",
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
parser.add_argument("--reuse-from", help="Previous web build directory or HTTPS base URL")
parser.add_argument("--radio-dir", type=Path, help="Explicitly include this prepared radio playlist as a web sidecar")
options = parser.parse_args()
html = Path(options.output).resolve()

godot = godot_binary()
os.environ["CAMPZ_EDITOR_VERSION"] = subprocess.check_output([str(godot), "--version"], text=True).strip()
html.parent.mkdir(parents=True, exist_ok=True)
for old in [*html.parent.glob("index.*"), *html.parent.glob("menu*.pck"), *html.parent.glob("content*.pck"), html.with_name("story.pck")]:
    if old.exists():
        old.unlink()
run(godot, "--headless", "--path", ".", "--editor", "--import")
# Only the model set the game loads goes into the pack (scripts/model_set.gd, ModelSet.OPTIMIZED).
optimized = "const OPTIMIZED := true" in (PROJECT / "scripts" / "model_set.gd").read_text(encoding="utf-8")
town = "const TOWN_ENABLED := true" in (PROJECT / "scripts" / "rules.gd").read_text(encoding="utf-8")
models = "assets/models-optimized/" if optimized else "assets/models/"
camp = "assets/camp-optimized/" if optimized else "assets/camp/"
staff = "assets/staff-optimized/" if optimized else "assets/staff/"
def patterns(names):
    return ", ".join(d.replace("assets/models/", models).replace("assets/camp/", camp).replace("assets/staff/", staff) for d in names)
unused = ("assets/models/*, assets/camp/*, assets/staff/*" if optimized
          else "assets/models-optimized/*, assets/camp-optimized/*, assets/staff-optimized/*")
unused += ", " + patterns(NOT_SHIPPED + ([] if town else TOWN_ONLY))



presets = PROJECT / "export_presets.cfg"
original_presets = presets.read_bytes().decode("utf-8")
web_start = original_presets.index('name="Web"')
web_filter = original_presets.index('exclude_filter="', web_start) + len('exclude_filter="')


def exclude(extra, formats=(True, True)):
    # formats: (S3TC/BPTC for desktops, ETC2/ASTC for phones) of the models' video-memory textures (ADR-0027)
    text = original_presets[:web_filter] + extra + ", " + original_presets[web_filter:]
    text = re.sub(r"^vram_texture_compression/for_desktop=\w+$", f"vram_texture_compression/for_desktop={str(formats[0]).lower()}", text, flags=re.M)
    text = re.sub(r"^vram_texture_compression/for_mobile=\w+$", f"vram_texture_compression/for_mobile={str(formats[1]).lower()}", text, flags=re.M)
    presets.write_bytes(text.encode("utf-8"))


DESKTOP, PHONE = (True, False), (False, True)
try:
    # each next pack holds only what the packs before it do not (--export-patch). menu.pck and content.pck hold
    # the models' textures compressed for video memory: menu.pck / content.pck with S3TC for desktops,
    # menu.etc2.pck / content.etc2.pck with ETC2 for phones; the page fetches only the pair its GPU reads
    # (tools/pack_web.py). index.pck and story.pck have no model textures.
    exclude(unused + ", " + patterns(NOT_IN_START))
    run(godot, "--headless", "--path", ".", "--export-release", "Web", html)
    for suffix, formats in (("", DESKTOP), (".etc2", PHONE)):
        menu, content = html.with_name(f"menu{suffix}.pck"), html.with_name(f"content{suffix}.pck")
        exclude(unused + ", " + patterns(NOT_IN_MENU), formats)
        run(godot, "--headless", "--path", ".", "--export-patch", "Web", menu, "--patches", html.with_suffix(".pck"))
        exclude(unused + ", " + patterns(STORY), formats)
        run(godot, "--headless", "--path", ".", "--export-patch", "Web", content,
            "--patches", f"{html.with_suffix('.pck')},{menu}")
    exclude(unused, DESKTOP)
    run(godot, "--headless", "--path", ".", "--export-patch", "Web", html.with_name("story.pck"),
        "--patches", f"{html.with_suffix('.pck')},{html.with_name('menu.pck')},{html.with_name('content.pck')}")
finally:
    presets.write_bytes(original_presets.encode("utf-8"))
pack_args = [sys.executable, "tools/pack_web.py", html]
if options.reuse_from:
    pack_args += ["--reuse-from", options.reuse_from]
if not options.ci:
    pack_args += ["--open-server", "--archive", "build/Camp-Z-Web.zip"]
run(*pack_args)
# Audio is opt-in: it is never included in a normal CI export or startup PCK.
radio_files = stage_radio(options.radio_dir, html.parent / "radio")
if radio_files and not options.ci:
    with ZipFile(PROJECT / "build" / "Camp-Z-Web.zip", "a", compression=ZIP_STORED) as archive:
        for path in radio_files:
            archive.write(path, f"radio/{path.name}")
# These files are intermediate Godot exports. The published page only uses the manifest's shards.
for name in ("menu", "menu.etc2", "content", "content.etc2", "story"):
    for suffix in (".pck", ".pck.gz"):
        html.with_name(name + suffix).unlink(missing_ok=True)
