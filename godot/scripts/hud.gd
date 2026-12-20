extends CanvasLayer
## Interface of the game: status, menus and, on touch screens, the mobile controls.
##
## Two layouts share the same widgets:
##   * desktop / keyboard: compact status panels, hints with the keys, the tent menu (scripts/camp/camp_menu.gd);
##   * touch (landscape only): floating stick on the left, camera swipe on the right, a big fire button with
##     jump, reload (ammo ring) and aim around it, context buttons that appear only near a fighter or the
##     tent, camp menu / pause behind icons. Portrait shows a "turn the phone" screen and pauses.

const Rules = preload("res://scripts/rules.gd")
const AbilityData = preload("res://scripts/ability_config.gd")
const AbilityPanel = preload("res://scripts/ability_panel.gd")
const CombatArt = preload("res://scripts/combat_hud_art.gd")
const HudMenus = preload("res://scripts/hud_menus.gd")
const Style = preload("res://scripts/interface_style.gd")
const Supply = preload("res://scripts/supply_drop.gd")
const WaveDirector = preload("res://scripts/night/wave_director.gd")
const PAUSE_BACKDROP := preload("res://shaders/pause_backdrop.gdshader")
const RADAR_MAP_PATH := "res://assets/ui/radar_map.webp"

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
	var ring_color := Style.ORANGE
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
		var r := size.x / 2 - 2
		var lit := down or active
		draw_circle(c, r, Color(Style.LIGHT, 0.85) if lit else Color(Style.BG, 0.52), true, -1, true)
		if not lit:
			draw_arc(c, r - 0.5, 0, TAU, 48, Color(Style.LIGHT, 0.85 if accent else 0.4), 2.5 if accent else 1.5, true)
		if ring >= 0.0:
			draw_arc(c, r - 1.5, -PI / 2, -PI / 2 + TAU * clampf(ring, 0.0, 1.0), 48, ring_color, 3.5, true)
		var tint := Style.INK if lit else Style.LIGHT
		if caption == "":
			Style.Icons.draw(self, icon, c, r * 0.44, tint)
			return
		# a number instead of the glyph: the seconds until the ability is ready
		var font := Style.display(700)
		var px := roundi(r * 0.8)
		draw_string(font, Vector2(c.x - r, c.y + px * 0.36), caption, HORIZONTAL_ALIGNMENT_CENTER, r * 2, px, tint)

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
		if game.camp_menu_open:
			return
		# four strokes with a gap and a dark edge: readable on grass, on snow-white fog and at night
		var gap := 4.0 if game.shoulder_aim else 7.0
		for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(center + axis * (gap - 1.0), center + axis * (gap + 10.0), Color(Style.BG, 0.55), 4.0)
			draw_line(center + axis * gap, center + axis * (gap + 9.0), Color(Style.LIGHT, 0.95), 2.0)
		draw_rect(Rect2(center - Vector2.ONE, Vector2.ONE * 2.0), Style.LIGHT)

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
		draw_rect(box, Color(Style.BG, 0.72))
		# the map follows the hero over a window (Rules.MAP_WINDOW); with the town its picture slides with it (the forest round the
		# camp is the plain dark ground)
		var town := Rect2(project(Rules.TOWN.position), project(Rules.TOWN.end) - project(Rules.TOWN.position))
		if Rules.TOWN_ENABLED and box.intersects(town):
			var shown := town.intersection(box.grow(-1.0))
			var picture := load(RADAR_MAP_PATH) as Texture2D
			var source := Rect2((shown.position - town.position) / town.size * picture.get_size(), shown.size / town.size * picture.get_size())
			draw_texture_rect_region(picture, shown, source)
		draw_rect(box, Color(Style.LIGHT, 0.35), false, 1)
		var center := size * 0.5
		for fraction in [0.24, 0.40, 0.49]:
			draw_arc(center, size.y * fraction, 0, TAU, 32, Color(Style.LIGHT, 0.18), 1, true)
		draw_string(Style.display(700), Vector2(center.x - 4, 13), "С", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Style.LIGHT)
		draw_line(Vector2(size.x / 2, 0), Vector2(size.x / 2, size.y), Color(Style.LIGHT, 0.15))
		draw_line(Vector2(0, size.y / 2), Vector2(size.x, size.y / 2), Color(Style.LIGHT, 0.15))
		# the camp: on the map when in the window, else on its rim towards it
		var camp_at := project(Rules.CAMP_AT).clamp(Vector2.ONE * 4.0, size - Vector2.ONE * 4.0)
		draw_circle(camp_at, 3.2, Style.ORANGE if game.camp_operational() else Style.MUT, false, 1.4, true)
		if game.supply_drop.running and not game.supply_drop.opened:
			var supplies := project(game.supply_drop.at).clamp(Vector2.ONE * 5.0, size - Vector2.ONE * 5.0)
			draw_rect(Rect2(supplies - Vector2.ONE * 3.0, Vector2.ONE * 6.0), Color("#ffce79"))
		marker_view.update_from(self, game.detection)
		for unit in game.squad.fighters:
			draw_circle(project(unit.at), 2.3, Style.MOSS)
		if game.phase == "day":
			for person in game.squad.waiting:
				if person.discovered:
					draw_circle(project(person.at), 3.0, Style.MOSS, false, 1.2, true)
		if Rules.TOWN_ENABLED and box.has_point(project(Vector2.ZERO)):
			draw_circle(project(Vector2.ZERO), 4, Style.ORANGE, false, 1.5)      # the town square
		var facing: Vector2 = game.world.camera.forward_on_ground()
		var across := Vector2(-facing.y, facing.x)
		var at := project(game.hero_at)
		draw_colored_polygon(PackedVector2Array([at + facing * 6.0, at - facing * 3.8 + across * 3.5, at - facing * 3.8 - across * 3.5]), Style.LIGHT)

	## World -> radar: a window of Rules.MAP_WINDOW (town-sized, or the whole arena without the town) centred on the hero.
	func project(at: Vector2) -> Vector2:
		var middle: Vector2 = game.hero_at if game != null else Rules.WORLD.get_center()
		return ((at - middle) / Rules.MAP_WINDOW + Vector2.ONE * 0.5) * size

## Floating stick: it appears under the thumb wherever the left part of the screen is touched and follows the
## thumb when it slides past the rim. Full deflection runs. At rest a faint stick shows where to put the thumb.
class TouchStick:
	extends Control
	signal direction_changed(direction: Vector2)
	const RADIUS := 72.0      # thumb-sized, like mobile shooters: about half the screen height across
	const KNOB := 34.0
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
		draw_circle(center, radius, Color(Style.BG, 0.42 * alpha))
		draw_arc(center, radius, 0, TAU, 48, Color(Style.LIGHT, 0.45 * alpha), 1.5, true)
		var running := direction.length_squared() > 0.98
		var knob := KNOB * radius / RADIUS
		var knob_at := center + direction * (radius - 8)
		draw_circle(knob_at, knob, Style.ORANGE if running else Color(Style.LIGHT, 0.8 * alpha), true, -1, true)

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
		draw_rect(Rect2(Vector2.ZERO, size), Style.BG)
		var c := Vector2(size.x / 2, size.y * 0.4)
		var scale_factor := maxf(minf(size.x / 380.0, size.y / 540.0), 0.25)
		var turn := smoothstep(0.15, 0.55, fmod(time, 2.2) / 2.2) * (1.0 - smoothstep(0.8, 0.95, fmod(time, 2.2) / 2.2))
		draw_set_transform(c, -turn * PI / 2, Vector2.ONE)
		Style.Icons.draw(self, "phone", Vector2.ZERO, 70 * scale_factor, Style.ORANGE)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		draw_arc(c, 120 * scale_factor, -PI * 0.9, -PI * 0.6, 16, Color(Style.SOFT, 0.7), 3, true)
		for line in [["ПОВЕРНИТЕ ЭКРАН", 34, Style.LIGHT, 0.63], ["Camp Z играется", 19, Style.SOFT, 0.685], ["в альбомной ориентации", 19, Style.SOFT, 0.721]]:
			var font := Style.display(700 if line[1] > 30 else 500)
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

	func cancel_touch() -> void:
		if finger != -1:
			finger = -1
			slid = 0.0
			touch_released.emit()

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
var chat = preload("res://scripts/ui/room_chat.gd").new()
var relay_indicator = preload("res://scripts/ui/relay_indicator.gd").new()
var relay_ui_in := 0.0
var root := Control.new()
var status := Control.new()
var overlay := ColorRect.new()
# desktop and touch share these clusters; adapt_layout moves them
var vital_panel: PanelContainer        # portrait, health, armour, ability
var face: TextureRect
var health: ProgressBar
var armor: ProgressBar
var hero_value: Label
var armor_value: Label
var shown_hero := ""
var quest_panel: PanelContainer
var quest_caption: Label
var quest_reward: Label
var quest_label: Label
var quest_bar: ProgressBar
var quest_count: Label
var quest_shown := ""
var clock_panel: PanelContainer
var phase_label: Label
var time_label: Label
var wave_label: Label
var compass: CombatArt.Compass
var map_position_panel: PanelContainer
var map_position_label: Label
var map_position := Vector2i(1000, 1000)
var supply_panel: PanelContainer
const SOS_ACCENT := Color("#6ce89a")
var sos_seen := 0
var field_panel: PanelContainer
var field_label: Label
var field_bar: ProgressBar
var sos_panel: PanelContainer
var sos_detail: Label
var sos_title: Label
var supply_status: Label
var supply_detail: Label
var supply_bar: ProgressBar
var supply_seen := 0
var wallet_panel: PanelContainer       # money, kills, pause (desktop)
var gold_label: Label
var kills_label: Label
var combat_streak: CombatArt.Streak
var bag_panel: PanelContainer          # weapon, rounds, medkits (desktop)
var slots: CombatArt.Slots
var weapon_picture: TextureRect
var weapon_label: Label
var ammo_label: Label
var spare_label: Label
var magazine_bar: ProgressBar
var medkit_row: Control
var medkit_label: Label
var aim_button: Button
var aim_state: Label
var action_panel: PanelContainer       # key hints
var night_button: Button
var journal_button: TapButton
var building_info: PanelContainer      # "[E] ..." for what is next to the hero
var building_key: Label
var building_label: Label
var signal_panel: PanelContainer       # phase and supply banners
var signal_standard_style: StyleBox
var signal_cargo_style: StyleBox
var signal_title: Label
var signal_subtitle: Label
var notice_panel: PanelContainer       # small news
var toast_label: Label
var ability_panel: AbilityPanel
var ability_header: TapButton
var ability_close: Button
var ability_cap: Control
var ability_icon: TextureRect
var ability_name: Label
var ability_state: Label
var radio_button: TapButton
var camp_menu: CampMenu
var breach_panel: PanelContainer
var breach_label: Label
var defense_panel: PanelContainer
var defense_label: Label
var radar: Radar # created only by the opt-in detection benchmark
var reticle := Reticle.new()
var vignette := Vignette.new()
const QaHitFeedback = preload("res://scripts/perf/qa_hit_feedback.gd")
var qa_hit_feedback: QaHitFeedback
var rotate_screen := RotateScreen.new()
# touch only
var stick: TouchStick
var touch_layer: Control
var touch_move := Vector2.ZERO
var touch_fire := false
var fire_button: RoundButton
var jump_button: RoundButton
var reload_button: RoundButton
var scope_button: RoundButton
var ability_touch: RoundButton
var menu_toggle: RoundButton
var view_toggle: RoundButton
var gold_chip: Label
var touch_kills_label: Label
var weapon_chip: TapButton
var touch_weapon: TextureRect
var touch_spare: Label
var night_pill: TapButton
var context_button: TapButton
var signal_time := 0.0
var signal_avoids_supply := false
var supply_arrival_time := 0.0
var night_view: NightPresentation    # night banner, event chips, boss bar, dev overlay (scripts/night)
var toast_time := 0.0
var menu_mode := "start"
var has_touch := false
var portrait := false
var profile_text_field: LineEdit
var pause_backdrop := ShaderMaterial.new()
const LivePortrait = preload("res://scripts/live_portrait.gd")
var live_portrait: LivePortrait
var portrait_qa_muted := false
const HealthFeedback = preload("res://scripts/health_feedback.gd")
var health_feedback := HealthFeedback.new()
var health_hint: Label
var health_tint := Style.LIGHT
var health_hint_state := 0
var health_hint_in := 0.0

