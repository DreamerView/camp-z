extends SceneTree
# The world around the camp: from outside, behind the hero, into the forest, and the same at night.
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	for i in 10:
		await process_frame
	game.start_game()
	game.sound_on = false
	game.ui.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in 20:
		await physics_frame
	game.set_physics_process(false)
	var cam: Camera3D = game.world.camera
	for pass_name in ["day", "night"]:
		if pass_name == "night":
			for i in 200:
				game.world.light_for_night(true, 0.05)
		cam.look_at_from_position(Vector3(2.0, 7.5, 13.0), Vector3(0, 0.5, 0))
		await save("world-%s-outside" % pass_name)
		cam.look_at_from_position(Vector3(0.5, 2.4, 6.5), Vector3(0, 1.0, -2.0))
		await save("world-%s-hero" % pass_name)
		cam.look_at_from_position(Vector3(6.0, 2.0, 9.0), Vector3(20, 1.5, 18))
		await save("world-%s-forest" % pass_name)
	print("PASS world captured")
	quit()
func save(name: String) -> void:
	for i in 5:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
