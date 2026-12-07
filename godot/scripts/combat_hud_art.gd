## Shared raster glyphs and the timed kill streak plate in the combat HUD.
const ATLAS := preload("res://assets/ui/hud_combat_icons.png")
const SLOTS := ["gold", "weapon", "kills", "pause", "settings", "reticle", "claws", "bolt"]
static var icons: Dictionary = {}

static func icon(name: String) -> AtlasTexture:
	if not icons.has(name):
		var slot := SLOTS.find(name)
		var texture := AtlasTexture.new()
		texture.atlas = ATLAS
		texture.region = Rect2(slot % 4 * 64 + 3, (slot >> 2) * 64 + 3, 58, 58)
		texture.filter_clip = true
		icons[name] = texture
	return icons[name]

class Streak extends Control:
	const WIDTH := 320.0
	const HEIGHT := 46.0
	const GOLD := Color("#ffba15")
	const INK := Color("#f0dfc5")
	const TITLE := "Серия убийств"
	var outline := PackedVector2Array([
		Vector2(278, 5), Vector2(25, 5), Vector2(19, 8), Vector2(7, 24),
		Vector2(3, 36), Vector2(6, 41), Vector2(14, 42), Vector2(269, 42),
	])
	var face := FontVariation.new()
	var reticle: Texture2D
	var bolt: Texture2D
	var track := StyleBoxFlat.new()
	var fill := StyleBoxFlat.new()
	var count := 0
	var ratio := 0.0
	var title_width := 0.0

	func _init(font: Font, target_art: Texture2D, bolt_art: Texture2D) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.base_font = font
		face.variation_transform = Transform2D(Vector2.RIGHT, Vector2(-0.17, 1.0), Vector2.ZERO)
		face.variation_embolden = 0.65
		title_width = face.get_string_size(TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
		reticle = target_art
		bolt = bolt_art
		track.bg_color = Color("#311b11")
		track.border_color = Color("#cf8a44")
		track.set_border_width_all(1)
		track.set_corner_radius_all(4)
		fill.bg_color = GOLD
		fill.set_corner_radius_all(4)
		hide()

	func show_progress(kills: int, remaining: float) -> void:
		visible = kills >= 2 and remaining > 0.0
		if visible and (kills != count or remaining != ratio):
			count = kills
			ratio = remaining
			queue_redraw()

	func _draw() -> void:
		draw_polygon(outline, PackedColorArray([
			Color("#30170834"), Color("#26180eef"), Color("#2b190dfa"), Color("#302011fa"),
			Color("#402113ef"), Color("#371a0ce4"), Color("#321807e9"), Color("#38251472"),
		]))
		draw_polyline(outline, Color("#fd6b0b21"), 10.0, true)
		draw_polyline(outline, Color("#fb7f154d"), 5.0, true)
		var rim := Color("#ffae67ef")
		var tail := Color("#ffae672b")
		draw_polyline_colors(outline, PackedColorArray([tail, rim, rim, rim, rim, rim, rim, tail]), 1.5, true)
		draw_texture_rect(reticle, Rect2(15, 0, 42, 42), false)
		draw_texture_rect(bolt, Rect2(259, -4, 60, 40), false, Color(1.0, 0.79, 0.42, 0.92))
		draw_string(face, Vector2(61, 28), TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, INK)
		draw_string(face, Vector2(70 + title_width, 29), "×%d" % count, HORIZONTAL_ALIGNMENT_LEFT, 65, 30, GOLD)
		draw_style_box(track, Rect2(51, 35, 219, 7))
		draw_style_box(fill, Rect2(52, 36, 217 * ratio, 6))
