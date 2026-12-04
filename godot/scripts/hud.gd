extends CanvasLayer

const Rules = preload("res://scripts/rules.gd")
const PAPER := Color("#fff3dd")
const MUTED := Color("#c1d2df")
const AMBER := Color("#ffc977")
const INK := Color("#2d273c")
const LINE := Color("#627c9b")
const MENU_INK := Color(0.10, 0.143, 0.23, 0.97)
const PANEL_INK := Color(0.105, 0.153, 0.235, 0.90)

class Reticle:
	extends Control
	var game

	func _draw() -> void:
		if game == null:
			return
		var center := size * 0.5
		if game.build_mode:
			var path := PackedVector2Array([
				center + Vector2(0, -7), center + Vector2(7, 0),
				center + Vector2(0, 7), center + Vector2(-7, 0),
				center + Vector2(0, -7),
			])
			draw_polyline(path, Color(0, 0, 0, 0.75), 4, true)
			draw_polyline(path, AMBER, 1.5, true)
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
		draw_rect(box, PANEL_INK)
		draw_rect(box, LINE, false, 1)
		draw_line(Vector2(size.x / 2, 0), Vector2(size.x / 2, size.y), LINE)
		draw_line(Vector2(0, size.y / 2), Vector2(size.x, size.y / 2), LINE)
		for b in game.buildings:
			if b.hp > 0:
				draw_circle(project(b.at), 1.25, MUTED)
		for e in game.enemies:
			draw_circle(project(e.at), 1.6, Color("#f58a71"))
		for unit in game.squad.fighters:
			draw_circle(project(unit.at), 2.3, Color("#a8cfdf"))
		draw_circle(project(Vector2.ZERO), 4, AMBER, false, 1.35)
		var facing: Vector2 = game.world.camera.forward_on_ground()
		var across := Vector2(-facing.y, facing.x)
		var at := project(game.hero_at)
		draw_colored_polygon(PackedVector2Array([
			at + facing * 5.0, at - facing * 3.4 + across * 2.8,
			at - facing * 3.4 - across * 2.8,
		]), PAPER)

	func project(at: Vector2) -> Vector2:
		return (at / (Rules.BOUNDS * 2) + Vector2.ONE * 0.5) * size

class TouchStick:
	extends Control
	signal direction_changed(direction: Vector2)
	var finger := -1
	var direction := Vector2.ZERO

	func _draw() -> void:
		var center := size / 2
		draw_circle(center, 49, Color(0.127, 0.18, 0.15, 0.77))
		draw_circle(center, 49, LINE, false, 1.0)
		draw_circle(center + direction * 34, 17, Color(0.70, 0.79, 0.73, 0.86))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and finger == -1:
				finger = event.index
				update(event.position)
				accept_event()
			elif not event.pressed and event.index == finger:
				reset()
				accept_event()
		elif event is InputEventScreenDrag and event.index == finger:
			update(event.position)
			accept_event()

	func update(at: Vector2) -> void:
		direction = ((at - size / 2) / 38).limit_length()
		direction_changed.emit(direction)
		queue_redraw()

	func reset() -> void:
		finger = -1
		direction = Vector2.ZERO
		direction_changed.emit(direction)
		queue_redraw()

class TapButton:
	extends Button
	signal touch_pressed
	signal touch_released
	var finger := -1

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and finger == -1 and not disabled:
				finger = event.index
				touch_pressed.emit()
				accept_event()
			elif not event.pressed and event.index == finger:
				finger = -1
				touch_released.emit()
				if not disabled and Rect2(Vector2.ZERO, size).has_point(event.position):
					if toggle_mode:
						button_pressed = true
					pressed.emit()
				accept_event()
		elif event is InputEventScreenDrag and event.index == finger:
			accept_event()

var game
var root := Control.new()
var status := Control.new()
var overlay := ColorRect.new()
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
var hero_value: Label
var camp_value: Label
var armor_value: Label
var squad_value: Label
var base_button: Button
var aim_button: Button
var night_button: Button
var palette: PanelContainer
var palette_buttons: Dictionary = {}
var radar := Radar.new()
var reticle := Reticle.new()
var stick := TouchStick.new()
var touch_controls: PanelContainer
var touch_move := Vector2.ZERO
var touch_fire := false
var fire_button: TapButton
var building_info: PanelContainer
var building_label: Label
var signal_time := 0.0
var toast_time := 0.0
var menu_mode := "start"
var has_touch := false

