extends CanvasLayer
## Interface of the game: status, menus and, on touch screens, the mobile controls.
##
## The look follows the game itself (a forest camp): charred wood panels, tent canvas, campfire embers, no
## glossy cartoon bubbles. Two layouts share the same widgets:
##   * desktop / keyboard: compact status panels, hints with the keys, build and shop palette;
##   * touch (landscape only): floating stick on the left, camera swipe on the right, a big fire button with
##     jump, reload (ammo ring) and aim around it, context buttons that appear only near a building or the
##     campfire, build / shop / menu behind icons. Portrait shows a "turn the phone" screen and pauses.

const Rules = preload("res://scripts/rules.gd")
const PAPER := Color("#f6ecd6")
const KHAKI := Color("#c9b88f")
const MUTED := Color("#a99d84")
const CANVAS := Color("#dccb9f")
const EMBER := Color("#ff9b42")
const EMBER_DEEP := Color("#d9692a")
const WOOD := Color("#4b3826")
const WOOD_LIGHT := Color("#6a4f34")
const LINE := Color("#7a5d3e")
const INK := Color("#2a1f15")
const CHAR := Color(0.105, 0.082, 0.058, 0.88)
const MENU_CHAR := Color(0.095, 0.074, 0.052, 0.97)
const HEALTH := Color("#e0412f")
const ARMOR := Color("#4d8fdc")
const CAMP := Color("#e8b04a")
const STAMINA := Color("#9cc65a")
const WINDED := Color("#b5652e")
const MOSS := Color("#a5c46a")
const ENEMY := Color("#f2694f")
const AMBER := EMBER
const Icons = preload("res://scripts/ui_icons.gd")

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
		var fill := Color(EMBER_DEEP, 0.92) if lit else (Color(0.13, 0.1, 0.07, 0.62) if not accent else Color(0.2, 0.12, 0.06, 0.72))
		draw_circle(c + Vector2(0, 3), r, Color(0, 0, 0, 0.28))
		draw_circle(c, r, fill)
		draw_arc(c, r, 0, TAU, 48, EMBER if accent or lit else Color(KHAKI, 0.85), 3.0 if accent else 2.0, true)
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
		if game.shoulder_aim:
			for axis in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(center + axis * 5, center + axis * 10, PAPER, 1.25, true)

class Radar:
	extends Control
	var game

	func _draw() -> void:
		if game == null:
			return
		var box := Rect2(Vector2.ZERO, size)
		draw_rect(box, CHAR)
		draw_rect(box, LINE, false, 2)
		draw_line(Vector2(size.x / 2, 0), Vector2(size.x / 2, size.y), Color(LINE, 0.6))
		draw_line(Vector2(0, size.y / 2), Vector2(size.x, size.y / 2), Color(LINE, 0.6))
		for b in game.buildings:
			if b.hp > 0:
				draw_circle(project(b.at), 1.4, KHAKI)
		for e in game.enemies:
			draw_circle(project(e.at), 1.7, ENEMY)
		for unit in game.squad.fighters:
			draw_circle(project(unit.at), 2.3, MOSS)
		draw_circle(project(Vector2.ZERO), 4, EMBER, false, 1.5)
		var facing: Vector2 = game.world.camera.forward_on_ground()
		var across := Vector2(-facing.y, facing.x)
		var at := project(game.hero_at)
		draw_colored_polygon(PackedVector2Array([at + facing * 5.0, at - facing * 3.4 + across * 2.8, at - facing * 3.4 - across * 2.8]), PAPER)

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

	func rest() -> Vector2:
		return Vector2(RADIUS + 26, size.y - RADIUS - 14)

	func _draw() -> void:
		var center := origin if finger >= 0 else rest()
		var alpha := 1.0 if finger >= 0 else 0.7
		draw_circle(center, RADIUS, Color(0.1, 0.075, 0.05, 0.42 * alpha))
		draw_arc(center, RADIUS, 0, TAU, 48, Color(KHAKI, 0.7 * alpha), 3.0, true)
		for k in 4:
			var axis := Vector2.RIGHT.rotated(k * PI / 2)
			var tip := center + axis * (RADIUS - 12)
			draw_colored_polygon(PackedVector2Array([tip + axis * 8, tip - axis * 3 + axis.orthogonal() * 8, tip - axis * 3 - axis.orthogonal() * 8]), Color(KHAKI, 0.55 * alpha))
		var running := direction.length_squared() > 0.98
		draw_circle(center + direction * (RADIUS - 8), KNOB, Color(EMBER if running else CANVAS, 0.92 * alpha))
		draw_arc(center + direction * (RADIUS - 8), KNOB, 0, TAU, 32, Color(INK, 0.5 * alpha), 2.0, true)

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
		if offset.length() > RADIUS:
			origin = at - offset.normalized() * RADIUS      # the base follows the thumb
			offset = at - origin
		direction = (offset / (RADIUS - 8)).limit_length()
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

