## The design system of the game: one set of tokens and components for the menu, the HUD, the camp journal,
## the pause, the results and the loading screen (ADR-0045). Nothing outside this file picks its own colours,
## fonts or button skins.
##
## The rules the components hold:
##   * type - Roboto Condensed for everything that is a heading, a label on a control or a number; Inter Tight for
##     sentences. Nothing is smaller than 13 px on a desktop and 12 px on a phone;
##   * surfaces - filled dark plates with no outline; hierarchy comes from how light a plate is. One amber accent,
##     only for what is chosen, what it costs and what is ready;
##   * over the live picture text always has an outline or a shade (shade()/band()) behind it.
const Icons = preload("res://scripts/ui_icons.gd")
const Rules = preload("res://scripts/rules.gd")
const BG := Color("#0d1012")
const DARK := Color("#0d1012e0")          # a plate over the live picture
const SURFACE := Color("#14181bf5")       # a panel that owns its part of the screen
const TILE := Color("#ffffff0d")          # a row or card on a panel
const EDGE := Color("#3b4145")
const ORANGE := Color("#eba13f")          # the accent: the Z of the logo, a little calmer
const LIGHT := Color("#f3eee2")
const SOFT := Color("#c6c3b8")
const MUT := Color("#9a9a91")
const INK := Color("#14181b")             # text on a light plate
const BLOOD := Color("#d2432f")
const SALMON := Color("#ee735b")          # refusals and losses, readable on dark
const ARMOR := Color("#7fa6c4")
const MOSS := Color("#a3bd7c")            # healthy, stamina, own people
const INTERFACE_FONT := preload("res://assets/fonts/InterTight.ttf")
const DISPLAY_FONT := preload("res://assets/fonts/RobotoCondensed.ttf")
const WORDMARK := preload("res://assets/ui/camp_z_wordmark.png")
const PORTRAITS := preload("res://assets/ui/hero_portraits.webp")
const WEAPONS := preload("res://assets/ui/weapon_icons.png")
const PORTRAIT_CELL := Vector2(192, 240)
const WEAPON_CELL := Vector2(256, 96)
const HERO_CLASSES := ["ranger", "doctor", "engineer", "heavy"]      # the columns of the portrait sheet
const HERO_EMBLEMS := {"ranger": "aim", "doctor": "cross", "engineer": "build", "heavy": "shield"}
const RADIUS := 4

static var _fonts := {}
static var _cells := {}
static var _shades := {}

# ---------------------------------------------------------------- type

static func _variation(base: Font, weight: int, spacing: int) -> FontVariation:
	var key := "%d:%d:%d" % [base.get_instance_id(), weight, spacing]
	if not _fonts.has(key):
		var font := FontVariation.new()
		font.base_font = base
		if base != INTERFACE_FONT:
			font.fallbacks = [INTERFACE_FONT]      # a browser has no system fonts: "∞" is only in this one
		font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		font.spacing_glyph = spacing
		_fonts[key] = font
	return _fonts[key]

## Headings, control labels, numbers.
static func display(weight := 600, spacing := 0) -> FontVariation:
	return _variation(DISPLAY_FONT, weight, spacing)

## Sentences.
static func body(weight := 400) -> FontVariation:
	return _variation(INTERFACE_FONT, weight, 0)

static func set_type(widget: Control, font: Font, size: int, color: Color) -> void:
	widget.add_theme_font_override("font", font)
	widget.add_theme_font_size_override("font_size", size)
	widget.add_theme_color_override("font_color", color)

## One line or paragraph. `title`: the display font; otherwise the body font.
static func text(parent: Control, value: String, size: int, color := LIGHT, title := false, weight := 0) -> Label:
	var label := Label.new()
	label.text = value
	set_type(label, display(weight if weight > 0 else 600) if title else body(weight if weight > 0 else 400), size, color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

## A sentence that wraps.
static func paragraph(parent: Control, value: String, size := 15, color := SOFT) -> Label:
	var label := text(parent, value, size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

## Small tracked capitals that name a group.
static func caption(parent: Control, value: String, color := MUT, size := 13) -> Label:
	var label := text(parent, value.to_upper(), size, color, true, 500)
	label.add_theme_font_override("font", display(500, 1))
	return label

## Text that lies straight on the live picture.
static func outlined(label: Control, size := 5) -> void:
	label.add_theme_constant_override("outline_size", size)
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.06, 0.62))