static var force_touch := false

func bind(source) -> void:
	game = source
	has_touch = force_touch or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	layer = 10
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Style.make_theme(15)
	add_child(root)
	status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status)
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(health_feedback)
	health_feedback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status.add_child(vignette)
	qa_hit_feedback = QaHitFeedback.new()
	qa_hit_feedback.name = "QaHitFeedback"
	status.add_child(qa_hit_feedback)
	qa_hit_feedback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reticle.game = game
	status.add_child(reticle)
	reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	set_offsets(reticle, Vector4(-24, -24, 24, 24))
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	make_vitals()
	make_quest()
	make_breach_alert()
	make_clock()
	make_supply_panel()
	make_sos_panel()
	make_wallet()
	make_bag()
	make_prompts()
	if has_touch:
		make_touch()
	make_ability()
	make_messages()
	camp_menu = CampMenu.new()
	status.add_child(camp_menu)
	camp_menu.setup(self)
	make_overlay()
	status.add_child(chat)
	chat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chat.setup(game)
	status.add_child(relay_indicator)
	relay_indicator.set_anchors_preset(Control.PRESET_CENTER_TOP)
	relay_indicator.pivot_offset = Vector2.ZERO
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

## A cluster at a screen edge: its shade fades towards the middle of the picture, so there is no box on it.
func cluster(anchor: Control.LayoutPreset, skin: StyleBox) -> PanelContainer:
	var panel := Style.box(status, skin)
	panel.set_anchors_preset(anchor)
	return panel

func make_vitals() -> void:
	vital_panel = cluster(Control.PRESET_TOP_LEFT if has_touch else Control.PRESET_BOTTOM_LEFT,
			Style.fade("top_left", Vector4(14, 10, 24, 8)) if has_touch else Style.fade("bottom_left", Vector4(26, 14, 60, 22)))
	var line := Style.row(vital_panel, 10 if has_touch else 14)
	face = Style.portrait_frame(line, Vector2(44, 52) if has_touch else Vector2(72, 88))
	var stack := Style.column(line, 4 if has_touch else 5)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var numbers := Style.row(stack, 6)
	hero_value = Style.text(numbers, "", 18 if has_touch else 23, Style.LIGHT, true, 700)
	hero_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Style.glyph(numbers, "armor", 14 if has_touch else 16, Style.ARMOR)
	armor_value = Style.text(numbers, "", 15 if has_touch else 17, Style.ARMOR, true)
	health = Style.bar(stack, Style.LIGHT, 7 if has_touch else 9)
	armor = Style.bar(stack, Style.ARMOR, 3 if has_touch else 4)
	health_hint = Style.text(stack, "", 12 if has_touch else 14, Style.SALMON, true)
	health_hint.hide()
	ability_header = TapButton.new()
	ability_header.focus_mode = Control.FOCUS_NONE
	ability_header.tooltip_text = "Сведения о способности (C)"
	ability_header.pressed.connect(toggle_ability_details)
	Style.bare(ability_header)
	if has_touch:
		# the whole status opens the details: a row of its own would be too small for a finger
		status.add_child(ability_header)
		set_offsets(ability_header, Vector4(0, 0, 240, 84))
		return
	ability_header.custom_minimum_size.y = 26
	stack.add_child(ability_header)
	var ability := Style.row(ability_header, 8)
	ability.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ability_cap = Style.key_cap(ability, "X", 22)
	ability_icon = Style.glyph(ability, "aim", 18, Style.LIGHT)
	ability_name = Style.text(ability, "", 16, Style.LIGHT, true, 500)
	ability_state = Style.text(ability, "", 16, Style.ORANGE, true)

func prepare_live_portrait() -> void:
	if live_portrait == null:
		if not LivePortrait.permitted(has_touch):
			return
		live_portrait = LivePortrait.new()
		live_portrait.name = "LivePortrait"
		add_child(live_portrait)
	live_portrait.prepare(game.world, game.hero_id)

func toggle_qa_portrait() -> void:
	if live_portrait == null:
		return
	portrait_qa_muted = not portrait_qa_muted
	if portrait_qa_muted:
		face.texture = Style.portrait(game.hero_id)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("performance.mark('cz-portrait-%s')" % ("off" if portrait_qa_muted else "on"), true)

func update_live_portrait(delta: float) -> void:
	if live_portrait == null:
		return
	var visible_now: bool = not portrait_qa_muted and game.active and not game.paused and status.is_visible_in_tree() and vital_panel.visible and not portrait
	live_portrait.step(delta, visible_now, game)
	if visible_now and live_portrait.rendered and live_portrait.hero == game.hero_id:
		var current: Texture2D = live_portrait.target.get_texture()
		if face.texture != current:
			face.texture = current

func make_quest() -> void:
	quest_panel = cluster(Control.PRESET_TOP_LEFT, Style.flat(Color.TRANSPARENT, 14, 4) if has_touch else Style.fade("top_left", Vector4(26, 22, 60, 16)))
	var stack := Style.column(quest_panel, 2 if has_touch else 4)
	var head := Style.row(stack, 10)
	quest_caption = Style.caption(head, "Задание", Style.SOFT, 12 if has_touch else 14)
	quest_reward = Style.text(head, "", 14 if has_touch else 16, Style.ORANGE, true)
	quest_label = Style.text(stack, "", 15 if has_touch else 19, Style.LIGHT, true)
	quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_label.max_lines_visible = 2
	var line := Style.row(stack, 10)
	quest_bar = Style.bar(line, Style.ORANGE, 4)
	quest_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quest_count = Style.text(line, "", 14 if has_touch else 16, Style.SOFT, true)
	quest_panel.hide()

func make_breach_alert() -> void:
	breach_panel = cluster(Control.PRESET_TOP_LEFT, Style.flat(Color(Style.BG, 0.90), 10, 5))
	breach_panel.name = "FenceBreachAlert"
	var row := Style.row(breach_panel, 7)
	Style.glyph(row, "fence", 16, Style.SALMON)
	breach_label = Style.text(row, "", 14 if has_touch else 16, Style.SALMON, true, 700)
	breach_panel.hide()
	defense_panel = cluster(Control.PRESET_TOP_LEFT, Style.flat(Color(Style.DARK, 0.88), 10, 5))
	defense_panel.name = "FlankDefenseProgress"
	defense_label = Style.text(defense_panel, "", 13 if has_touch else 15, Style.LIGHT, true, 600)
	defense_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	defense_label.custom_minimum_size.x = 204.0 if has_touch else 270.0
	defense_panel.hide()

