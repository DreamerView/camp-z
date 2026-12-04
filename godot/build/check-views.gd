extends SceneTree
# Camera views (V, as in GTA): close / normal / far behind the shoulder, cycled and saved. A saved first-person
# view (removed in 1.5.2) falls back to the normal one.
func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.auto_aim = false
	var cam = game.world.camera
	var arms := []
	for index in 3:
		cam.set_view(index)
		cam.reset()
		game.update_camera(0, true)
		arms.append(cam.global_position.distance_to(game.hero_model.global_position + Vector3(0, 1.34, 0)))
	assert(arms[0] < arms[1] and arms[1] < arms[2], "close, normal, far: %s" % [arms])
	cam.set_view(2)
	game.cycle_view()
	assert(cam.view == 0, "far goes back to close")
	assert(int(game.settings.get_value("options", "view", -1)) == 0, "saved")
	cam.set_view(3)
	assert(cam.view == 1, "an old first-person setting becomes the normal view")
	# aiming pulls in, but never further out than the chosen view
	cam.set_view(0)
	game.shoulder_aim = true
	for i in 60:
		game.update_camera(1.0 / 60)
	assert(cam.arm <= 3.05)
	game.shoulder_aim = false
	cam.set_view(1)
	game.save_options()
	print("PASS views: close / normal / far, cycled and saved, old first person falls back")
	quit()
