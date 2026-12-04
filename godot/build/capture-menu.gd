extends SceneTree
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	await save("camp-z-menu-engineer")
	game.start_game()
	game.sound_on = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.ui.signal_panel.hide()
	for i in 20:
		await physics_frame
	var hero: Node3D = game.hero_model
	var at := hero.global_position
	var front := hero.global_transform.basis.z
	var side := hero.global_transform.basis.x
	game.set_physics_process(false)
	game.world.camera.look_at_from_position(at + front * 2.2 - side * 0.8 + Vector3(0, 1.3, 0), at + Vector3(0, 1.0, 0))
	await save("camp-z-engineer-idle-pistol")
	game.world.camera.look_at_from_position(at - side * 2.2 + front * 0.6 + Vector3(0, 1.2, 0), at + Vector3(0, 1.0, 0))
	await save("camp-z-engineer-idle-side")
	var sk: Skeleton3D = hero.find_children("*", "Skeleton3D", true, false)[0]
	var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("RightHand")).origin
	game.world.camera.look_at_from_position(hand + front * 0.55 - side * 0.35 + Vector3(0, 0.12, 0), hand)
	await save("camp-z-pistol-hand-front")
	game.world.camera.look_at_from_position(hand - side * 0.6 + front * 0.1 + Vector3(0, 0.05, 0), hand)
	await save("camp-z-pistol-hand-side")
	game.set_physics_process(true)
	print("PASS menu animator=", game.hero_animator != null, " directional=", game.hero_animator.directional if game.hero_animator else false)
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
