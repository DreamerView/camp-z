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
##
## "Играть кооператив" opens the room panel: create a room (the server gives a code and the panel a link to send)
## or join one by code; a link with ?room=CODE joins by itself. The host's "Начать вместе" starts the run for the
## whole room through the same start() as solo (straight in, or the loading screen until everything is in).
##
## A hero with an intro story (scripts/story/story_library.gd, ADR-0022) shows it before that hero's first solo
## run; it can be skipped, is remembered per story in [story] of the save file and replays from "История" on the
## hero page. While the story covers the screen and the game is loaded, the 3D viewport is not drawn.
extends Node

const HudScript = preload("res://scripts/hud.gd")
const Style = preload("res://scripts/interface_style.gd")
const Icons = preload("res://scripts/ui_icons.gd")
const Rules = preload("res://scripts/rules.gd")
const Story = preload("res://scripts/story/story_library.gd")
const GAME_SCENE := "res://main.tscn"
const SAVE_PATH := "user://camp_z.cfg"
const BACKGROUND := "res://assets/ui/menu_background.jpg"
const MENU_SHADE := preload("res://assets/ui/menu_shade.png")
const START_TITLE := preload("res://assets/ui/start_title.png")
const HOME_LEFT := 53.0
const PREVIEWS := [
	[preload("res://assets/ui/forest_preview.webp"), "Лесной лагерь", "Выживай, строй, защищай"],
	[preload("res://assets/ui/camp_preview.webp"), "Оборона лагеря", "Укрепляй периметр"],
	[preload("res://assets/ui/day_preview.webp"), "Лес днём", "Готовься к нападению"],
	[preload("res://assets/ui/night_preview.webp"), "Последняя ночь", "Держи оборону до рассвета"],
]
## Loading shares: the downloads (both packs, by bytes), building the game scene, then loading the run's models.
const DOWNLOAD_SHARE := 0.75
const BUILD_SHARE := 0.05
## The picture stays until the live camp has drawn a few frames, then fades out.
const REVEAL_FRAMES := 8
const REVEAL_TIME := 0.8
const HERO_CLASSES := ["ranger", "doctor", "engineer", "heavy"]     # one card each; the look picks the model
const HERO_ORDER := ["ranger", "woman_ranger", "doctor", "woman_doctor", "engineer", "woman_engineer", "heavy", "woman_heavy"]
const HERO_VERTICAL_FRAME_WIDE := Vector2(55, 425)
const HERO_VERTICAL_FRAME_PORTRAIT := Vector2(224, 337)
const HERO_CARD_SCALE := 0.7
const HERO_TEXT := {
	"ranger": "Самый высокий запас здоровья среди героев.",
	"doctor": "Быстрее других героев и начинает с большим запасом денег.",
	"engineer": "Средний запас здоровья и больше стартовых денег, чем у Лесника.",
	"heavy": "Больше всех здоровья, но медленнее остальных и начинает с меньшим запасом денег.",
}
const HERO_SUBTITLE := {"ranger": "Опытный выживший в лесу", "doctor": "Самый быстрый герой", "engineer": "Боец с запасом снаряжения", "heavy": "Живой щит лагеря"}

var settings := ConfigFile.new()
var content := ContentPack.new()
var loading := LoadingScreen.new()
var layer: CanvasLayer
var root: Control
var picture: TextureRect
var shade: TextureRect
var meter: ProgressBar
var meter_label: Label
var reveal_in := -1            # frames until the picture starts to fade (-1: not yet)
var game: Node = null
var building := false          # the game scene is about to be built (next frames)
var waiting := false           # "Начать игру" pressed, loading screen up
var web_loading := OS.has_feature("web")
var web_loading_tick := 0.0
var touch := false
var bold := FontVariation.new()
var coop_public_button: Button
var coop_private_button: Button
var coop_private := false        # room mode toggle (two buttons, not an OptionButton: its popup window does not open on phones)
var coop_catalog: VBoxContainer
var coop_list: ItemList
var coop_next: Button
var coop_cursor := ""
var coop_public_ids: Array[String] = []
var coop: CoopClient           # the room connection, made when the co-op panel first opens
var start_button: Button
var start_glow_panel: PanelContainer
var start_loading_label: Label
var orientation_prompt := HudScript.RotateScreen.new()
var coop_box: VBoxContainer
var coop_status: Label
var coop_entry: Control
var coop_code: LineEdit
var coop_room: VBoxContainer
var coop_title: Label
var coop_link: LineEdit
var coop_players: Label
var coop_go: Button
var coop_wait: Label
var coop_back: Button
var canvas: Control
var home: Control
var portrait_coop_link: Button
var hero_page: Control
var utility: Control
var utility_title: Label
var utility_text: Label
var utility_back: Button
var settings_options: HFlowContainer
var hero_framing := Rect2()
var previous_hero_button: Button
var next_hero_button: Button
var hero_emblem: TextureRect
var hero_title: Label
var hero_description: Label
var hero_stats: Array[Label] = []
var hero_buttons: Dictionary = {}        # class -> card
var look_buttons: Array[Button] = []     # "Мужчина", "Женщина"
var layout_slots: Dictionary = {}
var aim_option: Button
var sound_option: Button
var graphics_option: Button
var fullscreen_option: Button
var record_value: Label
var points_value: Label
var hero_subtitle: Label
var preview_picture: TextureRect
var preview_title: Label
var preview_caption: Label
var story_player: StoryPlayer   # the intro on screen, null otherwise
var story_button: Button        # "История" on the hero page
var dev_mark: CanvasLayer       # "DEV" while the dev mode is on (scripts/dev_mode.gd)

func _ready() -> void:
	DevMode.from_launch()
	settings.load(SAVE_PATH)
	dev_mark = DevMode.make_mark()
	add_child(dev_mark)
	touch = DisplayServer.is_touchscreen_available()
	Style.apply_bold(bold)
	content.name = "ContentPack"
	add_child(content)
	loading.name = "LoadingScreen"
	add_child(loading)
	var orientation_layer := CanvasLayer.new()
	orientation_layer.layer = 100
	add_child(orientation_layer)
	orientation_layer.add_child(orientation_prompt)
	orientation_prompt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_window().size_changed.connect(update_orientation)
	update_orientation()
	mount_menu(true)
	MusicManager.play_menu()
	get_window().size_changed.connect(sync_fullscreen)
	content.pack_mounted.connect(on_pack_mounted)
	if content.has("menu"):
		build_game_soon()
	if OS.get_cmdline_user_args().has("--probe-start"):     # build/probe-packs.py: press "Начать игру" at once
		probe_start()
	if OS.get_cmdline_user_args().has("--probe-detection"):
		var probe = load("res://scripts/perf/detection_probe.gd").new()
		add_child(probe)
		probe.run.call_deferred(self)
	var invited := CoopClient.code_in_page()
	var public_room := CoopClient.public_room_in_page()
	if not public_room.is_empty():
		open_coop(false)
		join_public_room(public_room)
	elif not invited.is_empty():
		open_coop(false)
		join_room(invited)

# ---------------------------------------------------------------- loading behind the menu

