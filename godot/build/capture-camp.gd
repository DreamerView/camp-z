extends SceneTree
# The level 1 shelter (assets/camp/CampLevel1.tscn): start menu, top view, the zones, day and night (build/qa/camp-*.png).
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
	var views := {
		"top": [Vector3(0.0, 16.0, 2.5), Vector3(0, 0, 0)],
		"front": [Vector3(1.5, 4.5, 11.0), Vector3(0, 0.4, 0)],
		"back": [Vector3(-3.5, 6.5, -9.5), Vector3(0, 0.0, 0.0)],
		"living": [Vector3(1.8, 2.3, 0.4), Vector3(-0.9, 0.5, -3.0)],
		"arms": [Vector3(0.6, 2.2, 0.4), Vector3(3.9, 0.5, -0.8)],
		"stores": [Vector3(-0.6, 2.2, 0.6), Vector3(-4.0, 0.4, 0.4)],
	}
	for night in [false, true]:
		if night:
			game.start_night()
			game.enemies.clear()
		for frame in 30:
			game.world.light_for_night(night, 0.2)
		for view in views:
			game.camp_status.hide()
			cam.look_at_from_position(views[view][0], views[view][1])
			await save("camp-%s-%s" % [view, "night" if night else "day"])
	game.update_camera(0.0, true)
	await save("camp-hero-night")
	print("PASS camp frames")
	quit()
func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
