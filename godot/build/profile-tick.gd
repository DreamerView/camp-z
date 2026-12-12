extends SceneTree
# Freeze audit, part 3: a night fight with Game.tick replaced by the same steps timed one by one, so a long frame
# says which step it spent its time in. Night 6, a big wave, the specials, the squad, the camp's guards, auto fire.
#   godot --path . --rendering-driver opengl3 -s build/profile-tick.gd [-- --camp=2|--camp=3]
# --camp=2: the survivors' camp (camp level 2) built as well: palisade, staff, a fourth guard, electric lamps;
# --camp=3: the military outpost too: metal fence, four sentries on the towers, two more staff, floodlights.
const SLOW_MS := 12.0
var game
var totals := {}
var worst := {}
var slow: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func step(name: String, body: Callable, parts: Array) -> void:
	var t := Time.get_ticks_usec()
	body.call()
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	totals[name] = totals.get(name, 0.0) + ms
	worst[name] = maxf(worst.get(name, 0.0), ms)
	if ms > 1.0:
		parts.append("%s %.1f" % [name, ms])

func tick(delta: float) -> void:
	var parts := []
	var t := Time.get_ticks_usec()
	step("player", func(): game.step_player(delta), parts)
	step("phase", func(): game.step_phase(delta), parts)
	step("camp", func(): game.step_camp(delta); game.camp_guards.step(game, game.camp, delta), parts)
	step("projectiles", func(): game.step_projectiles(delta), parts)
	step("enemies", func(): game.step_enemies(delta), parts)
	step("squad", func(): game.squad.step(game, delta), parts)
	step("effects", func(): game.step_effects(delta), parts)
	step("light", func(): game.world.light_for_night(game.phase == "night", delta), parts)
	game.hud_delay -= delta
	if game.hud_delay <= 0:
		game.hud_delay = 0.10
		step("hud", func(): game.ui.refresh(), parts)
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	if ms > SLOW_MS:
		slow.append("  tick %6.1f ms  enemies %3d  projectiles %3d  fighters %d  |  %s" % [ms, game.enemies.size(), game.projectiles.size(), game.squad.fighters.size(), ", ".join(parts)])

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	menu.start()
	for i in 30:
		await process_frame
	game.invincible = 99999.0
	game.camp.fortify(99999.0)
	game.gold = 99999
	game.place_hero(game.Rules.CAMP_AT + Vector2(4.15, -5.5))
	game.equip("m4")
	preload("res://build/check-squad.gd").add_fighters(game, game.Rules.SQUAD_MAX)
	# the camp at its top: every structure at level 4, three guards on patrol (they stand in for the turrets of
	# the old benchmark: the same kind of shooting load)
	for id in game.camp.order:
		while not game.camp.of(id).maxed():
			game.camp.start_upgrade(id)
			game.camp.step(9999.0)
	var camp_target := 3 if OS.get_cmdline_user_args().has("--camp=3") else (2 if OS.get_cmdline_user_args().has("--camp=2") else 1)
	while game.camp.camp_level < camp_target:
		game.gold = 99999
		game.upgrade_camp()
		game.camp.step(game.camp.camp_left + 0.01)
		print("CAMP level %d" % game.camp.camp_level)
	game.camp.fortify(99999.0)
	game.auto_aim = true
	game.phase_time = 0.0
	for i in 5:
		await process_frame
	game.night = 9
	game.remaining = 90
	game.spawn_interval = 0.06
	game.set_physics_process(false)          # Game._process stops calling tick: this loop does instead
	var last := Time.get_ticks_usec()
	var specials := ["tank", "mutant", "zombie_hunter", "zombie_dog_2", "tank"]
	var frame_worst := 0.0
	var frames := 0
	var end := Time.get_ticks_msec() + 25000
	while Time.get_ticks_msec() < end:
		await process_frame
		var now := Time.get_ticks_usec()
		var delta := minf((now - last) / 1000000.0, 0.1)
		frame_worst = maxf(frame_worst, (now - last) / 1000.0)
		last = now
		frames += 1
		if frames % 300 == 0 and not specials.is_empty():
			game.spawn_enemy(specials.pop_front())
		var left := delta
		while left > 0.00001:
			var s := minf(left, 1.0 / 30.0)
			tick(s)
			left -= s
	print("FIGHT %d frames, worst frame %.1f ms" % [frames, frame_worst])
	var names := totals.keys()
	names.sort_custom(func(a, b): return totals[a] > totals[b])
	for name in names:
		print("STEP %-15s total %8.1f ms  avg %5.2f ms/frame  worst %6.1f ms" % [name, totals[name], totals[name] / frames, worst[name]])
	print("SLOW TICKS: %d" % slow.size())
	for line in slow.slice(0, 40):
		print(line)
	quit()
