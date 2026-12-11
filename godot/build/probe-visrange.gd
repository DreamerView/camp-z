extends SceneTree
# Does visibility_range_end cull MultiMesh instances under the Compatibility renderer? Day scene, same camera.
var game
func _initialize() -> void:
	run.call_deferred()
func measure(name: String) -> void:
	var p := 0.0
	var d := 0.0
	for i in 3:
		await process_frame
	for i in 120:
		await process_frame
		p += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		d += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("VISRANGE %-22s %8.0f prims draws %4.0f" % [name, p / 120.0, d / 120.0])
func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	menu.start()
	for i in 60:
		await process_frame
	var w = game.world
	var batches: Array = w.find_children("forest_*", "MultiMeshInstance3D", true, false)
	print("VISRANGE forest batches found: %d" % batches.size())
	await measure("forest range as-is")
	for batch in batches:
		batch.visibility_range_end = 5.0
	await measure("forest range 5 m")
	for batch in batches:
		batch.visibility_range_end = 0.0
	await measure("forest range 0 (off)")
	quit()