func breach_warning(openings: Array[String]) -> String:
	var sides := 0
	for sid in openings:
		var center: Vector2 = game.camp.fence_segments[sid].center
		if center.is_finite():
			sides |= 1 << int(game.perimeter_side(center))
	var directions := PackedStringArray()
	var labels := ["В", "З", "Ю", "С"]
	for side in labels.size():
		if (sides & (1 << side)) != 0:
			directions.append(labels[side])
	var warning := "Проломы ограждения: %d" % openings.size()
	return warning if directions.is_empty() else warning + " · " + "/".join(directions)

func place_breach_alert() -> void:
	if not breach_panel.visible:
		return
	var top := 172.0 if has_touch else 118.0
	if quest_panel.visible:
		top = maxf(top, quest_panel.position.y + quest_panel.size.y + 6.0)
	if supply_panel.visible:
		top = maxf(top, supply_panel.position.y + supply_panel.size.y + 6.0)
	if sos_panel.visible:
		top = maxf(top, sos_panel.get_rect().end.y + 6.0)
	if has_touch and ability_panel.visible:
		top = maxf(top, ability_panel.position.y + ability_panel.size.y + 6.0)
	var destination := Vector2(14.0 if has_touch else 26.0, top)
	if breach_panel.position != destination:
		breach_panel.position = destination

func refresh_defense(clear: bool) -> void:
	var progress: String = game.defense_progress_text() if clear and game.active and not game.paused \
		and not portrait and not ability_covers_quest() else ""
	defense_panel.visible = not progress.is_empty()
	if not defense_panel.visible:
		return
	if defense_label.text != progress:
		defense_label.text = progress
		defense_panel.reset_size()
	var top := 126.0 if has_touch else 86.0
	for control in [quest_panel, supply_panel, sos_panel, breach_panel, ability_panel if has_touch else null]:
		if control != null and control.visible:
			top = maxf(top, control.get_rect().end.y + 6.0)
	defense_panel.position = Vector2(14.0 if has_touch else 26.0, top)

func make_clock() -> void:
	clock_panel = cluster(Control.PRESET_CENTER_TOP, StyleBoxEmpty.new())
	var stack := Style.column(clock_panel, -4)
	phase_label = Style.caption(stack, "", Style.LIGHT, 13 if has_touch else 15)
	time_label = Style.text(stack, "", 27 if has_touch else 36, Style.LIGHT, true, 700)
	wave_label = Style.text(stack, "", 13 if has_touch else 15, Style.LIGHT, true, 500)
	for item in [phase_label, time_label, wave_label]:
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		Style.outlined(item, 6)
	compass = CombatArt.Compass.new()
	compass.name = "GameplayCompass"
	status.add_child(compass)
	compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	map_position_panel = cluster(Control.PRESET_CENTER_TOP, StyleBoxEmpty.new())
	map_position_label = Style.text(map_position_panel, "X 0   Y 0", 12 if has_touch else 13, Style.SOFT, true, 500)
	map_position_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Style.outlined(map_position_label, 5)

## Only the explicit detection benchmark uses the old renderer. Normal gameplay has no map node.
func mount_debug_radar() -> Radar:
	if radar == null:
		radar = Radar.new()
		radar.game = game
		radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		radar.position = Vector2(16, 172)
		radar.size = Vector2(160, 110)
		status.add_child(radar)
		game.detection.changed.connect(radar.queue_redraw)
	return radar

func make_supply_panel() -> void:
	supply_panel = cluster(Control.PRESET_TOP_LEFT, Style.flat(Color(Style.DARK, 0.78), 9, 5))
	supply_panel.name = "SupplyStatus"
	var stack := Style.column(supply_panel, 3)
	supply_status = Style.text(stack, "", 13 if has_touch else 15, Style.LIGHT, true, 600)
	supply_detail = Style.text(stack, "", 12 if has_touch else 14, Style.ORANGE, true, 600)
	supply_bar = Style.bar(stack, Style.ORANGE, 4)
	supply_detail.hide()
	supply_panel.hide()
	quest_panel.resized.connect(place_supply_status)
	quest_panel.visibility_changed.connect(place_supply_status)
	supply_panel.visibility_changed.connect(place_supply_status)

## Follow the actual height of the quest, including two-line titles.
func make_sos_panel() -> void:
	sos_panel = cluster(Control.PRESET_TOP_LEFT, Style.flat(Color(Style.DARK, 0.84), 9, 5))
	sos_panel.name = "SOSStatus"
	var stack := Style.column(sos_panel, 2)
	sos_title = Style.text(stack, "", 13 if has_touch else 15, SOS_ACCENT, true, 700)
	sos_detail = Style.text(stack, "", 12 if has_touch else 14, Style.LIGHT, true, 600)
	sos_panel.hide()

func refresh_sos(clear: bool) -> void:
	var data: Dictionary = game.sos_state()
	# Use the same banner slot as day/night, once per SOS on either host or guest.
	# Leave a pending SOS eligible while a phase banner owns the slot.
	if clear and game.active and not game.paused and not portrait and not data.is_empty():
		var number := int(data.number)
		if number > sos_seen and signal_time <= 0.0 and not night_view.banner.visible:
			sos_seen = number
			announce("СИГНАЛ SOS", "Выживший просит помощи", false, SOS_ACCENT)
	sos_panel.visible = clear and not portrait and not ability_covers_quest() and not data.is_empty()
	if not sos_panel.visible:
		return
	var heading := "SOS · Выживший"
	if sos_title.text != heading:
		sos_title.text = heading
	var line := "%s  ·  %d с" % [coordinates_text(data.at), ceili(data.left)]
	if sos_detail.text != line:
		sos_detail.text = line
	var top := quest_panel.position.y + (quest_panel.size.y if quest_panel.visible else 0.0) + 6.0
	if supply_panel.visible:
		top = maxf(top, supply_panel.get_rect().end.y + 6.0)
	var left := 14.0 if has_touch else 26.0
	var size_now := sos_panel.get_combined_minimum_size()
	set_offsets(sos_panel, Vector4(left, top, left + maxf(size_now.x, 190.0 if has_touch else 216.0), top + size_now.y))

func place_supply_status() -> void:
	var quest_bottom := quest_panel.position.y + (quest_panel.size.y if quest_panel.visible else 0.0)
	var left := 14.0 if has_touch else 26.0
	var top := quest_bottom + 6.0
	var panel_size := supply_panel.get_combined_minimum_size()
	var width := maxf(panel_size.x, 190.0 if has_touch else 216.0)
	set_offsets(supply_panel, Vector4(left, top, left + width, top + panel_size.y))

static func map_coordinates(at: Vector2) -> Vector2i:
	var offset := at - Rules.CAMP_AT
	return Vector2i(roundi(offset.x), roundi(-offset.y))

static func coordinates_text(at: Vector2) -> String:
	var coords := map_coordinates(at)
	return "X %d   Y %d" % [coords.x, coords.y]

func reset_supply_hud() -> void:
	sos_seen = 0
	sos_panel.hide()
	supply_seen = 0
	supply_arrival_time = 0.0
	supply_panel.hide()
	if compass != null:
		compass.clear_markers()

func refresh_supply(clear: bool) -> void:
	if game.tutorial != null:
		supply_panel.hide()
		return
	var drop: Supply = game.supply_drop
	var preview := drop.remote_wait if game.coop_is_guest() else drop.wait_progress()
	var airborne := drop.running and drop.age < Supply.LAND
	var seconds := ceili(drop.loot_left())
	var show_wait := not airborne and seconds <= 0 and (preview >= 0.0 or drop.opened)
	var show_status: bool = clear and game.active
	var new_arrival := show_status and seconds > 0 and drop.serial != supply_seen
	if new_arrival and has_touch:
		supply_seen = drop.serial
		supply_arrival_time = 3.5
	supply_panel.visible = show_status and not ability_covers_quest() and (airborne or seconds > 0 or show_wait)
	if supply_panel.visible:
		var relayout := supply_bar.visible != show_wait or supply_detail.visible != (seconds > 0)
		supply_bar.visible = show_wait
		supply_detail.visible = seconds > 0
		if airborne:
			supply_status.text = "Груз в пути"
		elif show_wait:
			supply_status.text = "Следующая помощь с неба"
			supply_bar.value = maxf(preview, 0.07) * 100.0
		else:
			var coords := coordinates_text(drop.at)
			var remaining := "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
			if has_touch and supply_arrival_time > 0.0 and drop.serial == supply_seen:
				supply_status.text = "ГРУЗ ДОСТАВЛЕН"
				supply_detail.text = "%s  ·  %s" % [coords, remaining]
			else:
				supply_status.text = coords
				supply_detail.text = "До исчезновения  " + remaining
		if relayout:
			place_supply_status()
	if new_arrival and not has_touch and signal_time <= 0.0 and not night_view.banner.visible:
		var coords := coordinates_text(drop.at)
		supply_seen = drop.serial
		announce("ПОМОЩЬ С НЕБА ПРИШЛА", "%s   ·   Поспешите!" % coords, true)

