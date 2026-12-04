extends SceneTree

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.set_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.sound_on = false
	game.ui.signal_panel.hide()
	await save("camp-z-engineer-game")
	var hero: Node3D = game.hero_model
	var at := hero.global_position
	var front := hero.global_transform.basis.z
	var side := hero.global_transform.basis.x
	game.world.camera.look_at_from_position(at + front * 2.8 + Vector3(0, 1.1, 0), at + Vector3(0, 0.95, 0))
	await save("camp-z-engineer-front")
	game.world.camera.look_at_from_position(at + side * 2.8 + Vector3(0, 1.1, 0), at + Vector3(0, 0.95, 0))
	await save("camp-z-engineer-side")
	game.hero_pose.step(PI * 0.5, 0.55)
	await save("camp-z-engineer-stride")
	game.world.camera.look_at_from_position(at - side * 1.3 + front * 0.5 + Vector3(0, 1.0, 0), at - side * 0.25 + Vector3(0, 0.85, 0))
	await save("camp-z-engineer-hand")
	game.world.camera.look_at_from_position(at + front * 0.9 + Vector3(0.2, 1.62, 0), at + Vector3(0, 1.5, 0))
	game.hero_pose.step(0.0, 0.0)
	await save("camp-z-engineer-face")
	print("PASS: engineer captured")
	quit()

func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
