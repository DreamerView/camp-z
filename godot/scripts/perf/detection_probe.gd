## Opt-in browser/native diagnostic. Run with -- --probe-detection; never invoked by normal gameplay.
## The web shell used by QA injects only this command-line argument.
extends Node
class LegacyDots extends Node2D:
	var game
	var map_view
	func _draw():
		# Historical renderer, used only by this explicit benchmark, never by the game HUD.
		for e in game.enemies:
			draw_circle(map_view.project(e.at), 1.7, Color("#e64435"))
var legacy := LegacyDots.new()
var game
var result := {}
func stats(values: Array[float]) -> Dictionary:
	values.sort()
	return {"p95": values[int(values.size() * 0.95)], "p99": values[int(values.size() * 0.99)], "max": values[-1]}
func phase(enabled: bool) -> Dictionary:
	legacy.visible = not enabled
	game.ui.radar.marker_view.visible = enabled
	if not enabled:
		for id in game.detection.known.keys():
			game.detection.release_marker(id)
	var times: Array[float] = []
	var ticks: Array[float] = []
	var frames: Array[float] = []
	var draws: Array[float] = []
	var gpu: Array[float] = []
	var render_cpu: Array[float] = []
	var view_rid = game.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view_rid, true)
	var nodes_start = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var previous := Time.get_ticks_usec()
	var peak_known := 0
	var peak_rays := 0
	for i in 300:
		await get_tree().process_frame
		var began := Time.get_ticks_usec()
		frames.append((began - previous) / 1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view_rid))
		render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view_rid))
		previous = began
		game.tick(1.0 / 60.0)
		if not enabled and i % 6 == 0:
			legacy.queue_redraw()
		ticks.append((Time.get_ticks_usec() - began) / 1000.0)
		began = Time.get_ticks_usec()
		if enabled:
			game.detection.step(game, 1.0 / 60.0)
		times.append((Time.get_ticks_usec() - began) / 1000.0)
		peak_known = maxi(peak_known, game.detection.known.size())
		peak_rays = maxi(peak_rays, game.detection.last_rays if enabled else 0)
	return {"detection_ms": stats(times), "tick_ms": stats(ticks), "frame_ms": stats(frames), "draws": stats(draws), "gpu_ms": stats(gpu), "render_cpu_ms": stats(render_cpu), "known": peak_known, "rays": peak_rays, "nodes_start": nodes_start, "nodes_end": Performance.get_monitor(Performance.OBJECT_NODE_COUNT), "pool": game.detection.pool.size() + game.detection.known.size()}
func run(menu):
	seed(7182)
	while not menu.ready_to_play():
		await get_tree().process_frame
	menu.start()
	game = menu.game
	game.set_physics_process(false)
	game.sound_on = false
	game.invincible = 99999.0
	game.camp.fortify(99999.0)
	game.phase_time = 99999.0
	game.squad.fighters.clear()
	game.hero_at = Vector2(20, 12)
	game.direction = Vector2.UP
	game.auto_aim = false
	game.world.camera.set_view(1)
	game.quality.choose("low")
	legacy.game = game
	legacy.map_view = game.ui.mount_debug_radar()
	game.ui.radar.add_child(legacy)
	for i in 170:
		game.spawn_enemy("zombie")
		var e = game.enemies[-1]
		e.at = Vector2(13 + (i % 17) * 0.7, -3 + (i / 17) * 0.7)
		e.node.position = game.World.to_3d(e.at)
		e.speed = 0.0
	for i in 30:
		await get_tree().process_frame
	result["baseline"] = await phase(false)
	result["enabled"] = await phase(true)
	result["enabled_repeat"] = await phase(true)
	result["baseline_repeat"] = await phase(false)
	result["enemies"] = game.enemies.size()
	result["platform"] = OS.get_name()
	print("DETECTION_PROBE " + JSON.stringify(result))
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.campZDetectionProbe = " + JSON.stringify(result), true)
	else:
		get_tree().quit()
