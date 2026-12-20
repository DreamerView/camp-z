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
const Abilities = preload("res://scripts/ability_config.gd")
const Rules = preload("res://scripts/rules.gd")
const Story = preload("res://scripts/story/story_library.gd")
const WorldSeason = preload("res://scripts/world_season.gd")
const GAME_SCENE := "res://main.tscn"
const SAVE_PATH := "user://camp_z.cfg"
const Difficulty = preload("res://scripts/run_difficulty.gd")
const Profile = preload("res://scripts/player_profile.gd")
const BACKGROUND := "res://assets/ui/menu_background.jpg"
## Loading shares: the downloads (both packs, by bytes), building the game scene, then loading the run's models.
const DOWNLOAD_SHARE := 0.75
const BUILD_SHARE := 0.05
## The picture stays until the live camp has drawn a few frames, then fades out.
const REVEAL_FRAMES := 8
const LIVE_DRAW_BATCH := 8  # split first submissions by mesh/material variant as well as count
const REVEAL_TIME := 0.8
const HERO_CLASSES := ["ranger", "doctor", "engineer", "heavy"]     # one card each; the look picks the model
const HERO_ORDER := ["ranger", "woman_ranger", "doctor", "woman_doctor", "engineer", "woman_engineer", "heavy", "woman_heavy"]
const HERO_ROLE := {"ranger": "Стрелок-одиночка", "doctor": "Полевой медик", "engineer": "Мастер обороны", "heavy": "Живой щит"}
const HERO_TEXT := {
	"ranger": "Выносливый охотник. Держит удар и успевает прицелиться там, где другие бегут.",
	"doctor": "Самый быстрый в отряде. Хрупкий, зато начинает с лучшим запасом денег.",
	"engineer": "Знает, как удержать периметр. Чинит и строит быстрее и дешевле остальных.",
	"heavy": "Больше всех здоровья. Медленнее остальных и начинает с меньшими деньгами.",
}
const HERO_ABILITY := {
	"ranger": "Мир вокруг замедляется, герой — нет.",
	"doctor": "Лечит себя и бойцов рядом.",
	"engineer": "Ремонт быстрее в 1,5 раза и на 20% дешевле.",
	"heavy": "Входящий урон на время ниже на 20%.",
}
## What the last release brought, on the card of the first screen and on its own page.
const NEWS := [
	["Новый интерфейс", "Меню, бой, журнал лагеря и итоги выглядят по-новому и читаются с первого взгляда."],
	["Кооператив до восьми игроков", "Один мир на всех. Если хозяин вышел, игру ведёт следующий боец."],
	["Караул и ограждение", "Семь постов по периметру, прочность у каждой секции, ремонт прямо на месте."],
]
const TRAINING_KEYS := [
	[["W", "A", "S", "D"], "Движение"], [["Shift"], "Бег"],
	[["Пробел"], "Прыжок"], [["ЛКМ"], "Огонь"],
	[["ПКМ"], "Прицел"], [["R"], "Перезарядка"],
	[["1", "5"], "Выбор оружия"], [["V"], "Вид от первого лица"],
	[["E"], "Взаимодействие и ремонт"], [["B"], "Журнал лагеря"],
	[["J"], "Нанять бойца рядом"], [["N"], "Начать ночь раньше"],
	[["X"], "Способность героя"], [["C"], "Сведения о способности"],
	[["Q"], "Автоогонь"], [["Esc"], "Пауза"],
]
const TRAINING_TOUCH := [
	["person", "Левый палец", "ходьба, дальше от центра — бег"], ["eye", "Правый палец", "обзор"],
	["fire", "Огонь", "держи и веди, чтобы целиться"], ["aim", "Прицел", "точная стрельба"],
	["jump", "Прыжок", "через низкие препятствия"], ["reload", "Перезарядка", "патроны — у оружейника"],
	["camp", "Кнопка снизу", "ремонт, наём, вход: что рядом"], ["moon", "Ночь", "касание начинает её раньше"],
]
enum CoopPage { HUB, BROWSE, JOIN, CREATE, LAN }
const TITLE_SIZE := 42
const HERO_FRAME := Vector2(0.085, 0.655)          # top and height of the hero in the window; the width is between the arrows
const HERO_FRAME_TOUCH := Vector2(0.06, 0.74)

var settings := ConfigFile.new()
var content := ContentPack.new()
var loading := LoadingScreen.new()
var layer: CanvasLayer
var root: Control
var picture: TextureRect
var shade: TextureRect            # the dark left side under the text
var hero_shade: TextureRect       # the same on the right, under the hero's numbers
var meter: ProgressBar
var meter_label: Label
var reveal_in := -1            # frames until the picture starts to fade (-1: not yet)
var game: Node = null
var building := false          # the game scene is about to be built (next frames)
var waiting := false           # "Начать игру" pressed, loading screen up
var web_loading := OS.has_feature("web")
var web_loading_tick := 0.0
var touch := false
var profile_page: Control
var profile_origin: Control
var profile_next: Callable
var profile_field: LineEdit
var profile_heading: Label
var profile_back: Button
var profile_error: Label
var profile_save: Button
var profile_skip: Button
var profile_option: Button
var training_requested := false
var coop_public_button: Button
var coop_private_button: Button
var coop_private := true
var coop_view := CoopPage.HUB
var coop_pending := ""
var coop_heading: Label
var coop_hub: Control
var coop_browse: Button
var coop_join_form: Control
var coop_create_form: Control
var coop_join_button: Button
var coop_create_button: Button
var coop_list_join: Button
var coop_refresh: Button
var coop_lan_route: Button
var coop_lan_create: Button
var coop_lan_note: Label
var coop_share: VBoxContainer
var coop_lan_invite: Label
var coop_lan_verified := false
var coop_rooms_note: Label
var coop_create_code: LineEdit
var coop_visibility_note: Label
var coop_invite_code: Control
var coop_catalog: VBoxContainer
var coop_list: ItemList
var coop_next: Button
var coop_cursor := ""
var coop_public_ids: Array[String] = []
var coop: CoopClient           # the room connection, made when the co-op panel first opens
var start_button: Button
var orientation_prompt := HudScript.RotateScreen.new()
var coop_status: Label
var coop_indicator: PanelContainer
var coop_indicator_in := 0.0
var coop_entry: Control
var coop_code: LineEdit
var coop_room: Control
var coop_title: Label
var coop_link: LineEdit
var coop_go: Button
var coop_wait: Label
var coop_menu_room := ""
var coop_play_confirmed := false
var coop_starting := false
var hero_play: Button
var difficulty_button: Button
var quick_solo_button: Button
var utility_back := Callable()
var coop_back: Button
var canvas: Control
var home: Control
var menu_dim: ColorRect           # the night dim over the live camp (M1 dark, M2 bright day)
var record_line: Label
var hero_page: Control
var coop_page: Control
var coop_code_big: Label
var coop_players: GridContainer
var coop_invite: PanelContainer
var utility: Control
var utility_title: Label
var utility_body: VBoxContainer
var settings_options: VBoxContainer
var hero_framing := Rect2()
var previous_hero_button: Button
var next_hero_button: Button
var hero_title: Label
var hero_description: Label
var hero_bonus: Label
var hero_role: Label
var hero_ability: Label
var hero_ability_icon: TextureRect
var hero_stat_values: Array[Label] = []
var hero_stat_bars: Array[ProgressBar] = []
var hero_max_hp := 1.0
var hero_max_speed := 1.0
var hero_buttons: Dictionary = {}        # class -> card
var look_buttons: Array[Button] = []     # "Мужчина", "Женщина"
var aim_option: Button
var sound_option: Button
var graphics_option: Button
var season_pick_room := false
var season_wait_label: Label
var season_join_button: Button
var fullscreen_option: Button
var story_player: StoryPlayer   # the intro on screen, null otherwise
var story_button: Button        # "История" on the hero page
var dev_mark: CanvasLayer       # "DEV" while the dev mode is on (scripts/dev_mode.gd)

func _ready() -> void:
	DevMode.from_launch()
	settings.load(SAVE_PATH)
	dev_mark = DevMode.make_mark()
	add_child(dev_mark)
	touch = HudScript.force_touch or DisplayServer.is_touchscreen_available()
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
		open_coop()
		show_coop_view(CoopPage.JOIN)
		join_public_room(public_room)
	elif not invited.is_empty():
		open_coop()
		show_coop_view(CoopPage.JOIN)
		join_room(invited)
	elif Profile.saved_name().is_empty():
		# Prepare the first screen while the web loader still covers the Godot canvas.
		open_profile(home, show_home)
	if OS.has_feature("web"):
		report_web_menu_frame()

