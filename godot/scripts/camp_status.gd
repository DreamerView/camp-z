## A world-space status card. Its UI texture redraws only when the values change.
extends Sprite3D

const Style = preload("res://scripts/interface_style.gd")
const Icons := preload("res://assets/ui/camp_status_icons.png")
const Rules = preload("res://scripts/rules.gd")
const CARD_SIZE := Vector2i(368, 120)
const AMBER := Color("#f69919")

var view := SubViewport.new()
var health_label: Label
var squad_label: Label
var health_bar: TextureProgressBar
var dots: Array[Panel] = []
var occupied := Style.panel(AMBER, Color.TRANSPARENT, 0, 8)
var vacant := Style.panel(Color("#464442"), Color.TRANSPARENT, 0, 8)

func _ready() -> void:
	view.size = CARD_SIZE
	view.transparent_bg = true
	view.disable_3d = true
	view.gui_disable_input = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	texture = view.get_texture()
	pixel_size = 0.0075
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	visibility_range_end = 18.0

	var card := Control.new()
	card.size = Vector2(CARD_SIZE)
	view.add_child(card)
	panel(card, Rect2(3, 3, 362, 57), Style.panel(Color("#171615e8"), Color("#34312e"), 0, 15))
	panel(card, Rect2(3, 67, 362, 49), Style.panel(Color("#171615ee"), Color("#34312e"), 0, 15))
	badge(card, Rect2(8, 8, 48, 47), 0)
	badge(card, Rect2(8, 71, 48, 41), 2)
	write(card, "Лагерь", Rect2(72, 9, 88, 28))
	write(card, "Отряд", Rect2(72, 76, 75, 29))
	divider(card, Vector2(164, 12))
	divider(card, Vector2(146, 80))
	divider(card, Vector2(245, 80))
	icon(card, 1, Rect2(195, 12, 23, 23))
	health_label = write(card, "", Rect2(231, 9, 124, 28))
	squad_label = write(card, "", Rect2(171, 76, 66, 29))

	health_bar = TextureProgressBar.new()
	health_bar.nine_patch_stretch = true
	health_bar.stretch_margin_left = 5
	health_bar.stretch_margin_right = 5
	health_bar.texture_under = ribbon(Color("#344432"), Color("#1c2919"))
	health_bar.texture_progress = ribbon(Color("#88ed48"), Color("#44b71b"))
	card.add_child(health_bar)
	health_bar.position = Vector2(72, 42)
	health_bar.size = Vector2(279, 9)
	panel(card, Rect2(266, 76, 86, 31), Style.panel(Color("#111110a0"), Color("#282625"), 0, 14))
	# one dot per follower place: Rules.SQUAD_MAX, one more with the military outpost's barracks (shown as needed)
	for index in Rules.SQUAD_MAX + 1:
		dots.append(panel(card, Rect2(276 + index * 26, 83, 15, 15), vacant))
	set_values(380.0, 380.0, 1)

func warm_up_sprite() -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = pixel_size
	sprite.billboard = billboard
	return sprite

func set_values(hp: float, max_hp: float, squad_count: int, squad_limit := Rules.SQUAD_MAX) -> void:
	var hp_text := "Разрушен" if hp <= 0 else "%d / %d" % [ceili(hp), int(max_hp)]
	var count_text := "%d / %d" % [squad_count, squad_limit]
	var fill := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0) * 100.0
	if health_label.text == hp_text and squad_label.text == count_text and is_equal_approx(health_bar.value, fill):
		return
	health_label.text = hp_text
	health_bar.value = fill
	if squad_label.text != count_text:
		squad_label.text = count_text
		var shown := mini(squad_limit, dots.size())
		var gap := 26.0 if shown <= 3 else 19.0          # four places still fit the 86 px panel
		for index in dots.size():
			dots[index].visible = index < shown
			dots[index].position.x = 276.0 + index * gap - (4.0 if shown > 3 else 0.0)
			dots[index].add_theme_stylebox_override("panel", occupied if index < squad_count else vacant)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

func panel(parent: Control, rect: Rect2, skin: StyleBox) -> Panel:
	var tile := Panel.new()
	tile.position = rect.position
	tile.size = rect.size
	tile.add_theme_stylebox_override("panel", skin)
	parent.add_child(tile)
	return tile

func ribbon(top: Color, bottom: Color) -> ImageTexture:
	var image := Image.create_empty(14, 9, false, Image.FORMAT_RGBA8)
	for y in image.get_height():
		for x in image.get_width():
			var centre := Vector2(clampf(x + 0.5, 4.5, 9.5), 4.5)
			var pixel := top.lerp(bottom, y / 8.0)
			pixel.a = clampf(5.0 - centre.distance_to(Vector2(x + 0.5, y + 0.5)), 0.0, 1.0)
			image.set_pixel(x, y, pixel)
	return ImageTexture.create_from_image(image)

func write(parent: Control, caption: String, rect: Rect2) -> Label:
	var label := Label.new()
	label.text = caption
	label.position = rect.position
	label.size = rect.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", Style.INTERFACE_FONT)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Style.LIGHT)
	parent.add_child(label)
	return label

func divider(parent: Control, at: Vector2) -> void:
	var rule := ColorRect.new()
	rule.color = Color("#9b95875e")
	rule.position = at
	rule.size = Vector2(1, 22)
	parent.add_child(rule)

func badge(parent: Control, rect: Rect2, index: int) -> void:
	panel(parent, rect, Style.panel(Color("#211f1c"), Color("#544637"), 0, 11))
	icon(parent, index, Rect2(rect.get_center() - Vector2(17, 16), Vector2(34, 32)))

func icon(parent: Control, index: int, rect: Rect2) -> void:
	var atlas := AtlasTexture.new()
	atlas.atlas = Icons
	atlas.region = Rect2(index * 64, 0, 64, 64)
	atlas.filter_clip = true
	var glyph := Style.graphic(parent, atlas)
	glyph.position = rect.position
	glyph.size = rect.size
