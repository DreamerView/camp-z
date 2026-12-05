## The first screen of the game (boot.tscn, the main scene). It needs nothing of the game at first: on the web it
## is in the small index.pck and shows as soon as the engine is up, as a still picture of the camp under the menu
## card, while the rest comes in behind it (ContentPack, in this order):
##   1. menu.pck (the first camp, the heroes, the pistol, the forest): the game scene (main.tscn) is built behind
##      the card and the picture fades into the live camp with the chosen hero (Game.behind_menu);
##   2. content.pck (zombies, rifles, the squad, camp levels 2-4): the game loads and draws the run's models
##      (Game.content_arrived).
## The card shows how far loading has got. "Начать игру" goes straight into the run when everything is loaded;
## otherwise the dark LoadingScreen says "подождите" with the share and the run starts by itself at the end.
## Options and the hero go to the same save file as the game's. A repeat visit has the packs in the browser.
extends Node

const HudScript = preload("res://scripts/hud.gd")
const Rules = preload("res://scripts/rules.gd")
const GAME_SCENE := "res://main.tscn"
const SAVE_PATH := "user://camp_z.cfg"
const BACKGROUND := "res://assets/ui/menu_background.jpg"
## Loading shares: the downloads (both packs, by bytes), building the game scene, then loading the run's models.
const DOWNLOAD_SHARE := 0.75
const BUILD_SHARE := 0.05
## The picture stays until the live camp has drawn a few frames, then fades out.
const REVEAL_FRAMES := 8
const REVEAL_TIME := 0.8

var settings := ConfigFile.new()
var content := ContentPack.new()
var loading := LoadingScreen.new()
var layer := CanvasLayer.new()
var root := Control.new()
var card: PanelContainer
var picture: TextureRect
var meter: ProgressBar
var meter_label: Label
var reveal_in := -1            # frames until the picture starts to fade (-1: not yet)
var game: Node = null
var building := false          # the game scene is about to be built (next frames)
var waiting := false           # "Начать игру" pressed, loading screen up
var touch := false
var bold := FontVariation.new()

func _ready() -> void:
	settings.load(SAVE_PATH)
	touch = DisplayServer.is_touchscreen_available()
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.85
	bold.spacing_glyph = 1
	content.name = "ContentPack"
	add_child(content)
	layer.layer = 20               # over the game's HUD (10), under the loading screen (50)
	add_child(layer)
	loading.name = "LoadingScreen"
	add_child(loading)
	build_menu()
	content.pack_mounted.connect(on_pack_mounted)
	if content.has("menu"):
		build_game_soon()
	if OS.get_cmdline_user_args().has("--probe-start"):     # build/probe-packs.py: press "Начать игру" at once
		probe_start()

# ---------------------------------------------------------------- loading behind the menu

func on_pack_mounted(pack: String) -> void:
	if pack == "menu" and game == null and not building:
		build_game_soon()
	elif pack == "content" and game != null:
		game.content_arrived()

## Let the menu (or the loading screen) draw first: building the game takes a long frame.
func build_game_soon() -> void:
	building = true
	for i in 2:
		await get_tree().process_frame
	build_game()

func build_game() -> void:
	game = (load(GAME_SCENE) as PackedScene).instantiate()
	game.behind_menu = true
	game.content_ready = content.has("content")
	add_child(game)
	move_child(game, 0)
	building = false
	reveal_in = REVEAL_FRAMES
	if waiting:
		game.request_start()

## Everything a run needs is downloaded, built and loaded.
func ready_to_play() -> bool:
	return game != null and game.loaded()

## The whole way to ready_to_play(), 0..1; it only grows.
func loading_progress() -> float:
	if ready_to_play():
		return 1.0
	var share := DOWNLOAD_SHARE * content.progress()
	if game != null:
		share += BUILD_SHARE
		if game.content_ready:
			share += (1.0 - DOWNLOAD_SHARE - BUILD_SHARE) * game.stream_progress()
	return minf(share, 0.99)

func loading_text() -> String:
	if not content.has("menu"):
		return "Скачиваем лагерь…"
	if game == null:
		return "Строим лагерь…"
	if not content.has("content"):
		return "Скачиваем зомби, оружие и отряд…"
	if game.stream_progress() < 0.45:
		return "Будим зомби…"
	return "Готовим лагерь к ночи…"

func start() -> void:
	if waiting:
		return
	if ready_to_play():
		game.request_start()
		enter_run()
		return
	waiting = true
	loading.open()
	loading.report(loading_progress(), loading_text())
	if game != null:
		game.request_start()

func _process(delta: float) -> void:
	show_progress()
	reveal(delta)
	if not waiting:
		return
	loading.report(loading_progress(), loading_text())
	if game != null and game.active:
		waiting = false
		loading.close()
		enter_run()

## The loading line under "Начать игру".
func show_progress() -> void:
	if ready_to_play():
		if meter.visible:
			meter.hide()
			meter_label.text = "Игра загружена"
			meter_label.add_theme_color_override("font_color", HudScript.MOSS)
		return
	meter.value = maxf(meter.value, loading_progress())
	meter_label.text = "Загрузка игры  ·  %d%%" % int(meter.value * 100.0)

