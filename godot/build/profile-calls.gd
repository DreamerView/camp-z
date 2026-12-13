extends SceneTree
# Freeze audit, part 2: how long single game calls take on the main thread (first call and a repeat), and how long
# the frame after them takes to draw (first draws of new materials compile shaders).
#   godot --path . --rendering-driver opengl3 -s build/profile-calls.gd
var game

func _initialize() -> void:
	run.call_deferred()

func timed(name: String, body: Callable) -> void:
	await process_frame
	var t := Time.get_ticks_usec()
	body.call()
	var call_ms := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	await process_frame
	var draw_ms := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	await process_frame
	var next_ms := (Time.get_ticks_usec() - t) / 1000.0
	print("CALL %-28s %7.1f ms   next frame %6.1f ms   then %6.1f ms" % [name, call_ms, draw_ms, next_ms])

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	for i in 30:
		await process_frame
	await timed("start_game", func(): menu.start())
	game.invincible = 99999.0
	game.camp.fortify(99999.0)
	game.gold = 99999
	for i in 60:
		await process_frame
	await timed("jump", func(): game.jump())
	await timed("shoot (first)", func(): game.fire_delay = 0; game.shoot())
	await timed("shoot (again)", func(): game.fire_delay = 0; game.shoot())
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	await timed("equip shotgun", func(): game.equip("shotgun"))
	await timed("equip m4", func(): game.equip("m4"))
	await timed("equip ak47", func(): game.equip("ak47"))
	await timed("camp menu on", func(): game.set_camp_menu(true))
	await timed("camp menu off", func(): game.set_camp_menu(false))
	await timed("camp menu on again", func(): game.set_camp_menu(true))
	game.set_camp_menu(false)
	await timed("armory upgrade done", func(): game.camp.start_upgrade("armory"); game.camp.step(9999.0))
	await timed("guard reports", func(): game.camp.start_upgrade("hq"); game.camp.step(9999.0); game.camp_guards.step(game, game.camp, 0.1))
	var before_recruit: Vector2 = game.hero_at
	var candidate = game.squad.waiting[0]
	game.place_hero(candidate.at + Vector2(0.12, 0))
	game.hero_floor = candidate.floor_height
	await timed("recruit_nearby", func(): game.recruit_nearby())
	game.place_hero(before_recruit)
	game.squad.place(game, candidate, before_recruit + Vector2(-1, 1))
	for i in 300:
		await process_frame
	await timed("start_night", func(): game.phase_time = 0.0)
	for kind in Rules.ENEMIES:
		await timed("spawn %s (first)" % kind, func(): game.spawn_enemy(kind))
		await timed("spawn %s (again)" % kind, func(): game.spawn_enemy(kind))
	await timed("kill one", func(): game.kill_enemy(0, game.enemies[0]))
	await timed("hurt hero", func(): game.invincible = 0; game.hurt_hero(5))
	game.invincible = 99999.0
	await timed("notice", func(): game.ui.notice("test"))
	await timed("announce", func(): game.ui.announce("НОЧЬ 02", "test"))
	await timed("hud refresh", func(): game.ui.refresh())
	game.remaining = 0
	for i in range(game.enemies.size() - 1, -1, -1):
		game.kill_enemy(i, game.enemies[i])
	await timed("start_day", func(): game.start_day())
	quit()

const Rules = preload("res://scripts/rules.gd")
