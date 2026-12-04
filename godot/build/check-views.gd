extends SceneTree
# Camera views (V, as in GTA): close / normal / far behind the shoulder and first person. First person puts the
# eye at the head bone, hides the hero's body and gun from the camera only, turns the hero with the view and
# still shoots at the crosshair; the choice is saved.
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
	cam.set_view(1)
	game.apply_view()
	var arms := []
	for index in 3:
		cam.set_view(index)
		cam.reset()
		game.update_camera(0, true)
		var head: Vector3 = game.hero_head()
		arms.append(cam.global_position.distance_to(head))
		assert(not cam.first_person())
	assert(arms[0] < arms[1] and arms[1] < arms[2], "close, normal, far: %s" % [arms])
	# V from far goes to first person, then back to close
	cam.set_view(2)
	game.cycle_view()
	assert(cam.first_person())
	game.update_camera(0, true)
	var head: Vector3 = game.hero_head()
	assert(head.y > 1.3 and head.y < 2.0, "head bone at eye height: %s" % head)
	assert(cam.global_position.distance_to(head) < 0.3, "eye at the head")
	assert(cam.fov > 70.0)
	assert(cam.cull_mask & game.FIRST_PERSON_HIDDEN == 0, "first person does not draw the hero")
	var meshes: Array = game.hero_model.find_children("*", "GeometryInstance3D", true, false)
	var hidden := 0
	for mesh in meshes:
		if mesh.layers == game.FIRST_PERSON_HIDDEN:
			hidden += 1
	assert(hidden >= 2, "body and gun on the hidden layer")
	assert(game.weapon_model.find_children("*", "GeometryInstance3D", true, false).all(func(m): return m.layers == game.FIRST_PERSON_HIDDEN))
	# the hero faces the view; the view looks near level by default
	cam.yaw = 1.0
	game.step_player(1.0 / 60)
	assert(game.direction.dot(cam.forward_on_ground()) > 0.99)
	assert(absf(cam.reticle_ray().y) < 0.25)
	# looking up and down goes further than behind the shoulder
	cam.orbit(Vector2(0, -100000))
	assert(cam.pitch < deg_to_rad(-40))
	# a shot flies to the crosshair
	var before: int = game.projectiles.size()
	game.ammo = 10
	game.fire_delay = 0.0
	game.ui.touch_fire = true
	game.step_player(1.0 / 60)
	game.ui.touch_fire = false
	assert(game.projectiles.size() == before + 1, "shot fired in first person")
	var p = game.projectiles[game.projectiles.size() - 1]
	assert(p.velocity.normalized().dot(cam.reticle_ray()) > 0.9, "towards the crosshair")
	# weapon change keeps the new gun hidden; the choice is saved
	game.gold = 1000
	game.equip("m4")
	assert(game.weapon_model.find_children("*", "GeometryInstance3D", true, false).all(func(m): return m.layers == game.FIRST_PERSON_HIDDEN))
	assert(int(game.settings.get_value("options", "view", -1)) == 3)
	# back behind the shoulder: drawn again, pitch back in range
	game.cycle_view()
	assert(cam.view == 0 and cam.cull_mask & game.FIRST_PERSON_HIDDEN != 0)
	assert(cam.pitch >= deg_to_rad(-22))
	assert(game.weapon_model.find_children("*", "GeometryInstance3D", true, false).all(func(m): return m.layers == 1))
	cam.set_view(1)
	game.save_options()
	print("PASS views: close / normal / far / first person, head eye, hidden body, facing, shots, saved")
	quit()
