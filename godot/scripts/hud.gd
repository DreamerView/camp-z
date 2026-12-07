extends CanvasLayer
## Interface of the game: status, menus and, on touch screens, the mobile controls.
##
## Two layouts share the same widgets:
##   * desktop / keyboard: compact status panels, hints with the keys, build and shop palette;
##   * touch (landscape only): floating stick on the left, camera swipe on the right, a big fire button with
##     jump, reload (ammo ring) and aim around it, context buttons that appear only near a building or the
##     campfire, build / shop / menu behind icons. Portrait shows a "turn the phone" screen and pauses.

const Rules = preload("res://scripts/rules.gd")
const AbilityData = preload("res://scripts/ability_config.gd")
const AbilityPanel = preload("res://scripts/ability_panel.gd")
const CombatArt = preload("res://scripts/combat_hud_art.gd")
const COMBAT_PANEL_WIDTH := 350.0
const COMBAT_PANEL_HEIGHT := 201.0
const COMBAT_INK := Color("#ded3bd")
const Style = preload("res://scripts/interface_style.gd")
const PAPER := Color("#f6ecd6")
const KHAKI := Color("#c9b88f")
const MUTED := Color("#a99d84")
const CANVAS := Color("#dccb9f")
const EMBER := Style.ORANGE
const EMBER_DEEP := Color("#d9692a")
const WOOD := Color("#4b3826")
const WOOD_LIGHT := Color("#6a4f34")
const LINE := Style.EDGE
const INK := Color("#2a1f15")
const CHAR := Style.DARK
const MENU_CHAR := Style.SURFACE
const HEALTH := Color("#e0412f")
const ARMOR := Color("#4d8fdc")
const CAMP := Color("#e8b04a")
const STAMINA := Color("#ff9b21")
const WINDED := Color("#b5652e")
const MOSS := Color("#a5c46a")
const ENEMY := Color("#f2694f")
const AMBER := EMBER
const Icons = preload("res://scripts/ui_icons.gd")
const CLOCK_PLATE := preload("res://assets/ui/clock_plate.png")
const PAUSE_FOREST := preload("res://assets/ui/pause_forest.webp")
const PAUSE_TITLE := preload("res://assets/ui/pause_title.png")
const PAUSE_BACKDROP := preload("res://shaders/pause_backdrop.gdshader")
const RADAR_MAP := preload("res://assets/ui/radar_map.webp")

## Round touch button: pressed fires on touch-down for snappy controls; dragging a held button can steer the
## camera (the fire button does, like in mobile shooters). `ring` > 0 draws a progress arc (ammo, reload).
class RoundButton:
	extends Control
	signal pressed
	signal held(down: bool)
	signal dragged(relative: Vector2)
	var icon := ""
	var caption := ""
	var accent := false
	var active := false
	var ring := -1.0
	var ring_color := EMBER
	var finger := -1
	var down := false

	func _init(kind := "", text := "", strong := false) -> void:
		icon = kind
		caption = text
		accent = strong
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _has_point(point: Vector2) -> bool:
		return point.distance_to(size / 2) <= size.x * 0.56

	func _draw() -> void:
		var c := size / 2
		var r := size.x / 2 - 3
		var lit := down or active
		var fill := Color(EMBER_DEEP, 0.92) if lit else (CHAR if not accent else Color("#35220dcf"))
		draw_circle(c + Vector2(0, 3), r, Color(0, 0, 0, 0.28))
		draw_circle(c, r, fill)
		draw_arc(c, r, 0, TAU, 48, EMBER if accent or lit else Color("#d7cec3ae"), 2.5 if accent else 1.7, true)
		if ring >= 0.0:
			draw_arc(c, r - 5, -PI / 2, -PI / 2 + TAU * clampf(ring, 0.0, 1.0), 48, ring_color, 4.0, true)
		var lift := -r * 0.12 if caption != "" else 0.0
		Icons.draw(self, icon, c + Vector2(0, lift), r * 0.42, INK if lit else PAPER)
		if caption != "":
			var font := ThemeDB.fallback_font
			var px := int(clampf(r * 0.3, 11, 18))
			var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			draw_string(font, Vector2(c.x - width / 2, c.y + r * 0.62), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px, INK if lit else PAPER)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and finger == -1:
				finger = event.index
				press()
				accept_event()
			elif not event.pressed and event.index == finger:
				finger = -1
				release()
				accept_event()
		elif event is InputEventScreenDrag and event.index == finger:
			dragged.emit(event.relative)
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				press()
			else:
				release()
			accept_event()

	func press() -> void:
		down = true
		held.emit(true)
		pressed.emit()
		Input.vibrate_handheld(12)
		queue_redraw()

	func release() -> void:
		if not down:
			return
		down = false
		held.emit(false)
		queue_redraw()

	func cancel() -> void:
		finger = -1
		release()

class Reticle:
	extends Control
	var game

	func _draw() -> void:
		if game == null:
			return
		var center := size * 0.5
		if game.build_mode:
			var path := PackedVector2Array([center + Vector2(0, -8), center + Vector2(8, 0), center + Vector2(0, 8), center + Vector2(-8, 0), center + Vector2(0, -8)])
			draw_polyline(path, Color(0, 0, 0, 0.75), 4, true)
			draw_polyline(path, EMBER, 1.6, true)
			return
		draw_circle(center, 3.0, Color(0, 0, 0, 0.68))
		draw_circle(center, 1.4, PAPER)
		for axis in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(center + axis * 5, center + axis * (12 if game.shoulder_aim else 9), PAPER, 1.25, true)

class Radar:
	extends Control
	const Markers = preload("res://scripts/detection/map_markers.gd")
	var marker_view := Markers.new()
	var redraw_in := 0.0
	var game

	func _ready() -> void:
		add_child(marker_view)

	func _process(delta: float) -> void:
		if not is_visible_in_tree() or game == null or not game.active or game.paused:
			return
		redraw_in -= delta / game.frame_time_scale
		if redraw_in <= 0.0:
			redraw_in = 0.05
			queue_redraw()

	func _draw() -> void:
		if game == null:
			return
		var box := Rect2(Vector2.ZERO, size)
		draw_rect(box, CHAR)
		draw_texture_rect(RADAR_MAP, box.grow(-1.0), false)
		draw_rect(box, LINE, false, 2)
		var center := size * 0.5
		for fraction in [0.24, 0.40, 0.49]:
			draw_arc(center, size.y * fraction, 0, TAU, 32, Color(LINE, 0.45), 1, true)
		draw_string(ThemeDB.fallback_font, Vector2(center.x - 3, 12), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, PAPER)
		draw_line(Vector2(size.x / 2, 0), Vector2(size.x / 2, size.y), Color(LINE, 0.6))
		draw_line(Vector2(0, size.y / 2), Vector2(size.x, size.y / 2), Color(LINE, 0.6))
		for b in game.buildings:
			if b.hp > 0:
				draw_circle(project(b.at), 1.4, KHAKI)
		marker_view.update_from(self, game.detection)
		for unit in game.squad.fighters:
			draw_circle(project(unit.at), 2.3, MOSS)
		for person in game.squad.waiting:
			if person.discovered:
				draw_circle(project(person.at), 3.0, MOSS, false, 1.2, true)
		for site in game.infrastructure.stations:
			var tint := Color("#d3cac1") if site.hp > 0.0 else Color("#d96d64")
			if game.infrastructure.operational(site.id):
				tint = Color("#8bd6a3")
			var tag: String = {"hospital": "+", "police": "П", "power": "Э"}[site.id]
			var point := project(site.at)
			draw_circle(point, 5.5, CHAR)
			draw_string(ThemeDB.fallback_font, point + Vector2(-5.0, 3.2), tag, HORIZONTAL_ALIGNMENT_CENTER, 10, 9, tint)
		draw_circle(project(Vector2.ZERO), 4, EMBER, false, 1.5)
		var facing: Vector2 = game.world.camera.forward_on_ground()
		var across := Vector2(-facing.y, facing.x)
		var at := project(game.hero_at)
		draw_colored_polygon(PackedVector2Array([at + facing * 6.0, at - facing * 3.8 + across * 3.5, at - facing * 3.8 - across * 3.5]), EMBER)

	func project(at: Vector2) -> Vector2:
		return (at / (Rules.BOUNDS * 2) + Vector2.ONE * 0.5) * size

## Floating stick: it appears under the thumb wherever the left part of the screen is touched and follows the
## thumb when it slides past the rim. Full deflection runs. At rest a faint stick shows where to put the thumb.
class TouchStick:
	extends Control
	signal direction_changed(direction: Vector2)
	const RADIUS := 106.0     # thumb-sized, like mobile shooters: about half the screen height across
	const KNOB := 46.0
	const DEAD_ZONE := 0.12
	var finger := -1
	var origin := Vector2.ZERO
	var direction := Vector2.ZERO
	var radius := RADIUS
	var bottom_clearance := 14.0

	func rest() -> Vector2:
		return Vector2(radius + 26, size.y - radius - bottom_clearance)

	func _draw() -> void:
		var center := origin if finger >= 0 else rest()
		var alpha := 1.0 if finger >= 0 else 0.7
		draw_circle(center, radius, Color(0.1, 0.075, 0.05, 0.42 * alpha))
		draw_arc(center, radius, 0, TAU, 48, Color(KHAKI, 0.7 * alpha), 3.0, true)
		for k in 4:
			var axis := Vector2.RIGHT.rotated(k * PI / 2)
			var tip := center + axis * (radius - 12)
			draw_colored_polygon(PackedVector2Array([tip + axis * 8, tip - axis * 3 + axis.orthogonal() * 8, tip - axis * 3 - axis.orthogonal() * 8]), Color(KHAKI, 0.55 * alpha))
		var running := direction.length_squared() > 0.98
		var knob := KNOB * radius / RADIUS
		draw_circle(center + direction * (radius - 8), knob, Color(EMBER if running else CANVAS, 0.92 * alpha))
		draw_arc(center + direction * (radius - 8), knob, 0, TAU, 32, Color(INK, 0.5 * alpha), 2.0, true)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and finger == -1:
				finger = event.index
				origin = event.position
				update(event.position)
				accept_event()
			elif not event.pressed and event.index == finger:
				reset()
				accept_event()
		elif event is InputEventScreenDrag and event.index == finger:
			update(event.position)
			accept_event()

	func update(at: Vector2) -> void:
		var offset := at - origin
		if offset.length() > radius:
			origin = at - offset.normalized() * radius      # the base follows the thumb
			offset = at - origin
		direction = (offset / (radius - 8)).limit_length()
		# a resting thumb does not creep; past the dead zone the response starts from zero
		var amount := direction.length()
		direction = Vector2.ZERO if amount < DEAD_ZONE else direction * ((amount - DEAD_ZONE) / (1.0 - DEAD_ZONE) / amount)
		direction_changed.emit(direction)
		queue_redraw()

	func reset() -> void:
		finger = -1
		direction = Vector2.ZERO
		direction_changed.emit(direction)
		queue_redraw()