## Once the live camp has drawn a few frames, the picture fades out and the camp is the menu's background.
func reveal(delta: float) -> void:
	if reveal_in < 0 or not is_instance_valid(picture):
		return
	if reveal_in > 0:
		reveal_in -= 1
		return
	picture.modulate.a -= delta / REVEAL_TIME
	if picture.modulate.a <= 0.0:
		picture.queue_free()
		reveal_in = -1

## The run is on: the menu is not needed any more (the game has its own pause and result menus).
func enter_run() -> void:
	layer.queue_free()
	set_process(false)

func probe_start() -> void:
	var began := Time.get_ticks_msec()
	print("PROBE menu up, packs pending: %s, game built: %s" % [content.pending(), game != null])
	await get_tree().process_frame
	start()
	while game == null or not game.active:
		await get_tree().process_frame
	print("PROBE run started after %d ms, streamed: %s, enemies' clips: %s" % [Time.get_ticks_msec() - began, game.streamed(), game.zombie_library != null])
	game.spawn_enemy()
	for i in 30:
		await get_tree().process_frame
	print("PROBE zombie on the field: %s, camp level 2: %s" % [not game.enemies.is_empty() and game.enemies[0].node != null, ResourceLoader.exists(game.camp_config.spec(2).scene)])
	get_tree().quit()

# ---------------------------------------------------------------- options (same keys as Game.save_options)

func hero_id() -> String:
	var id := str(settings.get_value("options", "hero", "engineer"))
	return id if Rules.HEROES.has(id) else str(Rules.HEROES.keys()[0])

func auto_aim() -> bool:
	return game.auto_aim if game != null else bool(settings.get_value("options", "auto_aim", touch))

func sound_on() -> bool:
	return game.sound_on if game != null else bool(settings.get_value("options", "sound", true))

func choose_hero(id: String) -> void:
	settings.set_value("options", "hero", id)
	if game != null:
		game.choose_hero(id)          # also saves
	else:
		settings.save(SAVE_PATH)

func toggle_aim() -> bool:
	if game != null:
		game.toggle_aim()
	else:
		settings.set_value("options", "auto_aim", not auto_aim())
		settings.save(SAVE_PATH)
	return auto_aim()

func toggle_sound() -> bool:
	if game != null:
		game.toggle_sound()
	else:
		settings.set_value("options", "sound", not sound_on())
		settings.save(SAVE_PATH)
	return sound_on()

# ---------------------------------------------------------------- the menu

func build_menu() -> void:
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = make_theme()
	layer.add_child(root)
	picture = TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.texture = load(BACKGROUND)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(picture)
	var shade := TextureRect.new()            # darker on the card's side, the camp stays clear on the right
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	var ramp := GradientTexture2D.new()
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color(0.07, 0.05, 0.03, 0.78), Color(0.07, 0.05, 0.03, 0.25), Color(0.07, 0.05, 0.03, 0.0)])
	ramp.gradient = gradient
	shade.texture = ramp
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)

	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", HudScript.plate(HudScript.MENU_CHAR, HudScript.LINE, 22, 6))
	root.add_child(card)
	var content_box := VBoxContainer.new()
	content_box.add_theme_constant_override("separation", 10)
	card.add_child(content_box)
	var top := HBoxContainer.new()
	content_box.add_child(top)
	label("ЛЕСНОЙ ЛАГЕРЬ  ·  ПОСЛЕДНЯЯ НОЧЬ", 12, HudScript.KHAKI, top, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 12, HudScript.EMBER, top, true)
	var heading := label("CAMP Z", 54, HudScript.EMBER, content_box, true)
	heading.add_theme_color_override("font_shadow_color", Color("#3a1d0c"))
	heading.add_theme_constant_override("shadow_offset_y", 4)
	heading.add_theme_constant_override("shadow_offset_x", 0)
	var line := ColorRect.new()
	line.color = Color(HudScript.LINE, 0.8)
	line.custom_minimum_size.y = 2
	content_box.add_child(line)
	label("Улучшай лагерь, собирай отряд и держи оборону до рассвета.", 17, HudScript.KHAKI, content_box).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var heroes := GridContainer.new()
	heroes.columns = 3 if touch else 2
	heroes.add_theme_constant_override("h_separation", 6)
	heroes.add_theme_constant_override("v_separation", 6)
	content_box.add_child(heroes)
	var group := ButtonGroup.new()
	for id in Rules.HEROES:
		var entry: Dictionary = Rules.HEROES[id]
		var hero := button("%s\n%d HP  ·  %d золота" % [entry.title, entry.hp, entry.gold], heroes, choose_hero.bind(id))
		hero.name = "Hero_" + id
		hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hero.custom_minimum_size.y = 60 if touch else 53
		hero.toggle_mode = true
		hero.button_group = group
		hero.set_pressed_no_signal(hero_id() == id)
	var go := button("Начать игру", content_box, start, true)
	go.name = "Start"
	go.custom_minimum_size.y = 58 if touch else 48
	var progress_row := VBoxContainer.new()
	progress_row.add_theme_constant_override("separation", 4)
	content_box.add_child(progress_row)
	meter_label = label("Загрузка игры  ·  0%", 12, HudScript.KHAKI, progress_row, true)
	meter = ProgressBar.new()
	meter.name = "Loading"
	meter.show_percentage = false
	meter.max_value = 1.0
	meter.step = 0.0
	meter.custom_minimum_size.y = 6
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.add_theme_stylebox_override("background", HudScript.plate(Color(0.03, 0.02, 0.01, 0.75), Color.TRANSPARENT, 0, 3))
	meter.add_theme_stylebox_override("fill", HudScript.plate(HudScript.EMBER, Color.TRANSPARENT, 0, 3))
	progress_row.add_child(meter)
	var options := HFlowContainer.new()
	options.add_theme_constant_override("h_separation", 6)
	options.add_theme_constant_override("v_separation", 6)
	content_box.add_child(options)
	var aim := button("Автоогонь: %s" % ("вкл" if auto_aim() else "выкл"), options, func(): pass)
	aim.pressed.connect(func(): aim.text = "Автоогонь: %s" % ("вкл" if toggle_aim() else "выкл"))
	var audio := button("Звук: %s" % ("вкл" if sound_on() else "выкл"), options, func(): pass)
	audio.pressed.connect(func(): audio.text = "Звук: %s" % ("вкл" if toggle_sound() else "выкл"))
	button("Полный экран", options, func():
		var window := get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN)
	for option in options.get_children():
		option.custom_minimum_size.y = 46 if touch else 36
	var best := int(settings.get_value("records", "nights", 0))
	var points := int(settings.get_value("records", "score", 0))
	label("Рекорд   %d ночей  ·  %d очков" % [best, points], 13, HudScript.EMBER, content_box, true)
	var controls := "Левый палец — ходьба (до упора — бег) · правый — обзор · кнопки справа — огонь, прыжок, перезарядка, прицел · глаз — дальность камеры" if touch else "WASD — движение  ·  Shift — бег  ·  Пробел — прыжок\nМышь — обзор  ·  V — вид  ·  ЛКМ — огонь  ·  ПКМ — прицел\nE — ремонт  ·  F — лагерь  ·  B — стройка  ·  N — ночь"
	label(controls, 13, HudScript.MUTED, content_box).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.resized.connect(place_card)
	place_card()