func make_wallet() -> void:
	wallet_panel = cluster(Control.PRESET_TOP_RIGHT, Style.fade("top_right", Vector4(70, 20, 26, 16)))
	wallet_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var line := Style.row(wallet_panel, 18)
	var stack := Style.column(line, 0)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gold := Style.row(stack, 8)
	gold.alignment = BoxContainer.ALIGNMENT_END
	Style.glyph(gold, "coin", 20, Style.ORANGE)
	gold_label = Style.text(gold, "", 27, Style.LIGHT, true, 700)
	var kills := Style.row(stack, 8)
	kills.alignment = BoxContainer.ALIGNMENT_END
	kills_label = Style.text(kills, "", 16, Style.SOFT, true, 500)
	var pause := TapButton.new()
	pause.name = "PauseButton"
	pause.tooltip_text = "Пауза (P)"
	pause.focus_mode = Control.FOCUS_NONE
	pause.pressed.connect(func(): game.set_pause(true))
	Style.icon_button(pause, "pause", 44, 20)
	pause.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(pause)
	combat_streak = CombatArt.Streak.new()
	status.add_child(combat_streak)
	combat_streak.set_anchors_preset(Control.PRESET_TOP_RIGHT)

func make_bag() -> void:
	bag_panel = cluster(Control.PRESET_BOTTOM_RIGHT, Style.fade("bottom_right", Vector4(70, 12, 26, 22)))
	bag_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var stack := Style.column(bag_panel, 5)
	if not has_touch:
		make_radio(stack)
	slots = CombatArt.Slots.new()
	stack.add_child(slots)
	var rounds := Style.row(stack, 8)
	rounds.alignment = BoxContainer.ALIGNMENT_END
	weapon_picture = Style.graphic(rounds, null, Style.LIGHT)
	weapon_picture.custom_minimum_size = Vector2(150, 56)
	Style.gap(rounds, 1).custom_minimum_size.x = 6
	ammo_label = Style.text(rounds, "", 54, Style.LIGHT, true, 700)
	spare_label = Style.text(rounds, "", 23, Style.SOFT, true, 500)
	spare_label.size_flags_vertical = Control.SIZE_SHRINK_END
	magazine_bar = Style.bar(stack, Style.LIGHT, 4)
	var foot := Style.row(stack, 14)
	foot.alignment = BoxContainer.ALIGNMENT_END
	weapon_label = Style.text(foot, "", 17, Style.LIGHT, true)
	weapon_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	medkit_row = Style.row(foot, 5)
	Style.glyph(medkit_row, "medkit", 18, Style.LIGHT)
	medkit_label = Style.text(medkit_row, "", 17, Style.LIGHT, true)
	aim_button = TapButton.new()
	aim_button.focus_mode = Control.FOCUS_NONE
	aim_button.tooltip_text = "Автоогонь (Q)"
	aim_button.pressed.connect(game.toggle_aim)
	Style.bare(aim_button)
	aim_button.custom_minimum_size = Vector2(112, 24)
	foot.add_child(aim_button)
	var aim := Style.row(aim_button, 7)
	aim.alignment = BoxContainer.ALIGNMENT_END
	aim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	aim_state = Style.text(aim, "Автоогонь", 15, Style.SOFT, true, 500)
	Style.key_cap(aim, "Q", 20)

## What the keys do here: the nearby interaction prompt and the action hints.
func make_prompts() -> void:
	action_panel = cluster(Control.PRESET_CENTER_BOTTOM, StyleBoxEmpty.new())
	var hints := Style.row(action_panel, 26)
	hints.alignment = BoxContainer.ALIGNMENT_CENTER
	night_button = key_hint(hints, "N", "Начать ночь", game.start_night)
	journal_button = key_hint(hints, "B", "Журнал лагеря", game.toggle_camp_menu)

	building_info = cluster(Control.PRESET_CENTER_BOTTOM, Style.flat(Style.DARK, 14, 9))
	building_info.grow_horizontal = Control.GROW_DIRECTION_BOTH
	building_info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var prompt := Style.row(building_info, 12)
	building_key = Style.key_cap(prompt, "E", 30).get_node("Letter") as Label
	building_label = Style.text(prompt, "", 19, Style.LIGHT, true)
	building_info.hide()

	field_panel = cluster(Control.PRESET_CENTER_BOTTOM, Style.flat(Color(Style.DARK, 0.94), 13, 8))
	field_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	field_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var work := Style.column(field_panel, 6)
	field_label = Style.text(work, "", 15 if has_touch else 17, Style.LIGHT, true, 700)
	field_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	field_bar = Style.bar(work, SOS_ACCENT, 5)
	field_bar.custom_minimum_size.x = 200.0
	field_panel.hide()

func refresh_field_task(clear: bool) -> void:
	var task: Dictionary = game.own_field_task()
	field_panel.visible = clear and not portrait and game.active and not game.paused and game.hero_hp > 0.0 and not task.is_empty()
	if not field_panel.visible:
		return
	var rescue: bool = task.kind == "sos"
	var left := float(task.left)
	var text := "%s · %.1f с" % ["Спасаем выжившего" if rescue else "Открываем ящик", left]
	if field_label.text != text:
		field_label.text = text
		place_centred(field_panel, -16.0 if has_touch else -104.0)
	field_bar.value = field_bar.max_value * (1.0 - left / float(game.FIELD_TASK_SECONDS[task.kind]))
	building_info.hide()

func key_hint(parent: Control, key: String, title: String, action: Callable) -> TapButton:
	var widget := TapButton.new()
	widget.focus_mode = Control.FOCUS_NONE
	widget.pressed.connect(action)
	Style.bare(widget)
	parent.add_child(widget)
	var line := Style.row(widget, 8)
	Style.key_cap(line, key, 22)
	Style.outlined(Style.text(line, title, 16, Style.LIGHT, true, 500))
	line.resized.connect(func(): widget.custom_minimum_size = line.size)
	return widget

func make_messages() -> void:
	signal_standard_style = Style.band(8 if has_touch else 14)
	signal_cargo_style = Style.flat(Color(Style.BG, 0.89), 10, 4, 6)
	signal_panel = cluster(Control.PRESET_CENTER_TOP, signal_standard_style)
	var messages := Style.column(signal_panel, 0)
	signal_title = Style.text(messages, "", 28 if has_touch else 42, Style.LIGHT, true, 700)
	signal_subtitle = Style.text(messages, "", 15 if has_touch else 18, Style.SOFT, true, 500)
	for item in [signal_title, signal_subtitle]:
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	signal_panel.hide()
	notice_panel = cluster(Control.PRESET_CENTER_BOTTOM, Style.flat(Style.DARK, 16, 9))
	notice_panel.z_index = 2                # a purchase is confirmed over the journal too
	notice_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	notice_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_label = Style.text(notice_panel, "", 14 if has_touch else 17, Style.LIGHT)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice_panel.hide()
	night_view = NightPresentation.new(self)
	status.add_child(night_view)

# ---------------------------------------------------------------- touch controls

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
	fire_button = round_button("fire", "", true, 64)
	fire_button.held.connect(func(down: bool):
		if down:
			begin_touch_fire()
		else:
			touch_fire = false)
	jump_button = round_button("jump", "", false, 38)
	jump_button.pressed.connect(game.jump)
	reload_button = round_button("reload", "", false, 38)
	reload_button.pressed.connect(game.start_reload)
	scope_button = round_button("aim", "", false, 32)
	scope_button.pressed.connect(func():
		game.shoulder_aim = not game.shoulder_aim
		refresh())
	ability_touch = round_button("aim", "", false, 32)
	ability_touch.pressed.connect(game.activate_ability)
	ability_touch.hide()
	make_radio(touch_layer)
	menu_toggle = round_button("pause", "", false, 27)
	menu_toggle.pressed.connect(func(): game.set_pause(true))
	view_toggle = round_button("eye", "", false, 23)
	view_toggle.pressed.connect(game.cycle_view)
	gold_chip = Style.text(touch_layer, "", 21, Style.LIGHT, true, 700)
	touch_kills_label = Style.text(touch_layer, "", 13, Style.LIGHT, true, 500)
	for item in [gold_chip, touch_kills_label]:
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		item.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		Style.outlined(item, 6)
	# the weapon in hand and its rounds: a tap takes the next weapon
	weapon_chip = TapButton.new()
	weapon_chip.focus_mode = Control.FOCUS_NONE
	weapon_chip.pressed.connect(cycle_weapon)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		weapon_chip.add_theme_stylebox_override(state, Style.flat(Color(Style.BG, 0.62 if state in ["normal", "hover"] else 0.9)))
		(weapon_chip.get_theme_stylebox(state) as StyleBoxFlat).content_margin_right = 46
	Style.set_type(weapon_chip, Style.display(700), 31, Style.LIGHT)
	for state in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		weapon_chip.add_theme_color_override(state, Style.LIGHT)
	weapon_chip.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	touch_layer.add_child(weapon_chip)
	weapon_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	touch_weapon = Style.graphic(weapon_chip, null, Style.LIGHT)
	set_offsets(touch_weapon, Vector4(8, 8, 92, 42))
	touch_spare = Style.text(weapon_chip, "", 16, Style.SOFT, true, 500)
	touch_spare.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	touch_spare.offset_left = -42
	touch_spare.offset_top = 8
	touch_spare.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	night_pill = plate_button("Начать ночь", "moon", start_night_from_touch)
	night_pill.name = "TouchStartNight"
	night_pill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	night_pill.hide()
	context_button = plate_button("", "", use_context)
	context_button.name = "TouchInteract"
	context_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	context_button.hide()
	# as in mobile shooters, a thumb that lands on a button and slides turns the camera: there is little bare
	# screen on the right, and the thumb rests on these buttons while walking
	for widget in [fire_button, jump_button, reload_button, scope_button, ability_touch, weapon_chip, night_pill, context_button, view_toggle]:
		widget.dragged.connect(func(relative: Vector2): game.world.camera.swipe(relative))