## Red edges when the hero is hurt.
class Vignette:
	extends Control
	var flash := 0.0

	func _draw() -> void:
		if flash <= 0.0:
			return
		var depth := minf(size.x, size.y) * 0.16
		for k in 6:
			var t := float(k) / 6.0
			var inset := depth * t
			draw_rect(Rect2(Vector2.ONE * inset, size - Vector2.ONE * inset * 2), Color(0.75, 0.05, 0.02, flash * 0.11 * (1.0 - t)), false, depth / 6.0)

## Landscape-only prompt used during boot, loading and play.
class RotateScreen:
	extends Control
	var time := 0.0

	func _input(_event: InputEvent) -> void:
		if is_visible_in_tree():
			get_viewport().set_input_as_handled()

	func _process(delta: float) -> void:
		if visible:
			time += delta
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#150f0b"))
		var c := Vector2(size.x / 2, size.y * 0.4)
		var scale_factor := maxf(minf(size.x / 380.0, size.y / 540.0), 0.25)
		var turn := smoothstep(0.15, 0.55, fmod(time, 2.2) / 2.2) * (1.0 - smoothstep(0.8, 0.95, fmod(time, 2.2) / 2.2))
		draw_set_transform(c, -turn * PI / 2, Vector2.ONE)
		Icons.draw(self, "phone", Vector2.ZERO, 70 * scale_factor, EMBER)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		draw_arc(c, 120 * scale_factor, -PI * 0.9, -PI * 0.6, 16, Color(KHAKI, 0.7), 3, true)
		var font := ThemeDB.fallback_font
		for line in [["Поверните экран", 30, PAPER, 0.63], ["Camp Z играется только", 18, KHAKI, 0.685], ["в альбомной ориентации", 18, KHAKI, 0.721]]:
			var font_size := roundi(line[1] * scale_factor)
			var width := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			draw_string(font, Vector2((size.x - width) / 2, size.y * line[3]), line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, line[2])

class TapButton:
	extends Button
	signal touch_pressed
	signal touch_released
	signal dragged(relative: Vector2)
	var finger := -1
	var slid := 0.0          # how far the finger travelled: a slide is a camera swipe, not a tap

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and finger == -1 and not disabled:
				finger = event.index
				slid = 0.0
				touch_pressed.emit()
				accept_event()
			elif not event.pressed and event.index == finger:
				finger = -1
				touch_released.emit()
				if not disabled and slid < 18.0 and Rect2(Vector2.ZERO, size).has_point(event.position):
					if toggle_mode:
						button_pressed = true
					Input.vibrate_handheld(10)
					pressed.emit()
				accept_event()
		elif event is InputEventScreenDrag and event.index == finger:
			slid += event.relative.length()
			dragged.emit(event.relative)
			accept_event()

var game
var root := Control.new()
var status := Control.new()
var overlay := ColorRect.new()
var bold := FontVariation.new()
var phase_label: Label
var phase_icon: TextureRect
var time_label: Label
var wave_label: Label
var weapon_label: Label
var ammo_label: Label
var gold_label: Label
var kills_label: Label
var touch_kills_label: Label
var combat_streak: CombatArt.Streak
var quest_label: Label
var quest_progress: Label
var toast_label: Label
var notice_panel: PanelContainer
var signal_panel: PanelContainer
var signal_title: Label
var signal_subtitle: Label
var health: ProgressBar
var armor: ProgressBar
var stamina: ProgressBar
var stamina_caption: Label
var stamina_value: Label
var hero_value: Label
var hero_emblem: TextureRect
var emblem_id := ""
var armor_value: Label
var vital_panel: PanelContainer
var clock_panel: PanelContainer
var bag_panel: PanelContainer
var quest_panel: PanelContainer
var action_panel: PanelContainer
var stamina_panel: PanelContainer
var ability_panel: AbilityPanel
var ability_header: TapButton
var ability_close: TapButton
var ability_cast: TapButton
var ability_touch: RoundButton
var aim_button: Button
var night_button: Button
var palette: PanelContainer
var palette_buttons: Dictionary = {}
var radar := Radar.new()
var map_position_panel: PanelContainer
var map_position_label: Label
var map_position := Vector2i(1000, 1000)
var reticle := Reticle.new()
var vignette := Vignette.new()
var rotate_screen := RotateScreen.new()
var building_info: PanelContainer
var building_label: Label
# touch layout
var stick: TouchStick
var touch_layer: Control
var touch_move := Vector2.ZERO
var touch_fire := false
var fire_button: RoundButton
var jump_button: RoundButton
var reload_button: RoundButton
var scope_button: RoundButton
var build_toggle: RoundButton
var shop_toggle: RoundButton
var menu_toggle: RoundButton
var gold_chip: Label
var weapon_chip: TapButton
var night_pill: TapButton
var view_toggle: RoundButton
var map_toggle: RoundButton
var context_button: TapButton
var build_bar: PanelContainer
var build_cards: Dictionary = {}
var shop_sheet: Control
var shop_cards: Dictionary = {}
var signal_time := 0.0
var night_view: NightPresentation    # night banner, event chips, boss bar, dev overlay (scripts/night)
var toast_time := 0.0
var menu_mode := "start"
var has_touch := false
var portrait := false
var wide_touch := false
var show_touch_radar := true
var pause_backdrop := ShaderMaterial.new()
## Tests turn the touch layout on without a touch screen.
static var force_touch := false

func bind(source) -> void:
	game = source
	game.detection.changed.connect(radar.queue_redraw)
	has_touch = force_touch or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	layer = 10
	Style.apply_bold(bold)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = make_theme()
	add_child(root)
	status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status)
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(vignette)
	make_status()
	if has_touch:
		make_touch()
	make_ability()
	make_overlay()
	rotate_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rotate_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	rotate_screen.hide()
	root.add_child(rotate_screen)
	if has_touch:
		get_window().size_changed.connect(scale_for_touch)
		scale_for_touch()
	root.resized.connect(adapt_layout)
	adapt_layout()

# ---------------------------------------------------------------- shared status