## On the left over the darker side of the picture on wide screens, centred on narrow ones.
func place_card() -> void:
	var width := minf(600 if touch else 550, root.size.x - 24)
	var height := minf(card.get_combined_minimum_size().y, root.size.y - 20)
	if root.size.x >= (760 if touch else 980):
		card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
		HudScript.set_offsets(card, Vector4(28, -height / 2, width + 28, height / 2))
	else:
		card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		HudScript.set_offsets(card, Vector4(-width / 2, -height / 2, width / 2, height / 2))

func button(title: String, parent: Control, action: Callable, primary := false) -> Button:
	var widget := Button.new()
	widget.text = title
	widget.custom_minimum_size.y = 36
	widget.focus_mode = Control.FOCUS_NONE
	widget.pressed.connect(action)
	if primary:
		widget.add_theme_font_override("font", bold)
		widget.add_theme_font_size_override("font_size", 16)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			widget.add_theme_color_override(state, HudScript.INK)
		widget.add_theme_stylebox_override("normal", HudScript.plate(HudScript.EMBER, HudScript.EMBER_DEEP, 12, 6, 4))
		widget.add_theme_stylebox_override("hover", HudScript.plate(Color("#ffb066"), HudScript.EMBER_DEEP, 12, 6, 4))
		widget.add_theme_stylebox_override("pressed", HudScript.plate(HudScript.EMBER_DEEP, Color("#a84d1c"), 12, 6, 1))
	parent.add_child(widget)
	return widget

func label(title: String, size: int, tint: Color, parent: Control, strong := false) -> Label:
	var widget := Label.new()
	widget.text = title
	widget.add_theme_font_size_override("font_size", size)
	widget.add_theme_color_override("font_color", tint)
	widget.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	widget.add_theme_constant_override("shadow_offset_y", 1)
	if strong:
		widget.add_theme_font_override("font", bold)
	widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(widget)
	return widget

## The game's own button look (Hud.make_theme).
func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 14 if touch else 13
	theme.set_color("font_color", "Button", HudScript.PAPER)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", HudScript.INK)
	theme.set_color("font_hover_pressed_color", "Button", HudScript.INK)
	theme.set_stylebox("normal", "Button", HudScript.plate(HudScript.WOOD, HudScript.LINE, 9, 6, 4))
	theme.set_stylebox("hover", "Button", HudScript.plate(HudScript.WOOD_LIGHT, HudScript.EMBER_DEEP, 9, 6, 4))
	theme.set_stylebox("pressed", "Button", HudScript.plate(HudScript.CANVAS, HudScript.EMBER_DEEP, 9, 6, 2))
	theme.set_stylebox("hover_pressed", "Button", HudScript.plate(HudScript.CANVAS, HudScript.EMBER, 9, 6, 2))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	return theme