func report_web_menu_frame() -> void:
	await RenderingServer.frame_post_draw
	JavaScriptBridge.eval("window.campZMenuReady && window.campZMenuReady()", true)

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
	game.tutorial_requested = training_requested
	game.content_ready = content.has("content")
	game.returned_to_menu.connect(restore_menu)
	var chosen := hero_id()
	add_child(game)
	if OS.has_feature("web"):
		stage_live_menu_draw(game)
	move_child(game, 0)
	if game.hero_id != chosen:
		game.choose_hero(chosen, false)
	if DevMode.enabled:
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

## The first live menu draw can make the WebGL driver compile many mesh/material variants in one frame.
## Keep the static menu over the real scene and submit related renderables in small groups. The only temporary
## change is the render layer mask: geometry, scene visibility, lighting, colliders and the later run warm-up
## are unchanged. A separate real frame with no live meshes gives the canvas/renderer a chance to draw first.
func stage_live_menu_draw(target: Node) -> void:
	var groups := {}
	for item: GeometryInstance3D in target.find_children("*", "GeometryInstance3D", true, false):
		if not item.is_visible_in_tree() or item.layers == 0:
			continue
		var mesh: Mesh
		if item is MeshInstance3D:
			mesh = item.mesh
		elif item is MultiMeshInstance3D and item.multimesh != null:
			mesh = item.multimesh.mesh
		var variant := [item.get_class(), mesh, item.material_override, item.material_overlay, item.cast_shadow]
		if not groups.has(variant):
			groups[variant] = []
		groups[variant].append([item, item.layers])
		item.layers = 0
	if groups.is_empty():
		return
	target.live_menu_draw_pending = true
	await RenderingServer.frame_post_draw
	for group: Array in groups.values():
		for i in range(0, group.size(), LIVE_DRAW_BATCH):
			await get_tree().process_frame
			if not is_instance_valid(target):
				return
			if not target.is_inside_tree():
				for pending: Array in groups.values():
					for entry: Array in pending:
						if is_instance_valid(entry[0]):
							entry[0].layers = int(entry[1])
				target.live_menu_draw_pending = false
				return
			for j in range(i, mini(i + LIVE_DRAW_BATCH, group.size())):
				var item: GeometryInstance3D = group[j][0]
				if is_instance_valid(item):
					item.layers = int(group[j][1])
			await RenderingServer.frame_post_draw
	if is_instance_valid(target):
		target.live_menu_draw_pending = false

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
	if not training_requested and not (coop != null and coop.in_room()) and Story.pending(hero_id(), settings):
		play_story(true)
		return
	if game != null:
		game.prepare_run_shader_profile()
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
	coop_indicator_in -= delta
	if coop_indicator_in <= 0.0:
		coop_indicator_in = 0.25
		if is_instance_valid(coop_indicator):
			coop_indicator.refresh(coop, coop_room.is_visible_in_tree())
		if _lan_view() and coop != null and coop.in_room():
			refresh_coop_play()
			var verified: bool = coop.lan_ready()
			if verified != coop_lan_verified:
				coop_lan_verified = verified
				_rebuild_coop_players()
			if hero_page.visible and coop_play_confirmed and coop.room_started and not _lan_guest_waiting():
				start_coop()
	if web_loading:
		update_web_loading(delta)
	if story_player != null:
		get_viewport().disable_3d = ready_to_play()     # loading or warming up: the camp keeps drawing behind
	show_progress()
	reveal(delta)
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
	if ready_to_play():
		web_loading = false
		show_progress() # Enable Play and hide its in-menu meter before revealing the canvas.
		report_web_playable_frame()
		return
	web_loading_tick -= delta
	if web_loading_tick <= 0.0:
		web_loading_tick = 0.15
		JavaScriptBridge.eval("window.campZLoadingReport && window.campZLoadingReport(%s, %s)" %
				[loading_progress(), JSON.stringify(loading_text())], true)

func report_web_playable_frame() -> void:
	await RenderingServer.frame_post_draw
	JavaScriptBridge.eval("window.campZLoadingDone && window.campZLoadingDone('playable')", true)

func update_orientation() -> void:
	var screen := get_window().size
	orientation_prompt.visible = screen.x < screen.y

## The loading line at the foot of the first screen: the bar and its share, gone once the game is ready.
func show_progress() -> void:
	if not is_instance_valid(start_button):
		return
	var ready := ready_to_play()
	if start_button.disabled == ready:
		start_button.disabled = not ready
		Style.light_row(start_button)
	start_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if ready else Control.CURSOR_ARROW
	if is_instance_valid(quick_solo_button) and quick_solo_button.disabled == ready:
		quick_solo_button.disabled = not ready
		Style.light_row(quick_solo_button)
		quick_solo_button.mouse_default_cursor_shape = start_button.mouse_default_cursor_shape
	meter.visible = not ready
	meter_label.visible = not ready
	record_line.visible = ready
	if ready:
		meter_label.text = "Игра загружена"
		return
	meter.value = maxf(meter.value, loading_progress())
	meter_label.text = "ЗАГРУЗКА ИГРЫ  %d%%" % int(meter.value * 100.0)

## Once the live camp has drawn a few frames, the picture fades out and the camp is the menu's background.
func reveal(delta: float) -> void:
	if game != null and game.live_menu_draw_pending:
		return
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
	if game != null and game.active and not training_requested and game.tutorial == null and not DevMode.enabled and not (coop != null and coop.in_room()):
		Profile.remember_solo(game.hero_id, game.run_difficulty, WorldSeason.IDS[WorldSeason.valid(game.world.season)])
	if OS.has_feature("web"):
		report_web_run_frame()
	hero_buttons.clear()
	look_buttons.clear()
	hero_stat_values.clear()
	hero_stat_bars.clear()
	layer.queue_free()
	set_process(false)

func report_web_run_frame() -> void:
	await RenderingServer.frame_post_draw
	JavaScriptBridge.eval("window.campZLoadingDone && window.campZLoadingDone('match')", true)

func restore_menu() -> void:
	training_requested = false
	coop_starting = false
	coop_play_confirmed = false
	coop_menu_room = ""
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
	root.theme = Style.make_theme(16)
	layer.add_child(root)
	picture = null
	if with_picture:
		picture = Style.graphic(root, load(BACKGROUND))
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	menu_dim = ColorRect.new()
	menu_dim.color = Style.BG
	menu_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(menu_dim)
	menu_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade = Style.shade(root, "left", 0.0)
	hero_shade = Style.shade(root, "right", 0.0)

	canvas = Control.new()
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(canvas)
	home = page()
	hero_page = page()
	utility = page()
	coop_page = page()
	profile_page = page()
	profile_page.hide()
	profile_origin = null
	profile_next = Callable()
	build_profile_page()
	build_home()
	build_hero_page()
	build_utility()
	build_coop_page()
	root.resized.connect(place_card)
	place_card()
	show_home()

## One screen of the menu, inside the margins of the design canvas.
func page() -> Control:
	var view := Control.new()
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32 if touch else 56)
	return view

## The design canvas: 1280x720 on a desktop, 960x480 on a phone, zoomed to the window; the spare side grows.
func place_card() -> void:
	if root.size.x <= 0.0 or root.size.y <= 0.0:
		return
	var design := Vector2(960, 480) if touch else Vector2(1280, 720)
	var zoom := maxf(minf(root.size.x / design.x, root.size.y / design.y), 0.01)
	canvas.size = root.size / zoom
	canvas.scale = Vector2.ONE * zoom
	canvas.position = Vector2.ZERO
	shade.offset_right = (620.0 if touch else 860.0) * zoom
	hero_shade.offset_left = -(600.0 if touch else 820.0) * zoom
	# the hero stands between the arrows, the camera frames him into this rectangle
	var band := HERO_FRAME_TOUCH if touch else HERO_FRAME
	var left := previous_hero_button.get_global_rect().get_center().x
	var right := next_hero_button.get_global_rect().get_center().x
	hero_framing = Rect2(left / root.size.x, band.x, (right - left) / root.size.x, band.y)
	if game != null and not game.active:
		game.world.camera.resize_menu_framing(hero_framing)

func quick_solo_settings() -> Dictionary:
	var saved := Profile.last_solo()
	if DevMode.enabled or saved.is_empty():
		return {}
	if not Rules.heroes().has(saved.hero) or not Difficulty.TITLES.has(saved.difficulty) or not WorldSeason.IDS.has(saved.season):
		return {}
	# Never bypass the first-run screen or a pending intro; normal Play always remains available.
	if tutorial_offer_needed() or Story.pending(saved.hero, settings):
		return {}
	return saved

func start_quick_solo() -> void:
	if waiting or coop_starting or orientation_prompt.visible or not home.visible or not ready_to_play() or (coop != null and coop.in_room()):
		return
	var saved := quick_solo_settings()
	if saved.is_empty():
		return
	if _needs_player_name(home, start_quick_solo):
		return
	settings.set_value("options", "hero", saved.hero)
	settings.set_value("options", "difficulty", saved.difficulty)
	var season := WorldSeason.IDS.find(saved.season)
	WorldSeason.save_choice(settings, season)
	game.settings.set_value("options", "hero", saved.hero)
	game.settings.set_value("options", "difficulty", saved.difficulty)
	WorldSeason.save_choice(game.settings, season)
	game.choose_hero(saved.hero, false)
	start()