func on_pack_mounted(pack: String) -> void:
	MusicManager.retry()            # music files come in the packs too (tools/build_web.py)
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
	game.returned_to_menu.connect(restore_menu)
	var chosen := hero_id()
	add_child(game)
	move_child(game, 0)
	if DevMode.enabled:             # the hero picked in the dev mode before the game was up lives only here
		if game.hero_id != chosen:
			game.choose_hero(chosen, false)
		settings = game.settings
	building = false
	reveal_in = REVEAL_FRAMES
	if hero_page.visible and not waiting:
		frame_menu_hero(true)
	if coop != null and coop.in_room():
		game.join_coop(coop)
	if waiting:
		game.request_start()
	show_progress()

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
	if game.streamed():
		return "Готовим графику…"
	return "Готовим лагерь к ночи…"

func start() -> void:
	if waiting or orientation_prompt.visible or story_player != null:
		return
	if not (coop != null and coop.in_room()) and Story.pending(hero_id(), settings):
		play_story(true)
		return
	if ready_to_play():
		game.request_start()
		enter_run()
		return
	waiting = true
	if OS.has_feature("web"):
		web_loading = true
		web_loading_tick = 0.0
		JavaScriptBridge.eval("window.campZLoadingShow && window.campZLoadingShow()", true)
	else:
		loading.open()
		loading.report(loading_progress(), loading_text())
	if game != null:
		game.request_start()

func _process(delta: float) -> void:
	if web_loading:
		update_web_loading(delta)
	if story_player != null:
		get_viewport().disable_3d = ready_to_play()     # loading or warming up: the camp keeps drawing behind
	show_progress()
	reveal(delta)
	if home.visible and not orientation_prompt.visible:
		var wave := 0.5 + 0.5 * cos(Time.get_ticks_msec() * TAU / 2350.0)
		start_glow_panel.modulate.a = lerpf(0.42, 1.0, wave)
	if not waiting:
		return
	if not OS.has_feature("web"):
		loading.report(loading_progress(), loading_text())
	if game != null and game.active:
		waiting = false
		if not OS.has_feature("web"):
			loading.close()
		enter_run()

func update_web_loading(delta: float) -> void:
	if (waiting and game != null and game.active) or (not waiting and ready_to_play()):
		web_loading = false
		JavaScriptBridge.eval("window.campZLoadingDone && window.campZLoadingDone()", true)
		return
	web_loading_tick -= delta
	if web_loading_tick <= 0.0:
		web_loading_tick = 0.15
		JavaScriptBridge.eval("window.campZLoadingReport && window.campZLoadingReport(%s, %s)" %
				[loading_progress(), JSON.stringify(loading_text())], true)

func update_orientation() -> void:
	var screen := get_window().size
	orientation_prompt.visible = screen.x < screen.y

## The loading line under "Начать игру".
func show_progress() -> void:
	if not is_instance_valid(start_button):
		return
	var ready := ready_to_play()
	start_button.disabled = not ready
	start_loading_label.visible = not ready
	start_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if ready else Control.CURSOR_ARROW
	var title: TextureRect = start_button.find_child("StartTitle", true, false)
	if title != null:
		title.visible = ready
	var icon: TextureRect = start_button.find_child("StartIcon", true, false)
	if icon != null:
		icon.visible = ready
	var arrow: TextureRect = start_button.find_child("StartArrow", true, false)
	if arrow != null:
		arrow.visible = ready
	start_glow_panel.visible = ready
	meter.visible = not ready
	meter_label.visible = not ready
	if ready:
		meter_label.text = "Игра загружена"
		return
	meter.value = maxf(meter.value, loading_progress())
	start_loading_label.text = "Загрузка игры"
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
	layout_slots.clear()
	hero_buttons.clear()
	look_buttons.clear()
	hero_stats.clear()
	layer.queue_free()
	set_process(false)

func restore_menu() -> void:
	sync_dev_settings()
	mount_menu(false)
	MusicManager.play_menu()
	show_progress()
	set_process(true)

# ---------------------------------------------------------------- intro story

## The chosen hero's story over everything; for_run: the run starts when it ends or is skipped.
func play_story(for_run: bool) -> void:
	var data := Story.load_story(hero_id())
	if data.is_empty():
		return
	story_player = StoryPlayer.new()
	story_player.name = "StoryPlayer"
	content.request_story(hero_id())
	story_player.setup(data, content.story_ready.bind(hero_id()), sound_on())
	story_player.finished.connect(story_finished.bind(str(data.id), for_run))
	add_child(story_player)

func story_finished(_skipped: bool, story_id: String, for_run: bool) -> void:
	story_player = null
	get_viewport().disable_3d = false
	remember_story(story_id)
	if for_run:
		start()
	else:
		MusicManager.play_menu()

# ---------------------------------------------------------------- dev mode (scripts/dev_mode.gd)

## Options and the story marks go to the save file, never in the dev mode.
func save_settings() -> void:
	if not DevMode.enabled:
		settings.save(SAVE_PATH)

## The menu reads what the game reads: in the dev mode the game's in-memory settings, otherwise the file.
func sync_dev_settings() -> void:
	if DevMode.enabled and game != null:
		settings = game.settings
	else:
		settings = ConfigFile.new()
		settings.load(SAVE_PATH)

## Ctrl+Shift+D on the start menu: the dev mode on or off. Off brings back the saved options.
func toggle_dev() -> void:
	var on := not DevMode.enabled
	if game != null:
		if game.active:
			return
		game.set_dev_mode(on)
	DevMode.enabled = on
	sync_dev_settings()
	dev_mark.visible = on
	print("Camp Z: dev mode %s" % ("on" if on else "off"))
	if is_instance_valid(layer):
		if home.visible:
			show_home()
		elif hero_page.visible:
			update_hero_page()

## Seen (or skipped) once: not shown before the next run. The game's own copy of the save file is written too,
## or its next save_options would drop the mark.
func remember_story(story_id: String) -> void:
	Story.mark_watched(settings, story_id)
	if game != null:
		Story.mark_watched(game.settings, story_id)
		game.save_profile()
	else:
		save_settings()

func replay_story() -> void:
	if story_player == null and not waiting:
		play_story(false)

func probe_start() -> void:
	var began := Time.get_ticks_msec()
	print("PROBE menu up, packs pending: %s, game built: %s" % [content.pending(), game != null])
	while not ready_to_play():
		await get_tree().process_frame
	if game.camp_level() == null:
		push_error("PROBE missing shelter after mounting the required packs")
		get_tree().quit(1)
		return
	game.request_start()
	while not game.active:
		await get_tree().process_frame
	print("PROBE run started after %d ms, streamed: %s" % [Time.get_ticks_msec() - began, game.streamed()])
	game.spawn_enemy()
	for i in 30:
		await get_tree().process_frame
	print("PROBE zombie on the field: %s, waiting recruits: %d" % [not game.enemies.is_empty() and game.enemies[0].node != null, game.squad.waiting.size()])
	get_tree().quit()

# ---------------------------------------------------------------- options (same keys as Game.save_options)

func hero_id() -> String:
	var id := str(settings.get_value("options", "hero", "engineer"))
	return id if Rules.heroes().has(id) else str(Rules.heroes().keys()[0])

func auto_aim() -> bool:
	return game.auto_aim if game != null else bool(settings.get_value("options", "auto_aim", touch))

func sound_on() -> bool:
	return game.sound_on if game != null else bool(settings.get_value("options", "sound", true))

func choose_hero(id: String) -> void:
	if not Rules.heroes().has(id) or id == hero_id():
		return
	settings.set_value("options", "hero", id)
	if coop != null and coop.in_room():
		coop.set_hero(id)
	if game != null:
		game.choose_hero(id)          # also saves
	else:
		save_settings()
	update_hero_page()

func toggle_aim() -> bool:
	if game != null:
		game.toggle_aim()
	else:
		settings.set_value("options", "auto_aim", not auto_aim())
		save_settings()
	return auto_aim()

