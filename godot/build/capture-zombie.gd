extends SceneTree

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.upgrade_base()
	game.ui.status.hide()
	game.ui.signal_panel.hide()
	game.world.light_for_night(true, 4)
	game.world.headlamp.hide()
	game.make_building("wall", Vector2(-3.5, 0.0))
	for slot in 2:
		game.spawn_enemy()
		var enemy = game.enemies[-1]
		enemy.at = Vector2(-3.5 + slot * 1.5, -0.625 - enemy.radius + 0.04)
		enemy.attack = 0
		if slot == 0:
			game.resolve_enemy_hits(enemy)
			game.advance_enemy_strike(enemy, 0.29)
		else:
			enemy.node.position = Vector3(enemy.at.x, 0.0, enemy.at.y)
			enemy.node.rotation.y = game.facing(Vector2.DOWN)
	game.world.camera.look_at_from_position(Vector3(-1.3, 1.75, 3.1), Vector3(-2.9, 1.02, -0.55))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/camp-z-zombie-strike.png") == OK)
	print("PASS: infected attack screenshot")
	quit()
