extends SceneTree
# Frame-time profile: menu -> start (engineer) -> 6 s of day -> night with a forced wave.
var game
var log_lines: Array[String] = []
var last := 0
var label := "boot"
var frames := 0
var worst := 0.0
var total := 0.0

func _initialize() -> void:
	run.call_deferred()

func tick() -> void:
	var now := Time.get_ticks_usec()
	if last > 0:
		var ms := (now - last) / 1000.0
		frames += 1
		total += ms
		worst = maxf(worst, ms)
		if ms > 40.0:
			log_lines.append("  SPIKE %-10s %6.1f ms  phys=%.1f proc=%.1f draws=%d objs=%d enemies=%d" % [label, ms,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				game.enemies.size() if game else 0])
			log_lines.append("        projectiles=%d effects=%d corpses=%d coins=%d guards=%d phase=%s t=%.2f" % [game.projectiles.size(), game.effects.size(), game.corpses.size(), game.coins_paid, game.camp_guards.alive().size(), game.phase, game.phase_time] if game and game.active else "")
	last = now

func section(name: String, seconds: float) -> void:
	label = name
	frames = 0; worst = 0.0; total = 0.0
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await process_frame
		tick()
	print("SECTION %-10s frames=%d avg=%.1f ms worst=%.1f ms draws=%d prims=%d" % [name, frames, total / maxi(frames, 1), worst,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])

func run() -> void:
	var t := Time.get_ticks_msec()
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	print("LOAD main %d ms" % (Time.get_ticks_msec() - t))
	await section("menu", 1.0)
	game.hero_id = "engineer"
	game.world.warm_up(["engineer"], [])
	await section("pick", 1.5)
	t = Time.get_ticks_msec()
	game.start_game()
	print("CALL start_game %d ms" % (Time.get_ticks_msec() - t))
	t = Time.get_ticks_usec()
	game.world.instance_model("engineer").free()
	print("  instance engineer %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	var probe = load("res://assets/models/zombie.glb").instantiate()
	print("  instance zombie %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	game.add_child(probe)
	CrowdAnimator.attach(probe, game.zombie_library, AnimationProfile.named("zombie"))
	print("  attach zombie animator %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	probe.queue_free()
	game.sound_on = false
	await section("day", 6.0)
	game.phase_time = 0.0
	await section("nightfall", 3.0)
	game.night = 6
	game.remaining = 70
	game.spawn_interval = 0.05
	game.invincible = 9999.0
	game.camp.fortify(99999.0)
	await section("wave", 8.0)
	game.auto_aim = true
	await section("fight", 6.0)
	for line in log_lines.slice(0, 40):
		print(line)
	quit()
