extends SceneTree

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.invincible = 999.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.ui.signal_panel.hide()
	for i in 7:
		game.spawn_enemy()
		var e = game.enemies[-1]
		e.at = Vector2(-6.0 + i * 1.9, -9.0 - (i % 3) * 1.4)
	game.make_building("wall", Vector2(1.4, -4.2))
	for i in 50:
		await physics_frame
	var cam: Camera3D = game.world.camera
	cam.look_at_from_position(Vector3(4.5, 2.3, 1.5), Vector3(-0.5, 0.9, -6.5))
	game.set_physics_process(false)
	await save("camp-z-zombies-walk")
	game.set_physics_process(true)
	for i in 40:
		await physics_frame
	game.set_physics_process(false)
	game.kill_enemy(0, game.enemies[0])
	game.set_physics_process(true)
	for i in 45:
		await physics_frame
	cam.look_at_from_position(Vector3(4.5, 2.3, 1.5), Vector3(-0.5, 0.9, -5.0))
	game.set_physics_process(false)
	await save("camp-z-zombies-attack")
	var e = game.enemies[1]
	var at: Vector3 = e.node.global_position
	cam.look_at_from_position(at + e.node.global_transform.basis.z * 2.2 + Vector3(0.6, 1.3, 0), at + Vector3(0, 1.0, 0))
	await save("camp-z-zombie-close")
	print("PASS: zombies captured, corpses=", game.corpses.size(), " anim=", e.anim != null, " role=", e.anim.current if e.anim else "")
	quit()

func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