## Graphics level in the menu: the game's Quality once it is up, the saved choice before that.
func quality_title() -> String:
	if game != null:
		return game.quality.title()
	var choice := str(settings.get_value("options", "quality", "auto"))
	return Quality.TITLES.auto if choice == "auto" or not Quality.CHOICES.has(choice) else str(Quality.TITLES[choice]).capitalize()

func cycle_quality() -> String:
	if game != null:
		return game.cycle_quality()
	var choice := str(settings.get_value("options", "quality", "auto"))
	settings.set_value("options", "quality", Quality.CHOICES[(maxi(0, Quality.CHOICES.find(choice)) + 1) % Quality.CHOICES.size()])
	save_settings()
	return quality_title()

func toggle_sound() -> bool:
	if game != null:
		game.toggle_sound()
	else:
		settings.set_value("options", "sound", not sound_on())
		save_settings()
		MusicManager.set_muted(not sound_on())
	return sound_on()

# ---------------------------------------------------------------- the menu

func mount_menu(with_picture: bool) -> void:
	layer = CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = make_theme()
	layer.add_child(root)
	picture = null
	if with_picture:
		picture = Style.graphic(root, load(BACKGROUND))
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	shade = Style.graphic(root, MENU_SHADE)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.stretch_mode = TextureRect.STRETCH_SCALE

	canvas = Control.new()
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(canvas)
	home = page()
	hero_page = page()
	utility = page()
	build_home()
	build_hero_page()
	build_utility()
	var tag := panel_box(canvas, Style.panel(Color("#101214df"), Style.EDGE, 2, 16))
	label("v" + HudScript.game_version(), 14, Style.ORANGE, tag, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place(tag, Rect2(959, 21, 77, 31), Rect2(433, 20, 106, 32))
	var divider := ColorRect.new()
	divider.color = Color("#b0b2b5bc")
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_page.add_child(divider)
	place(divider, Rect2(1047, 27, 1, 19), Rect2())
	root.resized.connect(place_card)
	place_card()
	show_home()

func page() -> Control:
	var view := Control.new()
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return view

func build_home() -> void:
	var small_logo := Style.graphic(home, Style.WORDMARK)
	place(small_logo, Rect2(24, 10, 177, 43), Rect2(20, 17, 174, 42))
	var navigation := panel_box(home, Style.panel(Color("#15110eeb"), Style.EDGE, 0, 14))
	navigation.set_meta("content_width", true)
	var nav_items := HFlowContainer.new()
	nav_items.add_theme_constant_override("h_separation", 0)
	nav_items.add_theme_constant_override("v_separation", 0)
	navigation.add_child(nav_items)
	var main_link := nav_button(nav_items, "Главное меню", "home", show_home, Style.ORANGE)
	var selected := Style.panel(Color("#60330ce5"), Style.ORANGE)
	selected.content_margin_left = 4
	selected.content_margin_right = 4
	main_link.add_theme_stylebox_override("normal", selected)
	nav_button(nav_items, "Снаряжение", "shop", show_equipment)
	nav_button(nav_items, "Обучение", "book", show_controls)
	nav_button(nav_items, "Настройки", "settings", show_settings)
	nav_button(nav_items, "Об игре", "info", show_about)
	var nav_width := 0.0
	for item: Button in nav_items.get_children():
		nav_width += item.get_combined_minimum_size().x
	portrait_coop_link = nav_button(nav_items, "Кооператив", "squad", open_coop)
	portrait_coop_link.hide()
	place(navigation, Rect2(HOME_LEFT, 489, nav_width + 1.0, 44), Rect2(20, 435, 468, 88))
	var coop_button := round_link(home, "Кооператив", "person", open_coop)
	coop_button.name = "Coop"
	place(coop_button, Rect2(1046, 16, 41, 41), Rect2())
	place(round_link(home, "Настройки", "settings", show_settings), Rect2(1093, 16, 41, 41), Rect2())
	if not OS.has_feature("web"):
		place(nav_button(home, "Выход", "exit", func(): get_tree().quit()), Rect2(44, 572, 110, 44), Rect2(20, 700, 150, 46))
	var subtitle := label("ЛЕСНОЙ ЛАГЕРЬ    ·    ПОСЛЕДНЯЯ НОЧЬ", 13, Style.LIGHT, home)
	subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	place(subtitle, Rect2(217, 10, 445, 43), Rect2(20, 102, 372, 28))
	place(Style.graphic(home, Style.WORDMARK), Rect2(49, 145, 329, 76), Rect2(16, 153, 472, 101))
	var accent := ColorRect.new()
	accent.color = Style.ORANGE
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.add_child(accent)
	accent.rotation = 0.12
	place(accent, Rect2(59, 230, 4, 39), Rect2(20, 261, 3, 44))
	var tagline := label("Ищи бойцов в лесу у лагеря, собирай отряд\nи держи оборону до рассвета.", 17, Style.LIGHT, home)
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	place(tagline, Rect2(74, 222, 377, 55), Rect2(35, 255, 470, 54))
	start_button = button("Начать игру", home, open_heroes, true, "play")
	start_button.name = "Start"
	start_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	Style.hide_button_text(start_button)
	start_button.add_theme_constant_override("icon_max_width", 35)
	place(start_button, Rect2(HOME_LEFT, 385, 347.4 * 0.85, 68), Rect2(20, 345, 468 * 0.85, 65))
	var start_glow := Style.panel(Color.TRANSPARENT, Color("#ff961a"), 0, 14)
	start_glow.shadow_color = Color("#ff7900bb")
	start_glow.shadow_size = 13
	start_glow.shadow_offset = Vector2.ZERO
	start_glow_panel = panel_box(start_button, start_glow)
	start_glow_panel.show_behind_parent = true
	start_glow_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var start_title := Style.graphic(start_button, START_TITLE)
	start_title.name = "StartTitle"
	start_loading_label = label("Загрузка игры", 14, Style.LIGHT, start_button, true)
	start_loading_label.name = "StartLoading"
	start_loading_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	start_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	start_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	HudScript.set_offsets(start_title, Vector4(62, -21, 222, 21))
	var icon_margin := Style.graphic(start_button, Icons.texture("play"))
	icon_margin.name = "StartIcon"
	start_button.icon = null
	icon_margin.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	HudScript.set_offsets(icon_margin, Vector4(24, -18, 58, 18))
	var start_arrow := Style.graphic(start_button, Icons.texture("next"), Style.ORANGE)
	start_arrow.name = "StartArrow"
	start_arrow.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	HudScript.set_offsets(start_arrow, Vector4(-67, -23, -12, 23))
	var progress_row := VBoxContainer.new()
	progress_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.add_child(progress_row)
	place(progress_row, Rect2(57, 456, 377, 24), Rect2(22, 411, 516, 23))
	meter_label = label("Загрузка игры  ·  0%", 12, Style.SOFT, progress_row, true)
	meter = ProgressBar.new()
	meter.name = "Loading"
	meter.show_percentage = false
	meter.max_value = 1.0
	meter.step = 0.0
	meter.custom_minimum_size.y = 4
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.add_theme_stylebox_override("background", Style.panel(Color("#181715b0"), Color.TRANSPARENT, 0, 3))
	meter.add_theme_stylebox_override("fill", Style.panel(Style.ORANGE, Color.TRANSPARENT, 0, 3))
	progress_row.add_child(meter)
	show_progress()
	var records := panel_box(home, Style.panel(Color("#171614ee"), Color("#bf852b"), 0, 14))
	place(records, Rect2(830, 448, 303, 88), Rect2(20, 574, 520, 104))
	var backdrop := GradientTexture2D.new()
	backdrop.fill = GradientTexture2D.FILL_RADIAL
	backdrop.fill_from = Vector2(0.5, 1.0)
	backdrop.fill_to = Vector2(0.98, 0.52)
	backdrop.gradient = Gradient.new()
	backdrop.gradient.colors = PackedColorArray([Color("#da75265c"), Color("#4e2a1700")])
	var record_glow := Style.graphic(records, backdrop)
	record_glow.stretch_mode = TextureRect.STRETCH_SCALE
	var wreaths := Style.RecordDecoration.new()
	wreaths.mouse_filter = Control.MOUSE_FILTER_IGNORE
	records.add_child(wreaths)
	var record_insets := MarginContainer.new()
	record_insets.mouse_filter = Control.MOUSE_FILTER_IGNORE
	record_insets.add_theme_constant_override("margin_left", 20)
	record_insets.add_theme_constant_override("margin_right", 20)
	records.add_child(record_insets)
	var record_box := HBoxContainer.new()
	record_box.add_theme_constant_override("separation", 10)
	record_insets.add_child(record_box)
	record_value = record_metric(record_box, "trophy", "Рекорд")
	points_value = record_metric(record_box, "coin", "Очки")
	var feature := panel_box(home, Style.panel(Color("#0a0e12ee"), Style.EDGE, 0, 12))
	place(feature, Rect2(830, 124, 303, 147), Rect2())
	preview_picture = Style.graphic(home, null)
	preview_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	place(preview_picture, Rect2(833, 127, 297, 83), Rect2())
	var preview_fade := GradientTexture2D.new()
	preview_fade.height = 32
	preview_fade.width = 1
	preview_fade.fill_to = Vector2(0, 1)
	preview_fade.gradient = Gradient.new()
	preview_fade.gradient.colors = PackedColorArray([Color("#10121400"), Color("#101214")])
	var fade := Style.graphic(preview_picture, preview_fade)
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	HudScript.set_offsets(fade, Vector4(0, -32, 0, 0))
	preview_title = label("", 23, Style.ORANGE, home, true)
	place(preview_title, Rect2(852, 204, 247, 29), Rect2())
	preview_caption = label("", 14, Style.LIGHT, home)
	place(preview_caption, Rect2(852, 233, 218, 21), Rect2())
	place(round_link(home, "Начать игру", "play", open_heroes), Rect2(1080, 219, 36, 36), Rect2())
	var preview_group := ButtonGroup.new()
	for index in PREVIEWS.size():
		var dot := button("", home, show_preview.bind(index))
		dot.tooltip_text = PREVIEWS[index][1]
		dot.toggle_mode = true
		dot.button_group = preview_group
		dot.set_pressed_no_signal(index == 0)
		dot.custom_minimum_size = Vector2.ZERO
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			dot.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		var dot_mark := panel_box(dot, Style.panel(Style.ORANGE if index == 0 else Color("#85868a"), Color.TRANSPARENT, 0, 4))
		dot_mark.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		HudScript.set_offsets(dot_mark, Vector4(-3, -3, 3, 3))
		dot.toggled.connect(func(active: bool):
			dot_mark.add_theme_stylebox_override("panel", Style.panel(Style.ORANGE if active else Color("#85868a"), Color.TRANSPARENT, 0, 4)))
		place(dot, Rect2(956 + index * 12, 274, 12, 18), Rect2())
	show_preview(0)
	var updates := panel_box(home, Style.panel(Color("#101110e9"), Style.EDGE, 12))
	place(updates, Rect2(830, 304, 303, 135), Rect2())
	var update_box := VBoxContainer.new()
	updates.add_child(update_box)
	var news_heading := HBoxContainer.new()
	update_box.add_child(news_heading)
	icon_text(news_heading, "news", "Что нового?", 16, Style.LIGHT)
	var changes := button("Все обновления ›", news_heading, show_updates)
	changes.flat = true
	changes.custom_minimum_size = Vector2(93, 20)
	changes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	changes.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	changes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	changes.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	changes.add_theme_font_size_override("font_size", 11)
	update_box.add_child(HSeparator.new())
	var notes := HBoxContainer.new()
	notes.add_theme_constant_override("separation", 10)
	update_box.add_child(notes)
	var note_rule := ColorRect.new()
	note_rule.custom_minimum_size.x = 2
	note_rule.color = Style.ORANGE
	note_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notes.add_child(note_rule)
	var note := label("v%s  ·  Оборона поселения\n• Восемь обликов охраны\n• Ползуны быстрее, зомби находят входы" % HudScript.game_version(), 14, Style.LIGHT, notes)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func show_preview(index: int) -> void:
	var view: Array = PREVIEWS[index]
	preview_picture.texture = view[0]
	preview_title.text = view[1]
	preview_caption.text = view[2]

func build_hero_page() -> void:
	place(Style.graphic(hero_page, Style.WORDMARK), Rect2(25, 21, 196, 46), Rect2(20, 17, 174, 42))
	var subtitle := label("ЛЕСНОЙ ЛАГЕРЬ   ·   ПОСЛЕДНЯЯ НОЧЬ", 13, Style.LIGHT, hero_page)
	subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	place(subtitle, Rect2(242, 21, 395, 46), Rect2())
	place(round_link(hero_page, "Кооператив", "person", open_coop), Rect2(1060, 19, 42, 37), Rect2())
	place(round_link(hero_page, "Настройки", "settings", show_settings), Rect2(1101, 19, 42, 37), Rect2())
	place(button("Назад", hero_page, show_home, false, "back"), Rect2(28, 91, 86, 35), Rect2(20, 89, 117, 46))
	var edge := ColorRect.new()
	edge.color = Style.ORANGE
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.rotation = 0.14
	hero_page.add_child(edge)
	place(edge, Rect2(31, 148, 4, 38), Rect2())
	place(label("Выбор персонажа", 23, Style.LIGHT, hero_page, true), Rect2(45, 143, 350, 32), Rect2(20, 154, 512, 39))
	place(label("Выберите своего героя для выживания в мире CAMP Z", 12, Style.LIGHT, hero_page), Rect2(45, 181, 415, 21), Rect2(21, 198, 510, 24))
	previous_hero_button = hero_arrow(-1, Rect2(221, 267, 46, 46), Rect2(20, 324, 54, 52))
	next_hero_button = hero_arrow(1, Rect2(725, 267, 46, 46), Rect2(204, 324, 50, 52))
	var details := Panel.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.clip_contents = true
	details.add_theme_stylebox_override("panel", Style.panel(Color("#17130ee9"), Color("#8c7e6a"), 0, 15))
	hero_page.add_child(details)
	place(details, Rect2(831, 133, 298, 290), Rect2(269, 284, 271, 262))
	var detail_box := VBoxContainer.new()
	detail_box.add_theme_constant_override("separation", 7)
	details.add_child(detail_box)
	detail_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	HudScript.set_offsets(detail_box, Vector4(17, 17, -17, -17))
	var hero_heading := HBoxContainer.new()
	hero_heading.add_theme_constant_override("separation", 13)
	detail_box.add_child(hero_heading)
	hero_emblem = Style.graphic(hero_heading, null, Style.ORANGE)
	hero_emblem.custom_minimum_size = Vector2(43, 46)
	var title_box := VBoxContainer.new()
	hero_heading.add_child(title_box)
	hero_title = label("", 27, Style.ORANGE, title_box, true)
	hero_subtitle = label("", 12, Style.SOFT, title_box)
	detail_box.add_child(HSeparator.new())
	hero_description = label("", 14, Style.SOFT, detail_box)
	hero_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_box.add_child(HSeparator.new())
	label("Особенности", 16, Style.ORANGE, detail_box, true)
	for glyph in ["heart", "boot", "coin"]:
		hero_stats.append(icon_text(detail_box, glyph, "", 14, Style.LIGHT))
	var selection := ButtonGroup.new()
	var wide_x := 33.0
	for index in HERO_CLASSES.size():
		var id: String = HERO_CLASSES[index]
		var hero := button("", hero_page, choose_class.bind(id))
		hero.name = "Hero_" + id
		hero.toggle_mode = true
		hero.button_group = selection
		hero_buttons[id] = hero
		var selected_box := Style.panel(Color("#573016e7"), Color("#ff950e"), 8, 11)
		selected_box.set_border_width_all(2)
		selected_box.shadow_color = Color("#ff7900b5")
		selected_box.shadow_size = 8
		hero.add_theme_stylebox_override("pressed", selected_box)
		hero.add_theme_stylebox_override("hover_pressed", selected_box)
		var wide_size := Vector2(160 if index == 0 else 143, 125) * HERO_CARD_SCALE
		var portrait_size := Vector2(168, 94) * HERO_CARD_SCALE
		var portrait_x := 20.0 + index * (portrait_size.x + 8.0)
		place(hero, Rect2(Vector2(wide_x, 592.0 - wide_size.y), wide_size),
			Rect2(Vector2(portrait_x, 671.0 - portrait_size.y), portrait_size))
		wide_x += wide_size.x + 11.0
		var emblem := Style.graphic(hero, Style.hero_emblem(id), Style.ORANGE)
		emblem.name = "Emblem"
		emblem.anchor_left = 0.5
		emblem.anchor_right = 0.5
		emblem.anchor_top = 0.39
		emblem.anchor_bottom = 0.39
		HudScript.set_offsets(emblem, Vector4(-26, -26, 26, 26) * HERO_CARD_SCALE)
		var hero_name := label(Rules.heroes()[id].title, 15, Style.LIGHT, hero, true)
		hero_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hero_name.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		HudScript.set_offsets(hero_name, Vector4(4, -23, -4, -4))
		hero_name.add_theme_stylebox_override("normal", Style.panel(Color("#0c0b0ac0"), Color.TRANSPARENT, 0, 5))
		var check := panel_box(hero, Style.panel(Style.ORANGE, Color.TRANSPARENT, 2, 10))
		check.name = "Selected"
		check.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		HudScript.set_offsets(check, Vector4(-27, 5, -7, 25))
		Style.graphic(check, Icons.texture("check"), Color("#201509"))
	var looks := ButtonGroup.new()
	for index in 2:
		var look := button(["Мужчина", "Женщина"][index], hero_page, choose_look.bind(index == 1), false, "person")
		look.name = ["LookMan", "LookWoman"][index]
		look.toggle_mode = true
		look.button_group = looks
		look_buttons.append(look)
		place(look, Rect2(842 + index * 144, 444, 138, 48), Rect2(269 + index * 138, 556, 133, 42))
	story_button = button("История", hero_page, replay_story, false, "book")
	story_button.name = "Story"
	story_button.tooltip_text = "Посмотреть вступление героя"
	place(story_button, Rect2(990, 91, 134, 35), Rect2(380, 89, 160, 46))
	var play := button("Играть", hero_page, start, true, "play")
	play.name = "Play"
	play.add_theme_font_size_override("font_size", 28)
	play.add_theme_constant_override("icon_max_width", 36)
	place(play, Rect2(842, 512, 282, 77), Rect2(20, 688, 520, 62))

func hero_arrow(direction: int, wide: Rect2, portrait: Rect2) -> Button:
	var arrow := button("", hero_page, cycle_hero.bind(direction))
	arrow.tooltip_text = "Предыдущий герой" if direction < 0 else "Следующий герой"
	var glyph := Style.graphic(arrow, Icons.texture("back"), Style.LIGHT)
	glyph.flip_h = direction > 0
	glyph.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	HudScript.set_offsets(glyph, Vector4(-17, -17, 17, 17))
	place(arrow, wide.grow(9.2), portrait.grow_individual(
		portrait.size.x * 0.2, portrait.size.y * 0.2, portrait.size.x * 0.2, portrait.size.y * 0.2))
	return arrow

func build_utility() -> void:
	var panel := panel_box(utility, Style.panel(Style.SURFACE, Style.ORANGE, 21, 14))
	place(panel, Rect2(299, 108, 554, 0), Rect2(20, 170, 520, 0))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 13)
	panel.add_child(body)
	utility_title = label("", 29, Style.LIGHT, body, true)
	utility_text = label("", 16, Style.SOFT, body)
	utility_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings_options = HFlowContainer.new()
	settings_options.add_theme_constant_override("h_separation", 8)
	settings_options.add_theme_constant_override("v_separation", 8)
	body.add_child(settings_options)
	make_options(settings_options)
	build_coop_panel(body)
	utility_back = button("Назад", body, show_home, false, "back")
	utility_back.name = "PageBack"

