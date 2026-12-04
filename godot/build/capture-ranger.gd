extends SceneTree
# Лесник: menu stance, in-game idle with the pistol, then the shotgun (Pro Rifle Pack) and a run frame.
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.choose_hero("ranger")
	for i in 30:
		await process_frame
	await save("camp-z-menu-ranger")
	game.start_game()
	game.sound_on = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.ui.signal_panel.hide()
	for i in 20:
		await physics_frame
	var hero: Node3D = game.hero_model
	assert(game.hero_animator != null and game.hero_hp == 110)
	var sk: Skeleton3D = hero.find_children("*", "Skeleton3D", true, false)[0]
	assert(sk.find_bone("RightHand") >= 0 and sk.find_bone("Hips") >= 0, "GeneralSkeleton bone names")
	var at := hero.global_position
	var front := hero.global_transform.basis.z
	var side := hero.global_transform.basis.x
	game.set_physics_process(false)
	game.world.camera.look_at_from_position(at + front * 2.2 - side * 0.8 + Vector3(0, 1.3, 0), at + Vector3(0, 1.0, 0))
	await save("camp-z-ranger-idle-pistol")
	game.world.camera.look_at_from_position(at - side * 2.2 + front * 0.6 + Vector3(0, 1.2, 0), at + Vector3(0, 1.0, 0))
	await save("camp-z-ranger-idle-side")
	game.gold = 500
	game.equip("shotgun")
	assert(game.hero_animator.profile == AnimationProfile.named("rifle"))
	for i in 20:
		await process_frame
	game.world.camera.look_at_from_position(at + front * 2.2 - side * 0.8 + Vector3(0, 1.3, 0), at + Vector3(0, 1.0, 0))
	await save("camp-z-ranger-idle-shotgun")
	for i in 40:
		game.hero_animator.move_local(Vector2(0, 5.5), true, 1.0 / 60.0)
		await process_frame
	await save("camp-z-ranger-run-shotgun")
	game.hero_id = "engineer"
	game.save_options()
	print("PASS ranger: menu, pistol, shotgun, run")
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
