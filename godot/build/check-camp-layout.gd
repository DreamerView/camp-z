extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	var camp: Camp = game.camp_level()
	var center := camp.plate().get_center()
	var fire := camp.get_node("Core/Campfire") as Node3D
	var fire_pos := camp.relative(fire).origin
	var fire_at := Vector2(fire_pos.x, fire_pos.z)
	var lighting := camp.relative(camp.fire_light()).origin
	assert(fire_at.is_equal_approx(center) and Vector2(lighting.x, lighting.z).is_equal_approx(center), str([fire_at, lighting, center]))
	assert(camp.interact_point().is_equal_approx(center))
	var rest := camp.get_node("Structures/RestTent") as Node3D
	var medic := camp.get_node("Structures/MedicalTent") as Node3D
	assert(rest.position.z > medic.position.z and absf(rest.position.x - medic.position.x) < 0.5)
	var supply := camp.get_node("Supplies/FoodRack") as Node3D
	var armory := camp.get_node("Structures/WeaponStall") as Node3D
	assert(supply.position.z > armory.position.z and absf(supply.position.x - armory.position.x) < 1.2)
	for at in camp.spawn_points():
		assert(not camp.blocked(at, game.PLAYER_RADIUS), "central fireplace blocks a spawn")
	for zone in camp.menu_zones:
		var rect: Rect2 = zone.rect
		var offset := rect.size * 0.42
		assert(camp.menu_point_near(rect.get_center() + offset, zone.page) == zone.page)
		assert(camp.menu_point_near(rect.get_center() - offset, zone.page) == zone.page)
		assert(camp.menu_point_near(rect.get_center() + rect.size * 0.55, zone.page) != zone.page)
		game.place_hero(rect.get_center())
		assert(game.menu_spot() == zone.page)
	assert(camp.catwalks.is_empty(), "level one has no new elevated deck")
	game.gold = 99999
	for level in range(2, 5):
		assert(game.upgrade_structure("hq"))
		game.camp.step(150.0)
		assert(game.upgrade_structure("fence"))
		game.camp.step(150.0)
		assert(game.camp.of("fence").level == level and game.camp.of("hq").level == level)
		assert(camp.menu_point_near(camp.origin() + Vector2(0, -3.35)) == "camp")
		var ladders := camp.catwalks.filter(func(route: Dictionary) -> bool: return route.has("ladder_at"))
		assert(ladders.size() >= 2, "both command-side approaches are accessible at tier %s" % level)
		for route: Dictionary in ladders:
			assert(not camp.blocked(route.foot, game.PLAYER_RADIUS))
			assert(not camp.blocked(route.ladder_at, game.PLAYER_RADIUS))
			game.place_hero(route.foot)
			game.interact_nearby()
			assert(not game.wall_ladder.is_empty(), "the interaction opens the climb")
			game.step_wall_ladder(0.35)
			assert(game.hero_altitude() > 0.0 and game.hero_altitude() < route.floor, "climb is gradual")
			assert(game.hero_at.distance_to(route.ladder_at) < 0.01)
			game.step_wall_ladder(2.0)
			assert(game.wall_ladder.is_empty() and game.hero_tower.has("catwalk"))
			assert(absf(game.hero_altitude() - float(route.floor)) < 0.01)
			game.interact_nearby()
			game.step_wall_ladder(0.35)
			assert(game.hero_altitude() > 0.0 and game.hero_altitude() < route.floor)
			game.step_wall_ladder(2.0)
			assert(game.hero_tower.is_empty() and is_zero_approx(game.hero_altitude()))
			assert(not camp.blocked(game.hero_at, game.PLAYER_RADIUS))
		game.place_hero(center + Vector2(2.65, 2.3))
	print("PASS camp layout: center fire/light, paired buildings, square menus, safe timed HQ ladders II-IV")
	game.queue_free()
	await process_frame
	quit()