func open_heroes() -> void:
	home.hide()
	utility.hide()
	hero_page.show()
	shade.modulate.a = 0.62
	frame_menu_hero(true)
	update_hero_page()
	hero_buttons[Rules.hero_class(hero_id())].grab_focus()

func show_home() -> void:
	utility.hide()
	if hero_page.visible:
		frame_menu_hero(false)
	hero_page.hide()
	home.show()
	shade.modulate.a = 1.0
	var nights := int(settings.get_value("records", "nights", 0))
	var suffix := "ночей"
	if nights % 100 not in range(11, 15):
		if nights % 10 == 1:
			suffix = "ночь"
		elif nights % 10 in [2, 3, 4]:
			suffix = "ночи"
	record_value.text = "%d %s" % [nights, suffix]
	points_value.text = str(settings.get_value("records", "score", 0))
	refresh_options()

func show_controls() -> void:
	show_utility("Обучение")
	utility_text.show()
	utility_text.text = "Левый палец — ходьба и бег. Правый — обзор. Рядом с бойцом нажми «Нанять»." if touch else "WASD — движение    Shift — бег    Пробел — прыжок\nМышь — обзор    ЛКМ — огонь    ПКМ — прицел\nR — перезарядка    V — камера    Esc — пауза\nE — ремонт    J — нанять бойца    B — стройка    N — ночь\nX — способность    C — её характеристики"