## "1 ночь", "3 ночи", "5 ночей".
static func plural(count: int, one: String, few: String, many: String) -> String:
	var tail := absi(count) % 100
	if tail in range(11, 15):
		return many
	match tail % 10:
		1: return one
		2, 3, 4: return few
	return many

static func nights(count: int) -> String:
	return "%d %s" % [count, plural(count, "ночь", "ночи", "ночей")]

## 12500 -> "12 500".
static func number(amount: int) -> String:
	var digits := str(absi(amount))
	var grouped := ""
	while digits.length() > 3:
		grouped = " " + digits.right(3) + grouped
		digits = digits.left(digits.length() - 3)
	return ("-" if amount < 0 else "") + digits + grouped

# ---------------------------------------------------------------- surfaces

## The flat plate everything is made of. `margin` is the horizontal padding; the vertical one is `tall` (or the same).
static func flat(color: Color, margin := 0, tall := -1, radius := RADIUS) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin
	box.content_margin_right = margin
	box.content_margin_top = margin if tall < 0 else tall
	box.content_margin_bottom = box.content_margin_top
	return box

## A plate with a rim: the focus ring, the chosen card.
static func rimmed(color: Color, edge: Color, margin := 0, width := 2, radius := RADIUS) -> StyleBoxFlat:
	var box := flat(color, margin, -1, radius)
	box.border_color = edge
	box.set_border_width_all(width)
	return box

static func focus_ring() -> StyleBoxFlat:
	var ring := rimmed(Color.TRANSPARENT, Color(LIGHT, 0.9))
	ring.draw_center = false
	ring.set_expand_margin_all(3)
	ring.set_corner_radius_all(RADIUS + 2)
	return ring

static func box(parent: Control, style: StyleBox) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	if parent != null:
		parent.add_child(panel)
	return panel

static func column(parent: Control, gap := 8) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", gap)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(stack)
	return stack

static func row(parent: Control, gap := 8) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", gap)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line

static func gap(parent: Control, height := 0) -> Control:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if height > 0:
		space.custom_minimum_size.y = height
	else:
		space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(space)
	return space

static func hairline(parent: Control, alpha := 0.12) -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(LIGHT, alpha)
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line

## A smooth gradient of the background colour, dark at one side ("left", "right", "top", "bottom") or in the
## middle ("band": fades out to the left and right). One small texture each, shared.
static func shade_texture(side: String) -> GradientTexture2D:
	if not _shades.has(side):
		var ramp := Gradient.new()
		if side == "band":
			ramp.offsets = PackedFloat32Array([0.0, 0.28, 0.72, 1.0])
			ramp.colors = PackedColorArray([Color(BG, 0.0), Color(BG, 0.78), Color(BG, 0.78), Color(BG, 0.0)])
		else:
			ramp.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
			ramp.colors = PackedColorArray([Color(BG, 1.0), Color(BG, 0.74), Color(BG, 0.2), Color(BG, 0.0)])
		var image := GradientTexture2D.new()
		image.gradient = ramp
		var along_x := side in ["left", "right", "band"]
		image.width = 128 if along_x else 4
		image.height = 4 if along_x else 128
		image.fill_from = {"left": Vector2.ZERO, "band": Vector2.ZERO, "right": Vector2.RIGHT, "top": Vector2.ZERO, "bottom": Vector2.DOWN}[side]
		image.fill_to = {"left": Vector2.RIGHT, "band": Vector2.RIGHT, "right": Vector2.ZERO, "top": Vector2.DOWN, "bottom": Vector2.ZERO}[side]
		_shades[side] = image
	return _shades[side]

