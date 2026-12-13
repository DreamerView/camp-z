"""Import settings for the textures the game ships: a size limit and a compression per kind of texture.
Model textures are compressed for video memory ("vram": S3TC/BPTC + ETC2/ASTC, ADR-0027); the rest is lossy WebP.

Godot imported every texture "Lossless" (PNG inside the pack): 1-4 MB each, ~80 MB in all, and the browser
decodes all of it at start. Lossy WebP is 5-10 times smaller and looks the same at game distances. On the
GPU both end up the same (uncompressed RGBA), so the limits below also cut memory and decoding time.

    py tools/texture_budget.py          # rewrite the .import files, drop the stale imports
    py tools/texture_budget.py --check  # list what would change, change nothing

Then import (tools/build_web.py does it) so Godot rebuilds the changed textures.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
QUALITY = 0.82
# (path pattern, size limit in pixels[, "lossless"]): first match wins; 0 = keep the size; None = leave the import as
# it is; "lossless" keeps the import's own compression (small interface art with sharp alpha edges).
RULES = [
    # HUD icons drawn at 13-15 px (scripts/hud.gd): 64 px leaves room for 3 device pixels per CSS pixel. The sources
    # are 1254 px (6 MB of video memory each); owner approved the limit (docs/WEB_FIRST_AUDIT.md, #6).
    (r"^assets/ui/(hud_health_icon|hud_armor_icon|stamina_lightning)\.png$", 64, "lossless"),
    (r"^assets/camp(-optimized)?/level_\d+_texture_pbr_[^/]*\.jpg$", 2048, "vram"),  # camp colour: big and close
    (r"^assets/camp(-optimized)?/", 1024, "vram"),                                   # camp normal / ORM
    (r"^assets/models(-optimized)?/command_[234]_.*(metallic|roughness|orm)[^/]*$", 512, "vram"),
    (r"^assets/models(-optimized)?/gun_station_[234]_.*(metallic|roughness|orm)[^/]*$", 512, "vram"),
    (r"^assets/models(-optimized)?/[^/]*_atlas\.png$", None),                         # foliage cards: as imported
    # wire cards (tools/import_wire_card.py): chain link 1.5 px wide at 1024 px, gone at 512
    (r"^assets/models(-optimized)?/[^/]*_card\.png$", 1024),
    # 2.10.0 (ADR-0027, approved by the owner): video-memory compression (S3TC on desktops, ETC2 on phones, each
    # browser fetches only its own packs, tools/build_web.py) takes 4-8 times less video memory than the
    # uncompressed RGBA of lossy WebP, so the models' textures come back up. Sizes are set by what the download
    # can carry: a compressed 2048 map is 2.7 MB in the pack (a normal map twice that), a 1024 one 0.7 MB.
    # big camp buildings, seen close and large on screen: colour 2048, normal 1024, metal/roughness 512
    (r"^assets/models(-optimized)?/(military_tent|military_barracks|engineering_workshop|watchtower|metal_gate|wooden_gate|survival_shelter|medical_tent_open|weapon_stall|primitive_gate|primitive_guard_post)_[^/]*_normal[^/]*$", 1024, "vram"),
    (r"^assets/models(-optimized)?/(military_tent|military_barracks|engineering_workshop|watchtower|metal_gate|wooden_gate|survival_shelter|medical_tent_open|weapon_stall|primitive_gate|primitive_guard_post)_[^/]*(metallic|roughness|orm)[^/]*$", 512, "vram"),
    (r"^assets/models(-optimized)?/(military_tent|military_barracks|engineering_workshop|watchtower|metal_gate|wooden_gate|survival_shelter|medical_tent_open|weapon_stall|primitive_gate|primitive_guard_post)_", 2048, "vram"),
    # small props (a lantern, a canister, a radio...): a few dozen pixels on screen
    (r"^assets/models(-optimized)?/(kerosene_lantern|metal_barrel|wooden_chair|field_radio|supply_sack|lamp_post|ammo_box|fuel_canister)_[^/]*(metallic|roughness|orm)[^/]*$", 256, "vram"),
    (r"^assets/models(-optimized)?/(kerosene_lantern|metal_barrel|wooden_chair|field_radio|supply_sack|lamp_post|ammo_box|fuel_canister)_", 512, "vram"),
    (r"^assets/models(-optimized)?/[^/]*_(metallic|roughness|orm)[^/]*$", 256, "vram"),   # metal / roughness
    (r"^assets/models(-optimized)?/(pistol|shotgun|m4|m14|ak47|zombie_dog)[^/]*_normal[^/]*$", 512, "vram"),
    (r"^assets/(models|staff)(-optimized)?/", 1024, "vram"),                         # colour and normal maps
    (r"^assets/textures/", None),                                                    # ground and road masks: as imported
    (r"^assets/ui/", None),                                                          # interface art: as imported
]
SKIP = ("build/", "tools/", ".godot/")


def rule_for(path: str):
    for rule in RULES:
        if re.search(rule[0], path):
            return rule
    return None


def limit_for(path: str):
    rule = rule_for(path)
    return rule[1] if rule else None


def updated(text: str, size: int, kind: str = "") -> str:
    if kind == "vram":
        text = re.sub(r"^compress/mode=\d+$", "compress/mode=2", text, flags=re.M)
        text = re.sub(r"^compress/high_quality=\w+$", "compress/high_quality=false", text, flags=re.M)
        text = re.sub(r"^mipmaps/generate=\w+$", "mipmaps/generate=true", text, flags=re.M)
    elif kind != "lossless":
        text = re.sub(r"^compress/mode=\d+$", "compress/mode=1", text, flags=re.M)
        text = re.sub(r"^compress/lossy_quality=[0-9.]+$", f"compress/lossy_quality={QUALITY}", text, flags=re.M)
    return re.sub(r"^process/size_limit=\d+$", f"process/size_limit={size}", text, flags=re.M)


def main() -> None:
    check = "--check" in sys.argv
    changed = 0
    for imp in sorted(ROOT.rglob("*.import")):
        source = imp.with_suffix("")
        path = source.relative_to(ROOT).as_posix()
        if path.startswith(SKIP) or source.suffix.lower() not in (".jpg", ".jpeg", ".png", ".webp"):
            continue
        text = imp.read_text(encoding="utf-8")
        if 'importer="texture"' not in text:
            continue
        rule = rule_for(path)
        if rule is None or rule[1] is None:
            continue
        size = rule[1]
        kind = rule[2] if len(rule) > 2 else ""
        new = updated(text, size, kind)
        if new == text:
            continue
        changed += 1
        print(f"{path}: {kind or f'lossy {QUALITY}'}, limit {size or 'none'}")
        if check:
            continue
        imp.write_text(new, encoding="utf-8", newline="\n")
        # the old import would be reused as it is: drop it so Godot rebuilds the texture
        for dest in re.findall(r'"(res://\.godot/imported/[^"]+)"', text):
            for stale in (dest, dest.rsplit(".", 1)[0] + ".md5"):
                target = ROOT / stale.replace("res://", "")
                if target.exists():
                    target.unlink()
    print(f"{changed} textures {'would change' if check else 'changed'}")


if __name__ == "__main__":
    main()