func show_equipment() -> void:
	show_utility("Снаряжение")
	var rows := PackedStringArray()
	for weapon in Rules.WEAPONS.values():
		rows.append("%s  ·  %s" % [weapon.title, "$%d" % weapon.cost if weapon.cost > 0 else "стартовое оружие"])
	utility_text.text = "\n".join(rows)
	utility_text.show()

func show_about() -> void:
	show_utility("Об игре")
	utility_text.text = "CAMP Z · Последняя ночь\nУкрепляй лесной лагерь, собирай отряд и переживи ночные атаки.\nВерсия %s" % HudScript.game_version()
	utility_text.show()

func show_updates() -> void:
	show_utility("Что нового?")
	utility_text.text = "v%s\nОбновлены восемь обликов охраны, хват оружия и коллизия бойцов. Зомби лучше обходят здания, а оба вида ползунов быстрее преследуют цели." % HudScript.game_version()
	utility_text.show()

func show_settings() -> void:
	show_utility("Настройки")
	settings_options.show()
	refresh_options()

func show_utility(title: String) -> void:
	home.hide()
	if hero_page.visible:
		frame_menu_hero(false)
	hero_page.hide()
	utility_title.text = title
	utility_text.hide()
	settings_options.hide()
	coop_box.hide()
	utility_back.show()
	utility.show()

