"""Draws the interface icon atlas: assets/ui/ui_icons.svg (8 columns of 64x64 cells, white on transparent).

The SVG is the source and the shipped texture: Godot rasterises it on import (svg/scale in its .import). Every
glyph is drawn here in one style - solid shapes, round joins, strokes of 5-7 units - so a new icon is one more
entry in ICONS. The order of the entries is the order of the cells; scripts/ui_icons.gd SLOTS must match it
(the script prints the list).

    py tools/make_ui_icons.py
"""
import math
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/ui/ui_icons.svg"
COLUMNS = 8


def p(d, extra=""):
    return f'<path d="{d}" {extra}/>'


def s(d, w=6, extra=""):
    return f'<path d="{d}" fill="none" stroke="#fff" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" {extra}/>'


def c(x, y, r):
    return f'<circle cx="{x}" cy="{y}" r="{r}"/>'


def ring(x, y, r, w=6):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="none" stroke="#fff" stroke-width="{w}"/>'


def r(x, y, w, h, rx=2):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}"/>'


def hole_circle(x, y, rad):
    """A circle sub-path wound for fill-rule evenodd holes."""
    return f"M{x - rad} {y}a{rad} {rad} 0 1 0 {2 * rad} 0a{rad} {rad} 0 1 0 {-2 * rad} 0Z"


EO = 'fill-rule="evenodd"'


def gear():
    teeth, outer, inner = 8, 26, 19.5
    points = []
    for k in range(teeth):
        a = k * 2 * math.pi / teeth
        for da, rad in ((-0.30, inner), (-0.19, outer), (0.19, outer), (0.30, inner)):
            points.append((32 + rad * math.cos(a + da), 32 + rad * math.sin(a + da)))
    d = "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in points) + "Z" + hole_circle(32, 32, 9)
    return p(d, EO)


def sun():
    rays = ""
    for k in range(8):
        a = k * math.pi / 4
        rays += f"M{32 + 20 * math.cos(a):.1f} {32 + 20 * math.sin(a):.1f}L{32 + 26 * math.cos(a):.1f} {32 + 26 * math.sin(a):.1f}"
    return c(32, 32, 12.5) + s(rays, 5)


