extends SceneTree
# Camera views (V), with two extra first-person angles. Optional output directory after --.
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
	var args := OS.get_cmdline_user_args()
	var output := args[0] if not args.is_empty() else "res://build/qa"
	DirAccess.make_dir_recursive_absolute(output)
	for index in 5:
		cam.set_view(mini(index, 3))
		cam.yaw = 2.4
		cam.pitch = deg_to_rad(82.0 if index == 4 else (0.0 if index == 3 else 12.0))
		for i in 50:
			await process_frame
		for i in 3:
			await RenderingServer.frame_post_draw
		assert(root.get_viewport().get_texture().get_image().save_png(output.path_join("view-%d.png" % index)) == OK)
	cam.set_view(1)
	game.save_options()
	print("captured")
	quit()