## A class card keeps the look (man or woman) of the hero picked now.
func choose_class(id: String) -> void:
	choose_hero(("woman_" if Rules.heroes()[hero_id()].get("woman", false) else "") + id)

func choose_look(woman: bool) -> void:
	choose_hero(("woman_" if woman else "") + Rules.hero_class(hero_id()))

func cycle_hero(step: int) -> void:
	choose_hero(HERO_ORDER[posmod(HERO_ORDER.find(hero_id()) + step, HERO_ORDER.size())])

func update_hero_page() -> void:
	var selected := hero_id()
	var spec: Dictionary = Rules.heroes()[selected]
	hero_emblem.texture = Style.hero_emblem(selected)
	hero_title.text = spec.title
	var hero_class := Rules.hero_class(selected)
	var woman: bool = spec.get("woman", false)
	hero_subtitle.text = HERO_SUBTITLE[hero_class]
	hero_description.text = HERO_TEXT[hero_class]
	hero_stats[0].text = "Здоровье   %d HP" % spec.hp
	hero_stats[1].text = "Скорость   %.2f м/с" % spec.speed
	hero_stats[2].text = "Стартовые деньги   $%d" % spec.gold
	for id in hero_buttons:
		var hero: Button = hero_buttons[id]
		hero.set_pressed_no_signal(id == hero_class)
		hero.get_node("Selected").visible = id == hero_class
	for index in look_buttons.size():
		look_buttons[index].set_pressed_no_signal(woman == (index == 1))
	if is_instance_valid(story_button):
		story_button.modulate.a = 1.0 if Story.has_story(selected) else 0.0
		story_button.disabled = not Story.has_story(selected)

func frame_menu_hero(selecting: bool) -> void:
	if game != null and is_instance_valid(game.menu_hero):
		game.world.camera.frame_menu_hero(game.menu_hero, selecting, hero_framing)

func make_options(parent: HFlowContainer) -> void:
	var aim := button("", parent, func():
		toggle_aim()
		refresh_options())
	var audio := button("", parent, func():
		toggle_sound()
		refresh_options())
	var graphics := button("", parent, func():
		cycle_quality()
		refresh_options())
	var fullscreen := button("", parent, toggle_fullscreen)
	Style.option(aim, "Автоогонь", "aim", 126, true)
	Style.option(audio, "Звук", "sound", 106, true)
	Style.option(graphics, "Графика", "screen", 131, false)
	Style.option(fullscreen, "Полный экран", "fullscreen", 151, true)
	graphics.tooltip_text = "Выбрать качество графики"
	aim_option = aim
	sound_option = audio
	graphics_option = graphics
	fullscreen_option = fullscreen

func refresh_options() -> void:
	Style.set_option(aim_option, "Автоогонь", "вкл" if auto_aim() else "выкл", auto_aim())
	Style.set_option(sound_option, "Звук", "вкл" if sound_on() else "выкл", sound_on())
	Style.set_option(graphics_option, "Графика", quality_title())
	sync_fullscreen()

func toggle_fullscreen() -> void:
	var window := get_window()
	window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
	sync_fullscreen()

func sync_fullscreen() -> void:
	if is_instance_valid(fullscreen_option):
		Style.set_option(fullscreen_option, "Полный экран", "", get_window().mode == Window.MODE_FULLSCREEN)

func nav_button(parent: Control, title: String, kind: String, action: Callable, icon_tint := Style.LIGHT) -> Button:
	var widget := button(title, parent, action)
	widget.alignment = HORIZONTAL_ALIGNMENT_CENTER
	widget.add_theme_font_size_override("font_size", 14)
	widget.add_theme_stylebox_override("normal", Style.panel(Color.TRANSPARENT, Color.TRANSPARENT, 7))
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var shape := widget.get_theme_stylebox(state)
		shape.content_margin_left = 4
		shape.content_margin_right = 4
	Style.hide_button_text(widget)
	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	widget.add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content_row := HBoxContainer.new()
	content_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content_row.add_theme_constant_override("separation", 7)
	centre.add_child(content_row)
	Style.graphic(content_row, Icons.texture(kind), icon_tint).custom_minimum_size = Vector2(22, 22)
	label(title, 14, Style.LIGHT, content_row).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	widget.custom_minimum_size = content_row.get_combined_minimum_size() + Vector2(20, 0)
	widget.custom_minimum_size.y = 44
	return widget

func round_link(parent: Control, title: String, kind: String, action: Callable) -> Button:
	var widget := button("", parent, action)
	widget.tooltip_text = title
	widget.set_meta("fixed_size", true)
	widget.custom_minimum_size.y = 0
	var normal := Style.panel(Color("#050709dd"), Color("#818085"), 6, 19)
	widget.add_theme_stylebox_override("normal", normal)
	for state in ["hover", "pressed", "hover_pressed"]:
		var highlighted := normal.duplicate() as StyleBoxFlat
		highlighted.bg_color = widget.get_theme_stylebox(state).bg_color
		highlighted.border_color = Style.ORANGE
		widget.add_theme_stylebox_override(state, highlighted)
	var focus := Style.panel(Color.TRANSPARENT, Style.LIGHT, 6, 19)
	focus.shadow_size = 0
	widget.add_theme_stylebox_override("focus", focus)
	# Compensate for the different distribution of opaque pixels in the atlas cells.
	var optical_offset: Vector2 = {
		"person": Vector2(0.25, -1.8), "settings": Vector2(0, 0.2), "play": Vector2(1.75, 0.2)
	}[kind]
	var icon_scale := 0.9 * (0.95 if kind == "play" else 1.0)
	optical_offset *= 0.9
	var half_size := 23.0 * icon_scale * 0.5
	var glyph := Style.graphic(widget, Icons.texture(kind), Style.LIGHT)
	glyph.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	HudScript.set_offsets(glyph, Vector4(optical_offset.x - half_size, optical_offset.y - half_size,
		optical_offset.x + half_size, optical_offset.y + half_size))
	return widget

func record_metric(parent: Control, glyph: String, title: String) -> Label:
	var metric := VBoxContainer.new()
	metric.alignment = BoxContainer.ALIGNMENT_CENTER
	metric.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(metric)
	var heading := HBoxContainer.new()
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.add_theme_constant_override("separation", 6)
	metric.add_child(heading)
	Style.graphic(heading, Icons.texture(glyph), Style.ORANGE).custom_minimum_size = Vector2(26, 26)
	label(title, 13, Style.LIGHT, heading)
	var number := label("", 23, Style.ORANGE, metric, true)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return number

func icon_text(parent: Control, kind: String, title: String, font_size: int, color: Color) -> Label:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	Style.graphic(row, Icons.texture(kind), Style.ORANGE).custom_minimum_size = Vector2(23, 22)
	return label(title, font_size, color, row, true)

func panel_box(parent: Control, style: StyleBox) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func place(control: Control, wide: Rect2, portrait: Rect2) -> void:
	layout_slots[control] = [wide, portrait]