func build_home() -> void:
	var quick := quick_solo_settings()
	var list := Style.column(home, 0)
	list.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	list.custom_minimum_size.x = 300 if touch else 380
	var logo := Style.graphic(list, Style.WORDMARK)
	logo.custom_minimum_size = Vector2(230, 50) if touch else Vector2(364, 78)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	Style.gap(list, 4 if touch else 8)
	var subtitle := Style.caption(list, "Последняя ночь", Style.SOFT, 14 if touch else 18)
	subtitle.add_theme_font_override("font", Style.display(500, 4))
	Style.gap(list, (6 if touch else 30) if not quick.is_empty() else (10 if touch else 52))

	var row_size := (20 if not quick.is_empty() else 23) if touch else 28
	start_button = menu_row(list, "Начать игру", open_heroes, row_size + (3 if touch else 6))
	start_button.name = "Start"
	quick_solo_button = null
	if not quick.is_empty():
		quick_solo_button = menu_row(list, "Быстрая игра", start_quick_solo, row_size)
		quick_solo_button.name = "QuickSolo"
		quick_solo_button.tooltip_text = "%s · %s · %s" % [Rules.heroes()[quick.hero].title,
			Difficulty.title(quick.difficulty), WorldSeason.title(WorldSeason.IDS.find(quick.season))]
	menu_row(list, "Сетевая игра", open_coop, row_size).name = "Coop"
	menu_row(list, "Снаряжение", show_equipment, row_size)
	menu_row(list, "Обучение", show_controls, row_size)
	menu_row(list, "Настройки", show_settings, row_size)
	menu_row(list, "Об игре", show_about, row_size)
	if not OS.has_feature("web"):
		menu_row(list, "Выход", func(): get_tree().quit(), row_size)

	# the foot: the record, or the loading line while the game is coming in
	var foot := Style.column(home, 8)
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	HudScript.set_offsets(foot, Vector4(0, -60, 300 if touch else 380, 0))
	meter_label = Style.caption(foot, "", Style.SOFT)
	meter = Style.bar(foot, Style.ORANGE, 4)
	meter.name = "Loading"
	meter.max_value = 1.0
	record_line = Style.text(foot, "", 15 if touch else 16, Style.SOFT, true, 500)
	Style.text(foot, "v" + HudScript.game_version(), 14, Style.MUT, true, 500)

	var news := HudScript.TapButton.new()
	news.name = "MoreNews"
	news.pressed.connect(show_updates)
	news.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for pair in [["normal", Style.DARK], ["hover", Color("#1d2327f0")], ["pressed", Color("#2a3136f0")], ["hover_pressed", Color("#2a3136f0")]]:
		news.add_theme_stylebox_override(pair[0], Style.flat(pair[1]))
	home.add_child(news)
	news.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	HudScript.set_offsets(news, Vector4(-300, -118, 0, 0) if touch else Vector4(-372, -136, 0, 0))
	var words := Style.column(news, 4)
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14 if touch else 18)
	var head := Style.row(words, 8)
	Style.caption(head, "Что нового", Style.ORANGE).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Style.glyph(head, "next", 14, Style.SOFT)
	Style.text(words, NEWS[0][0], 18 if touch else 20, Style.LIGHT, true)
	Style.paragraph(words, NEWS[0][1], 13 if touch else 14).max_lines_visible = 3
	show_progress()

func menu_row(parent: Control, title: String, action: Callable, size: int) -> Button:
	var widget := HudScript.TapButton.new()
	Style.menu_row(widget, title, size)
	widget.pressed.connect(action)
	parent.add_child(widget)
	return widget

## "Назад" and the title of a page; returns the column under them.
func page_head(view: Control, title: String, action: Callable, width: float) -> VBoxContainer:
	var stack := Style.column(view, 10 if touch else 18)
	stack.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	stack.offset_right = width
	var back := button("Назад", stack, action, false, "back", true)
	back.name = "PageBack"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var heading := Style.text(stack, title.to_upper(), 32 if touch else TITLE_SIZE, Style.LIGHT, true, 700)
	heading.name = "PageTitle"
	return stack

func build_hero_page() -> void:
	for spec in Rules.heroes().values():
		hero_max_hp = maxf(hero_max_hp, float(spec.hp))
		hero_max_speed = maxf(hero_max_speed, float(spec.speed))
	var left_width := 244.0 if touch else 312.0
	var right_width := 272.0 if touch else 348.0

	# the four classes
	var left := page_head(hero_page, "Выбор бойца", back_from_heroes, left_width)
	var cards := Style.column(left, 8 if touch else 10)
	var selection := ButtonGroup.new()
	for id: String in HERO_CLASSES:
		cards.add_child(hero_card(id, selection))

	# the hero himself between the arrows, the look under him
	var stage := Control.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_page.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.offset_left = left_width
	stage.offset_right = -right_width
	previous_hero_button = hero_arrow(stage, -1)
	next_hero_button = hero_arrow(stage, 1)
	var looks := Style.row(stage, 0)
	looks.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	HudScript.set_offsets(looks, Vector4(-120, -46, 120, 0))
	difficulty_button = button("", stage, show_difficulty, false, "next")
	difficulty_button.name = "RunDifficulty"
	difficulty_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	HudScript.set_offsets(difficulty_button, Vector4(-120, -96, 120, -52))
	var look_group := ButtonGroup.new()
	for index in 2:
		var look := button(["Мужчина", "Женщина"][index], looks, choose_look.bind(index == 1))
		look.name = ["LookMan", "LookWoman"][index]
		look.toggle_mode = true
		look.button_group = look_group
		look.custom_minimum_size = Vector2(120, 44)
		look.add_theme_stylebox_override("normal", Style.flat(Color("#0d1012b3"), 8, 4, 0))
		for state in ["pressed", "hover_pressed"]:
			look.add_theme_stylebox_override(state, Style.flat(Style.LIGHT, 8, 4, 0))
		look_buttons.append(look)

	# what the chosen one is worth
	var right := Style.column(hero_page, 8 if touch else 12)
	right.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right.offset_left = -right_width
	if not touch:
		Style.gap(right, 44)
	hero_role = Style.caption(right, "", Style.ORANGE, 14)
	hero_title = Style.text(right, "", 32 if touch else TITLE_SIZE, Style.LIGHT, true, 700)
	hero_description = Style.paragraph(right, "", 14 if touch else 16)
	hero_description.custom_minimum_size.y = 40 if touch else 66
	for index in 3:
		var stat := Style.column(right, 4)
		var line := Style.row(stat)
		Style.text(line, ["Здоровье", "Скорость", "Деньги на старте"][index], 15 if touch else 17, Style.SOFT, true, 500).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hero_stat_values.append(Style.text(line, "", 17 if touch else 20, Style.LIGHT, true, 700))
		if index < 2:
			hero_stat_bars.append(Style.bar(stat, Style.LIGHT, 5))
	var ability := Style.box(right, Style.flat(Style.TILE, 14, 8 if touch else 14))
	var ability_row := Style.row(ability, 12)
	hero_ability_icon = Style.glyph(ability_row, "aim", 26 if touch else 32, Style.ORANGE)
	var ability_words := Style.column(ability_row, 2)
	ability_words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_ability = Style.text(ability_words, "", 16 if touch else 18, Style.LIGHT, true)
	hero_bonus = Style.paragraph(ability_words, "", 13 if touch else 14)
	Style.gap(right)
	story_button = button("Вступление героя", right, replay_story, false, "book")
	story_button.name = "Story"
	story_button.custom_minimum_size.y = 40 if touch else 44
	hero_play = button("Далее", right, play_selected, true, "next")
	hero_play.name = "Play"
	hero_play.add_theme_font_size_override("font_size", 21)
	hero_play.custom_minimum_size.y = 50 if touch else 60

