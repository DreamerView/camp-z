extends SceneTree

const Pose = preload("res://scripts/actor_pose.gd")

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await save("camp-z-meadow-menu")
	game.start_game()
	game.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.sound_on = false
	game.upgrade_base()
	game.ui.signal_panel.hide()
	await save("camp-z-meadow-day")
	game.start_night()
	game.world.light_for_night(true, 4.0)
	game.world.aim_headlamp(Vector3(0, 0, 2.85))
	game.ui.signal_panel.hide()
	game.ui.refresh()
	await save("camp-z-meadow-night")
	game.ui.status.hide()
	game.hero_model.hide()
	for unit in game.squad.fighters:
		unit.model.hide()
	game.world.light_for_night(false, 4.0)
	var kinds := ["fast", "tank", "acid", "screamer"]
	for i in kinds.size():
		var model: Node3D = game.place_model(kinds[i], Vector2((i - 1.5) * 1.06 + 0.25, 5.08 - absf(i - 1.5) * 0.1))
		model.rotation.y = -0.10 + i * 0.08
		var pose := Pose.new(model)
		pose.step(1.2 + i * 0.77, 0.27, -0.20 - i * 0.065)
	game.world.camera.look_at_from_position(Vector3(.32, 1.45, 8.82), Vector3(.21, 1.02, 5.00))
	await save("camp-z-meadow-zombies")
	print("PASS: garden visuals at day and night")
	quit()

func save(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