## "Turn the phone" screen for portrait orientation on touch devices.
class RotateScreen:
	extends Control
	var time := 0.0

	func _process(delta: float) -> void:
		if visible:
			time += delta
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.055, 0.04, 0.98))
		var c := Vector2(size.x / 2, size.y * 0.4)
		var turn := smoothstep(0.15, 0.55, fmod(time, 2.2) / 2.2) * (1.0 - smoothstep(0.8, 0.95, fmod(time, 2.2) / 2.2))
		draw_set_transform(c, -turn * PI / 2, Vector2.ONE)
		Icons.draw(self, "phone", Vector2.ZERO, 70, EMBER)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		draw_arc(c, 120, -PI * 0.9, -PI * 0.6, 16, Color(KHAKI, 0.7), 3, true)
		var font := ThemeDB.fallback_font
		for line in [["Поверните телефон", 30, PAPER, 0.66], ["Camp Z играется только", 18, KHAKI, 0.72], ["в альбомной ориентации", 18, KHAKI, 0.76]]:
			var width := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1]).x
			draw_string(font, Vector2((size.x - width) / 2, size.y * line[3]), line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1], line[2])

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
var time_label: Label
var wave_label: Label
var weapon_label: Label
var gold_label: Label
var quest_label: Label
var toast_label: Label
var notice_panel: PanelContainer
var signal_panel: PanelContainer
var signal_title: Label
var signal_subtitle: Label
var health: ProgressBar
var camp: ProgressBar
var armor: ProgressBar
var stamina: ProgressBar
var stamina_value: Label
var hero_value: Label
var camp_value: Label
var armor_value: Label
var squad_value: Label
var vital_panel: PanelContainer
var clock_panel: PanelContainer
var bag_panel: PanelContainer
var quest_panel: PanelContainer
var action_panel: PanelContainer
var base_button: Button
var aim_button: Button
var night_button: Button
var palette: PanelContainer
var palette_buttons: Dictionary = {}
var radar := Radar.new()
var reticle := Reticle.new()
var vignette := Vignette.new()
var rotate_screen := RotateScreen.new()
var building_info: PanelContainer
var building_label: Label
# touch layout
var stick := TouchStick.new()
var touch_layer := Control.new()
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
## Tests turn the touch layout on without a touch screen.
static var force_touch := false