## A shade along one edge of `parent`, `reach` pixels deep.
static func shade(parent: Control, side: String, reach: float, alpha := 1.0) -> TextureRect:
	var image := TextureRect.new()
	image.texture = shade_texture(side)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_SCALE
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.modulate.a = alpha
	parent.add_child(image)
	match side:
		"left":
			image.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
			image.offset_right = reach
		"right":
			image.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
			image.offset_left = -reach
		"top":
			image.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
			image.offset_bottom = reach
		"bottom":
			image.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
			image.offset_top = -reach
	return image

## The skin of a HUD cluster: dark in its corner of the screen ("bottom_left"), melting away before any edge shows.
## Margins of the contents: left, top, right, bottom.
static func fade(corner: String, margins: Vector4, alpha := 0.9) -> StyleBoxTexture:
	var skin := StyleBoxTexture.new()
	if not _shades.has(corner):
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
		ramp.colors = PackedColorArray([Color(BG, 0.95), Color(BG, 0.72), Color(BG, 0.26), Color(BG, 0.0)])
		var image := GradientTexture2D.new()
		image.gradient = ramp
		image.width = 128
		image.height = 128
		image.fill = GradientTexture2D.FILL_RADIAL
		image.fill_from = Vector2(1.0 if corner.ends_with("right") else 0.0, 1.0 if corner.begins_with("bottom") else 0.0)
		image.fill_to = Vector2(1.0 - image.fill_from.x, image.fill_from.y)
		_shades[corner] = image
	skin.texture = _shades[corner]
	if corner.ends_with("right"):
		skin.expand_margin_left = 110
	else:
		skin.expand_margin_right = 110
	if corner.begins_with("bottom"):
		skin.expand_margin_top = 70
	else:
		skin.expand_margin_bottom = 70
	skin.modulate_color = Color(1, 1, 1, alpha)
	skin.content_margin_left = margins.x
	skin.content_margin_top = margins.y
	skin.content_margin_right = margins.z
	skin.content_margin_bottom = margins.w
	return skin

## The skin of a message across the picture: dark in the middle, nothing at the ends.
static func band(tall := 14) -> StyleBoxTexture:
	var skin := StyleBoxTexture.new()
	skin.texture = shade_texture("band")
	skin.content_margin_left = 40
	skin.content_margin_right = 40
	skin.content_margin_top = tall
	skin.content_margin_bottom = tall
	return skin

# ---------------------------------------------------------------- pictures

static func graphic(parent: Control, texture: Texture2D, tint := Color.WHITE) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.modulate = tint
	if parent != null:
		parent.add_child(image)
	return image

static func glyph(parent: Control, kind: String, side := 20, tint := LIGHT) -> TextureRect:
	var image := graphic(parent, Icons.texture(kind), tint)
	image.custom_minimum_size = Vector2(side, side)
	image.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return image

static func _cell(sheet: Texture2D, region: Rect2) -> AtlasTexture:
	var key := "%d:%s" % [sheet.get_instance_id(), region]
	if not _cells.has(key):
		var cut := AtlasTexture.new()
		cut.atlas = sheet
		cut.region = region
		cut.filter_clip = true
		_cells[key] = cut
	return _cells[key]

## Head and shoulders of a hero (build/capture-ui-art.gd bakes the sheet from the game's models).
static func portrait(id: String) -> AtlasTexture:
	var woman := 1 if id.begins_with("woman_") else 0
	return _cell(PORTRAITS, Rect2(Vector2(HERO_CLASSES.find(Rules.hero_class(id)), woman) * PORTRAIT_CELL, PORTRAIT_CELL))

## White silhouette of a weapon, muzzle to the left.
static func weapon(id: String) -> AtlasTexture:
	return _cell(WEAPONS, Rect2(Vector2(0, Rules.WEAPONS.keys().find(id)) * WEAPON_CELL, WEAPON_CELL))

static func hero_emblem(id: String) -> Texture2D:
	return Icons.texture(HERO_EMBLEMS[Rules.hero_class(id)])

## The portrait cropped to the face on a dark plate.
static func portrait_frame(parent: Control, size: Vector2) -> TextureRect:
	var frame := box(parent, flat(Color("#0d1012cc")))
	frame.custom_minimum_size = size
	frame.clip_contents = true
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var face := graphic(frame, null)
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	return face

