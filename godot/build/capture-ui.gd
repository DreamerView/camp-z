extends SceneTree
## Every screen of the interface, one picture each, into build/qa/ui-after (ADR-0045).
## Run with an isolated profile (APPDATA), a window and no --headless:
##   godot --path . -s build/capture-ui.gd --resolution 1280x720
##   godot --path . -s build/capture-ui.gd --resolution 1820x840 -- touch
##   ... -- only=menu | only=game
const OUT := "res://build/qa/ui-after/"
var prefix := "pc-"

func _initialize() -> void:
	create_timer(280.0).timeout.connect(quit)
	capture.call_deferred()

func wait(frames: int) -> void:
	for i in frames:
		await process_frame

func save(title: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT + prefix + title + ".png")

func capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var args := OS.get_cmdline_user_args()
	if args.has("touch"):
		load("res://scripts/hud.gd").force_touch = true
		prefix = "phone-"
	if not args.has("only=game"):
		await menu_pages()
	if not args.has("only=menu"):
		await game_pages()
	print("PASS capture-ui")
	quit()

func menu_pages() -> void:
	var boot = load("res://boot.tscn").instantiate()
	root.add_child(boot)
	await wait(3)
	await save("01-first-frame")
	while not boot.ready_to_play():
		await process_frame
	await wait(100)
	await save("02-home")
	boot.open_heroes()
	await wait(90)
	await save("03-heroes")
	boot.cycle_hero(3)
	await wait(60)
	await save("04-heroes-other")
	for page in [["05-equipment", boot.show_equipment], ["06-training", boot.show_controls], ["07-settings", boot.show_settings], ["08-about", boot.show_about], ["09-news", boot.show_updates]]:
		page[1].call()
		await wait(20)
		await save(page[0])
	boot.open_coop(false)
	boot.show_public_rooms([
		{"id": "1234567890abcdef1234567890abcdef", "players": 2, "limit": 4, "active": true},
		{"id": "2234567890abcdef1234567890abcd11", "players": 8, "limit": 8, "active": true},
		{"id": "3234567890abcdef1234567890abcd22", "players": 1, "limit": 4, "active": false}], "")
	await wait(20)
	await save("10-coop")
	var client = boot.coop
	room(client, 4)
	boot.refresh_coop()
	await wait(20)
	await save("11-coop-room")
	room(client, 8)
	boot.refresh_coop()
	await wait(10)
	await save("12-coop-room-8")
	boot.loading.open()
	boot.loading.report(0.46, "Будим зомби…")
	await wait(50)
	await save("13-loading")
	boot.queue_free()
	await wait(10)

func room(client, places: int) -> void:
	client.code = "482915"
	client.room_id = "1234567890abcdef1234567890abcdef"
	client.room_size = places
	client.me = 1
	client.host = 1
	client.players = {1: {"name": "Игрок", "hero": "engineer"}, 2: {"name": "Боря", "hero": "woman_ranger"}, 3: {"name": "Светлана", "hero": "doctor"}}

func hold(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func game_pages() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	await wait(120)
	game.start_game()
	await wait(40)
	await save("20-day-signal")
	await wait(160)
	await save("21-day")
	game.gold = 1250
	for id in ["shotgun", "m4", "m14"]:
		game.weapons[id] = true
	game.equip("m4")
	game.medkits = 2
	game.armor = 60.0
	game.hero_hp = 41.0
	hold(KEY_W, true)
	hold(KEY_SHIFT, true)
	await wait(60)
	game.ui.notice("Куплено: Автомат M4")
	await wait(6)
	await save("22-armed-sprint")
	hold(KEY_W, false)
	hold(KEY_SHIFT, false)
	game.start_reload()
	game.ui.toggle_ability_details()
	await wait(16)
	await save("23-ability-reload")
	game.ui.toggle_ability_details()
	var hq: Rect2 = game.camp_level().structure_rect("hq")
	game.hero_at = hq.get_center() + Vector2(0.0, 2.85)
	await wait(40)
	await save("24-prompt")
	game.set_physics_process(false)
	for tab in ["camp", "shop", "medpost", "supply", "staff"]:
		game.ui.camp_menu.show_tab(tab)
		game.set_camp_menu(true)
		game.ui.refresh()
		await wait(12)
		await save("25-journal-" + tab)
	game.set_camp_menu(false)
	game.set_physics_process(true)
	await wait(10)
	game.hero_hp = game.hero_max_hp
	game.start_night()
	await wait(45)
	await save("26-night-banner")
	for i in 14:
		game.spawn_enemy()
	game.kill_streak = 4
	game.kill_streak_left = 3.6
	game.ui.refresh()
	await wait(4)
	await save("27-night")
	var kinds: Array = load("res://scripts/rules.gd").ENEMIES.keys().filter(func(k): return load("res://scripts/rules.gd").ENEMIES[k].get("boss", false))
	if not kinds.is_empty():
		var before: int = game.enemies.size()
		game.spawn_enemy(kinds[0])
		print("boss spawned: ", game.enemies.size() > before)
	game.ui.night_view.banner_time = 0.01
	await wait(60)
	await save("28-boss")
	game.perks = {"vitality": 1, "legs": 2}
	game.set_pause(true)
	await wait(12)
	await save("30-pause")
	game.ui.show_menu("settings")
	await wait(12)
	await save("31-settings")
	game.set_pause(false)
	var offered: Array[String] = ["vitality", "firepower", "legs"]
	game.night = 4
	game.perk_choices = offered
	game.ui.show_menu("perk")
	await wait(12)
	await save("32-perk")
	game.perk_choices.clear()
	game.night = 6
	game.score = 12500
	game.kills = 187
	game.ui.show_menu("result")
	await wait(12)
	await save("33-result")
	game.ui.hide_menu()
	game.ui.rotate_screen.show()
	await wait(20)
	await save("34-rotate")