func bind(source) -> void:
	game = source
	has_touch = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	layer = 10
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = make_theme()
	add_child(root)
	status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status)
	make_status()
	make_overlay()
	if has_touch:
		get_window().size_changed.connect(scale_for_touch)
		scale_for_touch()
	root.resized.connect(adapt_layout)
	adapt_layout()

func make_status() -> void:
	var vital := stack_at(status, Control.PRESET_TOP_LEFT, Vector4(14, 12, 222, 0))
	var left := vital.get_child(0) as VBoxContainer
	hero_value = label("ГЕРОЙ", 13, PAPER, left)
	health = meter(left, Color("#e2302a"))   # GTA-style: red health, blue armour
	camp_value = label("ЛАГЕРЬ", 13, PAPER, left)
	camp = meter(left, AMBER)
	armor_value = label("БРОНЯ", 13, PAPER, left)
	armor = meter(left, Color("#3b82f0"))
	squad_value = label("ОТРЯД", 13, Color("#a8cfdf"), left)
	base_button = button("Улучшить базу", left, game.upgrade_base)
	var clock := stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-87, 12, 87, 0))
	var center := clock.get_child(0) as VBoxContainer
	phase_label = label("ДЕНЬ 01", 14, AMBER, center, true)
	time_label = label("00:48", 27, PAPER, center, true)
	wave_label = label("До ночи", 12, MUTED, center, true)
	var bag := stack_at(status, Control.PRESET_TOP_RIGHT, Vector4(-189, 12, -14, 0))
	var right := bag.get_child(0) as VBoxContainer
	gold_label = label("Золото   0", 17, AMBER, right)
	weapon_label = label("Пистолет", 14, PAPER, right)
	var actions := HBoxContainer.new()
	right.add_child(actions)
	aim_button = button("Ручной", actions, game.toggle_aim)
	button("||", actions, func(): game.set_pause(true)).tooltip_text = "Пауза"
	var quest := stack_at(status, Control.PRESET_BOTTOM_LEFT, Vector4(14, -67, 306, -14))
	var quest_stack := quest.get_child(0) as VBoxContainer
	label("ЗАДАНИЕ ДНЯ", 11, AMBER, quest_stack)
	quest_label = label("", 13, PAPER, quest_stack)
	var action_stack := stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-158, -63, 158, -14))
	var shortcut_row := HBoxContainer.new()
	shortcut_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_stack.get_child(0).add_child(shortcut_row)
	button("Стройка" if has_touch else "Стройка   B", shortcut_row, func(): game.set_build_mode(not game.build_mode))
	night_button = button("Начать ночь" if has_touch else "Начать ночь   N", shortcut_row, game.start_night)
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
	palette.hide()
	building_info = stack_at(status, Control.PRESET_CENTER_BOTTOM, Vector4(-170, -113, 170, -67))
	building_label = label("", 13, PAPER, building_info.get_child(0), true)
	building_info.hide()
	signal_panel = stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-169, 129, 169, 0))
	var messages := signal_panel.get_child(0) as VBoxContainer
	signal_title = label("", 26, AMBER, messages, true)
	signal_subtitle = label("", 14, PAPER, messages, true)
	signal_panel.hide()
	notice_panel = stack_at(status, Control.PRESET_CENTER_TOP, Vector4(-215, 220, 215, 0))
	toast_label = label("", 15, PAPER, notice_panel.get_child(0), true)
	notice_panel.hide()
	stick.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	status.add_child(stick)
	stick.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	set_offsets(stick, Vector4(14, -127, 132, -9))
	stick.mouse_filter = Control.MOUSE_FILTER_STOP
	stick.direction_changed.connect(func(value: Vector2): touch_move = value)
	touch_controls = stack_at(status, Control.PRESET_BOTTOM_RIGHT, Vector4(-151, -185, -14, -11))
	var mobile := touch_controls.get_child(0) as VBoxContainer
	fire_button = button("Огонь", mobile, func(): pass)
	fire_button.button_down.connect(begin_touch_fire)
	fire_button.button_up.connect(func(): touch_fire = false)
	fire_button.touch_pressed.connect(begin_touch_fire)
	fire_button.touch_released.connect(func(): touch_fire = false)
	button("Перезарядить", mobile, game.start_reload)
	button("Прыжок", mobile, game.jump)
	button("Ремонт / ур.", mobile, game.interact_nearby)
	stick.visible = has_touch
	touch_controls.visible = has_touch