func plate_button(title: String, icon: String, action: Callable) -> TapButton:
	var widget := button(title, touch_layer, action, false, icon)
	widget.add_theme_font_size_override("font_size", 16)
	widget.add_theme_stylebox_override("normal", Style.flat(Style.DARK, 12, 4))
	widget.add_theme_stylebox_override("hover", Style.flat(Style.DARK, 12, 4))
	widget.add_theme_stylebox_override("disabled", Style.flat(Style.DARK, 12, 4))
	widget.add_theme_color_override("font_disabled_color", Style.MUT)
	return widget

func make_radio(parent: Control) -> void:
	radio_button = button("", parent, MusicManager.radio.toggle)
	radio_button.custom_minimum_size = Vector2(60, 38) if has_touch else Vector2(132, 28)
	radio_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	radio_button.add_theme_font_size_override("font_size", 13)
	radio_button.add_theme_color_override("font_color", Style.SOFT)
	if has_touch:
		radio_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	MusicManager.radio.changed.connect(refresh_radio)
	refresh_radio()

func refresh_radio() -> void:
	var station = MusicManager.radio
	radio_button.text = ("Радио ✓" if station.enabled else "Радио") if has_touch else ("K  Радио: вкл" if station.enabled else "K  Радио: выкл")
	var color := Style.ORANGE if station.enabled else Style.SOFT
	for font in ["font_color", "font_hover_color", "font_pressed_color"]:
		radio_button.add_theme_color_override(font, color)
	if not station.status_text.is_empty():
		radio_button.tooltip_text = station.status_text
		if visible and radio_button.is_visible_in_tree():
			notice(station.status_text)
	elif station.loading:
		radio_button.tooltip_text = "Загрузка эфира…"
	else:
		radio_button.tooltip_text = station.current_title if station.enabled else "Включить игровое радио"

# ---------------------------------------------------------------- the ability

func make_ability() -> void:
	ability_panel = AbilityPanel.new()
	status.add_child(ability_panel)
	ability_close = TapButton.new()
	ability_close.focus_mode = Control.FOCUS_NONE
	ability_close.tooltip_text = "Закрыть (C)"
	ability_close.pressed.connect(toggle_ability_details)
	Style.icon_button(ability_close, "close", 40, 16)
	ability_panel.head.add_child(ability_close)
	ability_close.hide()
	if has_touch:
		ability_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		ability_panel.position = Vector2(14, 10)
	else:
		ability_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		ability_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		set_offsets(ability_panel, Vector4(26, -150, 26 + AbilityPanel.WIDTH, -150))

func toggle_ability_details() -> void:
	if game != null and game.active and game.abilities_enabled():
		ability_panel.expanded = not ability_panel.expanded
		ability_header.visible = not ability_panel.expanded
		ability_close.visible = ability_panel.expanded
		refresh()

func refresh_ability() -> void:
	var shown: bool = game.active and game.abilities_enabled()
	var id: String = game.ability.id
	var manual := id != "engineer"
	ability_panel.visible = shown and ability_panel.expanded and not game.camp_menu_open
	if ability_touch != null:
		ability_touch.visible = shown and manual and not game.camp_menu_open
	if ability_name != null:
		ability_header.modulate.a = 1.0 if shown else 0.0
	if not shown:
		return
	var running: bool = game.ability.is_running()
	var seconds := 0
	if manual:
		seconds = maxi(0, ceili((game.ability.ends_at if running else game.ability.ready_at) - game.ability.now()))
	if ability_name != null:
		ability_cap.visible = manual
		ability_name.text = "Мастер ремонта" if id == "engineer" else AbilityData.TITLES[id]
		ability_state.text = "" if not manual else ("%d с" % seconds if seconds > 0 else "готово")
		ability_state.add_theme_color_override("font_color", Style.ORANGE if running or seconds == 0 else Style.SOFT)
		ability_name.modulate.a = 1.0 if running or seconds == 0 else 0.6
	if ability_panel.visible:
		ability_panel.display(id, game.ability.level, floori(game.ability.xp), seconds, running)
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

## A weapon's numbers in a line: damage, shots a second, magazine, and whether it goes through zombies.
static func weapon_hint(id: String) -> String:
	var spec: Dictionary = Rules.WEAPONS[id]
	var line := "Урон %d%s  ·  %.1f выстр./с  ·  магазин %d" % [spec.damage, " ×%d" % spec.pellets if int(spec.pellets) > 1 else "", 1.0 / float(spec.cooldown), spec.size]
	if int(spec.get("pierce", 0)) > 0:
		line += "  ·  пробивает %d зомби насквозь" % spec.pierce
	return line

func open_shop() -> void:
	if game.at_shop_counter():
		if not game.camp_menu_open:
			game.toggle_camp_menu()
	else:
		game.ui.notice("Оружие и патроны — у оружейника в оружейном павильоне")

func close_shop() -> void:
	if game.camp_menu_open:
		game.set_camp_menu(false)

func begin_touch_fire() -> void:
	touch_fire = not game.camp_menu_open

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

## Touch action for a nearby fighter or the tent.
func context_action() -> Dictionary:
	if not game.active or game.paused or game.hero_hp <= 0 or game.camp_menu_open:
		return {}
	if game.rescue_player_nearby() > 0:
		return {"text": "Помочь" if has_touch else "Помочь напарнику", "do": "revive"}
	if game.sos_in_reach():
		return field_prompt("sos", "Спасти выжившего", "sos")
	var wound = game.wounded_nearby()
	if wound != null:
		var text := "Помочь"
		if not game.coop_is_guest():
			text += " · %d с" % ceili(wound.down)
		# Keep the touch label stable while the thumb owns the existing context button.
		return {"text": "Помочь" if has_touch else text, "do": "revive"}
	var tower: Dictionary = game.tower_at_hero()
	if not game.hero_tower.is_empty():
		return {} if tower.is_empty() else {"text": tower_prompt(false, tower), "do": "tower"}
	if game.supply_in_reach():
		return field_prompt("supply", "Открыть ящик с припасами", "supplies")
	if tower.has("watch_slot") or tower.has("catwalk"):
		return {"text": tower_prompt(false, tower), "do": "tower"}
	var spot: String = game.menu_spot()
	if spot != "":
		return {"text": building_prompt(spot, false), "do": "tent" if spot == "camp" else "building"}
	if not game.gate_at_hero().is_empty():
		return {"text": gate_prompt(false), "do": "gate"}
	var segment: String = game.fence_segment_at_hero()
	if segment != "":
		var blocked: String = game.camp.fence_segment_block(segment)
		if blocked == "" and game.gold < game.fence_segment_price(segment):
			blocked = "Нужно $%d" % game.fence_segment_price(segment)
		return {"text": fence_prompt(segment, false), "do": "fence", "disabled": blocked != ""}
	var person = null if game.squad.uses_sos(game) else game.squad.nearby_recruit(game)
	if person != null:
		var role: Dictionary = game.Survivors.ROLES[person.role]
		var disabled: bool = not game.squad.recruit_block(game, person).is_empty() or game.gold < int(role.cost)
		return {"text": recruit_prompt(role, false), "do": "recruit", "disabled": disabled}
	if not tower.is_empty():
		return {"text": tower_prompt(false), "do": "tower"}
	return {}

func field_prompt(kind: String, title: String, action: String) -> Dictionary:
	if not game.field_task_has_time(kind):
		return {"text": "Не успеть", "do": action, "disabled": true, "passive": true}
	return {"text": title, "do": action}

## A watchtower (ADR-0025): up to its deck from the stairs' foot, down from the deck.
func tower_prompt(key_hint: bool, tower := {}) -> String:
	var label := "Подняться на стену" if tower.has("catwalk") else "Подняться на вышку"
	return "%s%s" % ["E  " if key_hint else "", "Спуститься по лестнице" if not game.hero_tower.is_empty() else label]

## A shut gate (ADR-0025): out of the camp from inside, into it from outside.
func gate_prompt(key_hint: bool) -> String:
	return "%s%s" % ["E  " if key_hint else "", "Выйти из лагеря" if game.inside_gates(game.hero_at) else "Войти в лагерь"]

func building_prompt(spot: String, key_hint: bool) -> String:
	if spot == "camp":
		return tent_prompt(key_hint)
	var labels := {"shop": "Оружейная", "medpost": "Медпункт", "supply": "Пункт снабжения"}
	return "%s%s" % ["E  " if key_hint else "", labels[spot]]

## What the tent offers: its restoration when in ruins, its menu otherwise.
func tent_prompt(key_hint: bool) -> String:
	var hq = game.camp.of("hq")
	if hq.destroyed():
		return "%sВосстановить палатку · $%d" % ["E  " if key_hint else "", game.structure_repair_price("hq")]
	return "%sМеню лагеря" % ("E  " if key_hint else "")

## A hurt fence segment under the hero (E repairs it in place; there is no fence repair in the tent menu).
func fence_prompt(segment: String, key_hint: bool) -> String:
	var seg: Dictionary = game.camp.fence_segments.get(segment, {})
	var what := "ограждение"
	match String(seg.get("kind", "panel")):
		"gate":
			what = "ворота"
		"post":
			what = "караульный пост"
	return "%sВосстановить %s · $%d" % ["E  " if key_hint else "", what, game.fence_segment_price(segment)]

