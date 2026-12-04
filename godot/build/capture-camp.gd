extends SceneTree
# Camp levels in the game: menu, each level from outside (gate side) and the hero inside, a mid-fade frame.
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
	for level in [1, 2, 3, 4]:
		for i in 20:
			await physics_frame
		game.set_physics_process(false)
		var cam: Camera3D = game.world.camera
		cam.look_at_from_position(Vector3(2.0, 7.5, 13.0), Vector3(0, 0.5, 0))
		await save("camp-level-%d-outside" % level)
		cam.look_at_from_position(Vector3(-3.5, 9.5, -9.0), Vector3(0, 0.0, 0.5))
		await save("camp-level-%d-back" % level)
		game.set_physics_process(true)
		game.update_camera(0.0, true)
		for i in 10:
			await physics_frame
		await save("camp-level-%d-hero" % level)
		if level < 4:
			game.gold = 1000
			game.hero_at = game.camp_level().interact_point() + Vector2(1.0, 0.0)
			game.upgrade_base()
			var shot_mid := false
			while game.camp_site.transitioning():
				await process_frame
				if not shot_mid and game.camp_site.state == "fade_out" and game.camp_site.overlay.color.a > 0.45:
					shot_mid = true
					await save("camp-fade-%d" % level)
			for i in 6:
				await process_frame
			await save("camp-upgraded-%d" % (level + 1))
	print("PASS camp frames")
	quit()
func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
