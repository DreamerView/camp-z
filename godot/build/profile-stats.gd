extends SceneTree
# Performance benchmark: fixed scenes in a real window (vsync off), each held for a few seconds while the camera
# turns a full circle. Per scene: average FPS, 1% low, P95 / P99 / worst frame, draw calls, rendered
# primitives, objects, nodes, static memory, video memory. Same seed, same spots, same camera path every run, so
# runs before and after a change compare (docs/PERFORMANCE_BENCHMARK.md).
#   godot --path . --rendering-driver opengl3 -s build/profile-stats.gd [-- --quality=<name>] [--camp=2|--camp=3] [--lod=full]
# --lod=full: night lights, fire cards and grass at full whatever the level (the A/B of Quality night_lamps etc.).
# --camp=2 / --camp=3: the scenes after "menu" with the survivors' camp (camp level 2) or the military outpost
# (camp level 3) built.
const HOLD := 6.0
var game
var frames: PackedFloat32Array = []
var draws: PackedFloat32Array = []
var prims: PackedFloat32Array = []
var gpu: PackedFloat32Array = []
var cpu: PackedFloat32Array = []
var view_rid: RID

func _initialize() -> void:
	run.call_deferred()

func sample(ms: float) -> void:
	frames.append(ms)
	draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	# render time apart from vsync: the frame rate alone is capped by the screen on some runs
	gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view_rid))
	cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view_rid))

static func percentile(values: PackedFloat32Array, share: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(int(share * (sorted.size() - 1)), 0, sorted.size() - 1)]

static func mean(values: PackedFloat32Array) -> float:
	var sum := 0.0
	for v in values:
		sum += v
	return sum / maxf(1.0, values.size())

func scene(name: String, turn := true) -> void:
	frames.clear()
	draws.clear()
	prims.clear()
	gpu.clear()
	cpu.clear()
	var camera = game.world.camera
	var last := Time.get_ticks_usec()
	var end := Time.get_ticks_msec() + int(HOLD * 1000)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() < end:
		if turn and camera.has_method("orbit"):
			camera.orbit(Vector2(360.0 / (HOLD * 60.0) * 6.0, 0.0))
		await process_frame
		var now := Time.get_ticks_usec()
		sample((now - last) / 1000.0)
		last = now
	var avg_ms := mean(frames)
	# 1% low: the average FPS of the slowest 1% of frames
	var sorted := frames.duplicate()
	sorted.sort()
	var tail := sorted.slice(int(sorted.size() * 0.99))
	print("SCENE %-14s fps %6.1f  1%%low %6.1f  p95 %5.1f ms  p99 %5.1f ms  worst %6.1f ms  gpu %5.2f ms (p99 %5.2f)  render cpu %5.2f ms  draws %5.0f (max %4.0f)  prims %8.0f (max %8.0f)  objects %6d  nodes %5d  mem %6.1f MB  vram %6.1f MB  enemies %3d" % [
		name, 1000.0 / avg_ms, 1000.0 / maxf(0.001, mean(tail)), percentile(frames, 0.95), percentile(frames, 0.99), percentile(frames, 1.0),
		mean(gpu), percentile(gpu, 0.99), mean(cpu),
		mean(draws), percentile(draws, 1.0), mean(prims), percentile(prims, 1.0),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		game.enemies.size() if game.active else 0])

func run() -> void:
	seed(11)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(1280, 720)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)     # again: before the first frame it may not stick
	view_rid = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view_rid, true)
	game = menu.game
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			game.quality.choose(arg.get_slice("=", 1))
	if OS.get_cmdline_user_args().has("--lod=full"):
		# A/B within one build: the level's night lights, fire cards and grass as before 2.4.3 (everything on)
		game.world.set_night_lights(8, true)
		game.world.set_fire_particles(1.0)
		game.world.set_decor_density(1.0)
	print("QUALITY %s, 3D scale %.2f, lamps %d, lantern %s, grass %.2f" % [game.quality.title(), game.quality.render_scale(),
		game.world.lamp_limit, game.world.lantern_allowed, game.world.decor_density])
	for i in 60:
		await process_frame
	await scene("menu", false)
	menu.start()
	for i in 60:
		await process_frame
	game.invincible = 999999.0
	var camp_target := 3 if OS.get_cmdline_user_args().has("--camp=3") else (2 if OS.get_cmdline_user_args().has("--camp=2") else 1)
	while game.camp.camp_level < camp_target:
		# the next camp level built the real way (the tent first); the frame it comes in is timed
		game.gold = 99999
		while game.camp.of("hq").level < game.camp.camp_level + 1:
			game.upgrade_structure("hq")
			game.camp.step(999.0)
		await process_frame
		game.upgrade_camp()
		await process_frame
		game.camp.step(game.camp.camp_left - 0.001)   # no frame between: the game's own step would finish it
		var started := Time.get_ticks_usec()
		game.camp.step(0.01)
		var build_ms := (Time.get_ticks_usec() - started) / 1000.0
		var worst := 0.0
		var last := Time.get_ticks_usec()
		for i in 60:
			await process_frame
			worst = maxf(worst, (Time.get_ticks_usec() - last) / 1000.0)
			last = Time.get_ticks_usec()
		print("CAMP level %d built in %.2f ms, worst of the next 60 frames %.1f ms" % [game.camp.camp_level,
				build_ms, worst])
	game.camp.fortify(99999.0)
	await scene("day")
	var baseline_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var baseline_objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	game.phase_time = 0.0
	for i in 120:
		await process_frame
	game.night = 6
	game.remaining = 80
	game.spawn_interval = 0.05
	game.auto_aim = true
	for i in 240:
		await process_frame
	await scene("night wave")
	game.remaining = 0
	for i in range(game.enemies.size() - 1, -1, -1):
		game.kill_enemy(i, game.enemies[i])
	game.phase_time = 0.0
	for i in 60 * 14:                         # corpses fade, effects end, dawn comes
		await process_frame
	await scene("after wave")
	print("LEAK nodes %+d objects %+d after a night (day baseline %d nodes)" % [
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - baseline_nodes,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)) - baseline_objects, baseline_nodes])
	quit()
