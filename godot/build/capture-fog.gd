extends SceneTree
# Fog-wall check (ADR-0029): the camp from the menu framing and from a low grazing view, day and night.
# Drawn-range changes must not show a horizon seam or missing fogged trees in these frames.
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
	var camp := Vector3(game.Rules.CAMP_AT.x, 0, game.Rules.CAMP_AT.y)
	for pass_name in ["day", "night"]:
		if pass_name == "night":
			for i in 200:
				game.world.light_for_night(true, 0.05)
		else:
			game.world.frame_menu()
		await save("fog-%s-menu" % pass_name)
		cam.look_at_from_position(camp + Vector3(0, 2.2, 16), camp + Vector3(0, 1.6, -45))
		await save("fog-%s-graze" % pass_name)
	print("PASS fog captured")
	quit()
func save(name: String) -> void:
	for i in 5:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