func bind(source) -> void:
	game = source
	has_touch = force_touch or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	layer = 10
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.85
	bold.spacing_glyph = 1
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
	hero_value = label("ГЕРОЙ", 13, PAPER, left)
	health = meter(left, HEALTH, 7)
	stamina_value = label("ВЫНОСЛИВОСТЬ", 12, KHAKI, left)
	stamina = meter(left, STAMINA, 4)
	armor_value = label("БРОНЯ", 12, KHAKI, left)
	armor = meter(left, ARMOR, 4)
	camp_value = label("ЛАГЕРЬ", 12, KHAKI, left)
	camp = meter(left, CAMP, 5)
	squad_value = label("ОТРЯД", 12, MOSS, left)
	base_button = button("Улучшить базу", left, game.upgrade_base)
	clock_panel = stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-87, 12, 87, 0))
	var center := clock_panel.get_child(0) as VBoxContainer
	phase_label = label("ДЕНЬ 01", 13, EMBER, center, true, true)
	time_label = label("00:48", 27, PAPER, center, true, true)
	wave_label = label("До ночи", 12, KHAKI, center, true)
	bag_panel = stack_at(status, Control.PRESET_TOP_RIGHT, Vector4(-189, 12, -14, 0))
	var right := bag_panel.get_child(0) as VBoxContainer
	gold_label = label("Золото   0", 17, EMBER, right, false, true)
	weapon_label = label("Пистолет", 14, PAPER, right)
	var actions := HBoxContainer.new()
	right.add_child(actions)
	aim_button = button("Ручной", actions, game.toggle_aim)
	button("||", actions, func(): game.set_pause(true)).tooltip_text = "Пауза"
	quest_panel = stack_at(status, Control.PRESET_BOTTOM_LEFT, Vector4(14, -67, 306, -14))
	var quest_stack := quest_panel.get_child(0) as VBoxContainer
	label("ЗАДАНИЕ ДНЯ", 11, EMBER, quest_stack, false, true)
	quest_label = label("", 13, PAPER, quest_stack)
	action_panel = stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-158, -63, 158, -14))
	var shortcut_row := HBoxContainer.new()
	shortcut_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_panel.get_child(0).add_child(shortcut_row)
	button("Стройка   B", shortcut_row, func(): game.set_build_mode(not game.build_mode))
	night_button = button("Начать ночь   N", shortcut_row, game.start_night)
	radar.game = game
	status.add_child(radar)
	radar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	set_offsets(radar, Vector4(-174, -108, -14, -14))
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.game = game
	status.add_child(reticle)
	reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	set_offsets(reticle, Vector4(-22, -22, 22, 22))
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	palette = stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-322, -178, 322, -70))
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

# ---------------------------------------------------------------- touch layout

func make_touch() -> void:
	touch_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(touch_layer)
	# stick zone: the left part of the screen below the status panels
	stick.anchor_right = 0.46
	stick.anchor_bottom = 1.0
	stick.offset_top = 120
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
	menu_toggle = round_button("pause", "", false, 27)
	menu_toggle.pressed.connect(func(): game.set_pause(true))
	gold_chip = label("0", 19, EMBER, touch_layer, false, true)
	gold_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gold_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gold_chip.add_theme_stylebox_override("normal", plate(CHAR, LINE, 8, 6))
	weapon_chip = pill("Пистолет", touch_layer, cycle_weapon)
	weapon_chip.add_theme_font_size_override("font_size", 13)
	night_pill = pill("Начать ночь", touch_layer, game.start_night, true)
	context_button = pill("", touch_layer, use_context, true)
	context_button.add_theme_font_size_override("font_size", 17)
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
	set_offsets(sheet, Vector4(-280, -150, 280, 150))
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
		card.custom_minimum_size = Vector2(256, 52)
		card.add_theme_font_size_override("font_size", 15)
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

## What the context button does here: repair / upgrade the building at hand, or upgrade the camp at the fire.
func context_action() -> Dictionary:
	if game.build_mode or not game.active:
		return {}
	if game.can_repair_camp():
		return {"text": "%s лагерь · %d" % ["Восстановить" if game.camp_hp <= 0 else "Починить", game.camp_repair().y], "do": "camp_repair"}
	var b = game.nearby_building()
	if b != null:
		var spec: Dictionary = Rules.BUILDINGS[b.kind]
		var missing: float = b.max_hp - b.hp
		if missing > 0:
			return {"text": "%s · ремонт · %d" % [spec.title, maxi(1, ceili(missing / 44.0))], "do": "building"}
		if b.level < int(spec.level_cap):
			return {"text": "%s %d → %d · %d" % [spec.title, b.level, b.level + 1, int(spec.upgrade) + b.level * int(spec.upgrade_step)], "do": "building"}
		return {}
	if game.camp_level() != null and game.hero_at.distance_to(game.camp_level().interact_point()) <= game.BASE_REACH:
		var cost: int = game.base_upgrade_cost()
		if cost > 0:
			return {"text": "Улучшить лагерь · %d" % cost, "do": "camp"}
	return {}

