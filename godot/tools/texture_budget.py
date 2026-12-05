"""Import settings for the textures the game ships: lossy WebP and a size limit per kind of texture.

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
# (path pattern, size limit in pixels): first match wins; 0 = keep the size.
RULES = [
    (r"^assets/camp(-optimized)?/level_\d+_texture_pbr_[^/]*\.jpg$", 2048),          # camp colour: big and close
    (r"^assets/camp(-optimized)?/", 1024),                                           # camp normal / ORM
    (r"^assets/models(-optimized)?/(pistol|shotgun|m4|m14|ak47|rifle)_[^/]*_(normal|metallic)[^/]*$", 512),
    (r"^assets/models(-optimized)?/(pistol|shotgun|m4|m14|ak47|rifle)_", 1024),       # weapon colour
    (r"^assets/models(-optimized)?/[^/]*_(normal|orm)[^/]*$", 512),                  # character normal / ORM
    (r"^assets/models(-optimized)?/", 1024),                                         # character colour
    (r"^assets/textures/", 0),                                                       # ground: tiled, keep
    (r"^assets/ui/", 0),                                                             # menu picture: full screen
]
SKIP = ("build/", "tools/", ".godot/")


def limit_for(path: str):
    for pattern, size in RULES:
        if re.search(pattern, path):
            return size
    return None


def updated(text: str, size: int) -> str:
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
        size = limit_for(path)
        if size is None:
            continue
        new = updated(text, size)
        if new == text:
            continue
        changed += 1
        print(f"{path}: lossy {QUALITY}, limit {size or 'none'}")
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
