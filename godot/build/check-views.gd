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
	# First person: the camera is ahead and above the head, the world rig doesn't render,
	# and the same equipped asset is framed separately in the lower right.
	for i in 10:
		await process_frame
	cam.set_view(3)
	cam.reset()
	game.update_camera(0, true)
	var head: Vector3 = cam.head_eye
	assert(head.is_finite() and cam.is_first_person(), "first person has a head anchor")
	var forward: Vector2 = cam.forward_on_ground()
	var expected_offset := Vector3(forward.x * cam.FP_EYE_FORWARD, cam.FP_EYE_LIFT, forward.y * cam.FP_EYE_FORWARD)
	assert((cam.global_position - head).distance_to(expected_offset) < 0.001, "eye delta: %s expected %s" % [cam.global_position - head, expected_offset])
	assert(not game.hero_model.is_visible_in_tree() and not game.weapon_model.is_visible_in_tree(),
		"the world body and hand-held copy are hidden")
	var view_weapon: Node3D = game.fp_weapon
	assert(view_weapon.get_parent() == cam and view_weapon.is_visible_in_tree(), "the camera copy renders")
	var view_meshes := view_weapon.find_children("*", "MeshInstance3D", true, false)
	assert(not view_meshes.is_empty(), "the camera copy has the model, not an empty root")
	for mesh in view_meshes:
		assert(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "view model adds no shadow pass")
	assert(is_equal_approx(game.hero_rig.get_bone_pose_scale(game.hero_rig_head).x, 1.0), "the world rig isn't altered")
	var viewport: Rect2 = cam.get_viewport().get_visible_rect()
	var grip: Vector2 = cam.unproject_position(view_weapon.global_position)
	assert(viewport.has_point(grip) and grip.x > viewport.get_center().x and grip.y > viewport.get_center().y,
		"the pistol sits in the lower right of the screen")
	var original_rig: Skeleton3D = game.hero_rig
	var other: Node3D = game.place_model("engineer", game.hero_at + Vector2(3, 0))
	assert(other.is_visible_in_tree(), "other models are not hidden")
	cam.orbit(Vector2(0, 4000))
	game.update_camera(0, true)
	assert(cam.pitch > deg_to_rad(80) and not game.hero_model.is_visible_in_tree(), "the body stays hidden looking straight down")
	assert((cam.unproject_position(view_weapon.global_position) as Vector2).distance_to(grip) < 0.1, "the pistol stays framed with pitch")
	assert(game.hero_rig == original_rig, "spawning a world model cannot reset the local rig")
	assert(game.fp_weapon == view_weapon, "camera ticks do not recreate the weapon")
	cam.orbit(Vector2(0, -4000))
	game.update_camera(0, true)
	assert(cam.pitch < deg_to_rad(-60), "first person looks up past the third-person limit: %s" % cam.pitch)
	var rules = preload("res://scripts/rules.gd")
	for id in rules.WEAPONS:
		var old: Node3D = game.fp_weapon
		game.set_weapon(id)
		if id != "pistol":
			assert(not old.is_visible_in_tree(), "switching doesn't draw the old weapon for a frame")
		assert(game.fp_weapon_id == id and game.fp_weapon.is_visible_in_tree(), "equipped view model: " + id)
		var arm: MeshInstance3D = game.fp_arms
		assert(arm != null and arm.is_visible_in_tree() and arm.get_parent() == game.fp_weapon, "arms attached to " + id)
		assert(arm.mesh.surface_get_array_len(0) > 100 and arm.mesh.surface_get_array_len(0) < 12000, "forearms only: " + id)
		assert(arm.get_aabb().size.x > 0.07 and arm.get_aabb().size.y < 0.80, "two forearms, no torso: " + id)
	# All selectable hero skins contain usable arm geometry, not just the engineer used above.
	for id in rules.heroes():
		var model: Node3D = game.world.instance_model(id)
		game.add_child(model)
		var rigs := model.find_children("*", "Skeleton3D", true, false)
		assert(not rigs.is_empty() and not game.FirstPersonArms.extract(model, rigs[0]).is_empty(), "arms for hero " + id)
		game.remove_child(model)
		model.free()
	cam.set_view(1)
	game.update_camera(0, true)
	assert(game.hero_model.is_visible_in_tree() and game.weapon_model.is_visible_in_tree()
		and not game.fp_weapon.is_visible_in_tree() and not game.fp_arms.is_visible_in_tree(), "third person restores only the world model")
	game.cycle_view()
	assert(cam.view == 2, "normal -> far")
	game.cycle_view()
	assert(cam.view == 3, "far -> first person")
	game.cycle_view()
	assert(cam.view == cam.TIGHT_SHOULDER and not cam.is_first_person(), "first person advances to tight shoulder")
	assert(int(game.settings.get_value("options", "view", -1)) == cam.TIGHT_SHOULDER, "tight shoulder saved")
	cam.reset()
	game.update_camera(0, true)
	assert(cam.arm < arms[0] and game.hero_model.is_visible_in_tree(), "tight shoulder is closer and keeps the world body")
	var torso: Vector3 = game.hero_model.global_position + Vector3.UP * 1.10
	assert(viewport.has_point(cam.unproject_position(torso)), "player silhouette remains framed")
	cam.track(game.hero_model.global_position, false, 0.0, func(_start, _end): return 0.35, true)
	assert(cam.arm > 0.0 and cam.arm < cam.VIEWS[cam.TIGHT_SHOULDER] * 0.35, "obstacle shortens tight boom inside wall clearance")
	game.cycle_view()
	assert(cam.view == 0, "tight shoulder wraps to close")
	cam.set_view(5)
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
	print("PASS views: close / normal / far / first person / tight shoulder (offset eye, all five equipped view models have arms, hidden body and restored third person), cycled and saved")
	quit()
