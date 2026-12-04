extends SceneTree
const World = preload("res://scripts/world.gd")
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "ranger"
	game.start_game()
	game.sound_on = false
	game.ui.visible = false
	game.gold = 500
	game.equip("shotgun")
	print("PROFILE ", game.hero_animator.profile == AnimationProfile.named("rifle"), " gait roles ", game.hero_animator.gaits.size())
	for i in 30:
		await process_frame
	game.set_process(false)
	game.set_physics_process(false)
	var hero: Node3D = game.hero_model
	var at := hero.global_position
	var front := hero.global_transform.basis.z
	var side := hero.global_transform.basis.x
	game.world.camera.look_at_from_position(at + front * 2.4 + side * 0.8 + Vector3(0, 1.3, 0), at + Vector3(0, 1.0, 0))
	await save("ranger-shotgun-front")
	game.world.camera.look_at_from_position(at - side * 2.4 + front * 0.4 + Vector3(0, 1.2, 0), at + Vector3(0, 1.0, 0))
	await save("ranger-shotgun-side")
	var sk: Skeleton3D = hero.find_children("*", "Skeleton3D", true, false)[0]
	var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("RightHand")).origin
	game.world.camera.look_at_from_position(hand - side * 0.9 + front * 0.35 + Vector3(0, 0.15, 0), hand + front * 0.2)
	await save("ranger-shotgun-hands")
	# walk, run and strafe frames
	game.set_process(true)
	for v in [Vector2(0, 1.8), Vector2(0, 4.5), Vector2(3.0, 3.0), Vector2(-4.0, 0)]:
		for i in 20:
			game.hero_animator.move_local(v, true, 1.0 / 60.0)
			await process_frame
		print("GAIT ", v, " -> ", game.hero_animator.gait)
	game.world.camera.look_at_from_position(at + front * 2.4 - side * 1.2 + Vector3(0, 1.3, 0), at + Vector3(0, 1.0, 0))
	await save("ranger-shotgun-moving")
	game.hero_id = "engineer"
	game.save_options()
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name)
