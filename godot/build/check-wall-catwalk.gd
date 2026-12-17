extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.auto_aim = false
	var camp: Camp = game.camp_level()
	game.gold = 9999
	assert(camp.catwalks.is_empty(), "primitive barricades cannot be climbed")
	for level in range(2, 5):
		assert(game.upgrade_structure("fence"))
		game.camp.step(150.0)
		assert(game.camp.of("fence").level == level)
		if level == 2:
			assert(not camp.catwalks.is_empty(), "wooden fence has guarded catwalks")
		else:
			assert(not camp.catwalks.is_empty(), "reinforced fence has catwalks")
			assert(camp.catwalk_geometry.multimesh.instance_count > camp.catwalks.size())
			var usable := camp.catwalks.filter(func(route: Dictionary) -> bool: return (route.foot as Vector2).is_finite())
			assert(usable.size() >= 4, "most wall routes have an inside ladder")
			for route: Dictionary in usable:
				game.place_hero(route.foot)
				assert(game.ui.context_action().get("text", "").contains("стену"), "the real HUD prompts wall access")
				game.interact_nearby()
				if not game.wall_ladder.is_empty():
					game.step_wall_ladder(3.0)
				assert(game.hero_tower.has("catwalk") and absf(game.hero_altitude() - float(route.floor)) < 0.001, "E climbs fixed catwalk")
				var deck: Rect2 = route.deck
				var safe: Rect2 = deck.grow(-game.PLAYER_RADIUS)
				var heading: Vector2 = route.along
				var inward: Vector2 = route.out
				var moved: Vector2 = game.deck_position(game.hero_at + heading, game.hero_at)
				assert(moved.distance_to(game.hero_at) > 0.22, "wall is walkable along length")
				for displacement in [heading * 50.0, -heading * 50.0, inward * 30.0, -inward * 30.0]:
					var bounded: Vector2 = game.deck_position(game.hero_at + displacement, game.hero_at)
					assert(safe.grow(0.002).has_point(bounded), "edge railing keeps feet on deck")
				game.jump()
				assert(is_zero_approx(game.jump_speed), "unguarded jumping cannot go through the railing")
				game.interact_nearby()
				if not game.wall_ladder.is_empty():
					game.step_wall_ladder(3.0)
				assert(game.hero_tower.is_empty() and is_zero_approx(game.hero_altitude()), "E returns to inside ladder")
	var route: Dictionary = camp.catwalks.filter(func(r: Dictionary) -> bool:
		return (r.foot as Vector2).is_finite() and (r.out as Vector2).x != 0.0)[0]
	game.place_hero(route.foot)
	game.interact_nearby()
	var cam = game.world.camera
	cam.set_view(cam.TIGHT_SHOULDER)
	assert(cam.elevated and cam.clamp_pitch(deg_to_rad(89.0)) >= deg_to_rad(79.0), "elevated third-person aims down farther")
	cam.pitch = deg_to_rad(54.0)
	game.update_camera(0, true)
	var ray: Vector3 = cam.reticle_ray()
	var from: Vector3 = cam.global_position + ray * cam.arm
	var wanted := from + ray * ((1.0 - from.y) / ray.y)
	var enemy = game.spawn_enemy("zombie", Vector2(wanted.x, wanted.z))
	# An enemy at the reticle must be resolved in 3-D before the ground.
	assert(game.reticle_target(14.0).y > 0.65, "reticle resolves a lower target")
	var total: float = enemy.hp + enemy.armor
	var pellet: int = game.projectiles.size()
	var exact: Vector3 = game.reticle_target(14.0)
	game.shoot(0.0, exact)
	assert(game.projectiles.size() == pellet + 1, "gun clears the barrel, wall and safety rail")
	var projectile = game.projectiles.back()
	var max_range = game.Rules.WEAPONS["pistol"].speed * game.Rules.WEAPONS["pistol"].life
	assert(is_equal_approx(projectile.velocity.length() * projectile.life, max_range), "elevation does not extend weapon range")
	for i in 32:
		game.step_projectiles(1.0 / 120.0)
	assert(enemy.hp + enemy.armor < total, "actual projectile damages an enemy below, matching reticle")
	var center: Vector2 = (route.deck as Rect2).get_center()
	var inside: Vector2 = route.out
	var y := float(route.floor) - 0.6
	var chest := Vector3(center.x + inside.x * 1.4, y, center.y + inside.y * 1.4)
	var blocked_muzzle := Vector3(center.x - inside.x * 1.4, y, center.y - inside.y * 1.4)
	var count: int = game.projectiles.size()
	game.fire_bullet(chest, blocked_muzzle, chest.direction_to(blocked_muzzle), 19.0, 0.78, 22.0, null, game.tracer)
	assert(game.projectiles.size() == count, "a barrel through the wall is still blocked")
	var under := ""
	var elsewhere := ""
	for id in camp.fence_rect_by_id:
		if not str(id).begins_with("p4:"):
			continue
		var rect: Rect2 = camp.fence_rect_by_id[id]
		if rect.grow(0.08).has_point(game.hero_at):
			under = id
		elif rect.get_center().distance_to(game.hero_at) > 9.0:
			elsewhere = id
	assert(not under.is_empty() and not elsewhere.is_empty())
	game.camp.damage_fence_segment(elsewhere, 100000.0)
	assert(game.hero_tower.has("catwalk") and game.hero_altitude() > 1.0, "unrelated wall damage does not dismount")
	game.camp.damage_fence_segment(under, 100000.0)
	assert(game.hero_tower.is_empty() and is_zero_approx(game.hero_altitude()), "support collapse safely dismounts")
	assert(game.inside_gates(game.hero_at) and not camp.blocked(game.hero_at, game.PLAYER_RADIUS), "dismount is inside and not stuck")
	print("PASS wall catwalk: L3/L4 entry, rails, 3-D downward aim, actual hit/range, barrel occlusion and safe support collapse")
	quit()