func use_context() -> void:
	var action := context_action()
	if action.get("do", "") in ["building", "camp_repair"]:
		game.interact_nearby()
	elif action.get("do", "") == "camp":
		game.upgrade_base()
	refresh()

func pill(title: String, parent: Control, action: Callable, strong := false) -> TapButton:
	var widget := button(title, parent, action, strong)
	widget.custom_minimum_size.y = 46
	return widget

# ---------------------------------------------------------------- menus

func make_overlay() -> void:
	overlay.color = Color(0.04, 0.03, 0.02, 0.5)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(overlay)

func show_menu(mode: String) -> void:
	menu_mode = mode
	status.hide()
	overlay.show()
	close_shop()
	for old in overlay.get_children():
		overlay.remove_child(old)
		old.queue_free()
	var section := PanelContainer.new()
	section.add_theme_stylebox_override("panel", plate(MENU_CHAR, LINE, 22, 6))
	overlay.add_child(section)
	layout_menu(section)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	section.add_child(scroll)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	var running: bool = mode == "pause"
	var result: bool = mode == "result"
	var big := has_touch
	var top := HBoxContainer.new()
	content.add_child(top)
	label("ЛЕСНОЙ ЛАГЕРЬ  ·  ПОСЛЕДНЯЯ НОЧЬ", 12, KHAKI, top, false, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tag := label("v" + game_version(), 12, EMBER, top, false, true)
	tag.tooltip_text = "Версия игры"
	var title := "ПРИВАЛ" if running else ("ИТОГИ ЗАБЕГА" if result else ("РАССВЕТ" if mode == "perk" else "CAMP Z"))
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
		label("Уровень лагеря %d  ·  Бойцов в отряде %d" % [game.base_level, game.squad.fighters.size()], 14, KHAKI, content)
		label("Построено %d  ·  Починено %d  ·  Улучшено %d" % [game.built, game.repaired, game.upgraded], 14, KHAKI, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	elif running:
		label("Ночь %02d  ·  Золото %d  ·  %s" % [game.night, game.gold, "Лагерь разрушен" if game.camp_hp <= 0 else "Лагерь %d HP" % ceili(game.camp_hp)], 16, KHAKI, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if not game.quest.is_empty():
			var goal: Dictionary = game.quest
			var line := "Задание: %s   %d/%d   +%d золота" % [goal.title, mini(game.quest_progress, int(goal.count)), goal.count, goal.reward]
			label(line, 15, PAPER, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		label("Улучшай лагерь, собирай отряд и держи оборону до рассвета.", 17, KHAKI, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if running:
		var go := button("Продолжить", content, func(): game.set_pause(false), true)
		go.custom_minimum_size.y = 58 if big else 48
	elif Rules.HEROES.size() > 1:
		var heroes := GridContainer.new()
		heroes.columns = 3 if big and root.size.x > 700 else 2
		heroes.add_theme_constant_override("h_separation", 6)
		heroes.add_theme_constant_override("v_separation", 6)
		content.add_child(heroes)
		var group := ButtonGroup.new()
		for id in Rules.HEROES:
			var entry: Dictionary = Rules.HEROES[id]
			var hero := button("%s\n%d HP  ·  %d золота" % [entry.title, entry.hp, entry.gold], heroes, game.choose_hero.bind(id))
			hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hero.custom_minimum_size.y = 60 if big else 53
			hero.toggle_mode = true
			hero.button_group = group
			hero.set_pressed_no_signal(game.hero_id == id)
	var start := button("Новый забег" if running or result else "Начать игру", content, game.request_start, not running)
	start.custom_minimum_size.y = 58 if big else 48
	if running:
		var leave := button("Выйти в меню", content, game.exit_to_menu)
		leave.name = "ExitToMenu"
		leave.tooltip_text = "Забег закончится без итогов, рекорд не запишется."
		leave.custom_minimum_size.y = 50 if big else 40
	var options := HFlowContainer.new()
	options.add_theme_constant_override("h_separation", 6)
	options.add_theme_constant_override("v_separation", 6)
	content.add_child(options)
	var aim := button("Автоогонь: %s" % ("вкл" if game.auto_aim else "выкл"), options, func(): pass)
	var audio := button("Звук: %s" % ("вкл" if game.sound_on else "выкл"), options, func(): pass)
	aim.pressed.connect(func():
		game.toggle_aim()
		aim.text = "Автоогонь: %s" % ("вкл" if game.auto_aim else "выкл"))
	audio.pressed.connect(func():
		game.toggle_sound()
		audio.text = "Звук: %s" % ("вкл" if game.sound_on else "выкл"))
	var graphics := button("Графика: %s" % game.quality.title(), options, func(): pass)
	graphics.tooltip_text = "Авто подбирает качество под устройство. Правила игры от графики не зависят."
	graphics.pressed.connect(func(): graphics.text = "Графика: %s" % game.cycle_quality())
	button("Полный экран", options, func():
		var window := get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN)
	for option in options.get_children():
		option.custom_minimum_size.y = 46 if big else 36
	if not running:
		var best := int(game.settings.get_value("records", "nights", 0))
		var points := int(game.settings.get_value("records", "score", 0))
		label("Рекорд   %d ночей  ·  %d очков" % [best, points], 13, EMBER, content, false, true)
		var controls := "Левый палец — ходьба (до упора — бег) · правый — обзор · кнопки справа — огонь, прыжок, перезарядка, прицел · глаз — дальность камеры" if has_touch else "WASD — движение  ·  Shift — бег  ·  Пробел — прыжок\nМышь — обзор  ·  V — вид  ·  ЛКМ — огонь  ·  ПКМ — прицел\nE — ремонт  ·  F — лагерь  ·  B — стройка  ·  N — ночь"
		label(controls, 13, MUTED, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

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
	var is_day: bool = game.phase == "day"
	phase_label.text = ("%s  %02d" % ["ДЕНЬ" if is_day else "НОЧЬ", game.night])
	var seconds := ceili(game.phase_time)
	time_label.text = "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	wave_label.text = "До ночи" if is_day else "В волне   %d" % (game.remaining + game.enemies.size())
	gold_label.text = "Золото   %d" % game.gold
	var spec: Dictionary = Rules.WEAPONS[game.weapon]
	weapon_label.text = "Перезарядка…" if game.reload_time > 0 else "%s   %d/%d" % [spec.title, game.ammo, game.magazine(game.weapon)]
	aim_button.text = "Авто" if game.auto_aim else "Ручной"
	night_button.disabled = not is_day
	hero_value.text = "ГЕРОЙ   %d / %d" % [ceili(game.hero_hp), int(game.hero_max_hp)]
	camp_value.text = "ЛАГЕРЬ %d   РАЗРУШЕН" % game.base_level if game.camp_hp <= 0 else "ЛАГЕРЬ %d   %d / %d" % [game.base_level, ceili(game.camp_hp), int(game.camp_max_hp)]
	squad_value.text = "ОТРЯД   %d / %d" % [game.squad.fighters.size(), Rules.SQUAD_MAX]
	var cost: int = game.base_upgrade_cost()
	base_button.text = "F  Лагерь +1 · %d" % cost if cost > 0 else "Макс. уровень"
	base_button.disabled = cost == 0
	base_button.tooltip_text = "Улучшение лагеря и найм бойца у костра"
	armor_value.text = "БРОНЯ   %d / 100" % ceili(game.armor)
	health.value = game.hero_hp / game.hero_max_hp * 100
	camp.value = game.camp_hp / game.camp_max_hp * 100
	armor.value = game.armor
	stamina.value = game.stamina / game.STAMINA_MAX * 100
	stamina_value.text = "ВЫДОХСЯ   %d" % floori(game.stamina) if game.winded else "ВЫНОСЛИВОСТЬ   %d" % floori(game.stamina)
	if stamina.has_meta("winded") != game.winded:       # the fill turns rust while the hero is winded
		stamina.add_theme_stylebox_override("fill", plate(WINDED if game.winded else STAMINA, Color.TRANSPARENT, 0, 2))
		if game.winded:
			stamina.set_meta("winded", true)
		else:
			stamina.remove_meta("winded")
	stamina_value.modulate = WINDED.lightened(0.25) if game.winded else Color.WHITE
	if not game.quest.is_empty():
		var goal: Dictionary = game.quest
		var title: String = goal.title
		quest_label.text = "✓  %s" % title if game.quest_progress >= int(goal.count) else "%s   %d/%d   +%d" % [title, game.quest_progress, goal.count, goal.reward]
	for id in Rules.BUILDINGS:
		palette_buttons[id].set_pressed_no_signal(game.build_kind == id)
	for id in Rules.WEAPONS:
		var item: Dictionary = Rules.WEAPONS[id]
		palette_buttons[id].text = "%d  %s%s" % [(6 + Rules.WEAPONS.keys().find(id)) % 10, item.title, "" if game.weapons.has(id) else " · %d" % item.cost]
	if has_touch:
		refresh_touch(is_day, spec)
	else:
		palette.visible = game.build_mode
		quest_panel.visible = not (game.build_mode and root.size.x < 760)
		var target = game.nearby_building() if not game.build_mode else null
		var camp_fix: bool = not game.build_mode and game.can_repair_camp()
		building_info.visible = target != null or camp_fix
		if camp_fix:
			building_label.text = "Лагерь  ·  %s   /   E ремонт · %d" % ["разрушен" if game.camp_hp <= 0 else "%d / %d HP" % [ceili(game.camp_hp), int(game.camp_max_hp)], game.camp_repair().y]
		elif target != null:
			building_label.text = "%s  ·  ур. %d  ·  %d HP   /   %s" % [Rules.BUILDINGS[target.kind].title, target.level, ceili(target.hp), "E ремонт" if target.hp < target.max_hp else "E улучшить"]
		radar.queue_redraw()
	reticle.queue_redraw()
	night_view.refresh(game)

func refresh_touch(is_day: bool, spec: Dictionary) -> void:
	gold_chip.text = "%d  золота" % game.gold
	var building: bool = game.build_mode
	weapon_chip.text = "%s  ›" % spec.title       # tap to swap; the rounds are on the reload button
	reload_button.caption = "%d" % game.ammo if game.reload_time <= 0 else ""
	night_pill.visible = is_day and not building
	fire_button.icon = "build" if building else "fire"
	fire_button.caption = "Поставить" if building else ""
	fire_button.queue_redraw()
	reload_button.visible = not building
	jump_button.visible = not building
	scope_button.visible = not building and not game.auto_aim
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
	context_button.visible = not action.is_empty() and not shop_sheet.visible
	if context_button.visible:
		context_button.text = action.text
	if shop_sheet.visible:
		shop_cards.armor.text = "Броня  +45  ·  55" if game.armor < 100 else "Броня полная"
		shop_cards.armor.disabled = game.armor >= 100
		for id in Rules.WEAPONS:
			var item: Dictionary = Rules.WEAPONS[id]
			shop_cards[id].text = "%s  ·  %s" % [item.title, "в руках" if id == game.weapon else ("взять" if game.weapons.has(id) else "%d золота" % item.cost)]
			shop_cards[id].disabled = id == game.weapon

func scale_for_touch() -> void:
	var window := get_window()
	# landscape: ~420 logical pixels tall whatever the phone, so thumbs get big buttons
	var target := Vector2i(430, 720) if window.size.x < window.size.y else Vector2i(780, 420)
	if window.content_scale_size != target:
		window.content_scale_size = target

func adapt_layout() -> void:
	var narrow := root.size.x < 760 or has_touch
	portrait = has_touch and root.size.x < root.size.y
	rotate_screen.visible = portrait
	if portrait and game.active and not game.paused:
		game.set_pause(true)
	radar.visible = not narrow
	if has_touch:
		layout_touch()
	else:
		set_offsets(vital_panel, Vector4(9, 9, 160, 0) if narrow else Vector4(14, 12, 222, 0))
		set_offsets(clock_panel, Vector4(-62, 9, 62, 0) if narrow else Vector4(-87, 12, 87, 0))
		set_offsets(bag_panel, Vector4(-150, 9, -9, 0) if narrow else Vector4(-189, 12, -14, 0))
		set_offsets(quest_panel, Vector4(9, -67, 283, -10) if narrow else Vector4(14, -67, 306, -14))
		set_offsets(action_panel, Vector4(-158, -63, 158, -14))
		var grid := palette.get_child(0).get_child(0) as GridContainer
		grid.columns = 2 if narrow else 4
		set_offsets(palette, Vector4(-131, -268, 131, -111) if narrow else Vector4(-322, -178, 322, -70))
		set_offsets(signal_panel, Vector4(-180, 129, 180, 0))
		set_offsets(notice_panel, Vector4(-215, 220, 215, 0))
		night_view.layout(false)
	if overlay.visible and overlay.get_child_count() > 0:
		layout_menu(overlay.get_child(0) as Control)

func layout_touch() -> void:
	# the keyboard panels that the touch layout replaces
	for panel in [bag_panel, quest_panel, action_panel, palette, building_info]:
		panel.hide()
	base_button.hide()
	var edge := 18.0     # notches and rounded corners
	set_offsets(vital_panel, Vector4(edge, 8, edge + 160, 0))
	squad_value.hide()          # the fighters are right there on the field
	for line in [armor_value, camp_value]:
		line.add_theme_font_size_override("font_size", 11)
	set_offsets(clock_panel, Vector4(-64, 8, 64, 0))
	time_label.add_theme_font_size_override("font_size", 22)
	night_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	set_offsets(night_pill, Vector4(-74, 92, 74, 138))
	place_round(menu_toggle, edge + 27, 35, true)
	place_round(shop_toggle, edge + 89, 35, true)
	place_round(build_toggle, edge + 151, 35, true)
	gold_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	set_offsets(gold_chip, Vector4(-edge - 312, 14, -edge - 188, 56))
	weapon_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	set_offsets(weapon_chip, Vector4(-edge - 190, 66, -edge, 104))
	place_round(view_toggle, edge + 224, 85, true)     # camera views: left of the weapon chip
	# the thumb's arc around the fire button: jump below-left, reload left, aim above
	place_round(fire_button, edge + 84, 96)
	place_round(jump_button, edge + 222, 62)
	place_round(reload_button, edge + 210, 178)
	place_round(scope_button, edge + 86, 236)
	context_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	set_offsets(context_button, Vector4(-132, -70, 132, -14))
	# right of the stick, left of the fire button (jump and reload hide while building)
	build_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	var bar_left := clampf(root.size.x - edge - 180 - 440, 200, 240)
	set_offsets(build_bar, Vector4(bar_left, -84, bar_left + 440, -12))
	set_offsets(signal_panel, Vector4(-190, 150, 190, 0))
	set_offsets(notice_panel, Vector4(-210, 146, 210, 0))
	night_view.layout(true)

func layout_menu(section: Control) -> void:
	var width := minf(600 if has_touch else 550, root.size.x - 24)
	var height := minf(540, root.size.y - 20)
	if menu_mode == "start" and root.size.x >= (760 if has_touch else 980):
		section.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
		set_offsets(section, Vector4(28, -height / 2, width + 28, height / 2))
	else:
		section.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		set_offsets(section, Vector4(-width / 2, -height / 2, width / 2, height / 2))

func reset_touch() -> void:
	stick.reset()
	touch_fire = false
	if fire_button != null:
		for widget in [fire_button, jump_button, reload_button, scope_button]:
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

func stack_at(parent: Control, anchor: Control.LayoutPreset, offsets: Vector4) -> PanelContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	panel.set_anchors_and_offsets_preset(anchor)
	set_offsets(panel, offsets)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", plate(CHAR, LINE, 9, 6))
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