func make_status() -> void:
	vital_panel = stack_at(status, Control.PRESET_TOP_LEFT, Vector4(14, 12, 222, 0))
	var left := vital_panel.get_child(0) as VBoxContainer
	vital_panel.get_theme_stylebox("panel").set_content_margin(SIDE_TOP, 11)
	vital_panel.get_theme_stylebox("panel").set_content_margin(SIDE_BOTTOM, 11)
	left.add_theme_constant_override("separation", 4)
	var hero_row := HBoxContainer.new()
	hero_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_row.add_theme_constant_override("separation", 7)
	left.add_child(hero_row)
	var portrait_frame := PanelContainer.new()
	portrait_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_frame.add_theme_stylebox_override("panel", Style.panel(Color("#494038"), LINE, 2, 6))
	hero_row.add_child(portrait_frame)
	hero_emblem = Style.graphic(portrait_frame, null, Style.ORANGE)
	hero_emblem.custom_minimum_size = Vector2(35, 41) if has_touch else Vector2(42, 47)
	var health_row := VBoxContainer.new()
	health_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	health_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	health_row.alignment = BoxContainer.ALIGNMENT_CENTER
	health_row.add_theme_constant_override("separation", 4)
	hero_row.add_child(health_row)
	health = meter(health_row, HEALTH, 17)
	hero_value = label("", 12, PAPER, health, true, true)
	hero_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hero_value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	armor = meter(health_row, ARMOR, 17)
	armor.add_theme_stylebox_override("background", plate(Color("#10233c"), Color.TRANSPARENT, 0, 2))
	armor_value = label("", 12, PAPER, armor, true, true)
	armor_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	armor_value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for spec in [[health, "res://assets/ui/hud_health_icon.png"], [armor, "res://assets/ui/hud_armor_icon.png"]]:
		var glyph := Style.graphic(spec[0], load(spec[1]))
		glyph.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		glyph.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
		set_offsets(glyph, Vector4(3, -7, 17, 7))

	clock_panel = stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-87, 12, 87, 0))
	var clock_skin := StyleBoxTexture.new()
	clock_skin.texture = CLOCK_PLATE
	clock_skin.set_content_margin_all(8)
	clock_skin.set_content_margin(SIDE_TOP, 10)
	clock_skin.set_content_margin(SIDE_BOTTOM, 10)
	clock_panel.add_theme_stylebox_override("panel", clock_skin)
	var center := clock_panel.get_child(0) as VBoxContainer
	center.add_theme_constant_override("separation", 5)
	var phase_row := HBoxContainer.new()
	phase_row.alignment = BoxContainer.ALIGNMENT_CENTER
	phase_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(phase_row)
	phase_icon = Style.graphic(phase_row, Icons.texture("sun"), EMBER)
	phase_icon.custom_minimum_size = Vector2(18, 18)
	phase_label = label("День 01", 14, EMBER, phase_row, true, true)
	time_label = label("00:48", 32, PAPER, center, true, true)
	wave_label = label("До ночи", 12, KHAKI, center, true)
	make_combat_status()
	quest_panel = stack_at(status, Control.PRESET_BOTTOM_LEFT, Vector4(14, -74, 312, -14))
	var quest_stack := quest_panel.get_child(0) as VBoxContainer
	quest_panel.get_theme_stylebox("panel").set_content_margin(SIDE_TOP, 10)
	quest_panel.get_theme_stylebox("panel").set_content_margin(SIDE_BOTTOM, 10)
	quest_stack.add_theme_constant_override("separation", 6)
	quest_progress = status_line(quest_stack, "aim", "ЗАДАНИЕ ДНЯ", EMBER)
	quest_label = label("", 13, PAPER, quest_stack)
	quest_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	action_panel = stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-158, -63, 158, -14))
	action_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var shortcut_row := HBoxContainer.new()
	shortcut_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_panel.get_child(0).add_child(shortcut_row)
	var build := button("Стройка", shortcut_row, func(): game.set_build_mode(not game.build_mode))
	Style.button(build, "build", false, true)
	build.custom_minimum_size.x = 123
	build.add_theme_stylebox_override("normal", Style.panel(CHAR, Color("#a76026")))
	shortcut_badge(build, "B")
	night_button = button("Начать ночь", shortcut_row, game.start_night)
	Style.button(night_button, "moon", false, true)
	night_button.custom_minimum_size.x = 134
	night_button.add_theme_stylebox_override("normal", Style.panel(CHAR, Color("#a76026")))
	shortcut_badge(night_button, "N")
	make_stamina()
	radar.game = game
	status.add_child(radar)
	radar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	set_offsets(radar, Vector4(-174, -108, -14, -14))
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_position_panel = PanelContainer.new()
	map_position_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_position_panel.add_theme_stylebox_override("panel", plate(CHAR, LINE, 6, 2, 4))
	status.add_child(map_position_panel)
	map_position_label = label("X 0   Y 0", 12, PAPER, map_position_panel, true, true)
	reticle.game = game
	status.add_child(reticle)
	reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	set_offsets(reticle, Vector4(-22, -22, 22, 22))
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	palette = stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-365, -244, 365, -70))
	palette.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var choices := GridContainer.new()
	choices.columns = 4
	choices.add_theme_constant_override("h_separation", 5)
	choices.add_theme_constant_override("v_separation", 5)
	palette.get_child(0).add_child(choices)
	for id in ["wall", "turret", "medic", "gate"]:
		var spec: Dictionary = Rules.BUILDINGS[id]
		var number := choices.get_child_count() + 1
		palette_buttons[id] = button("%d  %s · %d" % [number, spec.title, spec.cost], choices, game.choose_building.bind(id))
		palette_buttons[id].toggle_mode = true
	button("5  Броня · 55", choices, game.buy_armor)
	for id in Rules.WEAPONS:
		palette_buttons[id] = button("", choices, game.equip.bind(id))
		palette_buttons[id].tooltip_text = weapon_hint(id)
	palette.hide()
	building_info = stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-170, -113, 170, -67))
	building_label = label("", 13, PAPER, building_info.get_child(0), true)
	building_info.hide()
	signal_panel = stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-180, 129, 180, 0))
	signal_panel.add_theme_stylebox_override("panel", plate(MENU_CHAR, EMBER_DEEP, 12, 4))
	var messages := signal_panel.get_child(0) as VBoxContainer
	signal_title = label("", 26, EMBER, messages, true, true)
	signal_subtitle = label("", 14, PAPER, messages, true)
	signal_panel.hide()
	notice_panel = stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-215, 220, 215, 0))
	toast_label = label("", 15, PAPER, notice_panel.get_child(0), true)
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice_panel.hide()
	night_view = NightPresentation.new(self)
	status.add_child(night_view)

func make_combat_status() -> void:
	bag_panel = stack_at(status, Control.PRESET_TOP_RIGHT, Vector4(-362, 12, -12, 213))
	bag_panel.pivot_offset.x = COMBAT_PANEL_WIDTH
	var skin := Style.panel(Color("#1a1b1bef"), Color("#807970"), 13, 17)
	skin.shadow_size = 6
	skin.shadow_offset = Vector2(0, 3)
	skin.shadow_color = Color("#0b0907b0")
	bag_panel.add_theme_stylebox_override("panel", skin)
	var rows := bag_panel.get_child(0) as VBoxContainer
	rows.add_theme_constant_override("separation", 0)
	gold_label = combat_line(rows, "gold", "Золото", Color("#ffa01c"), 35, 25)
	var separator := ColorRect.new()
	separator.color = Color("#877f7461")
	separator.custom_minimum_size.y = 1
	separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(separator)
	ammo_label = combat_line(rows, "weapon", "Пистолет", COMBAT_INK, 35, 20)
	weapon_label = ammo_label.get_parent().get_child(1)

	var kills_row := PanelContainer.new()
	kills_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var scar_skin := Style.panel(Color("#271410d9"), Color("#a24432"), 0, 12)
	scar_skin.shadow_size = 0
	kills_row.add_theme_stylebox_override("panel", scar_skin)
	rows.add_child(kills_row)
	var layer := Control.new()
	layer.custom_minimum_size.y = 34
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kills_row.add_child(layer)
	var claws := Style.graphic(layer, CombatArt.icon("claws"), Color(1.0, 0.64, 0.64, 0.64))
	claws.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	set_offsets(claws, Vector4(-106, -20, -64, 20))
	kills_label = combat_line(layer, "kills", "Убийств зомби", COMBAT_INK, 34, 25)
	var kill_line := kills_label.get_parent() as Control
	kill_line.set_anchors_preset(Control.PRESET_FULL_RECT)
	set_offsets(kill_line, Vector4(10, 0, -10, 0))

	var gap := Control.new()
	gap.custom_minimum_size.y = 9
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(gap)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	rows.add_child(actions)
	aim_button = combat_button(actions, "Ручной", "", game.toggle_aim, true)
	aim_button.toggle_mode = true
	aim_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pause := combat_button(actions, "", "pause", func(): game.set_pause(true))
	pause.tooltip_text = "Пауза (Esc)"
	var options := combat_button(actions, "", "settings", func():
		game.set_pause(true)
		show_menu("settings"))
	options.tooltip_text = "Настройки"

	combat_streak = CombatArt.Streak.new(bold, CombatArt.icon("reticle"), CombatArt.icon("bolt"))
	status.add_child(combat_streak)
	combat_streak.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	combat_streak.pivot_offset.x = CombatArt.Streak.WIDTH

func combat_line(parent: Control, glyph: String, title: String, tint: Color, height: int, digits: int) -> Label:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = height
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 9)
	parent.add_child(row)
	Style.graphic(row, CombatArt.icon(glyph)).custom_minimum_size = Vector2(30, 27)
	var caption := label(title, 20, tint, row, false, true)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var value := label("", digits, COMBAT_INK, row, false, true)
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return value

func combat_button(parent: Control, title: String, glyph: String, action: Callable, amber := false) -> TapButton:
	var widget := button(title, parent, action)
	widget.custom_minimum_size = Vector2(66, 57)
	widget.add_theme_font_size_override("font_size", 21)
	if glyph != "":
		widget.icon = CombatArt.icon(glyph)
		widget.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		widget.expand_icon = true
		widget.add_theme_constant_override("icon_max_width", 25)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var lit: bool = state != "normal"
		var edge := Color("#ffa20d") if amber or lit else Color("#746e65")
		var color := Color("#573006") if amber and lit else (Color("#3e230a") if amber else Color("#1b1916"))
		var box := Style.panel(color, edge, 9, 16)
		box.set_border_width_all(2 if amber else 1)
		widget.add_theme_stylebox_override(state, box)
	widget.add_theme_color_override("font_pressed_color", COMBAT_INK)
	widget.add_theme_color_override("font_hover_pressed_color", COMBAT_INK)
	return widget

func place_combat_status(factor: float, edge: float, top: float) -> void:
	bag_panel.scale = Vector2.ONE * factor
	set_offsets(bag_panel, Vector4(-edge - COMBAT_PANEL_WIDTH, top, -edge, top + COMBAT_PANEL_HEIGHT))
	var streak_edge := edge + (45.0 if has_touch else 16.0 * factor)
	place_combat_streak(minf(factor, 0.54), streak_edge, top + (COMBAT_PANEL_HEIGHT + 14.0) * factor)

func place_combat_streak(factor: float, edge: float, top: float) -> void:
	combat_streak.scale = Vector2.ONE * factor
	set_offsets(combat_streak, Vector4(-edge - CombatArt.Streak.WIDTH, top, -edge, top + CombatArt.Streak.HEIGHT))

func shortcut_badge(widget: Button, key: String) -> void:
	widget.alignment = HORIZONTAL_ALIGNMENT_LEFT
	widget.add_theme_constant_override("icon_max_width", 19)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		widget.get_theme_stylebox(state).content_margin_right = 29
	var badge := label(key, 12, PAPER, widget, true, true)
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_stylebox_override("normal", Style.panel(Color("#312c26"), LINE, 0, 4))
	badge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	set_offsets(badge, Vector4(-26, -10, -7, 10))

# ---------------------------------------------------------------- touch layout