func begin_touch_fire() -> void:
	if game.build_mode:
		game.try_build()
	else:
		touch_fire = true

func make_overlay() -> void:
	overlay.color = Color(0.05, 0.075, 0.068, 0.43)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(overlay)

func show_menu(mode: String) -> void:
	menu_mode = mode
	status.hide()
	overlay.show()
	for old in overlay.get_children():
		overlay.remove_child(old)
		old.queue_free()
	var section := PanelContainer.new()
	section.add_theme_stylebox_override("panel", plate(MENU_INK, LINE, 21))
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
	label("CAMP Z   /   LAST NIGHT" if running or result else "ЛЕСНОЙ ЛАГЕРЬ   /   ПОСЛЕДНЯЯ НОЧЬ", 13, AMBER, content)
	var title := "Пауза" if running else ("Итоги забега" if result else "CAMP Z")
	var heading := label(title, 52 if mode == "start" else 44, AMBER, content)
	heading.add_theme_color_override("font_shadow_color", Color("#703941"))
	heading.add_theme_constant_override("shadow_offset_y", 3)
	if result:
		label("Лагерь разрушен" if game.camp_hp <= 0 else "Герой погиб", 19, AMBER, content)
		var summary := "%d ночей   /   %d очков   /   %d убито" % [game.night - 1, game.score, game.kills]
		label(summary, 16, PAPER, content)
		label("Уровень базы %d   ·   Бойцов в отряде %d" % [game.base_level, game.squad.fighters.size()], 14, MUTED, content)
		label("Построено %d   ·   Починено %d   ·   Улучшено %d" % [game.built, game.repaired, game.upgraded], 14, MUTED, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	elif running:
		label("Волна %02d   ·   Золото %d   ·   HP лагеря %d" % [game.night, game.gold, ceili(game.camp_hp)], 16, MUTED, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		label("Улучшай базу, собирай отряд и держи оборону ночью.", 17, MUTED, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if running:
		button("Продолжить", content, func(): game.set_pause(false), true)
	elif Rules.HEROES.size() == 1:
		var only: Dictionary = Rules.HEROES[game.hero_id]
		label("%s   ·   %d HP   ·   %d золота   ·   пистолет" % [only.title, only.hp, only.gold], 15, PAPER, content)
	else:
		var heroes := GridContainer.new()
		heroes.columns = 2
		heroes.add_theme_constant_override("h_separation", 6)
		heroes.add_theme_constant_override("v_separation", 6)
		content.add_child(heroes)
		var group := ButtonGroup.new()
		for id in Rules.HEROES:
			var entry: Dictionary = Rules.HEROES[id]
			var hero := button("%s\n%d HP  ·  %d золота" % [entry.title, entry.hp, entry.gold], heroes, game.choose_hero.bind(id))
			hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hero.custom_minimum_size.y = 53
			hero.toggle_mode = true
			hero.button_group = group
			hero.set_pressed_no_signal(game.hero_id == id)
	button("Новый забег" if running or result else "Начать игру", content, game.start_game, not running)
	var options := HFlowContainer.new()
	content.add_child(options)
	var aim := button("Автоогонь: %s" % ("вкл" if game.auto_aim else "выкл"), options, func(): pass)
	var audio := button("Звук: %s" % ("вкл" if game.sound_on else "выкл"), options, func(): pass)
	aim.pressed.connect(func():
		game.toggle_aim()
		aim.text = "Автоогонь: %s" % ("вкл" if game.auto_aim else "выкл"))
	audio.pressed.connect(func():
		game.toggle_sound()
		audio.text = "Звук: %s" % ("вкл" if game.sound_on else "выкл"))
	button("Полный экран", options, func():
		var window := get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN)
	if not running:
		var best := int(game.settings.get_value("records", "nights", 0))
		var points := int(game.settings.get_value("records", "score", 0))
		label("Рекорд   %d ночей   /   %d очков" % [best, points], 13, AMBER, content)
		var controls := "Стик — движение · свайп по сцене — обзор" if has_touch else "WASD — движение  ·  Мышь — обзор  ·  Shift — бег  ·  Пробел — прыжок\nЛКМ — огонь  ·  ПКМ — прицел  ·  E — ремонт  ·  F — база  ·  B — стройка  ·  N — ночь"
		label(controls, 13, MUTED, content).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func hide_menu() -> void:
	overlay.hide()
	status.show()
	refresh()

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
	weapon_label.text = "Перезарядка…" if game.reload_time > 0 else "%s   %d/%d" % [spec.title, game.ammo, spec.size]
	aim_button.text = "Авто" if game.auto_aim else "Ручной"
	night_button.disabled = not is_day
	hero_value.text = "ГЕРОЙ   %d / %d" % [ceili(game.hero_hp), int(game.hero_max_hp)]
	camp_value.text = "БАЗА %d  %d/%d" % [game.base_level, ceili(game.camp_hp), int(game.camp_max_hp)]
	squad_value.text = "ОТРЯД   %d/%d" % [game.squad.fighters.size(), Rules.SQUAD_MAX]
	var cost: int = game.base_upgrade_cost()
	var base_key := "" if has_touch else "F "
	base_button.text = "%sБаза +1 · %d" % [base_key, cost] if cost > 0 else "Макс. уровень"
	base_button.disabled = cost == 0
	base_button.tooltip_text = "Улучшение базы и найм бойца у костра"
	armor_value.text = "БРОНЯ   %d / 100" % ceili(game.armor)
	health.value = game.hero_hp / game.hero_max_hp * 100
	camp.value = game.camp_hp / game.camp_max_hp * 100
	armor.value = game.armor
	if not game.quest.is_empty():
		var goal: Dictionary = game.quest
		var title: String = goal.title
		quest_label.text = "✓  %s" % title if game.quest_progress >= int(goal.count) else "%s   %d/%d   +%d" % [title, game.quest_progress, goal.count, goal.reward]
	palette.visible = game.build_mode
	fire_button.text = "Поставить" if game.build_mode else "Огонь"
	status.get_child(3).visible = not (game.build_mode and (root.size.x < 760 or has_touch))
	var target = game.nearby_building() if not game.build_mode and not has_touch else null
	building_info.visible = target != null
	if target != null:
		building_label.text = "%s  ·  ур. %d  ·  %d HP   /   %s" % [Rules.BUILDINGS[target.kind].title, target.level, ceili(target.hp), "E ремонт" if target.hp < target.max_hp else "E улучшить"]
	for id in Rules.BUILDINGS:
		palette_buttons[id].set_pressed_no_signal(game.build_kind == id)
	for id in Rules.WEAPONS:
		if palette_buttons.has(id):
			var item: Dictionary = Rules.WEAPONS[id]
			palette_buttons[id].text = "%d  %s%s" % [(6 + Rules.WEAPONS.keys().find(id)) % 10, item.title, "" if game.weapons.has(id) else " · %d" % item.cost]
	radar.queue_redraw()
	reticle.queue_redraw()

func scale_for_touch() -> void:
	var window := get_window()
	var target := Vector2i(430, 720) if window.size.x < window.size.y else Vector2i(850, 465)
	if window.content_scale_size != target:
		window.content_scale_size = target

func adapt_layout() -> void:
	var narrow := root.size.x < 760
	var portrait := root.size.x < 550
	radar.visible = not has_touch and not narrow
	var vital := status.get_child(0) as PanelContainer
	var clock := status.get_child(1) as PanelContainer
	var bag := status.get_child(2) as PanelContainer
	set_offsets(vital, Vector4(9, 9, 147, 0) if narrow else Vector4(14, 12, 222, 0))
	set_offsets(clock, Vector4(-59, 9, 59, 0) if narrow else Vector4(-87, 12, 87, 0))
	set_offsets(bag, Vector4(-137, 9, -9, 0) if narrow else Vector4(-189, 12, -14, 0))
	if portrait:
		set_offsets(clock, Vector4(-66, 114, 66, 0))
	var quest_panel := status.get_child(3) as PanelContainer
	set_offsets(quest_panel, Vector4(9, -185, 283, -127) if narrow or has_touch else Vector4(14, -67, 306, -14))
	var action_panel := status.get_child(4) as PanelContainer
	set_offsets(action_panel, Vector4(-128, -59, 128, -10))
	var grid := palette.get_child(0).get_child(0) as GridContainer
	grid.columns = 2 if narrow else 4
	set_offsets(palette, Vector4(-131, -268, 131, -111) if narrow else Vector4(-322, -178, 322, -70))
	set_offsets(signal_panel, Vector4(-169, 129, 169, 0))
	set_offsets(notice_panel, Vector4(-215, 220, 215, 0))
	if has_touch and portrait:
		set_offsets(action_panel, Vector4(-128, -242, 128, -193))
		set_offsets(quest_panel, Vector4(9, -302, 283, -244))
		set_offsets(palette, Vector4(-131, -419, 131, -244))
		set_offsets(signal_panel, Vector4(-162, 225, 162, 0))
		set_offsets(notice_panel, Vector4(-200, 312, 200, 0))
	if overlay.visible and overlay.get_child_count() > 0:
		layout_menu(overlay.get_child(0) as Control)

func layout_menu(section: Control) -> void:
	var width := minf(550, root.size.x - 24)
	var height := minf(524, root.size.y - 20)
	if menu_mode == "start" and root.size.x >= 980:
		section.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
		set_offsets(section, Vector4(42, -height / 2, width + 42, height / 2))
	else:
		section.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		set_offsets(section, Vector4(-width / 2, -height / 2, width / 2, height / 2))

func reset_touch() -> void:
	stick.reset()
	touch_fire = false
	fire_button.finger = -1

func announce(title: String, subtitle: String) -> void:
	signal_title.text = title
	signal_subtitle.text = subtitle
	signal_time = 2.5
	signal_panel.show()

func notice(message: String) -> void:
	toast_label.text = message
	toast_time = 2.2
	notice_panel.show()

func _process(delta: float) -> void:
	if signal_time > 0:
		signal_time = maxf(0, signal_time - delta)
		if signal_time == 0:
			signal_panel.hide()
	if toast_time > 0:
		toast_time = maxf(0, toast_time - delta)
		if toast_time == 0:
			notice_panel.hide()

func button(title: String, parent: Control, action: Callable, primary := false) -> TapButton:
	var widget := TapButton.new()
	widget.text = title
	widget.custom_minimum_size.y = 36
	widget.focus_mode = Control.FOCUS_NONE
	widget.pressed.connect(action)
	if primary:
		widget.custom_minimum_size.y = 48
		widget.add_theme_color_override("font_color", INK)
		widget.add_theme_color_override("font_hover_color", INK)
		widget.add_theme_color_override("font_pressed_color", INK)
		widget.add_theme_stylebox_override("normal", plate(AMBER, AMBER, 12))
		widget.add_theme_stylebox_override("hover", plate(Color("#ffdfa1"), AMBER, 12))
		widget.add_theme_stylebox_override("pressed", plate(Color("#efa95c"), AMBER, 12))
	parent.add_child(widget)
	return widget

func label(title: String, size: int, tint: Color, parent: Control, centered := false) -> Label:
	var widget := Label.new()
	widget.text = title
	widget.add_theme_font_size_override("font_size", size)
	widget.add_theme_color_override("font_color", tint)
	widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if centered:
		widget.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(widget)
	return widget

func meter(parent: Control, color: Color) -> ProgressBar:
	var widget := ProgressBar.new()
	widget.show_percentage = false
	widget.custom_minimum_size.y = 5
	widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	widget.add_theme_stylebox_override("background", plate(Color("#354766"), Color.TRANSPARENT, 0))
	widget.add_theme_stylebox_override("fill", plate(color, Color.TRANSPARENT, 0))
	parent.add_child(widget)
	return widget

func stack_at(parent: Control, anchor: Control.LayoutPreset, offsets: Vector4) -> PanelContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	panel.set_anchors_and_offsets_preset(anchor)
	set_offsets(panel, offsets)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", plate(PANEL_INK, LINE, 8))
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

static func plate(color: Color, border: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(0 if border.a == 0 else 1)
	style.set_corner_radius_all(13 if margin > 0 else 4)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin
	style.content_margin_bottom = margin
	return style

func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 13
	theme.set_color("font_color", "Button", PAPER)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", AMBER)
	theme.set_color("font_disabled_color", "Button", Color("#8d9db3"))
	theme.set_stylebox("normal", "Button", plate(Color("#304966"), LINE, 7))
	theme.set_stylebox("hover", "Button", plate(Color("#3d6280"), AMBER, 7))
	theme.set_stylebox("pressed", "Button", plate(Color("#70535e"), AMBER, 7))
	theme.set_stylebox("disabled", "Button", plate(Color("#26364e"), Color("#4c607c"), 7))
	theme.set_stylebox("focus", "Button", plate(Color.TRANSPARENT, AMBER, 1))
	return theme