## A filled bar: `track` under it, no rim.
static func bar(parent: Control, fill: Color, height := 6, track := Color("#ffffff26")) -> ProgressBar:
	var meter := ProgressBar.new()
	meter.show_percentage = false
	meter.max_value = 100.0
	meter.step = 0.0
	meter.custom_minimum_size.y = height
	meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.add_theme_stylebox_override("background", flat(track, 0, 0, 2))
	meter.add_theme_stylebox_override("fill", flat(fill, 0, 0, 2))
	parent.add_child(meter)
	return meter

static func tint_bar(meter: ProgressBar, fill: Color) -> void:
	(meter.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = fill

## A key on the keyboard.
static func key_cap(parent: Control, letter: String, side := 24) -> PanelContainer:
	var cap := box(parent, flat(LIGHT, 6, 0, 3))
	cap.custom_minimum_size = Vector2(side, side)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var mark := text(cap, letter, roundi(side * 0.62), INK, true, 700)
	mark.name = "Letter"
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return cap

# ---------------------------------------------------------------- buttons

## `primary`: the light plate, one to a screen. `quiet`: text only. Otherwise a dim plate.
static func button(widget: Button, icon := "", primary := false, quiet := false, size := 17) -> void:
	var ink := INK if primary else LIGHT
	set_type(widget, display(700 if primary else 600), size, SOFT if quiet else ink)
	for state in ["font_hover_color", "font_focus_color"]:
		widget.add_theme_color_override(state, ink)
	widget.add_theme_color_override("font_pressed_color", ORANGE if quiet else INK)
	widget.add_theme_color_override("font_hover_pressed_color", ORANGE if quiet else INK)
	widget.add_theme_color_override("font_disabled_color", Color(LIGHT, 0.42))
	var margin := 0 if quiet else 16
	var rest := LIGHT if primary else Color("#ffffff1f")
	var lit := Color.WHITE if primary else Color("#ffffff38")
	for pair in [["normal", rest], ["hover", lit], ["pressed", ORANGE], ["hover_pressed", ORANGE], ["disabled", Color("#ffffff0f")]]:
		var skin := flat(Color.TRANSPARENT if quiet else pair[1], margin, 6)
		if icon != "":
			skin.content_margin_left += size * 1.1 + 9.0
		widget.add_theme_stylebox_override(pair[0], skin)
	widget.add_theme_stylebox_override("focus", focus_ring())
	widget.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if icon != "":
		lead_icon(widget, icon, size * 1.1)

## A glyph right before the text of a button, in the colour the text has now. (Button.icon keeps to the edge of the
## plate while the text is centred: on a wide button they fall apart.) The skins leave `side` + 9 px for it.
static func lead_icon(widget: Button, kind: String, side: float) -> void:
	widget.draw.connect(func():
		var skin := widget.get_theme_stylebox("normal")
		var font := widget.get_theme_font("font")
		var width := font.get_multiline_string_size(widget.text, HORIZONTAL_ALIGNMENT_LEFT, -1, widget.get_theme_font_size("font_size")).x
		var left := skin.content_margin_left
		if widget.alignment == HORIZONTAL_ALIGNMENT_CENTER:
			left += maxf(0.0, (widget.size.x - skin.content_margin_left - skin.content_margin_right - width) * 0.5)
		var state: String = {BaseButton.DRAW_PRESSED: "font_pressed_color", BaseButton.DRAW_HOVER_PRESSED: "font_hover_pressed_color",
			BaseButton.DRAW_HOVER: "font_hover_color", BaseButton.DRAW_DISABLED: "font_disabled_color"}.get(widget.get_draw_mode(), "font_color")
		widget.draw_texture_rect(Icons.texture(kind), Rect2(left - 9.0 - side, (widget.size.y - side) * 0.5, side, side), false, widget.get_theme_color(state)))

static func bare(widget: Button) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		widget.add_theme_stylebox_override(state, StyleBoxEmpty.new())

## A square button that is only an icon.
static func icon_button(widget: Button, kind: String, side := 40, glyph_side := 18) -> void:
	button(widget)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		widget.add_theme_stylebox_override(state, flat((widget.get_theme_stylebox(state) as StyleBoxFlat).bg_color))
	widget.custom_minimum_size = Vector2(side, side)
	var image := graphic(widget, Icons.texture(kind), LIGHT)
	image.name = "Glyph"
	image.set_anchors_preset(Control.PRESET_CENTER)
	image.offset_left = -glyph_side * 0.5
	image.offset_top = -glyph_side * 0.5
	image.offset_right = glyph_side * 0.5
	image.offset_bottom = glyph_side * 0.5

static func hide_button_text(widget: Button) -> void:
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_disabled_color"]:
		widget.add_theme_color_override(state, Color.TRANSPARENT)

## A line of the main menu and of the pause: big condensed capitals; the one pointed at turns white, slides in and
## gets the amber mark. Keyboard focus lights it the same way.
static func menu_row(widget: Button, title: String, size := 27) -> void:
	widget.focus_mode = Control.FOCUS_ALL
	widget.custom_minimum_size = Vector2(0, roundi(size * 1.62))
	bare(widget)
	widget.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	widget.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var mark := ColorRect.new()
	mark.name = "Mark"
	mark.color = ORANGE
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	mark.offset_top = -size * 0.42
	mark.offset_bottom = size * 0.42
	mark.offset_right = 4
	mark.modulate.a = 0.0
	widget.add_child(mark)
	var name_label := text(widget, title.to_upper(), size, SOFT, true, 600)
	name_label.name = "Title"
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	widget.mouse_entered.connect(func(): focus_menu_control(widget))  # one lit row whatever lights it
	widget.focus_entered.connect(light_row.bind(widget))
	widget.focus_exited.connect(light_row.bind(widget))

## GUI callbacks can arrive after a page is hidden or its controls are detached.
static func focus_menu_control(widget: Control) -> void:
	if not is_instance_valid(widget) or widget.is_queued_for_deletion() or not widget.is_visible_in_tree():
		return
	if widget is BaseButton and widget.disabled:
		return
	widget.grab_focus()

static func defer_menu_focus(widget: Control) -> void:
	var target: WeakRef = weakref(widget)
	(func(): focus_menu_control(target.get_ref() as Control)).call_deferred()

static func light_row(widget: Button) -> void:
	var lit := widget.has_focus() and not widget.disabled
	var title := widget.get_node("Title") as Label
	title.add_theme_color_override("font_color", Color.WHITE if lit else (Color(LIGHT, 0.38) if widget.disabled else SOFT))
	if not widget.is_inside_tree():
		return
	var move := widget.create_tween().set_parallel(true).set_ignore_time_scale(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	move.tween_property(title, "offset_left", 18.0 if lit else 0.0, 0.16)
	move.tween_property(widget.get_node("Mark"), "modulate:a", 1.0 if lit else 0.0, 0.12)

## A tab: the chosen one is light with an amber line under its whole width.
static func tab(widget: Button, title: String, size := 16) -> void:
	widget.text = title
	widget.toggle_mode = true
	set_type(widget, display(600), size, MUT)
	for state in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		widget.add_theme_color_override(state, LIGHT)
	var rest := flat(Color.TRANSPARENT, 4, 8, 0)
	rest.border_color = Color(LIGHT, 0.14)
	rest.border_width_bottom = 2
	var chosen := rest.duplicate() as StyleBoxFlat
	chosen.border_color = ORANGE
	chosen.border_width_bottom = 3
	for state in ["normal", "hover"]:
		widget.add_theme_stylebox_override(state, rest)
	for state in ["pressed", "hover_pressed"]:
		widget.add_theme_stylebox_override(state, chosen)
	widget.add_theme_stylebox_override("focus", focus_ring())
	widget.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

# ---------------------------------------------------------------- settings rows

class SwitchMark extends Control:
	var enabled := false

	func _init() -> void:
		custom_minimum_size = Vector2(44, 24)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_enabled(value: bool) -> void:
		if value != enabled:
			enabled = value
			queue_redraw()

	func _draw() -> void:
		var track := ORANGE if enabled else Color("#565c60")
		draw_circle(Vector2(12, 12), 12, track, true, -1, true)
		draw_circle(Vector2(32, 12), 12, track, true, -1, true)
		draw_rect(Rect2(12, 0, 20, 24), track)
		draw_circle(Vector2(32 if enabled else 12, 12), 9, INK if enabled else LIGHT, true, -1, true)

## A settings row: icon, title on the left; the value and a switch (or a chevron: press for the next) on the right.
static func option(widget: Button, title: String, kind: String, with_switch: bool, height := 48) -> void:
	for pair in [["normal", TILE], ["hover", Color("#ffffff24")], ["pressed", Color("#ffffff33")], ["hover_pressed", Color("#ffffff33")]]:
		widget.add_theme_stylebox_override(pair[0], flat(pair[1]))
	widget.add_theme_stylebox_override("focus", focus_ring())
	hide_button_text(widget)
	widget.clip_text = true
	widget.focus_mode = Control.FOCUS_ALL
	widget.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	widget.custom_minimum_size = Vector2(0, height)
	widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line := row(widget, 14)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 16
	line.offset_right = -16
	glyph(line, kind, 20, SOFT)
	var name_label := text(line, title, 17, LIGHT, true, 500)
	name_label.name = "OptionCaption"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := text(line, "", 16, SOFT, true, 500)
	value.name = "OptionValue"
	if with_switch:
		var mark := SwitchMark.new()
		mark.name = "OptionSwitch"
		line.add_child(mark)
	else:
		glyph(line, "next", 14, ORANGE)

static func set_option(widget: Button, title: String, value: String, enabled := false) -> void:
	widget.text = title if value == "" else "%s: %s" % [title, value]
	(widget.find_child("OptionCaption", true, false) as Label).text = title
	var mark := widget.find_child("OptionSwitch", true, false) as SwitchMark
	if mark != null:
		mark.set_enabled(enabled)
	(widget.find_child("OptionValue", true, false) as Label).text = value if mark == null else ""

# ---------------------------------------------------------------- theme

## Defaults for whatever no component skinned.
static func make_theme(base_size := 15) -> Theme:
	var theme := Theme.new()
	theme.default_font = body()
	theme.default_font_size = base_size
	theme.set_font("font", "Button", display(600))
	theme.set_color("font_color", "Button", LIGHT)
	theme.set_stylebox("normal", "Button", flat(Color("#ffffff1f"), 16, 6))
	theme.set_stylebox("hover", "Button", flat(Color("#ffffff38"), 16, 6))
	theme.set_stylebox("pressed", "Button", flat(ORANGE, 16, 6))
	theme.set_stylebox("disabled", "Button", flat(Color("#ffffff0f"), 16, 6))
	theme.set_stylebox("focus", "Button", focus_ring())
	theme.set_stylebox("normal", "LineEdit", flat(Color("#ffffff17"), 14, 8))
	theme.set_stylebox("focus", "LineEdit", rimmed(Color("#ffffff1f"), ORANGE, 14, 2))
	theme.set_stylebox("read_only", "LineEdit", flat(Color("#ffffff0d"), 14, 8))
	theme.set_color("font_color", "LineEdit", LIGHT)
	theme.set_color("font_uneditable_color", "LineEdit", SOFT)
	theme.set_color("font_placeholder_color", "LineEdit", MUT)
	theme.set_color("caret_color", "LineEdit", ORANGE)
	theme.set_stylebox("panel", "TooltipPanel", flat(Color("#0d1012f2"), 10, 6))
	theme.set_color("font_color", "TooltipLabel", LIGHT)
	var thumb := flat(Color("#ffffff40"), 3, 3, 3)
	theme.set_stylebox("grabber", "VScrollBar", thumb)
	theme.set_stylebox("grabber_highlight", "VScrollBar", flat(Color("#ffffff73"), 3, 3, 3))
	theme.set_stylebox("grabber_pressed", "VScrollBar", flat(ORANGE, 3, 3, 3))
	theme.set_stylebox("scroll", "VScrollBar", flat(Color("#ffffff0d"), 3, 0, 3))
	return theme
