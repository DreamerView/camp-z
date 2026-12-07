extends SceneTree
# The camp at the start menu and in the run.
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	for i in 40:
		await process_frame
	await save("camp-menu")
	game.start_game()
	game.sound_on = false
	game.ui.signal_panel.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.set_physics_process(false)
	var cam: Camera3D = game.world.camera
	cam.look_at_from_position(Vector3(2.0, 7.5, 13.0), Vector3(0, 0.5, 0))
	await save("camp-level-1-outside")
	cam.look_at_from_position(Vector3(-3.5, 9.5, -9.0), Vector3(0, 0.0, 0.5))
	await save("camp-level-1-back")
	game.update_camera(0.0, true)
	await save("camp-level-1-hero")
	print("PASS camp frames")
	quit()
func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