func make_touch() -> void:
	stick = TouchStick.new()
	touch_layer = Control.new()
	touch_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(touch_layer)
	# stick zone: the left part of the screen below the status panels
	stick.anchor_right = 0.46
	stick.anchor_bottom = 1.0
	stick.offset_top = 161
	stick.mouse_filter = Control.MOUSE_FILTER_STOP
	stick.direction_changed.connect(func(value: Vector2): touch_move = value)
	touch_layer.add_child(stick)
	fire_button = round_button("fire", "", true, 76)
	fire_button.held.connect(func(down: bool):
		if down:
			begin_touch_fire()
		else:
			touch_fire = false)
	jump_button = round_button("jump", "", false, 50)
	jump_button.pressed.connect(game.jump)
	reload_button = round_button("reload", "", false, 42)
	reload_button.pressed.connect(game.start_reload)
	scope_button = round_button("aim", "", false, 40)
	scope_button.pressed.connect(func():
		game.shoulder_aim = not game.shoulder_aim
		refresh())
	build_toggle = round_button("build", "", false, 27)
	build_toggle.pressed.connect(func():
		close_shop()
		game.set_build_mode(not game.build_mode))
	shop_toggle = round_button("shop", "", false, 27)
	shop_toggle.pressed.connect(func():
		if shop_sheet.visible:
			close_shop()
		else:
			open_shop())
	view_toggle = round_button("eye", "", false, 23)
	view_toggle.pressed.connect(game.cycle_view)
	map_toggle = round_button("map", "", false, 23)
	map_toggle.tooltip_text = "Мини-карта"
	map_toggle.pressed.connect(func():
		show_touch_radar = not show_touch_radar
		radar.visible = show_touch_radar
		place_map_position()
		radar.queue_redraw())
	menu_toggle = round_button("pause", "", false, 27)
	menu_toggle.pressed.connect(func(): game.set_pause(true))
	gold_chip = label("0", 15, EMBER, touch_layer, false, true)
	gold_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var chip_skin := plate(CHAR, LINE, 8, 6)
	chip_skin.content_margin_left = 25
	chip_skin.content_margin_right = 49
	gold_chip.add_theme_stylebox_override("normal", chip_skin)
	gold_chip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	gold_chip.tooltip_text = "Золото и убийства зомби"
	var gold_icon := Style.graphic(gold_chip, CombatArt.icon("gold"))
	gold_icon.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	set_offsets(gold_icon, Vector4(5, -9, 23, 9))
	var skull_icon := Style.graphic(gold_chip, CombatArt.icon("kills"))
	skull_icon.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	set_offsets(skull_icon, Vector4(-48, -9, -30, 9))
	touch_kills_label = label("0", 14, COMBAT_INK, gold_chip, false, true)
	touch_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	touch_kills_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	touch_kills_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	touch_kills_label.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	set_offsets(touch_kills_label, Vector4(-31, 0, -6, 0))
	weapon_chip = pill("Пистолет", touch_layer, cycle_weapon)
	weapon_chip.add_theme_font_size_override("font_size", 13)
	weapon_chip.icon = CombatArt.icon("weapon")
	weapon_chip.expand_icon = true
	weapon_chip.add_theme_constant_override("icon_max_width", 22)
	night_pill = pill("Начать ночь", touch_layer, game.start_night, true)
	Style.button(night_pill, "moon", false, true, 6)
	night_pill.add_theme_stylebox_override("normal", Style.panel(Color("#211810ef"), Color("#df781f"), 4))
	context_button = pill("", touch_layer, use_context, true)
	Style.button(context_button, "build", false, true, 6)
	context_button.add_theme_stylebox_override("normal", Style.panel(Color("#211810ef"), Color("#df781f"), 4))
	context_button.add_theme_stylebox_override("disabled", Style.panel(Color("#25221fee"), Color("#786652"), 4))
	context_button.add_theme_color_override("font_disabled_color", Color("#e2d8c8"))
	context_button.add_theme_font_size_override("font_size", 14)
	context_button.hide()
	# build mode: cards of the four buildings, the fire button places
	build_bar = PanelContainer.new()
	build_bar.add_theme_stylebox_override("panel", plate(CHAR, LINE, 7, 8))
	touch_layer.add_child(build_bar)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 6)
	build_bar.add_child(cards)
	for id in ["wall", "turret", "medic", "gate"]:
		var spec: Dictionary = Rules.BUILDINGS[id]
		var card := button("%s\n%d" % [spec.title, spec.cost], cards, game.choose_building.bind(id))
		card.toggle_mode = true
		card.custom_minimum_size = Vector2(80, 56)
		card.add_theme_font_size_override("font_size", 15)
		build_cards[id] = card
	var done := button("Готово", cards, func(): game.set_build_mode(false), true)
	done.custom_minimum_size = Vector2(80, 56)
	build_bar.hide()
	# as in mobile shooters, a thumb that lands on a button and slides turns the camera: there is little bare
	# screen on the right, and the thumb rests on these buttons while walking
	for widget in [fire_button, jump_button, reload_button, scope_button, weapon_chip, night_pill, context_button, view_toggle]:
		widget.dragged.connect(func(relative: Vector2): game.world.camera.swipe(relative))
	make_shop()

func make_ability() -> void:
	ability_panel = AbilityPanel.new()
	status.add_child(ability_panel)
	ability_panel.hide()
	ability_header = ability_control(AbilityPanel.COMPACT_TITLE, "Характеристики способности · C", toggle_ability_details)
	ability_close = ability_control(AbilityPanel.CLOSE_AREA, "Свернуть характеристики · C", toggle_ability_details)
	ability_close.hide()
	ability_cast = ability_control(AbilityPanel.COMPACT_ACTION, "Активировать способность · X", game.activate_ability)
	ability_cast.hide()
	if has_touch:
		ability_touch = round_button("aim", "", true, 26)
		ability_touch.pressed.connect(game.activate_ability)
		ability_touch.dragged.connect(func(relative: Vector2): game.world.camera.swipe(relative))
		ability_touch.hide()
	vital_panel.resized.connect(place_ability_panel)

func ability_control(area: Rect2, hint: String, handler: Callable) -> TapButton:
	var hotspot := button("", ability_panel, handler)
	var empty := StyleBoxEmpty.new()
	for skin in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		hotspot.add_theme_stylebox_override(skin, empty)
	hotspot.position = area.position
	hotspot.size = area.size
	hotspot.tooltip_text = hint
	return hotspot

func place_ability_panel() -> void:
	ability_panel.position = vital_panel.position + Vector2(0, vital_panel.size.y + 5.0)
	ability_panel.scale = Vector2.ONE * (vital_panel.size.x / ability_panel.size.x)

func toggle_ability_details() -> void:
	if ability_panel.visible:
		ability_panel.set_expanded(not ability_panel.expanded)
		ability_header.visible = not ability_panel.expanded
		ability_close.visible = ability_panel.expanded
		ability_cast.visible = not ability_panel.expanded and not has_touch and game.ability.id != "engineer"
		place_ability_panel()

func refresh_ability() -> void:
	ability_panel.visible = game.active and game.abilities_enabled()
	var id: String = game.ability.id
	var manual := ability_panel.visible and id != "engineer"
	ability_cast.visible = manual and not has_touch and not ability_panel.expanded
	if ability_touch != null:
		ability_touch.visible = manual and not game.build_mode and not shop_sheet.visible
	if not ability_panel.visible:
		return
	var running: bool = game.ability.is_running()
	var seconds := 0
	if manual:
		seconds = maxi(0, ceili((game.ability.ends_at if running else game.ability.ready_at) - game.ability.now()))
	ability_panel.display(id, game.ability.level, floori(game.ability.xp), seconds, running)
	ability_cast.disabled = seconds > 0
	if ability_touch != null and manual:
		var caption := str(seconds) if seconds > 0 else ""
		var icon: String = AbilityData.ICONS[id]
		if ability_touch.caption != caption or ability_touch.active != running or ability_touch.icon != icon:
			ability_touch.caption = caption
			ability_touch.active = running
			ability_touch.icon = icon
			ability_touch.queue_redraw()

func round_button(kind: String, text: String, strong: bool, radius: float) -> RoundButton:
	var widget := RoundButton.new(kind, text, strong)
	widget.custom_minimum_size = Vector2.ONE * radius * 2
	widget.size = widget.custom_minimum_size
	touch_layer.add_child(widget)
	return widget

## Places a round button by its centre, measured from the bottom-right (or top-right) corner.
func place_round(widget: Control, from_right: float, from_edge: float, top := false) -> void:
	var r := widget.custom_minimum_size.x / 2
	widget.set_anchors_preset(Control.PRESET_TOP_RIGHT if top else Control.PRESET_BOTTOM_RIGHT)
	if top:
		set_offsets(widget, Vector4(-from_right - r, from_edge - r, -from_right + r, from_edge + r))
	else:
		set_offsets(widget, Vector4(-from_right - r, -from_edge - r, -from_right + r, -from_edge + r))

