extends SceneTree
# Camera views (V, as in GTA): close / normal / far behind the shoulder, then first person on the hero's
# head, cycled and saved. A saved index past the list falls back to the normal view.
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
	# first person: the eye sits on the Head bone, the body (arms, hands) stays in view around it, the weapon
	# stays, only the hero's own head (scaled away, cap and all) and the blob shadow go
	for i in 10:
		await process_frame
	cam.set_view(3)
	cam.reset()
	game.update_camera(0, true)
	var head: Vector3 = cam.head_eye
	assert(head.is_finite(), "first person has a head eye")
	assert(cam.global_position.distance_to(head) < 0.01, "the eye is on the head: %s vs %s" % [cam.global_position, head])
	assert(not cam.is_first_person() == false, "view 3 is first person")
	var body_visible := 0
	var weapon_visible := 0
	var extra_visible := 0
	for node in game.hero_model.find_children("*", "MeshInstance3D", true, false):
		if not node.visible:
			continue
		if game.weapon_model != null and game.weapon_model.is_ancestor_of(node):
			weapon_visible += 1
		elif (node as MeshInstance3D).skin != null:
			body_visible += 1
		else:
			extra_visible += 1
	assert(body_visible > 0 and weapon_visible > 0 and extra_visible == 0, "body and weapon show in first person, props hide: %d/%d/%d" % [body_visible, weapon_visible, extra_visible])
	assert(game.hero_rig.get_bone_pose_scale(game.hero_rig_head).x < 0.01, "the hero's own head is scaled away in first person")
	cam.orbit(Vector2(0, -4000))
	assert(cam.pitch < deg_to_rad(-60), "first person looks up past the third-person limit: %s" % cam.pitch)
	cam.set_view(1)
	game.update_camera(0, true)
	var restored := 0
	for node in game.hero_model.find_children("*", "MeshInstance3D", true, false):
		if node.visible:
			restored += 1
	assert(restored > weapon_visible, "leaving first person restores the body: %d" % restored)
	assert(is_equal_approx(game.hero_rig.get_bone_pose_scale(game.hero_rig_head).x, 1.0), "the head comes back outside first person")
	game.cycle_view()
	assert(cam.view == 2, "normal -> far")
	game.cycle_view()
	assert(cam.view == 3, "far -> first person")
	game.cycle_view()
	assert(cam.view == 0, "first person wraps to close")
	assert(int(game.settings.get_value("options", "view", -1)) == 0, "saved")
	cam.set_view(4)
	assert(cam.view == 1, "an index past the list becomes the normal view")
	# aiming pulls in, but never further out than the chosen view
	cam.set_view(0)
	game.shoulder_aim = true
	for i in 60:
		game.update_camera(1.0 / 60)
	assert(cam.arm <= 3.05)
	game.shoulder_aim = false
	cam.set_view(1)
	game.save_options()
	print("PASS views: close / normal / far / first person on the head (weapon kept, body restored), cycled and saved")
	quit()
