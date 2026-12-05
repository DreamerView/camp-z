extends SceneTree
var game
func _initialize() -> void:
	run.call_deferred()
func measure(name: String) -> void:
	var p := 0.0
	var d := 0.0
	var t := 0.0
	for i in 3:
		await process_frame
	var last := Time.get_ticks_usec()
	for i in 120:
		await process_frame
		p += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		d += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	t = (Time.get_ticks_usec() - last) / 120000.0
	print("PRIMS %-26s %8.0f  draws %4.0f  frame %.2f ms" % [name, p / 120, d / 120, t])
func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(1280, 720)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	menu.start()
	for i in 60:
		await process_frame
	var w = game.world
	await measure("day, all")
	w.sun.shadow_enabled = false
	await measure("no sun shadow")
	w.sun.shadow_enabled = true
	for id in ["grass", "flowers_cream", "flowers_coral", "brush"]:
		var n = w.get_node_or_null(id)
		if n: n.visible = false
	await measure("no small plants")
	for id in ["grass", "flowers_cream", "flowers_coral", "brush"]:
		var n = w.get_node_or_null(id)
		if n: n.visible = true
	for id in ["pine", "maple"]:
		var n = w.get_node_or_null(id)
		if n: n.visible = false
	await measure("no trees")
	for id in ["pine", "maple"]:
		var n = w.get_node_or_null(id)
		if n: n.visible = true
	game.field.visible = false
	await measure("no field (actors, camp)")
	game.field.visible = true
	game.camp_holder.visible = false
	await measure("no camp")
	game.camp_holder.visible = true
	root.scaling_3d_scale = 0.5
	await measure("3d scale 0.5")
	root.scaling_3d_scale = 1.0
	for id in ["pine", "maple", "grass", "rocks", "brush"]:
		var n = w.get_node_or_null(id)
		if n: print("  %s instances %d, mesh tris ~%d" % [id, n.multimesh.instance_count, n.multimesh.mesh.get_faces().size() / 3])
	quit()
