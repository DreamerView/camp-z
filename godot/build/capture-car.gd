extends SceneTree
# The car next to the camp, by day and by night (build/qa/car-*.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.ui.status.hide()
	var car: Vector3 = game.World.to_3d(game.world.CAR_AT)
	game.world.camera.look_at_from_position(car + Vector3(-5.5, 3.2, 5.0), car + Vector3(0, 0.9, 0))
	await save("car-day")
	game.world.camera.look_at_from_position(car + Vector3(4.5, 2.0, -5.5), car + Vector3(0, 0.9, 0))
	await save("car-back")
	game.hero_at = game.world.CAR_AT + Vector2(-3.2, 0.5)
	game.start_night()
	game.world.light_for_night(true, 4.0)
	game.world.camera.look_at_from_position(car + Vector3(-5.5, 3.2, 5.0), car + Vector3(0, 0.9, 0))
	await save("car-night")
	print("PASS: car captures")
	quit()

func save(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