# ---------------------------------------------------------------- co-op room panel

func build_coop_panel(parent: Control) -> void:
	coop_box = VBoxContainer.new()
	coop_box.name = "CoopPanel"
	coop_box.add_theme_constant_override("separation", 8)
	coop_box.hide()
	parent.add_child(coop_box)
	coop_status = label("", 14, HudScript.KHAKI, coop_box)
	coop_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	coop_entry = VBoxContainer.new()
	coop_entry.add_theme_constant_override("separation", 6)
	coop_box.add_child(coop_entry)

	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 6)
	coop_entry.add_child(modes)
	coop_public_button = button("Публичная", modes, func(): set_coop_mode(0))
	coop_public_button.name = "RoomModePublic"
	coop_public_button.custom_minimum_size.y = 50 if touch else 42
	coop_private_button = button("Приватная", modes, func(): set_coop_mode(1))
	coop_private_button.name = "RoomModePrivate"
	coop_private_button.custom_minimum_size.y = 50 if touch else 42
	_style_mode_buttons()
	var create := button("Создать комнату", modes, create_room, true)
	create.name = "CreateRoom"
	create.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	coop_catalog = VBoxContainer.new()
	coop_catalog.add_theme_constant_override("separation", 6)
	coop_entry.add_child(coop_catalog)
	coop_list = ItemList.new()
	coop_list.name = "PublicRooms"
	coop_list.custom_minimum_size.y = 116
	coop_list.item_selected.connect(func(index: int): join_public_room(coop_public_ids[index]))
	coop_catalog.add_child(coop_list)
	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation", 6)
	coop_catalog.add_child(navigation)
	var refresh := button("Обновить список", navigation, func(): load_public_rooms())
	refresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coop_next = button("Следующие", navigation, func(): load_public_rooms(coop_cursor))
	coop_next.disabled = true

	var entry := HBoxContainer.new()
	entry.add_theme_constant_override("separation", 6)
	coop_entry.add_child(entry)
	coop_code = LineEdit.new()
	coop_code.name = "RoomCode"
	coop_code.placeholder_text = "Код или ссылка"
	coop_code.max_length = 512
	coop_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coop_code.text_submitted.connect(func(_text): join_room(coop_code.text))
	entry.add_child(coop_code)
	button("Войти", entry, func(): join_room(coop_code.text)).name = "JoinRoom"
	for child in entry.get_children():
		child.custom_minimum_size.y = 50 if touch else 42

	coop_room = VBoxContainer.new()
	coop_room.add_theme_constant_override("separation", 6)
	coop_box.add_child(coop_room)
	coop_title = label("", 20, HudScript.PAPER, coop_room, true)
	label("Отправь ссылку другу — он зайдёт в эту комнату:", 12, HudScript.MUTED, coop_room)
	var link_row := HBoxContainer.new()
	link_row.add_theme_constant_override("separation", 6)
	coop_room.add_child(link_row)
	coop_link = LineEdit.new()
	coop_link.name = "RoomLink"
	coop_link.editable = false
	coop_link.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link_row.add_child(coop_link)
	var copy := button("Копировать", link_row, copy_link)
	copy.name = "CopyLink"
	coop_players = label("", 14, HudScript.KHAKI, coop_room)
	coop_go = button("Начать вместе", coop_room, func(): coop.start_run(), true)
	coop_go.name = "StartTogether"
	coop_go.custom_minimum_size.y = 58 if touch else 48
	coop_wait = label("Ждём, пока хозяин комнаты начнёт игру…", 13, HudScript.MUTED, coop_room)
	coop_back = button("Назад", coop_box, close_coop)
	coop_back.name = "CoopBack"
	coop_back.custom_minimum_size.y = 46 if touch else 36

func ensure_coop() -> void:
	if coop != null:
		return
	coop = CoopClient.new()
	coop.name = "CoopClient"
	add_child(coop)
	coop.room_changed.connect(refresh_coop)
	coop.failed.connect(func(text: String):
		if is_instance_valid(coop_status):
			coop_status.text = text
		refresh_coop())
	coop.started.connect(start_coop)
	coop.rooms_listed.connect(show_public_rooms)

func open_coop(show_list := true) -> void:
	ensure_coop()
	show_utility("Кооператив")
	utility_back.hide()
	coop_box.show()
	var modes_visible := not CoopClient.uses_legacy()
	coop_public_button.visible = modes_visible
	coop_private_button.visible = modes_visible
	coop_catalog.visible = modes_visible and not coop_private
	coop_status.text = "Введи код или вставь ссылку."
	refresh_coop()
	if show_list and coop_catalog.visible and not coop.in_room():
		load_public_rooms()

func close_coop() -> void:
	if coop != null:
		coop.leave()
	coop_box.hide()
	show_home()

## Public (0) or private (1) room: the toggle buttons call this; a real change leaves/loads as before.
func set_coop_mode(mode: int) -> void:
	if (mode == 1) == coop_private:
		return
	coop_private = mode == 1
	_style_mode_buttons()
	_on_coop_mode_changed(mode)

## The chosen mode wears the pressed plate (Style.button's pressed colours), the other the normal plate.
func _style_mode_buttons() -> void:
	if coop_public_button == null or coop_private_button == null:
		return
	coop_public_button.add_theme_stylebox_override("normal",
		Style.panel(Color("#5c310be8") if not coop_private else Color("#171614d9"), Style.ORANGE if not coop_private else Style.EDGE))
	coop_private_button.add_theme_stylebox_override("normal",
		Style.panel(Color("#5c310be8") if coop_private else Color("#171614d9"), Style.ORANGE if coop_private else Style.EDGE))

func _on_coop_mode_changed(mode: int) -> void:
	coop_catalog.visible = mode == 0
	if mode == 0:
		load_public_rooms()
	else:
		coop.leave()
		coop_status.text = "Выбери код из шести цифр и создай комнату. Для входа введи код или вставь ссылку."

func load_public_rooms(after := "") -> void:
	coop_list.clear()
	coop_public_ids.clear()
	coop_next.disabled = true
	coop_status.text = "Загружаем публичные комнаты…"
	coop.list_public(after)

func show_public_rooms(rooms: Array, next_cursor: String) -> void:
	if not is_instance_valid(coop_catalog) or not coop_catalog.visible:
		return
	coop_list.clear()
	coop_public_ids.clear()
	for room: Dictionary in rooms:
		if not CoopClient.is_room_id(str(room.id)):
			continue
		var caption := "Комната %s  ·  %d / %d" % [str(room.id).right(6).to_upper(), room.players, room.limit]
		if room.active:
			caption += "  ·  В игре"
		var index := coop_list.add_item(caption)
		coop_list.set_item_disabled(index, room.players >= room.limit)
		coop_public_ids.append(room.id)
	coop_cursor = next_cursor
	coop_next.disabled = coop_cursor.is_empty()
	coop_status.text = "Выбери комнату из списка или введи код." if not coop_public_ids.is_empty() else "На этой странице пока нет публичных комнат."

func create_room() -> void:
	var legacy := CoopClient.uses_legacy()
	var private_room := legacy or coop_private
	var preferred := coop_code.text.strip_edges() if private_room and not legacy else ""
	if private_room and not legacy and not CoopClient.is_numeric_code(preferred):
		coop_status.text = "Для приватной комнаты введи код из шести цифр."
		coop_code.grab_focus()
		return
	coop_status.text = "Создаём комнату…"
	coop.create("", hero_id(), private_room, preferred)