## A class: the portrait, the name and what he is for. The chosen one is a lighter plate with the amber edge.
func hero_card(id: String, selection: ButtonGroup) -> Button:
	var card := HudScript.TapButton.new()
	card.name = "Hero_" + id
	card.toggle_mode = true
	card.button_group = selection
	card.pressed.connect(choose_class.bind(id))
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.custom_minimum_size.y = 72 if touch else 100
	card.clip_contents = true
	var chosen := Style.flat(Color("#ffffff2e"))
	chosen.border_color = Style.ORANGE
	chosen.border_width_left = 4
	for pair in [["normal", Style.flat(Color("#0d101299"))], ["hover", Style.flat(Color("#ffffff24"))], ["pressed", chosen], ["hover_pressed", chosen], ["focus", StyleBoxEmpty.new()]]:
		card.add_theme_stylebox_override(pair[0], pair[1])
	var line := Style.row(card, 12)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8
	line.offset_right = -12
	var face := Style.graphic(line, Style.portrait(id))
	face.name = "Portrait"
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	face.custom_minimum_size.x = 62 if touch else 84
	var words := Style.column(line, 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Style.text(words, Rules.heroes()[id].title, 19 if touch else 23, Style.LIGHT, true)
	Style.text(words, HERO_ROLE[id], 13 if touch else 14, Style.SOFT)
	var emblem := Style.glyph(line, Style.HERO_EMBLEMS[id], 20 if touch else 24, Style.MUT)
	emblem.name = "Emblem"
	hero_buttons[id] = card
	return card

func hero_arrow(stage: Control, direction: int) -> Button:
	var arrow := HudScript.TapButton.new()
	arrow.tooltip_text = "Предыдущий герой" if direction < 0 else "Следующий герой"
	arrow.pressed.connect(cycle_hero.bind(direction))
	stage.add_child(arrow)
	Style.icon_button(arrow, "back" if direction < 0 else "next", 48, 20)
	arrow.set_anchors_preset(Control.PRESET_CENTER)
	var reach := 156.0 if touch else 212.0
	HudScript.set_offsets(arrow, Vector4(direction * reach - 24, -24, direction * reach + 24, 24))
	return arrow

## One page for the settings and the reading pages; show_utility fills the column anew.
func build_utility() -> void:
	var stack := page_head(utility, "", back_from_utility, 680.0 if touch else 760.0)
	utility_title = stack.get_node("PageTitle")
	utility_body = Style.column(stack, 10)
	settings_options = Style.column(stack, 8)
	make_options(settings_options)

func open_heroes() -> void:
	home.hide()
	utility.hide()
	coop_page.hide()
	hero_page.show()
	set_backdrop(0.0, 0.92, 0.95)
	frame_menu_hero(true)
	update_hero_page()
	if not touch and hero_page.is_visible_in_tree():
		hero_buttons[Rules.hero_class(hero_id())].grab_focus()

func back_from_heroes() -> void:
	if coop != null and coop.in_room():
		coop_play_confirmed = false
		open_coop()
	else:
		show_home()

func play_selected() -> void:
	if waiting or coop_starting or orientation_prompt.visible:
		return
	var joined := coop != null and coop.in_room()
	if not joined and _needs_player_name(hero_page, play_selected):
		return
	if joined and _lan_guest_waiting():
		return
	show_run_season()

## The hero is already selected. Keep the season with the rest of this run's options, not global settings.
func show_run_season() -> void:
	show_utility("Выбор сезона", back_from_run_season)
	season_pick_room = coop != null and coop.in_room()
	if season_pick_room and (not coop.is_host() or coop.room_started or coop.legacy):
		season_wait_label = Style.paragraph(utility_body, "", 16 if touch else 19)
		season_join_button = button("Готов", utility_body, confirm_run_season.bind(-1), true, "play")
		season_join_button.name = "SeasonJoin"
		refresh_season_guest()
		return
	Style.paragraph(utility_body, "Сезон меняет вид лагеря, но не правила игры.", 16 if touch else 19)
	var selected := WorldSeason.load_choice(settings)
	for index in WorldSeason.TITLES.size():
		var option_title := WorldSeason.title(index)
		var choice := button(option_title, utility_body, confirm_run_season.bind(index), index == selected, "play")
		choice.name = "Season_" + WorldSeason.IDS[index]
		choice.custom_minimum_size.y = 46 if touch else 54
		if index == selected and not touch:
			Style.defer_menu_focus(choice)

func back_from_run_season() -> void:
	coop_play_confirmed = false
	open_heroes()

func season_page_open() -> bool:
	return is_instance_valid(utility) and utility.visible and utility_back == back_from_run_season

func refresh_season_guest() -> void:
	if not is_instance_valid(season_wait_label) or not season_wait_label.is_visible_in_tree():
		return
	if coop == null or not coop.in_room():
		return
	season_wait_label.text = "Хост ещё не выбрал сезон." if coop.room_season < 0 \
		else "Сезон комнаты: %s." % WorldSeason.title(coop.room_season)
	season_join_button.disabled = coop_play_confirmed or coop_starting or _lan_guest_waiting()
	season_join_button.text = "Ждём хоста…" if coop_play_confirmed else ("Играть" if coop.room_started else "Готов")

func confirm_run_season(index: int) -> void:
	if waiting or coop_starting or orientation_prompt.visible or not utility.visible:
		return
	var joined := coop != null and coop.in_room()
	if season_pick_room and not joined:
		open_coop()
		return
	if not joined:
		if index < 0:
			return
		WorldSeason.save_choice(settings, index)
		if game != null:
			WorldSeason.save_choice(game.settings, index)
			game.world.set_season(index)
			game.save_profile()
		else:
			save_settings()
		if tutorial_offer_needed():
			show_tutorial_offer()
			return
		start()
		return
	if _lan_guest_waiting() or coop_play_confirmed:
		return
	if coop.is_host() and not coop.room_started and not coop.legacy:
		if index < 0:
			return
		WorldSeason.save_choice(settings, index)
		if game != null:
			WorldSeason.save_choice(game.settings, index)
			game.save_profile()
		else:
			save_settings()
		coop.select_room_season(index)
	coop_play_confirmed = true
	coop.set_hero(hero_id())
	if coop.room_started:
		start_coop()
	elif coop.is_host():
		coop.start_run()
	refresh_coop_play()

func refresh_coop_play() -> void:
	if not is_instance_valid(hero_play):
		return
	var joined := coop != null and coop.in_room()
	var pending := joined and coop_play_confirmed and not coop.room_started
	hero_play.disabled = pending or coop_starting
	hero_play.text = ("Запускаем…" if coop.is_host() else "Ждём хоста…") if pending else "Далее"
	if _lan_guest_waiting():
		hero_play.disabled = true
		hero_play.text = "Проверяем локальную сеть…"
	story_button.visible = not joined
	var locked := joined and (coop.legacy or not coop.is_host() or coop.room_started or coop_play_confirmed)
	difficulty_button.disabled = locked or waiting or coop_starting
	if joined and coop.legacy:
		difficulty_button.text = "Сложность: средняя"
		difficulty_button.tooltip_text = "Для этого режима действует классический баланс"
	elif joined and not coop.is_host():
		difficulty_button.text = "Сложность: выбирает хост"
		difficulty_button.tooltip_text = "Гости играют на уровне сложности хоста"
	else:
		difficulty_button.text = "Сложность: " + Difficulty.title(Difficulty.from_settings(settings))
		difficulty_button.tooltip_text = "Уровень сложности для следующего забега"
	refresh_season_guest()

func can_choose_difficulty() -> bool:
	if waiting or coop_starting:
		return false
	if coop == null or not coop.in_room():
		return true
	return not coop.legacy and coop.is_host() and not coop.room_started and not coop_play_confirmed

func show_difficulty() -> void:
	if not can_choose_difficulty():
		return
	show_utility("Сложность", open_heroes)
	var selected := Difficulty.from_settings(settings)
	for id: String in Difficulty.ORDER:
		var text: String = "%s  ·  %s" % [Difficulty.title(id), Difficulty.DESCRIPTIONS[id]]
		var choice := button(text, utility_body, choose_difficulty.bind(id), id == selected)
		choice.name = "Difficulty_" + id
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.custom_minimum_size.y = 46 if touch else 54
		choice.add_theme_font_size_override("font_size", 16 if touch else 19)
		choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func choose_difficulty(id: String) -> void:
	if not can_choose_difficulty():
		return
	var preset := Difficulty.valid_id(id)
	settings.set_value("options", "difficulty", preset)
	if game == null:
		save_settings()
	else:
		game.settings.set_value("options", "difficulty", preset)
		game.save_profile()
	open_heroes()

## How dark the camp is behind a page: all over, on the left, on the right.
func set_backdrop(over: float, left: float, right := 0.0) -> void:
	menu_dim.modulate.a = over
	shade.modulate.a = left
	hero_shade.modulate.a = right

func show_home() -> void:
	utility.hide()
	coop_page.hide()
	if hero_page.visible:
		frame_menu_hero(false)
	hero_page.hide()
	home.show()
	set_backdrop(0.12, 0.95)
	if not touch and start_button.is_visible_in_tree():
		start_button.grab_focus()
	var best := int(settings.get_value("records", "nights", 0))
	var score := int(settings.get_value("records", "score", 0))
	record_line.text = "Рекорд: %s, %s %s" % [Style.nights(best), Style.number(score), Style.plural(score, "очко", "очка", "очков")] if best > 0 or score > 0 else "Рекорда пока нет. Переживи первую ночь."
	refresh_options()

func tutorial_offer_needed() -> bool:
	return not Profile.tutorial_answered() and not settings.has_section("records") and not settings.has_section("story")

func show_tutorial_offer() -> void:
	show_utility("Перед первой игрой", show_run_season)
	Style.paragraph(utility_body, "Освой движение, стрельбу и перезарядку, а потом переживи одну короткую волну. Учебный забег не влияет на рекорд.", 19)
	add_tutorial_button()
	var skip := button("Пропустить и играть", utility_body, skip_tutorial)
	skip.name = "SkipTutorial"
	skip.custom_minimum_size.y = 54 if touch else 48

func add_tutorial_button() -> void:
	var train := button("Пройти обучение", utility_body, start_tutorial, true, "play")
	train.name = "StartTutorial"
	train.custom_minimum_size.y = 54 if touch else 52

func skip_tutorial() -> void:
	Profile.mark_tutorial_answered()
	start()

func start_tutorial() -> void:
	if waiting or orientation_prompt.visible or (coop != null and coop.in_room()):
		return
	if _needs_player_name(utility, start_tutorial):
		return
	training_requested = true
	if game != null:
		game.tutorial_requested = true
	start()

func show_controls() -> void:
	show_utility("Обучение")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	utility_body.add_child(grid)
	if touch:
		for tip: Array in TRAINING_TOUCH:
			var cell := Style.row(tile(grid, 8), 12)
			Style.glyph(cell, tip[0], 24, Style.ORANGE)
			var words := Style.column(cell, 0)
			Style.text(words, tip[1], 17, Style.LIGHT, true)
			Style.text(words, tip[2], 13, Style.SOFT)
	else:
		for tip: Array in TRAINING_KEYS:
			var cell := Style.row(tile(grid, 9), 6)
			Style.text(cell, tip[1], 17, Style.LIGHT, true, 500).size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for index in tip[0].size():
				if tip[0][0] == "1" and index == 1:
					Style.text(cell, "–", 17, Style.MUT, true)
				Style.key_cap(cell, tip[0][index], 26)
	add_tutorial_button()

func show_equipment() -> void:
	show_utility("Снаряжение")
	for id: String in Rules.WEAPONS:
		var spec: Dictionary = Rules.WEAPONS[id]
		var line := Style.row(tile(utility_body, 6 if touch else 10), 20)
		var shape := Style.graphic(line, Style.weapon(id), Style.LIGHT)
		shape.custom_minimum_size = Vector2(116, 44) if touch else Vector2(150, 56)
		Style.text(line, spec.title, 18 if touch else 20, Style.LIGHT, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var damage := "%d×%d" % [spec.damage, spec.pellets] if int(spec.pellets) > 1 else str(spec.damage)
		for fact in [["Урон", damage], ["Выстр./с", ("%.1f" % (1.0 / float(spec.cooldown))).replace(".", ",")], ["Магазин", str(spec.size)]]:
			var cell := Style.column(line, 0)
			cell.alignment = BoxContainer.ALIGNMENT_CENTER
			cell.custom_minimum_size.x = 74
			Style.text(cell, fact[0], 13, Style.MUT)
			Style.text(cell, fact[1], 18, Style.LIGHT, true)
		var price := Style.text(line, "$%d" % spec.cost if spec.cost > 0 else "Есть сразу", 18, Style.ORANGE if spec.cost > 0 else Style.SOFT, true)
		price.custom_minimum_size.x = 90
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if not touch:
		Style.paragraph(utility_body, "Оружие и патроны покупают в забеге, у прилавка оружейного павильона.")

func show_about() -> void:
	show_utility("Об игре")
	Style.paragraph(utility_body, "Днём чини ограждение, нанимай людей и покупай оружие. Ночью держи ворота лесного лагеря.", 17 if touch else 20, Style.LIGHT)
	Style.paragraph(utility_body, "Каждая следующая ночь тяжелее прошлой. Лучший результат остаётся в рекорде, а журнал лагеря и уровни героев сохраняются между забегами.", 15 if touch else 17)
	Style.gap(utility_body, 8)
	Style.text(utility_body, "Camp Z: Последняя ночь, версия %s" % HudScript.game_version(), 15, Style.MUT)

func show_updates() -> void:
	show_utility("Что нового")
	for item: Array in NEWS:
		var words := Style.column(tile(utility_body, 12), 4)
		Style.text(words, item[0], 20, Style.LIGHT, true)
		Style.paragraph(words, item[1], 14 if touch else 16)
	Style.text(utility_body, "Версия %s" % HudScript.game_version(), 15, Style.MUT)

func tile(parent: Control, tall: int) -> PanelContainer:
	var panel := Style.box(parent, Style.flat(Style.TILE, 16, tall))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel

func show_settings() -> void:
	show_utility("Настройки")
	settings_options.show()
	refresh_options()

func back_from_utility() -> void:
	var action := utility_back
	utility_back = Callable()
	if action.is_valid():
		action.call()
	else:
		show_home()

func show_utility(title: String, back := Callable()) -> void:
	utility_back = back
	season_wait_label = null
	season_join_button = null
	home.hide()
	if hero_page.visible:
		frame_menu_hero(false)
	hero_page.hide()
	coop_page.hide()
	set_backdrop(0.74, 0.9)
	utility_title.text = title.to_upper()
	for child in utility_body.get_children():
		utility_body.remove_child(child)
		child.queue_free()
	settings_options.hide()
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
	var hero_class := Rules.hero_class(selected)
	var woman: bool = spec.get("woman", false)
	hero_role.text = HERO_ROLE[hero_class].to_upper()
	hero_title.text = spec.title
	hero_description.text = HERO_TEXT[hero_class]
	hero_ability.text = Abilities.TITLES[hero_class]
	hero_ability_icon.texture = Style.Icons.texture(Abilities.ICONS[hero_class])
	hero_bonus.text = HERO_ABILITY[hero_class]
	hero_stat_values[0].text = "%d" % int(spec.hp)
	hero_stat_values[1].text = ("%.1f м/с" % float(spec.speed)).replace(".", ",")
	hero_stat_values[2].text = "$%d" % int(spec.gold)
	hero_stat_bars[0].value = float(spec.hp) / hero_max_hp * 100.0
	hero_stat_bars[1].value = float(spec.speed) / hero_max_speed * 100.0
	for id: String in hero_buttons:
		var card: Button = hero_buttons[id]
		card.set_pressed_no_signal(id == hero_class)
		(card.find_child("Portrait", true, false) as TextureRect).texture = Style.portrait(("woman_" if woman else "") + id)
		(card.find_child("Emblem", true, false) as CanvasItem).modulate = Style.ORANGE if id == hero_class else Style.MUT
	for index in look_buttons.size():
		look_buttons[index].set_pressed_no_signal(woman == (index == 1))
	story_button.modulate.a = 1.0 if Story.has_story(selected) else 0.0
	story_button.disabled = not Story.has_story(selected)
	refresh_coop_play()

func frame_menu_hero(selecting: bool) -> void:
	if game != null and is_instance_valid(game.menu_hero):
		game.world.camera.frame_menu_hero(game.menu_hero, selecting, hero_framing)

func make_options(parent: Control) -> void:
	profile_option = option(parent, "Имя игрока", "person", false, func(): open_profile(utility))
	profile_option.name = "PlayerNameOption"
	aim_option = option(parent, "Автоогонь", "aim", true, toggle_aim)
	sound_option = option(parent, "Звук", "sound", true, toggle_sound)
	graphics_option = option(parent, "Графика", "screen", false, cycle_quality)
	graphics_option.tooltip_text = "Нажми, чтобы выбрать следующий уровень"
	fullscreen_option = option(parent, "Полный экран", "fullscreen", true, toggle_fullscreen)

func option(parent: Control, title: String, kind: String, with_switch: bool, action: Callable) -> Button:
	var widget := HudScript.TapButton.new()
	widget.pressed.connect(func():
		action.call()
		refresh_options())
	Style.option(widget, title, kind, with_switch, 52)
	parent.add_child(widget)
	return widget

func refresh_options() -> void:
	Style.set_option(profile_option, "Имя игрока", Profile.display_name())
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

func button(title: String, parent: Control, action: Callable, primary := false, icon := "", quiet := false) -> Button:
	var widget := HudScript.TapButton.new()
	widget.text = title
	widget.custom_minimum_size.y = 40
	widget.pressed.connect(action)
	Style.button(widget, icon, primary, quiet)
	widget.alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(widget)
	return widget

# ---------------------------------------------------------------- player profile

func build_profile_page() -> void:
	var stack := page_head(profile_page, "Имя игрока", close_profile, 560.0 if touch else 620.0)
	profile_heading = stack.get_node("PageTitle")
	profile_back = stack.get_node("PageBack")
	Style.paragraph(stack, "Это имя будет видно в одиночной и сетевой игре. Его можно изменить в настройках.", 17)
	profile_field = Profile.field(stack, touch)
	profile_field.text_submitted.connect(func(_text): _save_player_name(profile_field.text))
	profile_error = Style.paragraph(stack, "", 15, Style.SALMON)
	profile_save = button("Сохранить", stack, func(): _save_player_name(profile_field.text), true)
	profile_save.name = "SavePlayerName"
	profile_save.custom_minimum_size.y = 54 if touch else 48
	profile_skip = button("Продолжить как «Игрок»", stack, func(): _save_player_name(Profile.DEFAULT_NAME), false, "", true)
	profile_skip.name = "SkipPlayerName"
	profile_skip.custom_minimum_size.y = 48

func _needs_player_name(origin: Control, next: Callable) -> bool:
	if not Profile.saved_name().is_empty():
		return false
	open_profile(origin, next)
	return true

func open_profile(origin: Control, next := Callable()) -> void:
	if profile_page.visible:
		return
	profile_origin = origin
	profile_next = next
	profile_heading.text = "КАК ТЕБЯ ЗОВУТ?" if next.is_valid() else "ИМЯ ИГРОКА"
	profile_save.text = "Сохранить и продолжить" if next.is_valid() else "Сохранить"
	profile_skip.visible = next.is_valid()
	profile_back.visible = not (origin == home and next.is_valid())
	profile_field.text = Profile.saved_name()
	profile_error.hide()
	if origin == hero_page:
		frame_menu_hero(false)
	origin.hide()
	profile_page.show()
	set_backdrop(0.74, 0.9)
	if not touch:
		profile_field.grab_focus()
		profile_field.select_all()

func close_profile() -> void:
	if not profile_page.visible:
		return
	profile_page.hide()
	profile_field.release_focus()
	var origin := profile_origin
	profile_origin = null
	profile_next = Callable()
	if not is_instance_valid(origin):
		show_home()
	elif origin == hero_page:
		open_heroes()
	else:
		origin.show()

func _save_player_name(value: String) -> void:
	var name := Profile.clean(value)
	if name.is_empty() or not Profile.save(name):
		profile_error.text = "Введи имя или никнейм." if name.is_empty() else "Не удалось сохранить имя. Попробуй ещё раз."
		profile_error.show()
		return
	var next := profile_next
	close_profile()
	refresh_options()
	if next.is_valid():
		next.call()

# ---------------------------------------------------------------- co-op room page

## Three ways in, then a shared lobby and hero selection. Only creation has a visibility setting.
func build_coop_page() -> void:
	var stack := page_head(coop_page, "Сетевая игра", back_coop, 560.0 if touch else 640.0)
	coop_back = stack.get_node("PageBack")
	coop_back.custom_minimum_size.y = 54 if touch else 40
	coop_heading = stack.get_node("PageTitle")
	coop_status = Style.paragraph(stack, "", 16)
	coop_status.hide()

	coop_entry = Style.column(stack, 12)
	coop_entry.name = "CoopEntry"
	coop_hub = Style.column(coop_entry, 8 if touch else 12)
	coop_hub.name = "CoopHub"
	Style.paragraph(coop_hub, "Объединяйтесь с друзьями и защищайте один лагерь.", 17)
	coop_route_card(coop_hub, "OpenCreateRoom", "Создать комнату", "Начать свою игру и позвать друзей", "squad", CoopPage.CREATE)
	coop_browse = coop_route_card(coop_hub, "BrowseRooms", "Публичные комнаты", "Открытый список игр", "eye", CoopPage.BROWSE)
	coop_route_card(coop_hub, "OpenJoinRoom", "Войти по коду", "Есть код или ссылка от друга", "next", CoopPage.JOIN)

	coop_lan_route = coop_route_card(coop_hub, "OpenLanRooms", "По локальной сети", "Игры в одной сети Wi-Fi или Ethernet", "eye", CoopPage.LAN)
	coop_catalog = Style.column(coop_entry, 8)
	coop_catalog.name = "CoopCatalog"
	coop_lan_note = Style.paragraph(coop_catalog, "Подключитесь к одной сети. Для поиска может понадобиться интернет; перед входом проверим прямое локальное соединение.", 16)
	coop_lan_create = button("Создать локальную комнату", coop_catalog, create_room, true, "squad")
	coop_lan_create.name = "CreateLanRoom"
	coop_rooms_note = Style.paragraph(coop_catalog, "", 16)
	coop_list = ItemList.new()
	coop_list.name = "PublicRooms"
	coop_list.custom_minimum_size.y = 110 if touch else 180
	coop_list.add_theme_stylebox_override("panel", Style.flat(Style.TILE, 8))
	coop_list.add_theme_stylebox_override("focus", Style.focus_ring())
	coop_list.add_theme_font_override("font", Style.display(500))
	coop_list.add_theme_font_size_override("font_size", 17)
	coop_list.add_theme_constant_override("v_separation", 12)
	coop_list.add_theme_color_override("font_color", Style.LIGHT)
	for state in ["font_selected_color", "font_hovered_color", "font_hovered_selected_color"]:
		coop_list.add_theme_color_override(state, Color.WHITE)
	coop_list.item_selected.connect(func(_index: int): _sync_coop_controls())
	coop_list.item_activated.connect(func(_index: int): _join_selected_room())
	coop_catalog.add_child(coop_list)
	preload("res://scripts/menu_touch_scroll.gd").attach(coop_list)
	coop_list_join = button("Войти в выбранную комнату", coop_catalog, _join_selected_room, true, "play")
	coop_list_join.name = "JoinSelectedRoom"
	coop_list_join.custom_minimum_size.y = 54 if touch else 48
	var navigation := Style.row(coop_catalog, 8)
	coop_refresh = button("Обновить список", navigation, func(): load_public_rooms(), false, "reload")
	coop_refresh.name = "RefreshRooms"
	coop_refresh.custom_minimum_size.y = 54 if touch else 48
	coop_refresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coop_next = button("Следующие комнаты", navigation, func(): load_public_rooms(coop_cursor), false, "next")
	coop_next.name = "NextRooms"
	coop_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	coop_join_form = Style.column(coop_entry, 10)
	coop_join_form.name = "CoopJoinForm"
	Style.paragraph(coop_join_form, "Введи код комнаты или вставь ссылку, которую прислал друг.", 17)
	coop_code = coop_text_field(coop_join_form, "RoomCode",
		"Код из 5 символов или ссылка" if CoopClient.uses_legacy() else "Код из 6 цифр или ссылка", 512)
	coop_code.text_submitted.connect(func(_text): join_room(coop_code.text))
	coop_join_button = button("Войти в комнату", coop_join_form, func(): join_room(coop_code.text), true, "play")
	coop_join_button.name = "JoinRoom"
	coop_join_button.custom_minimum_size.y = 54 if touch else 48

	coop_create_form = Style.column(coop_entry, 10)
	coop_create_form.name = "CoopCreateForm"
	var visibility := Style.column(coop_create_form, 6)
	visibility.visible = not CoopClient.uses_legacy()
	Style.caption(visibility, "Кто может войти")
	var modes := Style.row(visibility, 8)
	coop_private_button = mode_tab(modes, "По приглашению", 1)
	coop_private_button.name = "RoomModePrivate"
	coop_public_button = mode_tab(modes, "Все игроки", 0)
	coop_public_button.name = "RoomModePublic"
	coop_visibility_note = Style.paragraph(visibility, "", 16)
	coop_invite_code = Style.column(visibility, 4)
	Style.caption(coop_invite_code, "Свой код · необязательно")
	coop_create_code = coop_text_field(coop_invite_code, "PreferredRoomCode", "6 цифр или оставь пустым для случайного кода", 6)
	coop_create_code.text_submitted.connect(func(_text): create_room())
	coop_create_button = button("Создать комнату", coop_create_form, create_room, true, "squad")
	coop_create_button.name = "CreateRoom"
	coop_create_button.custom_minimum_size.y = 54 if touch else 52
	_style_mode_buttons()

	coop_room = Style.column(stack, 10 if touch else 16)
	coop_room.name = "CoopRoom"
	var lobby_line := Style.row(coop_room, 8)
	coop_title = Style.text(lobby_line, "", 16, Style.SOFT, true, 500)
	coop_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coop_indicator = preload("res://scripts/ui/relay_indicator.gd").new()
	lobby_line.add_child(coop_indicator)
	coop_players = GridContainer.new()
	coop_players.name = "CoopPlayers"
	coop_players.columns = 2
	coop_players.add_theme_constant_override("h_separation", 8)
	coop_players.add_theme_constant_override("v_separation", 8)
	coop_room.add_child(coop_players)
	coop_go = button("Выбрать бойца", coop_room, open_heroes, true, "play")
	coop_go.name = "StartTogether"
	coop_go.custom_minimum_size.y = 50 if touch else 60
	coop_go.add_theme_font_size_override("font_size", 20)
	coop_wait = Style.text(coop_room, "Ждём, пока командир начнёт игру…", 17, Style.SOFT, true, 500)
	coop_wait.custom_minimum_size.y = coop_go.custom_minimum_size.y
	coop_wait.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	# how the others get in
	coop_invite = Style.box(coop_page, Style.flat(Style.SURFACE, 16 if touch else 24))
	coop_invite.name = "CoopInvite"
	coop_invite.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	coop_invite.grow_vertical = Control.GROW_DIRECTION_BOTH
	HudScript.set_offsets(coop_invite, Vector4(-310 if touch else -400, 0, 0, 0))
	var words := Style.column(coop_invite, 10 if touch else 14)
	coop_share = Style.column(words, 6)
	coop_lan_invite = Style.paragraph(words, "Друзья найдут комнату через «По локальной сети». Код не нужен.", 16)
	var private_code := Style.column(coop_share, 6)
	private_code.name = "InviteCode"
	Style.caption(private_code, "Код комнаты")
	coop_code_big = Style.text(private_code, "", 40 if touch else 52, Style.LIGHT, true, 700)
	coop_code_big.add_theme_font_override("font", Style.display(700, 4))
	var copy_code := button("Скопировать код", private_code, copy_code_text, false, "copy")
	copy_code.name = "CopyCode"
	Style.caption(coop_share, "Ссылка для друзей")
	coop_link = LineEdit.new()
	coop_link.name = "RoomLink"
	coop_link.editable = false
	coop_link.add_theme_font_size_override("font_size", 14)
	coop_share.add_child(coop_link)
	var copy := button("Скопировать ссылку", coop_share, copy_link, false, "copy")
	copy.name = "CopyLink"
	var leave := button("Выйти из комнаты", words, leave_coop_room, false, "exit", true)
	leave.name = "LeaveRoom"
	leave.add_theme_color_override("font_color", Style.SALMON)

func coop_route_card(parent: Control, node_name: String, title: String, hint: String, icon: String, route: CoopPage) -> Button:
	var card := button(title, parent, show_coop_view.bind(route))
	card.name = node_name
	card.custom_minimum_size.y = 64 if touch else 74
	Style.hide_button_text(card)
	var line := Style.row(card, 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	Style.glyph(line, icon, 24, Style.ORANGE)
	var words := Style.column(line, 3)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Style.text(words, title, 22, Style.LIGHT, true, 700)
	Style.text(words, hint, 15, Style.SOFT)
	Style.glyph(line, "next", 16, Style.SOFT)
	return card

func coop_text_field(parent: Control, node_name: String, hint: String, limit: int) -> LineEdit:
	var field := LineEdit.new()
	field.name = node_name
	field.placeholder_text = hint
	field.max_length = limit
	field.custom_minimum_size.y = 54 if touch else 48
	field.add_theme_font_size_override("font_size", 17)
	parent.add_child(field)
	return field

func mode_tab(parent: Control, title: String, mode: int) -> Button:
	var widget := HudScript.TapButton.new()
	Style.tab(widget, title, 17)
	widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	widget.custom_minimum_size.y = 54 if touch else 44
	widget.pressed.connect(set_coop_mode.bind(mode))
	parent.add_child(widget)
	return widget

func copy_code_text() -> void:
	DisplayServer.clipboard_set(coop_code_big.text)
	_set_coop_status("Код скопирован.")

func _apply_coop_visibility() -> void:
	var inside := coop != null and coop.in_room()
	coop_entry.visible = not inside
	coop_hub.visible = not inside and coop_view == CoopPage.HUB
	coop_catalog.visible = not inside and coop_view in [CoopPage.BROWSE, CoopPage.LAN]
	coop_lan_note.visible = _lan_view()
	coop_lan_create.visible = _lan_view()
	coop_share.visible = not _lan_view()
	coop_lan_invite.visible = _lan_view()
	coop_join_form.visible = not inside and coop_view == CoopPage.JOIN
	coop_create_form.visible = not inside and coop_view == CoopPage.CREATE
	coop_heading.text = "КОМНАТА" if inside else ["СЕТЕВАЯ ИГРА", "ПУБЛИЧНЫЕ КОМНАТЫ", "ВХОД ПО КОДУ", "НОВАЯ КОМНАТА", "ПО ЛОКАЛЬНОЙ СЕТИ"][coop_view]
	if inside and _lan_view():
		coop_heading.text = "ЛОКАЛЬНАЯ СЕТЬ"
	coop_room.visible = inside
	coop_invite.visible = inside
	coop_back.visible = not inside          # out of a room only by its own button
	if inside:
		coop_go.show()
		coop_wait.hide()

func ensure_coop() -> void:
	if coop != null:
		return
	coop = CoopClient.new()
	coop.name = "CoopClient"
	add_child(coop)
	coop.room_changed.connect(refresh_coop)
	coop.failed.connect(func(message: String):
		if coop_pending == "list":
			coop_rooms_note.text = "Не удалось загрузить список. Попробуй обновить его."
		coop_pending = ""
		coop_play_confirmed = false
		coop_starting = false
		if waiting and not coop.in_room():
			waiting = false
			web_loading = OS.has_feature("web") and not ready_to_play()
			if is_instance_valid(game):
				game.start_waiting = false
			if OS.has_feature("web"):
				JavaScriptBridge.eval("window.campZLoadingDone && window.campZLoadingDone('cancel')", true)
			else:
				loading.close()
		if is_instance_valid(coop_status):
			if not coop.in_room() and (hero_page.visible or (season_pick_room and season_page_open())):
				open_coop()
			_set_coop_status(message, true)
			_sync_coop_controls()
		refresh_coop())
	coop.started.connect(start_coop)
	coop.rooms_listed.connect(show_public_rooms)

func open_coop() -> void:
	ensure_coop()
	home.hide()
	utility.hide()
	if hero_page.visible:
		frame_menu_hero(false)
	hero_page.hide()
	coop_page.show()
	set_backdrop(0.74, 0.9)
	coop_browse.visible = not CoopClient.uses_legacy()
	coop_lan_route.visible = not CoopClient.uses_legacy()
	refresh_coop()

func back_coop() -> void:
	if coop.in_room():
		return # leaving is deliberate, via the lobby's own button
	if coop_view != CoopPage.HUB:
		show_coop_view(CoopPage.HUB)
	else:
		close_coop()

func leave_coop_room() -> void:
	coop.leave()
	show_coop_view(CoopPage.HUB)

func close_coop() -> void:
	coop_menu_room = ""
	coop_play_confirmed = false
	coop_starting = false
	coop_pending = ""
	coop_view = CoopPage.HUB
	if coop != null:
		coop.leave()
		coop.lan_only = false
	_set_coop_status("")
	coop_page.hide()
	show_home()

func _lan_view() -> bool:
	return coop_view == CoopPage.LAN

func _lan_guest_waiting() -> bool:
	return _lan_view() and coop != null and coop.in_room() and not coop.is_host() and not coop.lan_ready()

func show_coop_view(view: CoopPage) -> void:
	ensure_coop()
	if coop.in_room() or (view in [CoopPage.BROWSE, CoopPage.LAN] and CoopClient.uses_legacy()):
		return
	var lan := view == CoopPage.LAN
	if not coop_pending.is_empty() or coop.lan_only != lan:
		coop.leave()
	coop_pending = ""
	coop.lan_only = lan
	coop_view = view
	_set_coop_status("")
	if view == CoopPage.CREATE:
		coop_private = true
		coop_create_code.clear()
		_style_mode_buttons()
	refresh_coop()
	_sync_coop_controls()
	if view in [CoopPage.BROWSE, CoopPage.LAN]:
		load_public_rooms()
	elif not touch and view == CoopPage.JOIN and coop_join_form.is_visible_in_tree():
		coop_code.grab_focus()

func _set_coop_status(message: String, error := false) -> void:
	coop_status.text = message
	coop_status.visible = not message.is_empty()
	coop_status.add_theme_color_override("font_color", Style.SALMON if error else Style.SOFT)

func _sync_coop_controls() -> void:
	var busy := not coop_pending.is_empty()
	coop_join_button.disabled = busy
	coop_create_button.disabled = busy
	coop_lan_create.disabled = busy
	coop_public_button.disabled = busy
	coop_private_button.disabled = busy
	coop_code.editable = not busy
	coop_create_code.editable = not busy
	coop_refresh.disabled = busy
	coop_next.visible = not coop_cursor.is_empty()
	coop_next.disabled = busy
	coop_list_join.disabled = busy or coop_list.get_selected_items().is_empty()

func set_coop_mode(mode: int) -> void:
	if coop_view == CoopPage.CREATE and coop_pending.is_empty():
		coop_private = mode == 1
		_set_coop_status("")
	_style_mode_buttons()

func _style_mode_buttons() -> void:
	coop_public_button.set_pressed_no_signal(not coop_private)
	coop_private_button.set_pressed_no_signal(coop_private)
	coop_invite_code.visible = coop_private
	coop_visibility_note.text = "Войти могут друзья с кодом или ссылкой." if coop_private else "Комнату видно в открытом списке. Друзьям можно отправить ссылку."

func load_public_rooms(after := "") -> void:
	if coop_view not in [CoopPage.BROWSE, CoopPage.LAN] or not coop_pending.is_empty():
		return
	coop_pending = "list"
	coop_cursor = ""
	coop_list.clear()
	coop_public_ids.clear()
	coop_list.hide()
	coop_list_join.hide()
	coop_rooms_note.text = "Ищем локальные комнаты…" if _lan_view() else "Загружаем открытые комнаты…"
	_set_coop_status("")
	_sync_coop_controls()
	coop.list_public(after)

func show_public_rooms(rooms: Array, next_cursor: String) -> void:
	if not coop_catalog.is_visible_in_tree():
		return
	coop_pending = ""
	coop_list.clear()
	coop_public_ids.clear()
	for room: Dictionary in rooms:
		if not CoopClient.is_room_id(str(room.id)):
			continue
		var caption := "Комната %s  ·  %d / %d" % [str(room.id).right(6).to_upper(), room.players, room.limit]
		if _lan_view():
			caption += "  ·  Идёт игра" if room.active else "  ·  В ожидании"
		elif room.active:
			caption += "  ·  В игре"
		var index := coop_list.add_item(caption)
		coop_list.set_item_disabled(index, room.players >= room.limit)
		coop_public_ids.append(room.id)
	coop_cursor = next_cursor
	var has_rooms := not coop_public_ids.is_empty()
	coop_list.visible = has_rooms
	coop_list_join.visible = has_rooms
	if has_rooms:
		coop_rooms_note.text = "Можно войти и в уже начатую игру, если есть свободное место." if _lan_view() else "Выбери комнату из списка."
	else:
		coop_rooms_note.text = "Локальных комнат пока нет. Можно создать свою." if _lan_view() else "На этой странице нет открытых комнат. Можно создать свою."
	_sync_coop_controls()

func _join_selected_room() -> void:
	var selected := coop_list.get_selected_items()
	if not selected.is_empty() and selected[0] < coop_public_ids.size() and not coop_list.is_item_disabled(selected[0]):
		join_public_room(coop_public_ids[selected[0]])

func _begin_room_request(message: String) -> void:
	coop_pending = "room"
	_set_coop_status(message)
	_sync_coop_controls()

func create_room() -> void:
	if coop_view not in [CoopPage.CREATE, CoopPage.LAN] or not coop_pending.is_empty() or coop.in_room():
		return
	var legacy := CoopClient.uses_legacy()
	var private_room := not _lan_view() and (legacy or coop_private)
	var preferred := coop_create_code.text.strip_edges() if private_room and not legacy else ""
	if not preferred.is_empty() and not CoopClient.is_numeric_code(preferred):
		_set_coop_status("Свой код должен состоять из шести цифр.", true)
		coop_create_code.grab_focus()
		return
	if _needs_player_name(coop_page, create_room):
		return
	_begin_room_request("Создаём комнату…")
	coop.create(Profile.display_name(), hero_id(), private_room, preferred)

func join_public_room(id: String) -> void:
	if not CoopClient.is_room_id(id) or not coop_pending.is_empty() or coop.in_room():
		return
	if _needs_player_name(coop_page, join_public_room.bind(id)):
		return
	_begin_room_request("Входим в комнату…")
	coop.join_public(id, hero_id(), Profile.display_name())

func join_room(value: String) -> void:
	if _lan_view() or not coop_pending.is_empty() or coop.in_room():
		return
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
		_set_coop_status("Введи код комнаты или вставь ссылку приглашения.", true)
		return
	coop_code.text = clean
	if _needs_player_name(coop_page, join_room.bind(clean)):
		return
	_begin_room_request("Входим в комнату…")
	coop.join(clean, Profile.display_name(), hero_id())

func copy_link() -> void:
	DisplayServer.clipboard_set(coop_link.text)
	_set_coop_status("Ссылка скопирована.")

func refresh_coop() -> void:
	if not is_instance_valid(coop_page) or coop == null:
		return
	var inside := coop.in_room()
	if inside and game != null:
		game.prepare_coop_heroes(coop)     # the friends' heroes load behind the menu, not when they appear in the run
	if inside:
		var title := "Публичная комната" if coop.code.is_empty() else "Приватная комната"
		if _lan_view():
			title = "Локальная комната"
		if CoopClient.is_numeric_code(coop.code):
			title += " " + coop.code
		coop_title.text = "%s  ·  %d / %d" % [title, coop.players.size(), coop.room_size]
		coop_link.text = "" if _lan_view() else coop.invite_link()
		coop_code_big.text = coop.code
		coop_code_big.get_parent().visible = not coop.code.is_empty()
		_rebuild_coop_players()
		if coop_pending == "room":
			coop_pending = ""
			_set_coop_status("Ты хозяин комнаты." if coop.is_host() else "Ты в комнате.")
			_sync_coop_controls()
	_apply_coop_visibility()
	coop_indicator.refresh(coop, inside)
	if not inside:
		coop_menu_room = ""
		refresh_coop_play()
		return
	var joined_room := coop.room_id if not coop.room_id.is_empty() else coop.code
	if joined_room != coop_menu_room and not waiting and not coop_starting and (game == null or not game.active):
		coop_menu_room = joined_room
		coop_play_confirmed = false
		open_heroes()
	else:
		if season_page_open() and season_pick_room and not coop_play_confirmed:
			var read_only := not coop.is_host() or coop.room_started or coop.legacy
			if read_only != is_instance_valid(season_wait_label):
				show_run_season()
		refresh_coop_play()
		if coop_play_confirmed and coop.room_started and coop.room_season >= 0:
			start_coop()

## Who is in the room: portrait, name, class; then the free places.
func _rebuild_coop_players() -> void:
	for child in coop_players.get_children():
		coop_players.remove_child(child)
		child.queue_free()
	var ids := coop.players.keys()
	ids.sort()
	var slim: bool = coop.room_size > 4 or touch
	for slot in coop.room_size:
		var taken: bool = slot < ids.size()
		var panel := tile(coop_players, 4)
		panel.custom_minimum_size.y = 46 if slim else 68
		var line := Style.row(panel, 12)
		if not taken:
			Style.glyph(line, "person", 20, Color(Style.LIGHT, 0.3))
			Style.text(line, "Свободно", 16, Style.MUT, true, 500)
			continue
		var id = ids[slot]
		var member: Dictionary = coop.players[id]
		if _lan_view() and id != coop.me and not coop.lan_ready():
			Style.glyph(line, "person", 20, Style.MUT)
			Style.text(line, "Проверяем соединение…", 16, Style.MUT, true, 500)
			continue
		var known: bool = Rules.heroes().has(member.hero)
		if known:
			var face := Style.graphic(line, Style.portrait(member.hero))
			face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			face.custom_minimum_size.x = 34 if slim else 48
		var words := Style.column(line, 0)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		var who := Style.text(words, "%s (вы)" % Profile.display_name() if id == coop.me else str(member.name), 17 if slim else 20, Style.LIGHT, true)
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var role := str(Rules.heroes()[member.hero].title) if known else str(member.hero)
		Style.text(words, role + (", командир" if id == coop.host else ""), 13, Style.ORANGE if id == coop.host else Style.SOFT)

## A relay start only permits entry; every member confirms their own hero, even in an active room.
func start_coop() -> void:
	if _lan_guest_waiting():
		refresh_coop_play()
		return
	if not coop_play_confirmed or coop.room_season < 0 or coop_starting or waiting or (game != null and game.active):
		refresh_coop_play()
		return
	if orientation_prompt.visible:
		coop_play_confirmed = false
		refresh_coop_play()
		return
	coop_starting = true
	if game != null:
		if game.hero_id != hero_id():
			game.choose_hero(hero_id(), false)
		game.join_coop(coop)
	start()

## LineEdit cannot focus a screen touch without mouse emulation; TapButtons handle their own taps.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		focus_text_field_at(event.position)

func focus_text_field_at(at: Vector2) -> void:
	if is_instance_valid(profile_page) and profile_page.is_visible_in_tree():
		Profile.focus_at(profile_field, at)
		return
	for field in [coop_code, coop_create_code]:
		if is_instance_valid(field) and field.editable and field.is_visible_in_tree() \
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
		if profile_page.visible:
			if profile_back.visible:
				close_profile()
		elif coop_page.visible:
			back_coop()
		elif hero_page.visible:
			back_from_heroes()
		elif utility.visible:
			back_from_utility()
		else:
			show_home()
		get_viewport().set_input_as_handled()
	elif hero_page.visible and event.keycode in [KEY_LEFT, KEY_RIGHT]:
		cycle_hero(-1 if event.keycode == KEY_LEFT else 1)
		get_viewport().set_input_as_handled()
