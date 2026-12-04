extends SceneTree
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	game.ui.visible = false
	for i in 30:
		await process_frame
	game.set_process(false)
	game.set_physics_process(false)
	var hero: Node3D = game.hero_model
	var sk: Skeleton3D = hero.find_children("*", "Skeleton3D", true, false)[0]
	var w: Node3D = game.weapon_model
	var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("RightHand"))
	print("HAND ", hand.origin, " WEAPON ", w.global_position, " scale ", w.global_transform.basis.get_scale(), " visible ", w.is_visible_in_tree())
	for m in w.find_children("*", "MeshInstance3D", true, false):
		print("MESH ", m.name, " aabb ", m.get_aabb())
	var at := hero.global_position
	var front := hero.global_transform.basis.z
	var side := hero.global_transform.basis.x
	game.world.camera.look_at_from_position(at + front * 2.4 + Vector3(0, 1.2, 0), at + Vector3(0, 1.0, 0))
	await save("hand-front")
	game.world.camera.look_at_from_position(at - side * 2.4 + Vector3(0, 1.2, 0), at + Vector3(0, 1.0, 0))
	await save("hand-side")
	game.world.camera.look_at_from_position(at + front * 1.8 + side * 0.4 + Vector3(0, 0.6, 0), at + Vector3(0, 0.45, 0))
	await save("legs-front")
	game.world.camera.look_at_from_position(at - side * 1.8 + front * 0.3 + Vector3(0, 0.6, 0), at + Vector3(0, 0.45, 0))
	await save("legs-side")
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name)
