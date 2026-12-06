## The monochrome atlas contains silhouettes isolated from the interface references.
const ATLAS := preload("res://assets/ui/reference_icons.png")
const SLOTS := ["home", "shop", "book", "settings", "info", "exit", "play", "sound",
	"screen", "fullscreen", "trophy", "coin", "controls", "person", "news", "chevron",
	"pine", "heart", "boot", "aim", "check", "back", "sun", "stamina",
	"armor", "camp", "squad", "weapon", "build", "fire", "jump", "reload",
	"pause", "moon", "run", "next", "map"]
static var textures: Dictionary = {}

static func texture(kind: String) -> AtlasTexture:
	if textures.has(kind):
		return textures[kind]
	var index := SLOTS.find(kind)
	if index < 0:
		return null
	var glyph := AtlasTexture.new()
	glyph.atlas = ATLAS
	glyph.region = Rect2(index % 8 * 48, (index >> 3) * 48, 48, 48)
	glyph.filter_clip = true
	textures[kind] = glyph
	return glyph

## Symbols outside the atlas are the existing line icons used by gameplay.
static func draw(item: CanvasItem, kind: String, c: Vector2, s: float, color: Color) -> void:
	var glyph := texture(kind)
	if glyph != null:
		item.draw_texture_rect(glyph, Rect2(c - Vector2.ONE * s * 1.25, Vector2.ONE * s * 2.5), false, color)
		return
	var w := maxf(2.0, s * 0.16)
	match kind:
		"fire":
			item.draw_arc(c, s * 0.62, 0, TAU, 32, color, w, true)
			for axis in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				item.draw_line(c + axis * s * 0.38, c + axis * s * 1.0, color, w, true)
			item.draw_circle(c, w * 0.75, color)
		"jump":
			for k in 2:
				var y := c.y + s * (0.05 + 0.45 * k) - s * 0.25
				item.draw_polyline(PackedVector2Array([Vector2(c.x - s * 0.62, y + s * 0.32), Vector2(c.x, y - s * 0.3), Vector2(c.x + s * 0.62, y + s * 0.32)]), color, w * 1.2, true)
		"reload":
			item.draw_arc(c, s * 0.62, -PI * 0.35, PI * 1.35, 28, color, w, true)
			var tip := c + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * s * 0.62
			item.draw_colored_polygon(PackedVector2Array([tip + Vector2(-s * 0.36, -s * 0.12), tip + Vector2(s * 0.12, s * 0.36), tip + Vector2(s * 0.2, -s * 0.3)]), color)
		"aim":
			item.draw_arc(c, s * 0.5, 0, TAU, 28, color, w, true)
			item.draw_line(c + Vector2(-s, 0), c + Vector2(-s * 0.25, 0), color, w, true)
			item.draw_line(c + Vector2(s * 0.25, 0), c + Vector2(s, 0), color, w, true)
			item.draw_line(c + Vector2(0, -s), c + Vector2(0, -s * 0.25), color, w, true)
			item.draw_line(c + Vector2(0, s * 0.25), c + Vector2(0, s), color, w, true)
		"build":
			var handle := PackedVector2Array([c + Vector2(-0.62, 0.78) * s, c + Vector2(-0.82, 0.58) * s, c + Vector2(0.12, -0.36) * s, c + Vector2(0.32, -0.16) * s])
			item.draw_colored_polygon(handle, color)
			var head := PackedVector2Array([c + Vector2(-0.18, -0.62) * s, c + Vector2(0.18, -0.98) * s, c + Vector2(0.92, -0.24) * s, c + Vector2(0.56, 0.12) * s])
			item.draw_colored_polygon(head, color)
		"shop":
			item.draw_rect(Rect2(c + Vector2(-0.7, -0.25) * s, Vector2(1.4, 1.05) * s), color)
			item.draw_arc(c + Vector2(0, -0.25) * s, s * 0.4, PI, TAU, 16, color, w, true)
		"menu":
			for k in 3:
				var y := c.y + (k - 1) * s * 0.5
				item.draw_line(Vector2(c.x - s * 0.7, y), Vector2(c.x + s * 0.7, y), color, w * 1.15, true)
		"pause":
			item.draw_rect(Rect2(c + Vector2(-0.55, -0.7) * s, Vector2(0.38, 1.4) * s), color)
			item.draw_rect(Rect2(c + Vector2(0.17, -0.7) * s, Vector2(0.38, 1.4) * s), color)
		"close":
			item.draw_line(c + Vector2(-0.6, -0.6) * s, c + Vector2(0.6, 0.6) * s, color, w * 1.3, true)
			item.draw_line(c + Vector2(0.6, -0.6) * s, c + Vector2(-0.6, 0.6) * s, color, w * 1.3, true)
		"swap":
			item.draw_line(c + Vector2(-0.75, -0.3) * s, c + Vector2(0.6, -0.3) * s, color, w, true)
			item.draw_colored_polygon(PackedVector2Array([c + Vector2(0.85, -0.3) * s, c + Vector2(0.45, -0.62) * s, c + Vector2(0.45, 0.02) * s]), color)
			item.draw_line(c + Vector2(0.75, 0.35) * s, c + Vector2(-0.6, 0.35) * s, color, w, true)
			item.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.85, 0.35) * s, c + Vector2(-0.45, 0.03) * s, c + Vector2(-0.45, 0.67) * s]), color)
		"camp":
			var flame := PackedVector2Array()
			for k in 25:
				var t := float(k) / 24.0 * TAU
				var r := s * (0.52 + 0.4 * pow(maxf(0.0, -sin(t)), 3.0))
				flame.append(c + Vector2(cos(t) * s * 0.52 * (1.0 - 0.45 * maxf(0.0, -sin(t))), sin(t) * r * 1.1) + Vector2(0, s * 0.15))
			item.draw_colored_polygon(flame, color)
		"eye":
			var lid := PackedVector2Array()
			for k in 17:
				var t := float(k) / 16.0 * PI
				lid.append(c + Vector2(-cos(t) * s * 0.95, -sin(t) * s * 0.55))
			for k in 17:
				var t := float(k) / 16.0 * PI
				lid.append(c + Vector2(cos(t) * s * 0.95, sin(t) * s * 0.55))
			item.draw_polyline(lid, color, w, true)
			item.draw_circle(c, s * 0.3, color)
		"phone":
			item.draw_rect(Rect2(c - Vector2(0.45, 0.8) * s, Vector2(0.9, 1.6) * s), color, false, w)
			item.draw_circle(c + Vector2(0, 0.6) * s, w * 0.6, color)
		# night kinds (assets/nights/nights.tres "icon")
		"moon":
			item.draw_arc(c + Vector2(-0.08, 0) * s, s * 0.52, PI * 0.3, PI * 1.7, 24, color, s * 0.4, true)
		"drop":
			var drop := PackedVector2Array([c + Vector2(0, -0.95) * s])
			for k in 17:
				var t := -PI * 0.1 + float(k) / 16.0 * PI * 1.2
				drop.append(c + Vector2(0, 0.2) * s + Vector2(cos(t), sin(t)) * s * 0.58)
			item.draw_colored_polygon(drop, color)
		"fog":
			for k in 3:
				var y := c.y + (k - 1) * s * 0.5
				var shift := s * (0.18 if k == 1 else -0.1)
				item.draw_line(Vector2(c.x - s * 0.8 + shift, y), Vector2(c.x + s * 0.8 + shift, y), color, w * 1.2, true)
		"paw":
			item.draw_circle(c + Vector2(0, 0.35) * s, s * 0.38, color)
			for toe in [Vector2(-0.58, -0.12), Vector2(-0.22, -0.55), Vector2(0.22, -0.55), Vector2(0.58, -0.12)]:
				item.draw_circle(c + toe * s, s * 0.17, color)
		"dark":
			item.draw_arc(c, s * 0.7, 0, TAU, 28, color, w, true)
			item.draw_line(c + Vector2(-0.75, 0.75) * s, c + Vector2(0.75, -0.75) * s, color, w * 1.1, true)
		"castle":
			item.draw_rect(Rect2(c + Vector2(-0.7, -0.2) * s, Vector2(1.4, 0.95) * s), color)
			for k in 3:
				item.draw_rect(Rect2(c + Vector2(-0.7 + k * 0.53, -0.62) * s, Vector2(0.34, 0.42) * s), color)
		"skull":
			item.draw_circle(c + Vector2(0, -0.12) * s, s * 0.62, color)
			item.draw_rect(Rect2(c + Vector2(-0.34, 0.3) * s, Vector2(0.68, 0.45) * s), color)
			var hole := Color(0.08, 0.06, 0.04, 0.9)
			item.draw_circle(c + Vector2(-0.24, -0.1) * s, s * 0.16, hole)
			item.draw_circle(c + Vector2(0.24, -0.1) * s, s * 0.16, hole)
		"coin":
			item.draw_circle(c, s * 0.72, color)
			item.draw_arc(c, s * 0.48, 0, TAU, 24, Color(0.08, 0.06, 0.04, 0.55), w * 0.8, true)