func recruit_prompt(role: Dictionary, key_hint: bool) -> String:
	return "%s\n%sНанять · $%d" % [role.title, "J  " if key_hint else "", role.cost]

func touch_night_available(is_day: bool, clear: bool) -> bool:
	return clear and game.active and not game.paused and not game.world_paused and not portrait 		and game.hero_hp > 0.0 and is_day and game.tutorial == null 		and game.dawn_perk_delay <= 0.0 and not game.coop_is_guest()

func start_night_from_touch() -> void:
	# A menu, guest status, or a new interaction can appear while a thumb is already on the slot.
	if touch_night_available(game.phase == "day", not game.camp_menu_open) and context_action().is_empty():
		game.start_night()
		refresh()

func use_context() -> void:
	var action := context_action()
	if action.get("passive", false):
		return
	if action.get("do", "") in ["tent", "building", "supplies", "revive", "sos"]:
		game.interact_nearby()
	elif action.get("do", "") == "recruit":
		game.recruit_nearby()
	elif action.get("do", "") == "tower":
		game.use_tower()
	elif action.get("do", "") == "fence":
		game.use_fence_repair()
	elif action.get("do", "") == "gate":
		game.use_gate()
	refresh()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and overlay.visible and menu_mode == "player_name":
		HudMenus.Profile.focus_at(profile_text_field, event.position)

# ---------------------------------------------------------------- menus

func make_overlay() -> void:
	pause_backdrop.shader = PAUSE_BACKDROP
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(overlay)

## Pause, settings, the dawn choice and the result lie over the stopped game (scripts/hud_menus.gd builds them).
func show_menu(mode: String) -> void:
	profile_text_field = null
	menu_mode = mode
	status.hide()
	if ability_panel.expanded:
		toggle_ability_details()
	overlay.color = Color(Style.BG, {"pause": 0.55, "settings": 0.6, "perk": 0.74, "result": 0.8}.get(mode, 0.5))
	overlay.show()
	close_shop()
	for old in overlay.get_children():
		overlay.remove_child(old)
		old.queue_free()
	HudMenus.build(self, mode)

# ---------------------------------------------------------------- refresh / layout

func refresh() -> void:
	chat.sync()
	if not status.visible:
		return
	var from_camp: Vector2 = game.hero_at - Rules.CAMP_AT     # metres from the camp, Y to the north
	var position_on_map := map_coordinates(game.hero_at)
	if position_on_map != map_position:
		map_position = position_on_map
		map_position_label.text = "X %d   Y %d" % [map_position.x, map_position.y]
	refresh_ability()
	var is_day: bool = game.phase == "day"
	phase_label.text = "ДЕНЬ %d, ДО НОЧИ" % game.night if is_day else "НОЧЬ %d, ДО РАССВЕТА" % game.night
	var seconds := ceili(game.phase_time)
	time_label.text = "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	var beat := WaveDirector.stage(game.night, game.phase_time)
	var beats := ["Первая атака", "Натиск", "Последний натиск"]
	wave_label.text = "" if is_day else "Волна %d · %s" % [game.night, beats[beat]]
	if game.tutorial != null:
		clock_panel.visible = not is_day
		phase_label.text = "УЧЕБНАЯ ВОЛНА · ДО РАССВЕТА"
		wave_label.text = ""
	refresh_quest()
	if shown_hero != game.hero_id:
		shown_hero = game.hero_id
		face.texture = Style.portrait(shown_hero)
		if ability_icon != null:
			ability_icon.texture = Style.Icons.texture(AbilityData.ICONS[Rules.hero_class(shown_hero)])
	var share: float = game.hero_hp / game.hero_max_hp
	hero_value.text = str(ceili(game.hero_hp))
	armor_value.text = str(ceili(game.armor))
	health.value = share * 100.0
	armor.value = game.armor
	var alarm := HealthFeedback.color_for(share, Style.LIGHT, Style.SALMON)
	if health_tint != alarm:
		health_tint = alarm
		hero_value.add_theme_color_override("font_color", alarm)
		Style.tint_bar(health, alarm)
	game.refresh_camp_status()
	# the camp journal owns its part of the screen while open: the clusters under it step aside
	var journal_open: bool = game.camp_menu_open
	var clear := not journal_open
	var openings: Array[String] = []
	if (clear or journal_open) and game.active and not game.paused and game.tutorial == null:
		openings = game.camp.fence_breaches()
	var warning := breach_warning(openings) if not openings.is_empty() else ""
	breach_panel.visible = clear and not warning.is_empty()
	if breach_panel.visible and breach_label.text != warning:
		breach_label.text = warning
		breach_panel.reset_size()
	vital_panel.visible = clear or not has_touch
	radio_button.visible = clear and game.active
	clock_panel.visible = clear and (game.tutorial == null or not is_day)
	map_position_panel.visible = clear and not portrait
	quest_panel.visible = clear and quest_shown != "" and not ability_covers_quest()
	wallet_panel.visible = clear and not has_touch
	bag_panel.visible = clear and not has_touch
	action_panel.visible = clear and not has_touch
	night_button.visible = game.tutorial == null and is_day and game.dawn_perk_delay <= 0.0 and not game.coop_is_guest()
	combat_streak.show_progress(game.kill_streak, game.kill_streak_left / game.KILL_STREAK_WINDOW if clear else 0.0)
	if camp_menu.visible != (journal_open and game.active):
		camp_menu.visible = not camp_menu.visible
		place_notice()
	if camp_menu.visible:
		camp_menu.refresh()
		camp_menu.show_breaches(warning)
	if has_touch:
		refresh_touch(is_day, clear)
	else:
		refresh_bag()
		refresh_prompt()
	reticle.queue_redraw()
	night_view.refresh(game)
	refresh_supply(clear)
	refresh_sos(clear)
	refresh_field_task(clear)
	place_breach_alert()
	refresh_defense(clear)
	compass.visible = clear and game.active and not portrait and (game.tutorial == null or not is_day)
	if compass.visible and game.world != null and game.world.camera != null:
		var ahead: Vector3 = -game.world.camera.global_transform.basis.z
		var drop: Supply = game.supply_drop
		var landed := drop.at if game.tutorial == null and drop.loot_left() > 0.0 else Vector2.INF
		compass.point(atan2(ahead.x, -ahead.z), atan2(-from_camp.x, from_camp.y), from_camp.length() < 14.0)
		var sos: Dictionary = game.sos_state()
		compass.update_markers(game.hero_at, landed, sos.get("at", Vector2.INF))
	if signal_panel.visible:
		place_signal()
	refresh_world_status(clear and game.active and not game.paused and not portrait)

# World overlays don't own the screen: reserve the reticle and the currently visible HUD.
func refresh_world_status(clear: bool) -> void:
	var camera: Camera3D = game.world.camera if game.world != null else null
	if not is_instance_valid(camera):
		return
	var keepout: Array[Rect2] = []
	if clear:
		var aim_box := Vector2(104.0, 68.0) if has_touch else Vector2(152.0, 88.0)
		keepout.append(Rect2((root.size - aim_box) * 0.5, aim_box))
		for control: Control in [quest_panel, supply_panel, sos_panel, breach_panel, defense_panel, clock_panel,
			compass, map_position_panel, ability_panel, vital_panel, signal_panel, notice_panel,
			building_info, night_view.banner, night_view.boss_panel]:
			if control.is_visible_in_tree() and control.modulate.a > 0.1:
				keepout.append(control.get_global_rect().grow(6.0))
		for control: Control in ([menu_toggle, view_toggle, gold_chip, touch_kills_label, weapon_chip] if has_touch else [wallet_panel, bag_panel]):
			if control.is_visible_in_tree():
				keepout.append(control.get_global_rect().grow(6.0))
	for set_of_status in [game.structure_statuses, game.segment_statuses]:
		for instance in set_of_status.values():
			var world_status := instance as StructureStatus
			if world_status.visible:
				world_status.fit_view(camera, keepout, clear)
	if game.camp_status.visible:
		var p: Vector3 = game.camp_status.global_position
		var dimension := Vector2(2.25, 0.78)
		game.camp_status.visible = clear and StructureStatus.world_plate_fits(camera, p, dimension, keepout, 226.0)

## Just one bounded HUD hint per actual damage event; returns whether a remote hint may be broadcast.
func note_compass_attack(at: Vector2, local_hero := false) -> bool:
	if compass == null or not at.is_finite() or not Rules.WORLD.has_point(at):
		return false
	return compass.mark_attack(at, local_hero)

## The host-validated request for help is distinct from a normal hit.
func note_compass_guard_help(side: int, at: Vector2) -> void:
	if compass != null and at.is_finite() and Rules.WORLD.has_point(at):
		compass.mark_guard_help(side, at)

## On a phone the details of the ability open where the quest is.
func ability_covers_quest() -> bool:
	return has_touch and ability_panel.expanded

