extends SceneTree
# Freeze audit, part 4: a frozen night fight (90 zombies around the camp, turrets, walls, the squad) and each
# per-tick piece of Game.tick called many times in a row, in microseconds per call: stable numbers to compare
# before / after an optimization, unlike a live fight.
#   godot --path . --rendering-driver opengl3 -s build/profile-bench.gd
var game

func _initialize() -> void:
	run.call_deferred()

func bench(name: String, times: int, body: Callable) -> void:
	var t := Time.get_ticks_usec()
	for i in times:
		body.call()
	print("BENCH %-26s %8.1f us/call" % [name, float(Time.get_ticks_usec() - t) / times])

func run() -> void:
	seed(7)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	menu.start()
	for i in 30:
		await process_frame
	game.invincible = 99999.0
	game.camp_hp = 99999.0
	game.gold = 99999
	game.equip("m4")
	preload("res://build/check-squad.gd").add_fighters(game, game.Rules.SQUAD_MAX)
	for spot in [Vector2(4, 4), Vector2(-4, 4), Vector2(4, -4), Vector2(-4, -4)]:
		game.make_building("turret", spot)
	for spot in [Vector2(0, 6), Vector2(2, 6), Vector2(-2, 6)]:
		game.make_building("wall", spot)
	game.phase_time = 0.0
	for i in 5:
		await process_frame
	game.remaining = 0
	for i in 90:
		game.spawn_enemy()
	for e in game.enemies:               # a ring 6..16 m around the camp, as in a big wave
		var angle := randf() * TAU
		e.at = Vector2.from_angle(angle) * randf_range(6.0, 16.0)
	game.set_physics_process(false)
	await process_frame
	var d := 1.0 / 60.0
	var hero_range := float(game.Rules.WEAPONS[game.weapon].range)
	print("enemies %d, fighters %d, buildings %d" % [game.enemies.size(), game.squad.fighters.size(), game.buildings.size()])
	bench("nearest_target hero", 400, func(): game.nearest_target(game.hero_at, hero_range, null, 0.15))
	bench("obstacle_hit", 4000, func(): game.obstacle_hit(Vector3(0, 1, 9), Vector3(9, 1, -9), null, 0.1))
	bench("solid_hit", 4000, func(): game.solid_hit(game.hero_at, Vector2(8, 8), null, 0.15))
	bench("terrain_near", 4000, func(): game.world.terrain_near(Vector2(0, 9), Vector2(9, -9), 2.3))
	var e = game.enemies[3]
	bench("hunt_target", 20000, func(): game.hunt_target(e))
	bench("enemy_target", 20000, func(): game.enemy_target(e.at))
	bench("stalk", 20000, func(): game.stalk(e, Vector2.ZERO))
	bench("try_enemy_jump", 20000, func(): game.try_enemy_jump(e, Vector2.ZERO))
	bench("resolve_enemy_hits", 20000, func(): e.attack = 9.0; game.resolve_enemy_hits(e))
	bench("anim.move", 20000, func(): e.anim.move(1.2, d))
	var keep: Array = []
	for x in game.enemies:
		keep.append(x.at)
	bench("step_enemies (90)", 200, func():
		for i in game.enemies.size():
			game.enemies[i].at = keep[i]
			game.enemies[i].attack = 9.0
		game.step_enemies(d))
	bench("step_player", 400, func(): game.fire_delay = 9.0; game.step_player(d))
	bench("step_player + auto aim", 200, func(): game.auto_aim = true; game.fire_delay = 0; game.reload_time = 0; game.ammo = 30; game.step_player(d))
	game.auto_aim = false
	bench("squad.step", 400, func(): game.squad.step(game, d))
	bench("step_buildings", 400, func():
		for b in game.buildings:
			b.cooldown = 0
		game.step_buildings(d)
		for p in game.projectiles:
			game.release(game.tracer_pool, p.node)
		game.projectiles.clear())
	quit()
