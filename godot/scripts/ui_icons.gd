## The interface icons: one white atlas drawn as vectors (tools/make_ui_icons.py -> assets/ui/ui_icons.svg), 96 px
## cells with mipmaps after import, so the same glyph is sharp at 14 px and on a big touch button.
const ATLAS := preload("res://assets/ui/ui_icons.svg")
const CELL := 96.0
const COLUMNS := 8
const SLOTS := [
	"home", "shop", "book", "settings", "info", "exit", "play", "sound",
	"mute", "screen", "fullscreen", "trophy", "coin", "person", "squad", "radio",
	"pine", "heart", "cross", "medkit", "boot", "aim", "check", "back",
	"next", "sun", "moon", "stamina", "armor", "shield", "camp", "weapon",
	"build", "wrench", "fire", "ammo", "jump", "reload", "pause", "run",
	"map", "skull", "crate", "fence", "lock", "close", "up", "eye",
	"clock", "copy", "phone", "drop", "fog", "paw", "dark", "castle",
	"news", "dots",
]
static var textures: Dictionary = {}

static func texture(kind: String) -> AtlasTexture:
	if textures.has(kind):
		return textures[kind]
	var index := SLOTS.find(kind)
	if index < 0:
		push_warning("no interface icon \"%s\"" % kind)
		return null
	var glyph := AtlasTexture.new()
	glyph.atlas = ATLAS
	glyph.region = Rect2(index % COLUMNS * CELL, floorf(float(index) / COLUMNS) * CELL, CELL, CELL)
	glyph.filter_clip = true
	textures[kind] = glyph
	return glyph

## The glyph on a canvas item's own drawing, centred at `c`; `s` is about half its side.
static func draw(item: CanvasItem, kind: String, c: Vector2, s: float, color: Color) -> void:
	var glyph := texture(kind)
	if glyph != null:
		item.draw_texture_rect(glyph, Rect2(c - Vector2.ONE * s * 1.15, Vector2.ONE * s * 2.3), false, color)