ICONS = {
    "home": p("M32 8L6 31h8v24h13V39h10v16h13V31h8Z"),
    "shop": p("M22 16v-3a10 8 0 0 1 20 0v3h2a9 9 0 0 1 9 9v25a6 6 0 0 1-6 6H17a6 6 0 0 1-6-6V25a9 9 0 0 1 9-9ZM28 16h8v-3a4 3 0 0 0-8 0ZM18 33v5h10v4h8v-4h10v-5Z", EO),
    "book": p("M6 13c9-3 18-2 24 3v38c-6-5-15-6-24-3ZM58 13c-9-3-18-2-24 3v38c6-5 15-6 24-3Z"),
    "settings": gear(),
    "info": p("M6 32a26 26 0 1 0 52 0a26 26 0 1 0-52 0ZM28.5 28h7v19h-7ZM28 20a4 4 0 1 0 8 0a4 4 0 1 0-8 0Z", EO),
    "exit": s("M36 10H14v44h22", 6) + s("M28 32h26M44 21l11 11l-11 11", 6),
    "play": p("M17 10.5v43a2 2 0 0 0 3 1.7l35-21.500a2 2 0 0 0 0-3.400L20 8.800a2 2 0 0 0-3 1.700Z"),
    "sound": p("M6 24h11l15-13v42L17 40H6Z") + s("M41 24c4 4 4 12 0 16M48 16c9 9 9 23 0 32", 5),
    "mute": p("M6 24h11l15-13v42L17 40H6Z") + s("M42 24l15 16M57 24L42 40", 5),
    "screen": p("M7 11h50a3 3 0 0 1 3 3v30a3 3 0 0 1-3 3H7a3 3 0 0 1-3-3V14a3 3 0 0 1 3-3ZM10 17v24h44V17Z", EO) + r(20, 51, 24, 5),
    "fullscreen": s("M10 24V10h14M40 10h14v14M54 40v14H40M24 54H10V40", 6),
    "trophy": p("M17 8h30v5h9v8c0 8-5 12-11 13c-2 4-5 6-9 7v7h9v8H19v-8h9v-7c-4-1-7-3-9-7C13 33 8 29 8 21v-8h9ZM17 18h-4v3c0 4 2 6 4 7ZM47 18v10c2-1 4-3 4-7v-3Z", EO),
    "coin": p("M6 32a26 26 0 1 0 52 0a26 26 0 1 0-52 0ZM29 13h6v5c5 1 9 4 9 9h-7c0-2-2-3-5-3s-5 1-5 3c0 6 18 2 18 13c0 5-4 8-10 9v5h-6v-5c-6-1-10-4-10-10h7c0 3 3 4 6 4s6-1 6-3c0-6-18-2-18-13c0-5 4-8 9-9Z", EO),
    "person": c(32, 19, 12) + p("M9 56c0-13 9-21 23-21s23 8 23 21Z"),
    "squad": c(32, 20, 9.500) + p("M15 54c0-12 7-19 17-19s17 7 17 19Z") + c(12, 25, 6.500) + c(52, 25, 6.500)
    + p("M2 49c0-8 4-14 11-14c2 0 4 .5 5 1.500c-4 3-6 7-7 12.500ZM62 49c0-8-4-14-11-14c-2 0-4 .5-5 1.500c4 3 6 7 7 12.500Z"),
    "radio": p("M20 22h24a5 5 0 0 1 5 5v27a5 5 0 0 1-5 5H20a5 5 0 0 1-5-5V27a5 5 0 0 1 5-5ZM22 29v9h20v-9ZM23 44v4h7v-4ZM34 44v4h7v-4Z", EO) + r(20, 3, 5, 20, 2.500) + s("M33 14c3-3 3-6 0-9M41 17c5-5 5-10 0-15", 4),
    "pine": p("M32 4L18 23h6L12 39h9L8 53h20v8h8v-8h20L43 39h9L40 23h6Z"),
    "heart": p("M32 56C12 42 5 33 5 22C5 13 11 8 18.500 8C24 8 29 11 32 16C35 11 40 8 45.500 8C53 8 59 13 59 22C59 33 52 42 32 56Z"),
    "cross": p("M23 8h18v15h15v18H41v15H23V41H8V23h15Z"),
    "medkit": p("M22 15v-3a5 5 0 0 1 5-5h10a5 5 0 0 1 5 5v3h11a5 5 0 0 1 5 5v30a5 5 0 0 1-5 5H11a5 5 0 0 1-5-5V20a5 5 0 0 1 5-5ZM28 15h8v-2h-8ZM28 24v7h-7v8h7v7h8v-7h7v-8h-7v-7Z", EO),
    "boot": p("M16 6h19v20c4 6 10 8 16 9c5 1 7 4 7 9v3H14V30ZM14 51h44v7H36l-3-3l-3 3H14Z"),
    "aim": ring(32, 32, 18, 5) + s("M32 5v16M32 43v16M5 32h16M43 32h16", 5) + c(32, 32, 3),
    "check": s("M11 34l14 14l28-31", 8),
    "back": s("M40 11L19 32l21 21", 7),
    "next": s("M24 11l21 21l-21 21", 7),
    "sun": sun(),
    "moon": p("M42 7A26 26 0 1 0 58 41A22 22 0 0 1 42 7Z"),
    "stamina": p("M38 3L12 36h16l-6 25L52 26H34Z"),
    "armor": p("M18 6l7 1c1 6 13 6 14 0l7-1l3 14c1 5 4 7 8 8v25c-8 4-16 6-25 6S15 57 7 53V28c4-1 7-3 8-8ZM15 35v6h14v-6ZM35 35v6h14v-6ZM15 45v5h14v-5ZM35 45v5h14v-5Z", EO),
    "shield": p("M32 4c8 5 16 7 24 7c1 24-6 40-24 49C14 51 7 35 8 11c8 0 16-2 24-7Z"),
    "camp": p("M29 9l3 4l3-4l5 3l-4 6l24 37H39L32 39l-7 16H4l24-37l-4-6Z"),
    "weapon": p("M5 17h47l2-3h3v3h2v13H41c-1 6-4 9-9 9h-5l-5 15H8l6-23H7a2 2 0 0 1-2-2ZM28 30l-1 4h4c2 0 3-1 4-4Z", EO),
    "build": p("M12 15L23 5c9 0 16 3 21 9l-5 5l4 4l-8 8l-4-4l-4 4l-8-8c0-3-2-5-7-8Z") + s("M36 30L53 51", 9),
    "wrench": p("M57 18a15 15 0 0 1-20 16L18 55a7 7 0 0 1-10-10L29 26A15 15 0 0 1 45 7l-8 8l2 9l9 2Z"),
    "fire": p("M32 3c7 7 10 14 10 23H22C22 17 25 10 32 3ZM22 30h20v22H22ZM20 55h24v6H20Z"),
    "ammo": p("M13 8c4 5 6 9 6 15H7C7 17 9 13 13 8ZM32 8c4 5 6 9 6 15H26c0-6 2-10 6-15ZM51 8c4 5 6 9 6 15H45c0-6 2-10 6-15ZM7 27h12v21H7ZM26 27h12v21H26ZM45 27h12v21H45ZM5 51h16v6H5ZM24 51h16v6H24ZM43 51h16v6H43Z"),
    "jump": s("M14 33L32 15l18 18", 8) + s("M14 52L32 34l18 18", 8),
    "reload": s("M52 20A23 23 0 0 0 11 26M12 44A23 23 0 0 0 53 38", 6) + p("M57 7v19H38ZM7 57V38h19Z"),
    "pause": r(15, 10, 12, 44, 3) + r(37, 10, 12, 44, 3),
    "run": c(41, 10, 6.500) + s("M36 22L27 37l12 8l-2 15M27 37l-5 11l-14 1M36 22L22 21l-7 10M36 22l7 10l11 1", 7),
    "map": p("M5 13l16-6v44L5 57ZM24 7l16 6v44l-16-6ZM43 13l16-6v44l-16 6Z"),
    "skull": p("M32 5C17 5 7 15 7 28c0 8 3 13 9 17v8a4 4 0 0 0 4 4h24a4 4 0 0 0 4-4v-8c6-4 9-9 9-17C57 15 47 5 32 5ZM16 31a6.500 6.500 0 1 0 13 0a6.500 6.500 0 1 0-13 0ZM35 31a6.500 6.500 0 1 0 13 0a6.500 6.500 0 1 0-13 0ZM32 38l4 8h-8ZM25 51v6h3v-6ZM36 51v6h3v-6Z", EO),
    "crate": p("M8 10h48a3 3 0 0 1 3 3v38a3 3 0 0 1-3 3H8a3 3 0 0 1-3-3V13a3 3 0 0 1 3-3ZM11 24v16h42V24ZM11 16v3h42v-3ZM11 45v3h42v-3Z", EO) + p("M17 24h8l22 16h-8Z"),
    "fence": p("M6 18l6-8l6 8v5h5v-5l6-8l6 8v5h5v-5l6-8l6 8v38H40v-7h-5v7H23v-7h-5v7H6ZM18 30v12h5V30ZM35 30v12h5V30Z", EO),
    "lock": p("M16 27v-7a16 16 0 0 1 32 0v7h2a4 4 0 0 1 4 4v23a4 4 0 0 1-4 4H14a4 4 0 0 1-4-4V31a4 4 0 0 1 4-4ZM23 27h18v-7a9 9 0 0 0-18 0ZM29 38v10h6V38Z", EO),
    "close": s("M15 15l34 34M49 15L15 49", 7),
    "up": s("M32 54V13M14 30l18-18l18 18", 8),
    "eye": p("M3 32C10 19 20 12 32 12s22 7 29 20c-7 13-17 20-29 20S10 45 3 32ZM21 32a11 11 0 1 0 22 0a11 11 0 1 0-22 0Z", EO) + c(32, 32, 5.500),
    "clock": ring(32, 32, 23, 6) + s("M32 18v15l10 6", 5),
    "copy": p("M8 5h28a3 3 0 0 1 3 3v8h-6v-5H11v28h5v6H8a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3Z") + r(21, 20, 37, 39, 4),
    "phone": p("M20 4h24a5 5 0 0 1 5 5v46a5 5 0 0 1-5 5H20a5 5 0 0 1-5-5V9a5 5 0 0 1 5-5ZM21 12v36h22V12ZM29 52v4h6v-4Z", EO),
    "drop": p("M32 4C43 19 50 28 50 40a18 18 0 0 1-36 0C14 28 21 19 32 4Z"),
    "fog": s("M8 18h34M52 18h4M16 32h40M6 32h1M10 46h28M48 46h8", 6),
    "paw": p("M32 30c9 0 17 9 17 18c0 6-4 9-9 8c-5-1-11-1-16 0c-5 1-9-2-9-8c0-9 8-18 17-18Z") + c(11, 28, 6.500) + c(24, 16, 7) + c(40, 16, 7) + c(53, 28, 6.500),
    "dark": p("M32 6A26 26 0 1 0 32 58A26 26 0 1 0 32 6ZM32 13A19 19 0 0 1 32 51Z", EO),
    "castle": p("M8 8h9v7h8V8h14v7h8V8h9v20h-5v28H39V44a7 7 0 0 0-14 0v12H13V28H8Z"),
    "news": p("M10 8h34a3 3 0 0 1 3 3v36h5V20h5v30a7 7 0 0 1-7 7H14a7 7 0 0 1-7-7V11a3 3 0 0 1 3-3ZM14 15v12h14V15ZM32 15v4h9v-4ZM32 23v4h9v-4ZM14 33v4h27v-4ZM14 42v4h27v-4Z", EO),
    "dots": c(13, 32, 5.500) + c(32, 32, 5.500) + c(51, 32, 5.500),
}


def main():
    rows = -(-len(ICONS) // COLUMNS)
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{COLUMNS * 64}" height="{rows * 64}" viewBox="0 0 {COLUMNS * 64} {rows * 64}" fill="#fff">']
    for index, (name, body) in enumerate(ICONS.items()):
        # a 5% margin keeps neighbours apart when the atlas is sampled with mipmaps
        x, y = index % COLUMNS * 64 + 3.2, index // COLUMNS * 64 + 3.2
        parts.append(f'<g id="{name}" transform="translate({x} {y}) scale(0.9)">{body}</g>')
    parts.append("</svg>\n")
    OUT.write_text("\n".join(parts), encoding="utf-8", newline="\n")
    print(len(ICONS), "icons,", rows, "rows ->", OUT.relative_to(ROOT).as_posix())
    print("const SLOTS := [" + ", ".join(f'"{n}"' for n in ICONS) + "]")


if __name__ == "__main__":
    main()
