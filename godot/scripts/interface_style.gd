## Shared colours, buttons and images for the camp interface.
const Icons = preload("res://scripts/ui_icons.gd")
const Rules = preload("res://scripts/rules.gd")
const DARK := Color("#141515d9")
const SURFACE := Color("#141413ed")
const EDGE := Color("#69645c")
const ORANGE := Color("#ffa01c")
const LIGHT := Color("#fff6e8")
const SOFT := Color("#d7cbbb")
const INTERFACE_FONT := preload("res://assets/fonts/RobotoCondensed.ttf")
const WORDMARK := preload("res://assets/ui/camp_z_wordmark.png")
const AMBER_BUTTON := preload("res://assets/ui/amber_button.webp")
const HERO_EMBLEMS := {"ranger": "pine", "doctor": "heart", "engineer": "build", "heavy": "armor"}

class RecordDecoration extends Control:
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		var centre := Vector2(size.x * 0.52, size.y * 0.51)
		draw_line(centre - Vector2(0, size.y * 0.27), centre + Vector2(0, size.y * 0.27),
			Color("#a78e6944"), 1.0, true)
		draw_line(Vector2(10, size.y - 1), Vector2(size.x - 10, size.y - 1), Color("#ed8618a6"), 1.0, true)
		var branch := PackedVector2Array([Vector2(22, 54), Vector2(10, 46), Vector2(5, 35),
			Vector2(4, 24), Vector2(8, 13), Vector2(16, 4)])
		var leaf := PackedVector2Array([Vector2(0, 0), Vector2(2, -4), Vector2(8, -7), Vector2(3, -1)])
		for side in [1.0, -1.0]:
			draw_set_transform(Vector2(0.0 if side > 0.0 else size.x, size.y * 0.21), 0.0, Vector2(side, size.y / 88.0))
			draw_polyline(branch, Color("#77511969"), 1.0, true)
			for i in range(1, branch.size()):
				var at := branch[i]
				var origin := Vector2(at.x if side > 0.0 else size.x - at.x, size.y * (0.21 + at.y / 88.0))
				draw_set_transform(origin, side * (0.4 - 0.13 * i), Vector2(side, 1.25))
				draw_colored_polygon(leaf, Color("#ad6a207f"))
				draw_set_transform(origin, side * (-0.2 + 0.09 * i), Vector2(-side, 1.25))
				draw_colored_polygon(leaf, Color("#bc762282"))

static func panel(fill := DARK, edge := EDGE, margin := 12, radius := 10) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1 if edge.a > 0.0 else 0)
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin
	box.content_margin_right = margin
	box.content_margin_top = margin
	box.content_margin_bottom = margin
	if edge.a > 0.0:
		box.shadow_color = Color(0, 0, 0, 0.32)
		box.shadow_size = 3
		box.shadow_offset = Vector2(0, 2)
	return box

static func button(widget: Button, icon := "", primary := false, accent := false, vertical_margin := -1) -> void:
	if icon != "":
		widget.icon = Icons.texture(icon)
		widget.expand_icon = true
		widget.add_theme_constant_override("icon_max_width", 23)
		widget.add_theme_constant_override("h_separation", 9)
		widget.add_theme_color_override("icon_normal_color", ORANGE if accent and not primary else LIGHT)
	widget.add_theme_color_override("font_color", LIGHT)
	widget.add_theme_color_override("font_hover_color", LIGHT)
	widget.add_theme_color_override("font_focus_color", LIGHT)
	widget.add_theme_color_override("font_pressed_color", LIGHT)
	widget.add_theme_color_override("font_hover_pressed_color", LIGHT)
	widget.add_theme_stylebox_override("focus", panel(Color.TRANSPARENT, LIGHT, 0))
	widget.add_theme_stylebox_override("normal", panel(Color("#171614d9"), EDGE))
	widget.add_theme_stylebox_override("hover", panel(Color("#332617ef"), ORANGE))
	widget.add_theme_stylebox_override("pressed", panel(Color("#5c310be8"), ORANGE))
	widget.add_theme_stylebox_override("hover_pressed", panel(Color("#683a12ef"), ORANGE))
	if primary:
		for state in ["normal", "hover", "pressed"]:
			var plate := StyleBoxTexture.new()
			plate.texture = AMBER_BUTTON
			plate.modulate_color = {"normal": Color.WHITE, "hover": Color(1.15, 1.12, 1.05), "pressed": Color("#d89b64")}[state]
			for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				plate.set_texture_margin(side, 13)
				plate.set_content_margin(side, 14)
			widget.add_theme_stylebox_override(state, plate)
		widget.add_theme_color_override("font_shadow_color", Color("#4d230f"))
		widget.add_theme_constant_override("shadow_offset_y", 2)
	if vertical_margin >= 0:
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var plate := widget.get_theme_stylebox(state)
			plate.content_margin_top = vertical_margin
			plate.content_margin_bottom = vertical_margin