## Shop: armour and weapons, a sheet over the game that does not pause it (buying in a quiet moment).
func make_shop() -> void:
	shop_sheet = Control.new()
	shop_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shop_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch_layer.add_child(shop_sheet)
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.02, 0.01, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.gui_input.connect(func(event: InputEvent):
		if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
			close_shop())
	shop_sheet.add_child(shade)
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel", plate(MENU_CHAR, LINE, 16, 8))
	sheet.set_anchors_preset(Control.PRESET_CENTER)
	set_offsets(sheet, Vector4(-193, -181, 193, 181))
	shop_sheet.add_child(sheet)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	sheet.add_child(content)
	var head := HBoxContainer.new()
	content.add_child(head)
	var title := label("СНАРЯЖЕНИЕ", 22, EMBER, head, false, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := button("Закрыть", head, close_shop)
	close.custom_minimum_size = Vector2(110, 44)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	content.add_child(grid)
	shop_cards["armor"] = button("", grid, func():
		game.buy_armor()
		refresh())
	for id in Rules.WEAPONS:
		shop_cards[id] = button("", grid, func():
			game.equip(id)
			refresh())
		shop_cards[id].tooltip_text = weapon_hint(id)
	for card in shop_cards.values():
		card.custom_minimum_size = Vector2(174, 43)
		card.add_theme_font_size_override("font_size", 13)
	shop_sheet.hide()

## A weapon's numbers in a line: damage, shots a second, magazine, and whether it goes through zombies.
static func weapon_hint(id: String) -> String:
	var spec: Dictionary = Rules.WEAPONS[id]
	var line := "Урон %d%s  ·  %.1f выстр./с  ·  магазин %d" % [spec.damage, " ×%d" % spec.pellets if int(spec.pellets) > 1 else "", 1.0 / float(spec.cooldown), spec.size]
	if int(spec.get("pierce", 0)) > 0:
		line += "  ·  пробивает %d зомби насквозь" % spec.pierce
	return line

func open_shop() -> void:
	if game.build_mode:
		game.set_build_mode(false)
	shop_sheet.show()
	stick.reset()
	touch_fire = false
	refresh()

func close_shop() -> void:
	if shop_sheet != null:
		shop_sheet.hide()

func begin_touch_fire() -> void:
	if game.build_mode:
		game.try_build()
	else:
		touch_fire = true

## Weapon chip: next weapon the hero owns; with only the pistol it opens the shop.
func cycle_weapon() -> void:
	var owned: Array = []
	for id in Rules.WEAPONS:
		if game.weapons.has(id):
			owned.append(id)
	if owned.size() < 2:
		open_shop()
		return
	game.equip(owned[(owned.find(game.weapon) + 1) % owned.size()])
	refresh()

## Touch action for a nearby fighter, building or campfire.
func context_action() -> Dictionary:
	if game.build_mode or not game.active:
		return {}
	if game.squad.nearby_recruit(game) != null:
		return {"text": recruit_prompt(false), "do": "recruit", "disabled": not game.camp_operational()}
	if game.can_repair_camp():
		return {"text": "%s лагерь · %d" % ["Восстановить" if game.camp_hp <= 0 else "Починить", game.camp_repair().y], "do": "camp_repair"}
	var b = game.nearby_building()
	if b != null:
		var spec: Dictionary = Rules.BUILDINGS[b.kind]
		var missing: float = b.max_hp - b.hp
		if missing > 0:
			return {"text": "%s · ремонт · %d" % [spec.title, game.building_repair_cost(b)], "do": "building"}
		if b.level < int(spec.level_cap):
			return {"text": "%s %d → %d · %d" % [spec.title, b.level, b.level + 1, int(spec.upgrade) + b.level * int(spec.upgrade_step)], "do": "building"}
		return {}
	var site = game.infrastructure.nearest(game.hero_at)
	if site != null:
		return {"text": "%s\n%s" % [game.infrastructure.status(game, site), game.infrastructure.action(game, site)], "do": "site", "disabled": not game.infrastructure.can_interact(game, site)}
	return {}

func recruit_prompt(key_hint: bool) -> String:
	if not game.camp_operational():
		return "Восстанови лагерь"
	if game.squad.fighters.size() >= game.squad_capacity():
		return "Отряд полон"
	return ("J  Нанять · %d золота" if key_hint else "Нанять · %d зол.") % Rules.RECRUIT_COST

func use_context() -> void:
	var action := context_action()
	if action.get("do", "") in ["building", "camp_repair", "site"] and not action.get("disabled", false):
		game.interact_nearby()
	elif action.get("do", "") == "recruit":
		game.recruit_nearby()
	refresh()

func pill(title: String, parent: Control, action: Callable, strong := false) -> TapButton:
	var widget := button(title, parent, action, strong)
	widget.custom_minimum_size.y = 46
	return widget

# ---------------------------------------------------------------- menus

func make_overlay() -> void:
	pause_backdrop.shader = PAUSE_BACKDROP
	overlay.color = Color("#09090891")
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(overlay)

func show_menu(mode: String) -> void:
	menu_mode = mode
	overlay.material = pause_backdrop if mode in ["pause", "settings"] else null
	status.hide()
	if ability_panel.expanded:
		toggle_ability_details()
	overlay.show()
	close_shop()
	for old in overlay.get_children():
		overlay.remove_child(old)
		old.queue_free()
	var section := PanelContainer.new()
	var pause_mode := mode in ["pause", "settings"]
	var shell := Style.panel(Color("#100e0bea") if pause_mode else MENU_CHAR, EMBER if pause_mode else LINE, 11 if has_touch else 20, 15)
	if pause_mode:
		shell.set_border_width_all(2)
	section.add_theme_stylebox_override("panel", shell)
	overlay.add_child(section)
	layout_menu(section)
	if mode == "pause":
		var header_art := Control.new()
		header_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		section.add_child(header_art)
		var forest := Style.graphic(header_art, PAUSE_FOREST)
		forest.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		set_offsets(forest, Vector4(-364, 4, -3, 110))
		forest.stretch_mode = TextureRect.STRETCH_SCALE
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	section.add_child(scroll)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4 if pause_mode and has_touch else 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	var result: bool = mode == "result"
	var big := has_touch
	var top := HBoxContainer.new()
	content.add_child(top)
	label("ЛЕСНОЙ ЛАГЕРЬ  ·  ПОСЛЕДНЯЯ НОЧЬ", 12, KHAKI, top, false, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tag := label("v" + game_version(), 12, EMBER, top, false, true)
	tag.tooltip_text = "Версия игры"
	if pause_mode:
		build_pause(content, mode == "settings")
		return
	var title := "ИТОГИ ЗАБЕГА" if result else ("РАССВЕТ" if mode == "perk" else "CAMP Z")
	var heading := label(title, 54 if mode == "start" else 40, EMBER, content, false, true)
	heading.add_theme_color_override("font_shadow_color", Color("#3a1d0c"))
	heading.add_theme_constant_override("shadow_offset_y", 4)
	heading.add_theme_constant_override("shadow_offset_x", 0)
	content.add_child(rule())
	if mode == "perk":
		# dawn: one perk for the run (Game.offer_perks); the game waits for the pick
		label("Ночь %d пережита. Выбери, чем герой станет сильнее:" % (game.night - 1), 17, KHAKI, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var index := 0
		for id in game.perk_choices:
			index += 1
			var spec: Dictionary = Rules.PERKS[id]
			var taken := int(game.perks.get(id, 0))
			var hint := "" if has_touch else "%d   " % index
			var choice := button("%s%s
%s   ·   %d / %d" % [hint, spec.title, spec.text, taken + 1, spec.max], content, game.pick_perk.bind(id), index == 1)
			choice.name = "Perk_" + id
			choice.custom_minimum_size.y = 68 if big else 58
		label("Улучшения действуют до конца забега.", 13, MUTED, content)
		return
	if result:
		label("Герой погиб", 19, EMBER, content, false, true)
		var summary := "%d ночей  ·  %d очков  ·  %d убито" % [game.night - 1, game.score, game.kills]
		label(summary, 17, PAPER, content)
		label("Бойцов в отрядах %d / %d" % [game.squad.fighters.size(), game.squad_capacity()], 14, KHAKI, content)
		label("Построено %d  ·  Починено %d  ·  Улучшено %d" % [game.built, game.repaired, game.upgraded], 14, KHAKI, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		label("Ищи бойцов в домах, собирай отряд и держи оборону до рассвета.", 17, KHAKI, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if Rules.heroes().size() > 1:
		var heroes := GridContainer.new()
		heroes.columns = 4 if big and root.size.x > 700 else 2
		heroes.add_theme_constant_override("h_separation", 6)
		heroes.add_theme_constant_override("v_separation", 6)
		content.add_child(heroes)
		var group := ButtonGroup.new()
		for id in Rules.heroes():
			var entry: Dictionary = Rules.heroes()[id]
			var who: String = " · она" if entry.get("woman", false) else ""
			var hero := button("%s%s\n%d HP  ·  %d золота" % [entry.title, who, entry.hp, entry.gold], heroes, game.choose_hero.bind(id))
			hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hero.custom_minimum_size.y = 60 if big else 53
			hero.toggle_mode = true
			hero.button_group = group
			hero.set_pressed_no_signal(game.hero_id == id)
	var start := button("Новый забег" if result else "Начать игру", content, game.request_start, true)
	start.custom_minimum_size.y = 58 if big else 48
	make_menu_options(content)
	var best := int(game.settings.get_value("records", "nights", 0))
	var points := int(game.settings.get_value("records", "score", 0))
	label("Рекорд   %d ночей  ·  %d очков" % [best, points], 13, EMBER, content, false, true)
	var controls := "Левый палец — ходьба (до упора — бег) · правый — обзор · рядом с бойцом в доме нажми «Нанять»" if has_touch else "WASD — движение  ·  Shift — бег  ·  Пробел — прыжок\nМышь — обзор  ·  V — вид  ·  ЛКМ — огонь  ·  ПКМ — прицел\nE — ремонт  ·  J — нанять бойца  ·  B — стройка  ·  N — ночь\nX — способность  ·  C — её характеристики"
	label(controls, 13, MUTED, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func build_pause(content: VBoxContainer, settings_page: bool) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	content.add_child(header)
	var icon_size := 35.0 if has_touch else 56.0
	var pause_badge := PanelContainer.new()
	pause_badge.add_theme_stylebox_override("panel", Style.panel(Color("#69350c"), EMBER, 5, 13))
	header.add_child(pause_badge)
	Style.graphic(pause_badge, Icons.texture("settings" if settings_page else "pause"), EMBER).custom_minimum_size = Vector2.ONE * (icon_size - 10.0)
	if settings_page:
		label("Настройки", 29, PAPER, header, false, true)
		make_menu_options(content)
		pause_button(content, "Назад", "back", func(): show_menu("pause"))
		return
	var title := Style.graphic(header, PAUSE_TITLE)
	title.custom_minimum_size = Vector2(138, 34) if has_touch else Vector2(204, 50)
	title.tooltip_text = "Привал"
	var underline := ColorRect.new()
	underline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	underline.color = Color("#f88613")
	underline.rotation = -0.025
	title.add_child(underline)
	underline.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	set_offsets(underline, Vector4(13, -3, -14, 0))
	if not has_touch:
		var heading_gap := Control.new()
		heading_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		heading_gap.custom_minimum_size.y = 8
		content.add_child(heading_gap)
	var summary := pause_panel(content)
	summary.custom_minimum_size.y = 30 if has_touch else 51
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", 8)
	summary.add_child(facts)
	var day: bool = game.phase == "day"
	for fact in [["sun" if day else "moon", "%s %02d" % ["День" if day else "Ночь", game.night]],
		["coin", "Золото %d" % game.gold],
		["camp", "Лагерь %d HP" % ceili(game.camp_hp) if game.camp_hp > 0 else "Лагерь разрушен"],
		["squad", "Бойцы %d/%d" % [game.squad.fighters.size(), game.squad_capacity()]]]:
		if facts.get_child_count() > 0:
			var divider := VSeparator.new()
			divider.modulate.a = 0.85
			facts.add_child(divider)
		var entry := HBoxContainer.new()
		entry.alignment = BoxContainer.ALIGNMENT_CENTER
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_theme_constant_override("separation", 6)
		facts.add_child(entry)
		Style.graphic(entry, Icons.texture(fact[0]), EMBER if fact[0] in ["sun", "moon", "coin"] else PAPER).custom_minimum_size = Vector2(22, 25)
		label(fact[1], 14 if has_touch else 15, PAPER, entry, false, true)
	if not game.quest.is_empty():
		var goal: Dictionary = game.quest
		var quest_box := HBoxContainer.new()
		quest_box.add_theme_constant_override("separation", 12)
		pause_panel(content, Color("#9d5526")).add_child(quest_box)
		Style.graphic(quest_box, Icons.texture("aim"), EMBER).custom_minimum_size = Vector2(30, 30)
		var quest_copy := VBoxContainer.new()
		quest_copy.add_theme_constant_override("separation", 0)
		quest_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		quest_box.add_child(quest_copy)
		label("Задание дня", 16, EMBER, quest_copy, false, true)
		label(goal.title, 14, PAPER, quest_copy).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var progress := label("%d / %d" % [mini(game.quest_progress, int(goal.count)), goal.count], 16, PAPER, quest_box, false, true)
		progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var reward := PanelContainer.new()
		reward.add_theme_stylebox_override("panel", Style.panel(Color("#472506"), Color("#8f4c13"), 4, 7))
		quest_box.add_child(reward)
		var prize := HBoxContainer.new()
		reward.add_child(prize)
		Style.graphic(prize, Icons.texture("coin"), EMBER).custom_minimum_size = Vector2(23, 21)
		label("+%d золота" % goal.reward, 14, PAPER, prize, false, true)
	pause_button(content, "Продолжить", "play", func(): game.set_pause(false), true).name = "Resume"
	pause_button(content, "Новый забег", "run", game.request_start).name = "NewRun"
	pause_button(content, "Настройки", "settings", func(): show_menu("settings")).name = "Settings"
	var leave := pause_button(content, "Выйти в меню", "exit", game.exit_to_menu)
	leave.name = "ExitToMenu"
	leave.tooltip_text = "Забег закончится без итогов и записи рекорда"
	make_menu_options(content)

func pause_panel(parent: Control, edge := LINE) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Style.panel(Color("#191610db"), edge, 5 if has_touch else 9))
	parent.add_child(panel)
	return panel

func pause_button(parent: Control, title: String, glyph: String, action: Callable, primary := false) -> TapButton:
	var widget := button(title, parent, action)
	Style.button(widget, glyph, primary, false, 6 if has_touch else 9)
	widget.alignment = HORIZONTAL_ALIGNMENT_LEFT
	widget.add_theme_constant_override("icon_max_width", 27)
	widget.add_theme_constant_override("h_separation", 18)
	if not has_touch:
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			widget.get_theme_stylebox(state).content_margin_left = 45
	widget.add_theme_font_override("font", bold)
	widget.add_theme_font_size_override("font_size", (22 if has_touch else 28) if primary else 17)
	widget.custom_minimum_size.y = (42 if has_touch else 57) if primary else (33 if has_touch else 42)
	var arrow := Style.graphic(widget, Icons.texture("next"), EMBER if primary else MUTED)
	arrow.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	set_offsets(arrow, Vector4(-58, -14, -20, 14))
	return widget

func make_menu_options(content: VBoxContainer) -> void:
	var options := HFlowContainer.new()
	options.add_theme_constant_override("h_separation", 6)
	options.add_theme_constant_override("v_separation", 6)
	content.add_child(options)
	var aim := button("", options, func(): pass)
	var audio := button("", options, func(): pass)
	Style.option(aim, "Автоогонь", "aim", 141, true)
	Style.option(audio, "Звук", "sound", 122, true)
	Style.set_option(aim, "Автоогонь", "вкл" if game.auto_aim else "выкл", game.auto_aim)
	Style.set_option(audio, "Звук", "вкл" if game.sound_on else "выкл", game.sound_on)
	aim.pressed.connect(func():
		game.toggle_aim()
		Style.set_option(aim, "Автоогонь", "вкл" if game.auto_aim else "выкл", game.auto_aim))
	audio.pressed.connect(func():
		game.toggle_sound()
		Style.set_option(audio, "Звук", "вкл" if game.sound_on else "выкл", game.sound_on))
	var graphics := button("", options, func(): pass)
	Style.option(graphics, "Графика", "screen", 138, false)
	Style.set_option(graphics, "Графика", game.quality.title())
	graphics.tooltip_text = "Авто подбирает качество под устройство. Правила игры от графики не зависят."
	graphics.pressed.connect(func(): Style.set_option(graphics, "Графика", game.cycle_quality()))
	var fullscreen := button("", options, func(): pass)
	Style.option(fullscreen, "Полный экран", "fullscreen", 158, true)
	Style.set_option(fullscreen, "Полный экран", "", get_window().mode == Window.MODE_FULLSCREEN)
	fullscreen.pressed.connect(func():
		var window := get_window()
		var enabled := window.mode != Window.MODE_FULLSCREEN
		window.mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
		Style.set_option(fullscreen, "Полный экран", "", enabled))
	for option in options.get_children():
		option.custom_minimum_size.y = 36 if has_touch else 47

## Game version from project.godot (application/config/version), bumped by tools/bump_version.py.
static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))

func rule() -> Control:
	var line := ColorRect.new()
	line.color = Color(LINE, 0.8)
	line.custom_minimum_size.y = 2
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line

func hide_menu() -> void:
	overlay.hide()
	status.show()
	refresh()

# ---------------------------------------------------------------- refresh / layout

func refresh() -> void:
	if not status.visible:
		return
	var position_on_map := Vector2i(roundi(game.hero_at.x), roundi(-game.hero_at.y))
	if position_on_map != map_position:
		map_position = position_on_map
		map_position_label.text = "X %d   Y %d" % [map_position.x, map_position.y]
	refresh_ability()
	var is_day: bool = game.phase == "day"
	phase_label.text = "%s %02d" % ["День" if is_day else "Ночь", game.night]
	phase_icon.texture = Icons.texture("sun" if is_day else "moon")
	var seconds := ceili(game.phase_time)
	time_label.text = "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	wave_label.text = "До ночи" if is_day else "В волне   %d" % (game.remaining + game.enemies.size())
	gold_label.text = str(game.gold)
	var spec: Dictionary = Rules.WEAPONS[game.weapon]
	weapon_label.text = "Перезарядка…" if game.reload_time > 0 else spec.title
	ammo_label.text = "" if game.reload_time > 0 else "%d/%d" % [game.ammo, game.magazine(game.weapon)]
	kills_label.text = str(game.kills)
	combat_streak.show_progress(game.kill_streak, game.kill_streak_left / game.KILL_STREAK_WINDOW)
	aim_button.text = "Авто" if game.auto_aim else "Ручной"
	aim_button.set_pressed_no_signal(game.auto_aim)
	night_button.disabled = not is_day
	if emblem_id != game.hero_id:
		emblem_id = game.hero_id
		hero_emblem.texture = Style.hero_emblem(emblem_id)
	hero_value.text = "%d / %d" % [ceili(game.hero_hp), int(game.hero_max_hp)]
	game.refresh_camp_status()
	armor_value.text = "%d / 100" % ceili(game.armor)
	health.value = game.hero_hp / game.hero_max_hp * 100
	armor.value = game.armor
	if not game.quest.is_empty():
		var goal: Dictionary = game.quest
		var complete: bool = game.quest_progress >= int(goal.count)
		quest_label.text = "✓  " + goal.title if complete else goal.title
		quest_progress.text = "Выполнено" if complete else "%d / %d   +%d" % [game.quest_progress, goal.count, goal.reward]
	for id in Rules.BUILDINGS:
		palette_buttons[id].set_pressed_no_signal(game.build_kind == id)
	if game.build_mode and not has_touch:
		var index := 0
		for id in Rules.WEAPONS:
			var item: Dictionary = Rules.WEAPONS[id]
			var owned: bool = game.weapons.has(id)
			palette_buttons[id].visible = owned or game.infrastructure.can_buy(id)
			var shortcut := "%d  " % ((6 + index) % 10) if index < 5 else ""
			palette_buttons[id].text = "%s%s%s" % [shortcut, item.title, "" if owned else " · %d" % game.infrastructure.weapon_price(id)]
			index += 1
	if has_touch:
		refresh_touch(is_day, spec)
	else:
		palette.visible = game.build_mode
		quest_panel.visible = not game.quest.is_empty() and not (game.build_mode and root.size.x < 760)
		var target = game.nearby_building() if not game.build_mode else null
		var camp_fix: bool = not game.build_mode and game.can_repair_camp()
		var recruit = game.squad.nearby_recruit(game) if not game.build_mode else null
		var site = game.infrastructure.nearest(game.hero_at) if not game.build_mode else null
		building_info.visible = recruit != null or target != null or camp_fix or site != null
		if recruit != null:
			building_label.text = "%s  /  %s" % [recruit.spec.name, recruit_prompt(true)]
		elif camp_fix:
			building_label.text = "Лагерь  ·  %s   /   E ремонт · %d" % ["разрушен" if game.camp_hp <= 0 else "%d / %d HP" % [ceili(game.camp_hp), int(game.camp_max_hp)], game.camp_repair().y]
		elif target != null:
			var action := "E ремонт · %d" % game.building_repair_cost(target) if target.hp < target.max_hp else "E улучшить"
			building_label.text = "%s  ·  ур. %d  ·  %d HP   /   %s" % [Rules.BUILDINGS[target.kind].title, target.level, ceili(target.hp), action]
		elif site != null:
			var key := "E  " if game.infrastructure.can_interact(game, site) else ""
			building_label.text = "%s\n%s%s" % [game.infrastructure.status(game, site), key, game.infrastructure.action(game, site)]
		radar.queue_redraw()
	refresh_stamina()
	reticle.queue_redraw()
	night_view.refresh(game)

func refresh_touch(is_day: bool, spec: Dictionary) -> void:
	gold_chip.text = str(game.gold)
	touch_kills_label.text = kills_label.text
	var building: bool = game.build_mode
	weapon_chip.text = "%s  ›" % spec.title       # tap to swap; the rounds are on the reload button
	reload_button.caption = "%d" % game.ammo if game.reload_time <= 0 else ""
	night_pill.visible = is_day and not building and not wide_touch
	if wide_touch:
		action_panel.visible = not building and not shop_sheet.visible
		quest_panel.visible = not game.quest.is_empty() and not shop_sheet.visible
		if radar.visible:
			radar.queue_redraw()
	fire_button.icon = "build" if building else "fire"
	fire_button.caption = "Поставить" if building else ""
	fire_button.queue_redraw()
	reload_button.visible = not building
	jump_button.visible = not building
	scope_button.visible = not building and (wide_touch or not game.auto_aim)
	scope_button.active = game.shoulder_aim
	scope_button.queue_redraw()
	if game.reload_time > 0:
		reload_button.ring = 1.0 - game.reload_time / float(spec.reload)
		reload_button.ring_color = KHAKI
	else:
		reload_button.ring = float(game.ammo) / float(game.magazine(game.weapon))
		reload_button.ring_color = HEALTH if game.ammo <= game.magazine(game.weapon) / 4 else EMBER
	reload_button.queue_redraw()
	build_toggle.active = building
	build_toggle.queue_redraw()
	shop_toggle.active = shop_sheet.visible
	shop_toggle.queue_redraw()
	build_bar.visible = building
	for id in build_cards:
		build_cards[id].set_pressed_no_signal(game.build_kind == id)
	var action := context_action()
	context_button.visible = not action.is_empty() and not shop_sheet.visible and not (wide_touch and ability_panel.expanded)
	context_button.disabled = action.get("disabled", false)
	if context_button.visible:
		context_button.text = action.text
	if shop_sheet.visible:
		shop_cards.armor.text = "Броня  +45  ·  55" if game.armor < 100 else "Броня полная"
		shop_cards.armor.disabled = game.armor >= 100
		for id in Rules.WEAPONS:
			var item: Dictionary = Rules.WEAPONS[id]
			var owned: bool = game.weapons.has(id)
			var allowed: bool = game.infrastructure.can_buy(id)
			var detail := "%d золота" % game.infrastructure.weapon_price(id)
			if owned:
				detail = "в руках" if id == game.weapon else "взять"
			elif not allowed:
				detail = "Участок ур. %d" % game.infrastructure.RARE_LEVELS[id]
			shop_cards[id].text = "%s\n%s" % [item.title, detail]
			shop_cards[id].disabled = id == game.weapon or (not owned and not allowed)

func scale_for_touch() -> void:
	var window := get_window()
	# landscape: ~420 logical pixels tall whatever the phone, so thumbs get big buttons
	var target := Vector2i(430, 720) if window.size.x < window.size.y else Vector2i(780, 420)
	if window.content_scale_size != target:
		window.content_scale_size = target

func adapt_layout() -> void:
	var narrow := root.size.x < 760 or has_touch
	portrait = root.size.x < root.size.y
	rotate_screen.visible = portrait and not game.behind_menu
	if portrait and game.active and not game.paused:
		game.set_pause(true)
	radar.visible = not narrow
	if has_touch:
		layout_touch()
	else:
		var vital_bounds := Vector4(9, 9, 172, 0) if narrow else Vector4(14, 12, 246, 0)
		set_offsets(vital_panel, vital_bounds)
		set_offsets(clock_panel, Vector4(-62, 9, 62, 0) if narrow else Vector4(-87, 12, 87, 0))
		var combat_scale := (vital_bounds.z - vital_bounds.x) / COMBAT_PANEL_WIDTH
		place_combat_status(combat_scale, vital_bounds.x, vital_bounds.y)
		set_offsets(quest_panel, Vector4(9, -77, 283, -10) if narrow else Vector4(14, -81, 312, -14))
		set_offsets(action_panel, Vector4(-158, -63, 158, -14))
		var grid := palette.get_child(0).get_child(0) as GridContainer
		grid.columns = 2 if narrow else 4
		set_offsets(palette, Vector4(-193, -267, 193, -82) if narrow else Vector4(-365, -244, 365, -70))
		set_offsets(signal_panel, Vector4(-180, 129, 180, 0))
		set_offsets(notice_panel, Vector4(-215, 220, 215, 0))
		night_view.layout(false)
	if overlay.visible and overlay.get_child_count() > 0:
		layout_menu(overlay.get_child(0) as Control)
	place_ability_panel()
	place_stamina()
	place_map_position()

func place_map_position() -> void:
	if radar.visible:
		map_position_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		set_offsets(map_position_panel, Vector4(radar.offset_left, radar.offset_top - 25, radar.offset_right, radar.offset_top - 4))
	else:
		map_position_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		set_offsets(map_position_panel, Vector4(-59, -110, 59, -89))

func layout_touch() -> void:
	wide_touch = root.size.x >= 870 and not portrait
	for panel in [palette, building_info]:
		panel.hide()
	var edge := 11.0 if wide_touch else 18.0
	bag_panel.visible = wide_touch
	action_panel.visible = wide_touch
	quest_panel.visible = wide_touch
	radar.visible = wide_touch and show_touch_radar
	map_toggle.visible = wide_touch
	for control in [gold_chip, weapon_chip, menu_toggle, build_toggle, night_pill]:
		control.visible = not wide_touch
	for data in [[fire_button, 72, 152], [jump_button, 44, 100], [reload_button, 44, 84], [scope_button, 44, 80], [shop_toggle, 38, 54], [view_toggle, 38, 46], [map_toggle, 38, 46]]:
		data[0].custom_minimum_size = Vector2.ONE * data[1 if wide_touch else 2]
	stick.radius = 51.0 if wide_touch else TouchStick.RADIUS
	stick.bottom_clearance = 78.0 if wide_touch else 14.0
	stick.queue_redraw()
	set_offsets(vital_panel, Vector4(edge, 8, edge + 173, 0))
	var vital_skin := vital_panel.get_theme_stylebox("panel")
	vital_skin.content_margin_top = 7 if wide_touch else 9
	vital_skin.content_margin_bottom = 8 if wide_touch else 9
	var vitals := vital_panel.get_child(0) as VBoxContainer
	vitals.add_theme_constant_override("separation", 3)
	hero_emblem.custom_minimum_size = Vector2(30, 30) if wide_touch else Vector2(35, 41)
	health.custom_minimum_size.y = 16 if wide_touch else 17
	armor.custom_minimum_size.y = health.custom_minimum_size.y
	armor_value.add_theme_font_size_override("font_size", 10 if wide_touch else 11)
	set_offsets(clock_panel, Vector4(-64, 8, 64, 0))
	time_label.add_theme_font_size_override("font_size", 22)
	phase_label.add_theme_font_size_override("font_size", 12 if wide_touch else 14)
	wave_label.add_theme_font_size_override("font_size", 10 if wide_touch else 12)
	if wide_touch:
		set_offsets(clock_panel, Vector4(-82, 5, 82, 0))
		place_combat_status(0.56, 11.0, 8.0)
		set_offsets(quest_panel, Vector4(12, -73, 240, -12))
		set_offsets(action_panel, Vector4(-151, -48, 151, -12))
		set_offsets(radar, Vector4(-124, -89, -12, -12))
		place_round(shop_toggle, 31, 155, true)
		place_round(view_toggle, 31, 197, true)
		place_round(map_toggle, 31, 239, true)
		place_round(ability_touch, 31, 285, true)
		place_round(scope_button, 124, 232, true)
		place_round(fire_button, 141, 130)
		place_round(jump_button, 198, 101)
		place_round(reload_button, 237, 77)
		context_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
		set_offsets(context_button, Vector4(19, 158, 181, 187))
	else:
		layout_compact_touch(edge)
		place_combat_streak(0.52, edge + 65.0, 111.0)
	build_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	var bar_left := clampf(root.size.x - edge - 180 - 440, 200, 240)
	set_offsets(build_bar, Vector4(bar_left, -84, bar_left + 440, -12))
	set_offsets(signal_panel, Vector4(-190, 150, 190, 0))
	set_offsets(notice_panel, Vector4(-210, 146, 210, 0))
	night_view.layout(true)

func layout_compact_touch(edge: float) -> void:
	night_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	set_offsets(night_pill, Vector4(-74, 104, 74, 150))
	place_round(menu_toggle, edge + 27, 35, true)
	place_round(shop_toggle, edge + 89, 35, true)
	place_round(build_toggle, edge + 151, 35, true)
	gold_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	set_offsets(gold_chip, Vector4(-edge - 299, 14, -edge - 188, 56))
	weapon_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	set_offsets(weapon_chip, Vector4(-edge - 190, 66, -edge, 104))
	place_round(view_toggle, edge + 224, 85, true)     # camera views: left of the weapon chip
	place_round(ability_touch, edge + 29, 137, true)
	# the thumb's arc around the fire button: jump below-left, reload left, aim above
	place_round(fire_button, edge + 84, 96)
	place_round(jump_button, edge + 222, 62)
	place_round(reload_button, edge + 210, 178)
	place_round(scope_button, edge + 86, 236)
	var context_width := 200.0
	var context_right := minf((root.size.x + context_width) * 0.5, root.size.x + jump_button.offset_left - 8.0)
	context_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	set_offsets(context_button, Vector4(context_right - context_width, -70, context_right, -14))

func layout_menu(section: Control) -> void:
	var pause_mode := menu_mode in ["pause", "settings"]
	var width := minf(686 if pause_mode else (600 if has_touch else 550), root.size.x - 24)
	var height := minf(572 if menu_mode == "pause" else (220 if menu_mode == "settings" else 540), root.size.y - 20)
	if menu_mode == "start" and root.size.x >= (760 if has_touch else 980):
		section.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
		set_offsets(section, Vector4(28, -height / 2, width + 28, height / 2))
	else:
		section.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		var shift_y := -10.0 if menu_mode == "pause" and not has_touch else 0.0
		set_offsets(section, Vector4(-width / 2, -height / 2 + shift_y, width / 2, height / 2 + shift_y))

func reset_touch() -> void:
	if stick != null:
		stick.reset()
	touch_fire = false
	if fire_button != null:
		for widget in [fire_button, jump_button, reload_button, scope_button, ability_touch]:
			widget.cancel()

func announce(title: String, subtitle: String) -> void:
	signal_title.text = title
	signal_subtitle.text = subtitle
	signal_time = 2.5
	signal_panel.show()

## Night falls: the night's banner takes the signal's place (scripts/night/night_presentation.gd).
func show_night(context: NightContext, wave: String) -> void:
	signal_time = 0.0
	signal_panel.hide()
	night_view.show_night(context, wave)

func clear_night() -> void:
	if night_view != null:
		night_view.clear()

func toggle_night_debug() -> void:
	night_view.toggle_debug()

func notice(message: String) -> void:
	toast_label.text = message
	toast_time = 2.4
	notice_panel.show()

## Red flash at the screen edges and a short buzz on phones when the hero takes damage.
func hurt_flash(amount: float) -> void:
	vignette.flash = clampf(0.45 + amount / 30.0, 0.45, 1.0)
	vignette.queue_redraw()
	if has_touch:
		Input.vibrate_handheld(int(clampf(25 + amount * 3, 25, 90)))

func _process(delta: float) -> void:
	delta /= game.frame_time_scale
	if signal_time > 0:
		signal_time = maxf(0, signal_time - delta)
		if signal_time == 0:
			signal_panel.hide()
	if toast_time > 0:
		toast_time = maxf(0, toast_time - delta)
		if toast_time == 0:
			notice_panel.hide()
	if vignette.flash > 0:
		vignette.flash = maxf(0, vignette.flash - delta * 2.2)
		vignette.queue_redraw()

# ---------------------------------------------------------------- widgets and theme

func button(title: String, parent: Control, action: Callable, primary := false) -> TapButton:
	var widget := TapButton.new()
	widget.text = title
	widget.custom_minimum_size.y = 36
	widget.focus_mode = Control.FOCUS_NONE
	widget.pressed.connect(action)
	if primary:
		widget.custom_minimum_size.y = 48
		widget.add_theme_font_override("font", bold)
		widget.add_theme_font_size_override("font_size", 16)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			widget.add_theme_color_override(state, INK)
		widget.add_theme_stylebox_override("normal", plate(EMBER, EMBER_DEEP, 12, 6, 4))
		widget.add_theme_stylebox_override("hover", plate(Color("#ffb066"), EMBER_DEEP, 12, 6, 4))
		widget.add_theme_stylebox_override("pressed", plate(EMBER_DEEP, Color("#a84d1c"), 12, 6, 1))
		widget.add_theme_stylebox_override("disabled", plate(Color("#6a5a46"), Color("#4a3e30"), 12, 6, 4))
	parent.add_child(widget)
	return widget

func label(title: String, size: int, tint: Color, parent: Control, centered := false, strong := false) -> Label:
	var widget := Label.new()
	widget.text = title
	widget.add_theme_font_size_override("font_size", size)
	widget.add_theme_color_override("font_color", tint)
	widget.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	widget.add_theme_constant_override("shadow_offset_y", 1)
	if strong:
		widget.add_theme_font_override("font", bold)
	widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if centered:
		widget.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(widget)
	return widget

func meter(parent: Control, color: Color, height := 6) -> ProgressBar:
	var widget := ProgressBar.new()
	widget.show_percentage = false
	widget.custom_minimum_size.y = height
	widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	widget.add_theme_stylebox_override("background", plate(Color(0.03, 0.02, 0.01, 0.75), Color.TRANSPARENT, 0, 2))
	widget.add_theme_stylebox_override("fill", plate(color, Color.TRANSPARENT, 0, 2))
	parent.add_child(widget)
	return widget

func make_stamina() -> void:
	stamina_panel = PanelContainer.new()
	stamina_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamina_panel.add_theme_stylebox_override("panel", plate(CHAR, Color("#a76026"), 7, 8))
	status.add_child(stamina_panel)
	stamina_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	stamina_panel.add_child(row)
	var bolt := Style.graphic(row, preload("res://assets/ui/stamina_lightning.png"), STAMINA)
	bolt.custom_minimum_size = Vector2(13, 15)
	stamina_caption = label("Выносливость", 12, PAPER, row, false, true)
	stamina_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stamina = meter(row, STAMINA, 7)
	stamina.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stamina.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stamina_value = label("100", 12, PAPER, row, true, true)
	stamina_value.custom_minimum_size.x = 21
	stamina_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stamina_panel.hide()

func place_stamina() -> void:
	var above: Control = action_panel
	if has_touch:
		if build_bar.visible:
			above = build_bar
		elif not wide_touch:
			above = context_button
	elif palette.visible:
		above = palette
	elif building_info.visible:
		above = building_info
	var bottom := above.offset_top - 5.0
	if stamina_panel.offset_bottom != bottom:
		set_offsets(stamina_panel, Vector4(-112, bottom - 27.0, 112, bottom))

func refresh_stamina() -> void:
	stamina_panel.visible = game.active and game.hero_hp > 0 and game.stamina < game.STAMINA_MAX
	if not stamina_panel.visible:
		return
	place_stamina()
	stamina.value = game.stamina / game.STAMINA_MAX * 100
	stamina_value.text = str(floori(game.stamina))
	var caption := "Выдохся" if game.winded else "Выносливость"
	if stamina_caption.text != caption:
		stamina_caption.text = caption
		stamina.add_theme_stylebox_override("fill", plate(WINDED if game.winded else STAMINA, Color.TRANSPARENT, 0, 2))
		stamina_value.modulate = WINDED.lightened(0.25) if game.winded else Color.WHITE

func status_line(parent: Control, glyph: String, title: String, tint: Color) -> Label:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	Style.graphic(row, Icons.texture(glyph), tint).custom_minimum_size = Vector2(17, 17)
	var caption := label(title, 12, tint, row, false, true)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var value := label("", 12, PAPER, row, false, true)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return value

func stack_at(parent: Control, anchor: Control.LayoutPreset, offsets: Vector4) -> PanelContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	panel.set_anchors_and_offsets_preset(anchor)
	set_offsets(panel, offsets)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", Style.panel(CHAR, LINE, 9))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	return panel

static func set_offsets(control: Control, offsets: Vector4) -> void:
	control.offset_left = offsets.x
	control.offset_top = offsets.y
	control.offset_right = offsets.z
	control.offset_bottom = offsets.w

## Panels and buttons: a flat board with a 2 px rim and a thicker bottom edge (`bevel`), like planks.
static func plate(color: Color, border: Color, margin: int, radius := 6, bevel := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(0 if border.a == 0 else 2)
	if bevel > 0:
		style.border_width_bottom = bevel
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin * 0.7 if margin > 0 else 0
	style.content_margin_bottom = margin * 0.7 if margin > 0 else 0
	if border.a > 0 and margin > 0:
		style.shadow_color = Color(0, 0, 0, 0.3)
		style.shadow_size = 3
		style.shadow_offset = Vector2(0, 2)
	return style

func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = Style.INTERFACE_FONT
	theme.default_font_size = 14 if has_touch else 13
	theme.set_color("font_color", "Button", PAPER)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", INK)
	theme.set_color("font_hover_pressed_color", "Button", INK)
	theme.set_color("font_disabled_color", "Button", Color("#8a7c66"))
	theme.set_stylebox("normal", "Button", plate(WOOD, LINE, 9, 6, 4))
	theme.set_stylebox("hover", "Button", plate(WOOD_LIGHT, EMBER_DEEP, 9, 6, 4))
	theme.set_stylebox("pressed", "Button", plate(CANVAS, EMBER_DEEP, 9, 6, 2))
	theme.set_stylebox("hover_pressed", "Button", plate(CANVAS, EMBER, 9, 6, 2))
	theme.set_stylebox("disabled", "Button", plate(Color("#33281d"), Color("#4a3b2a"), 9, 6, 4))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var grabber := plate(LINE, Color.TRANSPARENT, 0, 3)
	theme.set_stylebox("grabber", "VScrollBar", grabber)
	theme.set_stylebox("grabber_highlight", "VScrollBar", plate(EMBER_DEEP, Color.TRANSPARENT, 0, 3))
	theme.set_stylebox("scroll", "VScrollBar", plate(Color(0, 0, 0, 0.25), Color.TRANSPARENT, 0, 3))
	return theme