func refresh_bag() -> void:
	gold_label.text = Style.number(game.gold)
	kills_label.text = "Убито %d" % game.kills
	var spec: Dictionary = Rules.WEAPONS[game.weapon]
	weapon_picture.texture = Style.weapon(game.weapon)
	slots.show_weapons(game.weapons, game.weapon)
	var spare: int = game.reserve(game.weapon)
	spare_label.text = "/ ∞" if spare < 0 else "/ %d" % spare
	ammo_label.text = str(game.ammo)
	var reloading: bool = game.reload_time > 0
	var low: bool = game.ammo <= game.magazine(game.weapon) / 4
	weapon_label.text = "Перезарядка…" if reloading else spec.title
	magazine_bar.value = (1.0 - game.reload_time / float(spec.reload) if reloading else float(game.ammo) / float(game.magazine(game.weapon))) * 100.0
	var tint := Style.ORANGE if reloading else (Style.BLOOD if low else Style.LIGHT)
	if (magazine_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color != tint:
		Style.tint_bar(magazine_bar, tint)
		ammo_label.add_theme_color_override("font_color", Style.SALMON if low and not reloading else Style.LIGHT)
	ammo_label.modulate.a = 0.45 if reloading else 1.0
	medkit_row.visible = game.medkits > 0
	medkit_label.text = str(game.medkits)
	if aim_state != null:
		aim_state.get_parent().visible = game.tutorial == null
		aim_state.modulate = Style.ORANGE if game.auto_aim else Color(1, 1, 1, 0.7)

func refresh_prompt() -> void:
	var action := context_action()
	if game.camp_menu_open or game.paused or not game.active:
		journal_button.hide()
		building_info.hide()
		return
	journal_button.visible = action.get("do", "") in ["tent", "building"]      # it opens at the counters only
	if action.is_empty():
		show_building_hint(passive_approach_text(), "", -104.0)
	else:
		var key := "" if action.get("passive", false) else ("J" if action.get("do", "") == "recruit" else "E")
		show_building_hint(action.text, key, -104.0,
			0.55 if action.get("disabled", false) else 1.0)

func passive_approach_text() -> String:
	if game.player_wound_left > 0.0:
		return "Вы ранены · помощь напарника · %d с" % ceili(game.player_wound_left)
	var cargo := supply_approach_text()
	return cargo if not cargo.is_empty() else building_approach_text()

func supply_approach_text() -> String:
	var drop: Supply = game.supply_drop
	if game.tutorial != null or drop.loot_left() <= 0.0 or not drop.at.is_finite():
		return ""
	var distance: float = game.hero_at.distance_to(drop.at)
	if distance > 12.0:
		return ""
	if distance <= Supply.CLAIM_RADIUS:
		return "Груз · спуститесь к ящику" if not game.supply_in_reach() else ""
	return "Груз · ещё %d м" % ceili(distance - Supply.CLAIM_RADIUS)

func building_approach_text() -> String:
	var guidance: Dictionary = game.camp_menu_approach()
	if guidance.is_empty():
		return ""
	var labels := {"camp": "Штаб", "shop": "Оружейная", "medpost": "Медпункт", "supply": "Снабжение"}
	var heading: Vector2 = (guidance.center as Vector2) - game.hero_at
	var octant := posmod(roundi(atan2(heading.x, -heading.y) / (PI / 4.0)), 8)
	var compass_labels := ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
	return "%s · к стойке: %s" % [labels.get(guidance.page, ""), compass_labels[octant]]

func show_building_hint(text: String, key: String, bottom: float, opacity := 1.0) -> void:
	building_info.visible = not text.is_empty()
	if text.is_empty():
		return
	var cap := building_key.get_parent() as Control
	if building_label.text != text or cap.visible != not key.is_empty():
		building_label.text = text
		cap.visible = not key.is_empty()
		building_info.reset_size()
		place_centred(building_info, bottom)
	building_key.text = key
	building_label.modulate.a = opacity


## The active quest: its parts are set when the line changes (kills move it each refresh, so the compare keeps it
## to a string build per call and a layout only on change).
func refresh_quest() -> void:
	if game.tutorial != null:
		var tutorial = game.tutorial
		var title: String = tutorial.instruction(has_touch)
		if quest_shown != title:
			quest_shown = title
			quest_caption.text = "ОБУЧЕНИЕ"
			quest_reward.text = ""
			quest_label.text = title
			quest_count.text = "%d / %d" % [tutorial.lesson + 1, tutorial.LESSONS]
		quest_bar.value = tutorial.progress() * 100.0
		return
	quest_caption.text = "ЗАДАНИЕ"
	var text: String = game.quest_text()
	if text == quest_shown:
		return
	quest_shown = text
	var def: QuestDef = game.quest_def()
	if def == null:
		return
	var progress: Array = game.quest_progress(def)
	var target := maxi(1, int(progress[1]))
	var done := mini(int(progress[0]), target)
	quest_label.text = def.title
	quest_reward.text = "+$%d" % def.reward
	quest_bar.value = 100.0 * done / target
	quest_count.text = "%d / %d" % [done, target]

func refresh_touch(is_day: bool, clear: bool) -> void:
	var spec: Dictionary = Rules.WEAPONS[game.weapon]
	for control in [fire_button, jump_button, reload_button, scope_button, view_toggle]:
		control.visible = clear and game.player_wound_left <= 0.0
	for control in [menu_toggle, gold_chip, touch_kills_label, weapon_chip]:
		control.visible = clear
	gold_chip.text = "$" + Style.number(game.gold)
	touch_kills_label.text = "Убито %d" % game.kills
	weapon_chip.text = str(game.ammo)
	touch_weapon.texture = Style.weapon(game.weapon)
	var spare: int = game.reserve(game.weapon)
	touch_spare.text = "/ ∞" if spare < 0 else "/%d" % spare
	scope_button.active = game.shoulder_aim
	scope_button.queue_redraw()
	if game.reload_time > 0:
		reload_button.ring = 1.0 - game.reload_time / float(spec.reload)
		reload_button.ring_color = Style.LIGHT
	else:
		reload_button.ring = float(game.ammo) / float(game.magazine(game.weapon))
		reload_button.ring_color = Style.BLOOD if game.ammo <= game.magazine(game.weapon) / 4 else Style.ORANGE
	reload_button.queue_redraw()
	var action := context_action() if clear and not portrait else {}
	var interacting := not action.is_empty()
	var blocked: bool = action.get("disabled", false)
	var working: bool = not game.own_field_task().is_empty()
	var show_night := not working and not interacting and touch_night_available(is_day, clear)
	if not show_night:
		night_pill.cancel_touch()
	if not interacting or context_button.disabled != blocked or (interacting and context_button.text != action.text):
		context_button.cancel_touch()
	# Each plate owns only touches that started on itself. Replacing one cannot forward a held touch.
	night_pill.visible = show_night
	context_button.visible = interacting and not working
	context_button.disabled = blocked
	if interacting and context_button.text != action.text:
		context_button.text = action.text
	# Passive wayfinding does not occupy the Start Night / interaction button slot on touch.
	show_building_hint(passive_approach_text() if clear and not portrait and not interacting else "", "", -78.0)

func adapt_layout() -> void:
	var was_portrait := portrait
	portrait = root.size.x < root.size.y
	if was_portrait != portrait:
		game._sync_browser_pointer_prompt()
	rotate_screen.visible = portrait and not game.behind_menu
	if portrait and game.active and not game.paused:
		game.set_pause(true)
	if has_touch:
		layout_touch()
	else:
		layout_desktop()
	set_offsets(relay_indicator, Vector4(-76, 122 if has_touch else 153, 76, 144 if has_touch else 179))
	signal_panel.grow_vertical = Control.GROW_DIRECTION_END
	night_view.layout(has_touch)
	place_supply_status()
	if overlay.visible and overlay.get_child_count() > 0 and menu_mode not in ["start", "player_name"]:
		show_menu(menu_mode)
	camp_menu.layout(root.size, has_touch)
	if signal_panel.visible:
		place_signal()

func layout_desktop() -> void:
	vital_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	set_offsets(vital_panel, Vector4(0, -1, 380, 0))
	set_offsets(quest_panel, Vector4(0, 0, 380, 0))
	set_offsets(clock_panel, Vector4(-150, 14, 150, 14))
	set_offsets(compass, Vector4(-170, 92, 170, 132))
	set_offsets(map_position_panel, Vector4(-80, 133, 80, 151))
	set_offsets(wallet_panel, Vector4(-260, 0, 0, 0))
	set_offsets(combat_streak, Vector4(-26 - CombatArt.Streak.WIDTH, 92, -26, 92 + CombatArt.Streak.HEIGHT))
	set_offsets(bag_panel, Vector4(-410, -1, 0, 0))
	set_offsets(action_panel, Vector4(-160, -44, 160, -20))
	place_centred(building_info, -104.0)
	set_offsets(signal_panel, Vector4(-420, 172, 420, 172))
	place_notice()

## Landscape phones, about 420 logical pixels tall. Right thumb: fire in the corner with jump, reload, aim and
## the ability round it. Top right: pause, view and money.
func layout_touch() -> void:
	building_info.hide()
	set_offsets(vital_panel, Vector4(0, 0, 240, 0))
	set_offsets(quest_panel, Vector4(0, 86, 236, 86))
	set_offsets(clock_panel, Vector4(-100, 6, 100, 6))
	set_offsets(compass, Vector4(-126, 61, 126, 101))
	set_offsets(map_position_panel, Vector4(-60, 104, 60, 120))
	place_round(menu_toggle, 43, 38, true)
	place_round(view_toggle, 104, 38, true)
	var money_right := -136.0
	set_offsets(gold_chip, Vector4(money_right - 120, 12, money_right, 38))
	set_offsets(touch_kills_label, Vector4(money_right - 120, 38, money_right, 56))
	# Keep the radio below the top controls and directly above the weapon chip.
	var weapon_top := 116.0
	set_offsets(radio_button, Vector4(-92, weapon_top - 46, -16, weapon_top - 8))
	set_offsets(weapon_chip, Vector4(-192, weapon_top, -16, weapon_top + 50))
	var streak_top := weapon_top + 52
	set_offsets(combat_streak, Vector4(-16 - CombatArt.Streak.WIDTH, streak_top, -16, streak_top + CombatArt.Streak.HEIGHT))
	place_round(fire_button, 88, 92)
	place_round(jump_button, 198, 62)
	place_round(reload_button, 198, 148)
	place_round(scope_button, 72, 200)
	place_round(ability_touch, 148, 224)
	var action_slot := Vector4(-124, -70, 124, -16)
	set_offsets(night_pill, action_slot)
	set_offsets(context_button, action_slot)
	set_offsets(signal_panel, Vector4(-300, 138, 300, 138))
	place_notice()

## Keeps a plate that grows from its text in the middle, its lower edge `bottom` from the screen's.
func place_centred(panel: Control, bottom: float) -> void:
	var half := panel.get_combined_minimum_size().x * 0.5
	set_offsets(panel, Vector4(-half, bottom, half, bottom))

## The news: over the hints; beside the open journal on a desktop, over it on a phone.
func place_notice() -> void:
	place_centred(notice_panel, -116.0 if has_touch else -172.0)
	if game.camp_menu_open and has_touch:
		place_centred(notice_panel, -14.0)
	elif game.camp_menu_open:
		notice_panel.offset_left -= camp_menu.size.x * 0.5
		notice_panel.offset_right -= camp_menu.size.x * 0.5

func place_signal() -> void:
	var reach := 270.0 if signal_avoids_supply else (292.0 if has_touch else 420.0)
	var half := minf(reach, root.size.x * 0.5 - 12.0)
	var top := 138.0 if has_touch else 172.0
	if signal_avoids_supply:
		# Landing notices yield to the boss bar and left stack, even if a boss enters
		# during the banner. The clock/compass stay at their usual coordinates.
		var left := root.size.x * 0.5 - half
		for control: Control in [supply_panel, defense_panel, breach_panel, night_view.boss_panel]:
			if control.visible:
				var rect := control.get_rect()
				if rect.end.x + 6.0 > left:
					top = maxf(top, rect.end.y + 8.0)
		# Keep the pickup notice brief and compact; it is not a second night title.
	var start := Vector2(root.size.x * 0.5 - half, top)
	if not signal_panel.position.is_equal_approx(start) or not is_equal_approx(signal_panel.size.x, half * 2.0):
		set_offsets(signal_panel, Vector4(-half, top, half, top))

func announce(title: String, subtitle: String, avoid_supply := false, tint: Color = Style.LIGHT) -> void:
	signal_avoids_supply = avoid_supply
	signal_panel.add_theme_stylebox_override("panel", signal_cargo_style if avoid_supply else signal_standard_style)
	signal_panel.reset_size()
	signal_title.add_theme_font_size_override("font_size", (22 if has_touch else 27) if avoid_supply else (28 if has_touch else 42))
	signal_subtitle.add_theme_font_size_override("font_size", (13 if has_touch else 15) if avoid_supply else (15 if has_touch else 18))
	signal_title.add_theme_color_override("font_color", tint)
	signal_title.text = title
	signal_subtitle.text = subtitle
	signal_panel.modulate.a = 1.0
	signal_time = 2.5
	place_signal()
	signal_panel.show()

func notice(message: String) -> void:
	toast_label.text = message
	toast_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	toast_label.custom_minimum_size.x = 0.0
	var widest := 340.0 if has_touch else 560.0
	if toast_label.get_minimum_size().x > widest:
		toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		toast_label.custom_minimum_size.x = widest
	toast_time = maxf(2.4, 1.2 + message.length() * 0.04)
	notice_panel.reset_size()
	place_notice()
	notice_panel.show()

func _process(delta: float) -> void:
	update_live_portrait(delta / maxf(0.05, game.frame_time_scale))
	relay_ui_in -= delta
	if relay_ui_in <= 0.0:
		relay_ui_in = 0.25
		relay_indicator.refresh(game.coop_peer, game.active and not game.camp_menu_open and not portrait)
	delta /= game.frame_time_scale
	supply_arrival_time = maxf(0.0, supply_arrival_time - delta)
	var playing: bool = visible and status.visible and game.active and not game.paused \
		and not game.camp_menu_open and not portrait and game.hero_hp > 0.0
	var hp_share: float = game.hero_hp / maxf(1.0, game.hero_max_hp)
	health_feedback.update_local(hp_share, playing, game.sound_on and not MusicManager.hidden, delta)
	refresh_health_hint(hp_share, playing, delta)
	if signal_time > 0:
		signal_time = maxf(0, signal_time - delta)
		signal_panel.modulate.a = minf(1.0, signal_time * 4.0)
		if signal_time == 0:
			signal_panel.hide()
	if toast_time > 0:
		toast_time = maxf(0, toast_time - delta)
		notice_panel.modulate.a = minf(1.0, toast_time * 5.0)
		if toast_time == 0:
			notice_panel.hide()
	if vignette.flash > 0:
		vignette.flash = maxf(0, vignette.flash - delta * 2.2)
		vignette.queue_redraw()
	if qa_hit_feedback != null and qa_hit_feedback.left > 0.0:
		var may_flash: bool = visible and status.visible and game.active and not game.paused \
			and not game.camp_menu_open and not portrait
		qa_hit_feedback.advance(delta, may_flash)

func refresh_health_hint(share: float, playing: bool, delta: float) -> void:
	var state := 0
	if playing and HealthFeedback.level(share) == 2:
		# The tier, inventory and ruin state take effect immediately; distance is only a UI readout.
		state = 1 if game.medkits > 0 else (2 if game.camp.of("medpost").destroyed() else 3)
	if state != health_hint_state or (state == 3 and health_hint_in <= 0.0):
		health_hint_state = state
		health_hint_in = 0.15
		var hint := critical_health_hint(share, state)
		if health_hint.text != hint:
			health_hint.text = hint
			health_hint.visible = not hint.is_empty()
	health_hint_in -= delta

func critical_health_hint(share: float, state: int) -> String:
	if state == 0:
		return ""
	if state == 1:
		return HealthFeedback.hint_for(share, true, true)
	if state == 2:
		return HealthFeedback.hint_for(share, true, false, false)
	if game.hero_in_medpost_zone():
		return HealthFeedback.hint_for(share, true, false, true, true)
	var distance_sq: float = game.medpost_distance_squared(game.hero_at)
	if is_finite(distance_sq):
		return "Медпункт · %d м" % ceili(sqrt(distance_sq))
	return HealthFeedback.hint_for(share, true, false, true, false)

# ---------------------------------------------------------------- widgets

func button(title: String, parent: Control, action: Callable, primary := false, icon := "") -> TapButton:
	var widget := TapButton.new()
	widget.text = title
	widget.focus_mode = Control.FOCUS_NONE
	widget.custom_minimum_size.y = 40
	widget.pressed.connect(action)
	Style.button(widget, icon, primary)
	parent.add_child(widget)
	return widget

## Game version from project.godot (application/config/version), bumped by tools/bump_version.py.
static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))