static func graphic(parent: Control, texture: Texture2D, tint := Color.WHITE) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.modulate = tint
	parent.add_child(image)
	return image

static func hero_emblem(id: String) -> Texture2D:
	return Icons.texture(HERO_EMBLEMS[Rules.hero_class(id)])

static func hide_button_text(widget: Button) -> void:
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_shadow_color"]:
		widget.add_theme_color_override(state, Color.TRANSPARENT)

static func apply_bold(font: FontVariation) -> void:
	font.base_font = INTERFACE_FONT
	var text_server := TextServerManager.get_primary_interface()
	font.variation_opentype = {text_server.name_to_tag("wght"): 700}

class SwitchMark extends Control:
	var enabled := false

	func set_enabled(value: bool) -> void:
		if value != enabled:
			enabled = value
			queue_redraw()

	func _draw() -> void:
		var color := Color("#ff8a00") if enabled else Color("#666769")
		draw_rect(Rect2(6, 0, 12, 12), color)
		draw_circle(Vector2(6, 6), 6, color, true, -1, true)
		draw_circle(Vector2(18, 6), 6, color, true, -1, true)
		draw_circle(Vector2(18 if enabled else 6, 6), 4.8, Color.WHITE, true, -1, true)

static func option(widget: Button, title: String, glyph: String, width: int, with_switch: bool) -> void:
	button(widget)
	widget.icon = null
	widget.custom_minimum_size = Vector2(width, 43)
	widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	widget.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hide_button_text(widget)
	var image := graphic(widget, Icons.texture(glyph), LIGHT)
	image.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	image.offset_left = 9
	image.offset_right = 32
	image.offset_top = -12
	image.offset_bottom = 12
	var caption := Label.new()
	caption.name = "OptionCaption"
	caption.text = title
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 12)
	if title == "Полный экран":
		caption.add_theme_font_size_override("font_size", 10)
	widget.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	caption.offset_left = 38
	caption.offset_right = -34
	if with_switch:
		var indicator := SwitchMark.new()
		indicator.name = "OptionSwitch"
		indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
		widget.add_child(indicator)
		indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		indicator.offset_left = -33
		indicator.offset_right = -9
		indicator.offset_top = -6
		indicator.offset_bottom = 6
	else:
		var arrow := graphic(widget, Icons.texture("back"), LIGHT)
		arrow.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		arrow.offset_left = -24
		arrow.offset_right = -10
		arrow.offset_top = -7
		arrow.offset_bottom = 7
		arrow.pivot_offset = Vector2(7, 7)
		arrow.rotation = -PI / 2

static func set_option(widget: Button, title: String, value: String, enabled := false) -> void:
	widget.text = title if value == "" else "%s: %s" % [title, value]
	var caption := widget.get_node("OptionCaption") as Label
	caption.text = title if value == "" else "%s\n%s" % [title, value.capitalize()]
	var indicator := widget.get_node_or_null("OptionSwitch") as SwitchMark
	if indicator != null:
		indicator.set_enabled(enabled)
