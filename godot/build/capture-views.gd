extends SceneTree
# The four camera views (V): build/qa/view-<n>.png, in the same spot and direction.
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.auto_aim = false
	var cam = game.world.camera
	for index in 4:
		cam.set_view(index)
		game.apply_view()
		cam.yaw = 2.4
		cam.pitch = deg_to_rad(12)
		for i in 50:
			await process_frame
		for i in 3:
			await RenderingServer.frame_post_draw
		assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/view-%d.png" % index) == OK)
	cam.set_view(1)
	game.save_options()
	print("captured")
	quit()