func hide_menu() -> void:
	overlay.hide()
	status.show()
	refresh()

func earned_total() -> int:
	var total := 0
	for value in game.economy.totals.values():
		total += int(value)
	return total

func scale_for_touch() -> void:
	var window := get_window()
	# landscape: ~420 logical pixels tall whatever the phone, so thumbs get big buttons
	var target := Vector2i(430, 720) if window.size.x < window.size.y else Vector2i(780, 420)
	if window.content_scale_size != target:
		window.content_scale_size = target

func reset_touch() -> void:
	if stick != null:
		stick.reset()
	touch_fire = false
	if fire_button != null:
		for widget in [fire_button, jump_button, reload_button, scope_button, ability_touch]:
			widget.cancel()
	if night_pill != null:
		night_pill.cancel_touch()
	if context_button != null:
		context_button.cancel_touch()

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

## Feedback uses the accepted local damage for solo, host, and guest. No reticle or camera changes.
func hero_hit_feedback(health_loss: float, origin: Vector2, lethal: bool) -> bool:
	if qa_hit_feedback == null or health_loss <= 0.0 or not visible or not status.visible \
			or not game.active or game.paused or game.camp_menu_open or portrait:
		return false
	var right: Vector3 = game.world.camera.global_transform.basis.x
	var bearing := QaHitFeedback.screen_bearing(origin - game.hero_at, Vector2(right.x, right.z))
	var share := health_loss / maxf(game.hero_max_hp, 1.0)
	var accepted := qa_hit_feedback.pulse(bearing, share, lethal, Time.get_ticks_msec())
	if accepted and has_touch:
		Input.vibrate_handheld(int(clampf(25 + health_loss * 2, 25, 75)))
	return accepted

## Red flash at the screen edges and a short buzz on phones when the hero takes damage.
func hurt_flash(amount: float) -> void:
	vignette.flash = clampf(0.45 + amount / 30.0, 0.45, 1.0)
	vignette.queue_redraw()
	if has_touch:
		Input.vibrate_handheld(int(clampf(25 + amount * 3, 25, 90)))

static func set_offsets(control: Control, offsets: Vector4) -> void:
	control.offset_left = offsets.x
	control.offset_top = offsets.y
	control.offset_right = offsets.z
	control.offset_bottom = offsets.w
