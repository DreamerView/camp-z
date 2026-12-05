extends SceneTree
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	root.size = Vector2i(1280, 720)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	menu.start()
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for i in 60:
		await process_frame
	for s in [1.0, 0.8, 0.62, 0.5]:
		root.scaling_3d_scale = s
		for i in 10:
			await process_frame
		var cpu := 0.0
		var gpu := 0.0
		for i in 200:
			await process_frame
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		print("SCALE %.2f render cpu %.2f ms gpu %.2f ms" % [s, cpu / 200, gpu / 200])
	quit()