func join_public_room(id: String) -> void:
	if not CoopClient.is_room_id(id):
		return
	coop_status.text = "Входим в комнату…"
	coop.join_public(id, hero_id())

func join_room(value: String) -> void:
	var target := value.strip_edges()
	var query_start := target.find("?")
	if query_start >= 0:
		var query := target.substr(query_start + 1).get_slice("#", 0)
		target = ""
		for parameter in query.split("&", false):
			var pair := parameter.split("=", true, 1)
			if pair.size() != 2:
				continue
			if pair[0] == "public_room" and not CoopClient.uses_legacy():
				var id := pair[1].uri_decode()
				if CoopClient.is_room_id(id):
					join_public_room(id)
					return
			elif pair[0] == "room":
				target = pair[1].uri_decode()
	var clean := CoopClient.clean_code(target)
	if clean.is_empty():
		coop_status.text = "Введи код комнаты или вставь ссылку приглашения."
		return
	coop_code.text = clean
	coop_status.text = "Входим в комнату…"
	coop.join(clean, "", hero_id())

func copy_link() -> void:
	DisplayServer.clipboard_set(coop_link.text)
	coop_status.text = "Ссылка скопирована."

func refresh_coop() -> void:
	if not is_instance_valid(coop_box) or coop == null:
		return
	var inside := coop.in_room()
	if inside and game != null:
		game.prepare_coop_heroes(coop)     # the friends' heroes load behind the menu, not when they appear in the run
	coop_entry.visible = not inside
	coop_room.visible = inside
	coop_back.text = "Выйти из комнаты" if inside else "Назад"
	if inside:
		var title := "Публичная комната" if coop.code.is_empty() else "Приватная комната"
		if CoopClient.is_numeric_code(coop.code):
			title += " " + coop.code
		if coop.rtt_ms > 0:
			title += "  ·  %d мс" % coop.rtt_ms
			if coop.is_host():
				title += "  ·  вы ведёте мир"
		coop_title.text = "%s  ·  %d / %d" % [title, coop.players.size(), coop.room_size]
		coop_link.text = coop.invite_link()
		var lines := []
		var ids := coop.players.keys()
		ids.sort()
		for id in ids:
			var p: Dictionary = coop.players[id]
			var hero: String = str(Rules.heroes()[p.hero].title) if Rules.heroes().has(p.hero) else str(p.hero)
			var marks := ("  ·  хозяин" if id == coop.host else "") + ("  (ты)" if id == coop.me else "")
			lines.append("•  %s — %s%s" % [p.name, hero, marks])
		coop_players.text = "\n".join(lines)
		coop_go.visible = coop.is_host()
		coop_wait.visible = not coop.is_host()
		if coop_status.text.begins_with("Создаём") or coop_status.text.begins_with("Входим"):
			coop_status.text = "Ты хозяин комнаты." if coop.is_host() else "Ты в комнате."
	place_card()

## The host began the run (or this player joined one already going): the same start as solo.
func start_coop() -> void:
	if game != null:
		game.join_coop(coop)
	start()

func place_card() -> void:
	if root.size.x <= 0.0 or root.size.y <= 0.0:
		return
	var portrait := root.size.x < root.size.y * 1.18
	portrait_coop_link.visible = portrait
	var resolution := Vector2(560, 768) if portrait else Vector2(1152, 648)
	var zoom := maxf(minf(root.size.x / resolution.x, root.size.y / resolution.y), 0.01)
	var document_size := resolution if portrait else root.size / zoom
	var stretch := document_size / resolution
	canvas.size = document_size
	canvas.scale = Vector2.ONE * zoom
	canvas.position = (root.size - document_size * zoom) * 0.5
	for item: Control in layout_slots:
		var placement: Rect2 = layout_slots[item][int(portrait)]
		item.visible = placement.size.x > 0.0
		placement.position *= stretch
		if item.has_meta("fixed_size"):
			placement.size = Vector2.ONE * minf(placement.size.x, placement.size.y)
		else:
			placement.size *= stretch
			if item.has_meta("content_width") and not portrait:
				placement.size.x /= stretch.x
		item.position = placement.position
		item.size = placement.size
	var vertical_frame := HERO_VERTICAL_FRAME_PORTRAIT if portrait else HERO_VERTICAL_FRAME_WIDE
	var left := previous_hero_button.get_global_rect().get_center().x
	var right := next_hero_button.get_global_rect().get_center().x
	var top := canvas.position.y + vertical_frame.x * stretch.y * zoom
	var height := vertical_frame.y * stretch.y * zoom
	hero_framing = Rect2(Vector2(left, top) / root.size, Vector2(right - left, height) / root.size)
	if game != null and not game.active:
		game.world.camera.resize_menu_framing(hero_framing)

## Touch taps the GUI would otherwise miss with mouse-from-touch emulation off: a plain Button ignores
## ScreenTouch (the menu's TapButtons handle it themselves) and LineEdit focuses only on mouse press,
## so a phone tap on the room-mode buttons or the code field does nothing. Hit-test here, before the GUI.
func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch and event.pressed):
		return
	focus_text_field_at(event.position)
	if coop_private_button != null and coop_private_button.is_visible_in_tree() \
			and coop_private_button.get_global_rect().has_point(event.position):
		set_coop_mode(1)
	elif coop_public_button != null and coop_public_button.is_visible_in_tree() \
			and coop_public_button.get_global_rect().has_point(event.position):
		set_coop_mode(0)

func focus_text_field_at(at: Vector2) -> void:
	for field in [coop_code, coop_link]:
		if field != null and field.editable and field.is_visible_in_tree() \
				and field.get_global_rect().has_point(at):
			field.grab_focus()
			return

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_instance_valid(layer) or not event.pressed or event.echo or waiting:
		return
	if DevMode.is_toggle(event) and story_player == null:
		toggle_dev()
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_ESCAPE and not home.visible:
		if coop_box.visible:
			close_coop()
		else:
			show_home()
		get_viewport().set_input_as_handled()
	elif hero_page.visible and event.keycode in [KEY_LEFT, KEY_RIGHT]:
		cycle_hero(-1 if event.keycode == KEY_LEFT else 1)
		get_viewport().set_input_as_handled()

func button(title: String, parent: Control, action: Callable, primary := false, icon := "") -> Button:
	var widget := HudScript.TapButton.new()
	widget.text = title
	widget.custom_minimum_size.y = 36
	widget.pressed.connect(action)
	Style.button(widget, icon, primary)
	if primary:
		widget.add_theme_font_override("font", bold)
		widget.add_theme_font_size_override("font_size", 18)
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
	theme.default_font = Style.INTERFACE_FONT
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
	# the room code and link fields of the co-op panel
	theme.set_stylebox("normal", "LineEdit", HudScript.plate(Color(0.03, 0.02, 0.01, 0.8), HudScript.LINE, 8, 6))
	theme.set_stylebox("focus", "LineEdit", HudScript.plate(Color(0.03, 0.02, 0.01, 0.8), HudScript.EMBER, 8, 6))
	theme.set_stylebox("read_only", "LineEdit", HudScript.plate(Color(0.03, 0.02, 0.01, 0.55), HudScript.LINE, 8, 6))
	theme.set_color("font_color", "LineEdit", HudScript.PAPER)
	theme.set_color("font_uneditable_color", "LineEdit", HudScript.KHAKI)
	theme.set_color("font_placeholder_color", "LineEdit", HudScript.MUTED)
	theme.set_color("caret_color", "LineEdit", HudScript.EMBER)
	return theme
