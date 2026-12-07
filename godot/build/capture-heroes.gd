extends SceneTree
# Heroes (all, or the ids after --): pistol idle (front, side) and shotgun idle (front, side).
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var ids: Array = OS.get_cmdline_user_args() if not OS.get_cmdline_user_args().is_empty() else ["ranger", "doctor", "engineer"]
	for id in ids:
		var game = load("res://main.tscn").instantiate()
		root.add_child(game)
		game.hero_id = id
		game.start_game()
		game.sound_on = false
		game.ui.visible = false
		for weapon in ["pistol", "shotgun"]:
			game.gold = 500
			game.equip(weapon)
			game.set_process(true)
			for i in 30:
				await process_frame
			game.set_physics_process(false)
			var hero: Node3D = game.hero_model
			var at := hero.global_position
			var front := hero.global_transform.basis.z
			var side := hero.global_transform.basis.x
			game.world.camera.look_at_from_position(at + front * 2.4 + side * 0.8 + Vector3(0, 1.3, 0), at + Vector3(0, 1.0, 0))
			await save("hero-%s-%s-front" % [id, weapon])
			game.world.camera.look_at_from_position(at - side * 2.4 + front * 0.4 + Vector3(0, 1.2, 0), at + Vector3(0, 1.0, 0))
			await save("hero-%s-%s-side" % [id, weapon])
			game.set_physics_process(true)
		game.hero_id = "engineer"
		game.save_options()
		game.queue_free()
		await process_frame
	print("PASS heroes captured")
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
