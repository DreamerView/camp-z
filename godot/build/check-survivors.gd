extends SceneTree

const Squad = preload("res://scripts/squad.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const Survivors = preload("res://scripts/survivor_config.gd")
const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.sound_on = false
	if not Rules.TOWN_ENABLED:
		verify_without_guards(game)
		return
	var layouts := {}
	var roles := {}
	for seed_value in [19, 24, 31, 43, 53, 77]:
		game.run_seed = seed_value
		game.start_game()
		assert(game.squad.waiting.size() == Survivors.START_COUNT)
		assert(game.squad.waiting[0].role == "follower")
		if Rules.TOWN_ENABLED:
			assert(not game.squad.waiting[0].home_plot.is_empty())
			assert(game.squad.waiting.any(func(unit): return unit.home_plot.is_empty()))
		else:
			# no town (ADR-0019): everyone waits in the forest round the camp, outside its fence, inside the arena
			for unit: Squad.Fighter in game.squad.waiting:
				assert(unit.home_plot.is_empty() and unit.role == "follower", "only followers, outdoors")
				assert(Rules.WORLD.has_point(unit.at) and unit.at.distance_to(Rules.CAMP_AT) > 14.0, "in the forest round the camp: %s" % unit.at)
		var locations := []
		for unit: Squad.Fighter in game.squad.waiting:
			assert(not unit.model.visible and unit.anim != null)
			assert(game.resolve_ground_actor(unit.at, Squad.RADIUS, unit.floor_height).distance_to(unit.at) < 0.3)
			locations.append([unit.at, unit.role])
			roles[unit.role] = true
		layouts[str(locations)] = true
	assert(layouts.size() == 6 and roles.size() >= (3 if Survivors.GUARD_ROLES else 1))
	var first: Squad.Fighter = game.squad.waiting[0]
	var outdoors: Squad.Fighter = game.squad.waiting[1]
	close_to(game, outdoors)
	assert(game.squad.nearby_recruit(game) == outdoors)
	close_to(game, first)
	assert(game.squad.nearby_recruit(game) == first and first.model.visible)
	var gold: int = game.gold
	game.start_night()
	assert(not first.model.visible and not outdoors.model.visible and game.squad.nearby_recruit(game) == null)
	assert(not game.squad.sign_recruit(game, first))
	game.recruit_nearby()
	assert(game.gold == gold and game.squad.fighters.is_empty())
	game.start_day()
	game.pick_perk(game.perk_choices[0])
	assert(game.squad.nearby_recruit(game) == first)
	game.place_hero(Rules.CAMP_AT)
	var with_arrival := 0
	var without_arrival := 0
	for day in range(3, 34):
		game.night = day
		game.squad.dawn(game)
		assert(game.squad.waiting.size() <= Survivors.WAITING_LIMIT)
		assert(game.squad.waiting.all(func(unit): return day - unit.since_day < Survivors.DAYS_AVAILABLE))
		if game.squad.waiting.any(func(unit): return unit.since_day == day):
			with_arrival += 1
		else:
			without_arrival += 1
	assert(with_arrival > 0 and without_arrival > 0)
	print("PASS encounters: random day layout, %s, night concealment, random dawn and expiration" % ("interiors and outdoors" if Rules.TOWN_ENABLED else "the forest round the camp"))
	if not Survivors.GUARD_ROLES:
		verify_without_guards(game)
		return
	game.start_game()
	clear_waiting(game)
	game.gold = 1000
	var index := 0
	var price_sum := 0
	for role: String in Survivors.POSTS:
		for slot in int(Survivors.ROLES[role].limit):
			var unit := candidate(game, role, index)
			if slot == 0:
				var before: int = game.gold
				game.gold = int(Survivors.ROLES[role].cost) - 1
				game.recruit_nearby()
				assert(game.squad.waiting.has(unit) and game.gold == int(Survivors.ROLES[role].cost) - 1)
				game.gold = before
			game.recruit_nearby()
			assert(game.squad.guards.has(unit) and unit.post == Survivors.POSTS[role][slot])
			price_sum += int(Survivors.ROLES[role].cost)
			index += 1
	assert(game.gold == 1000 - price_sum and game.squad.guards.size() == 6 and game.squad.fighters.is_empty())
	var excess := candidate(game, "hospital", 2)
	gold = game.gold
	game.recruit_nearby()
	assert(game.squad.waiting.has(excess) and game.gold == gold)
	game.place_hero(Vector2(2, 10))
	game.start_night()
	for tick in 2700:
		game.squad.step(game, 1.0 / 30.0)
		if game.squad.guards.all(func(unit): return unit.stationed):
			break
	for unit: Squad.Fighter in game.squad.guards:
		assert(unit.stationed and unit.at.distance_to(unit.post) < 0.5, "%s stuck at %s on route to %s" % [unit.role, unit.at, unit.post])
		assert(unit.anim != null and unit.anim.has_role("fire"))
		check_body_and_grip(game, unit)
	print("PASS stations: six assigned guards walk from residential rooms to all six posts")
	var guard: Squad.Fighter = game.squad.guards[0]
	var position := guard.at
	game.spawn_enemy("zombie")
	var enemy = game.enemies[0]
	enemy.at = guard.at + Vector2(0, 3.0)
	enemy.hp = 10.0
	assert(game.enemy_target(enemy.at) == guard.at)
	for tick in 90:
		game.squad.step(game, 1.0 / 30.0)
		game.step_projectiles(1.0 / 30.0)
		if game.enemies.is_empty():
			break
	assert(game.enemies.is_empty() and guard.at == position, "stationed guard shoots without chasing")
	game.spawn_enemy("zombie")
	enemy = game.enemies[0]
	enemy.at = guard.at + Vector2(0, 0.4)
	enemy.attack = 0.0
	enemy.damage = 1000.0
	game.resolve_enemy_hits(enemy)
	assert(enemy.strike_kind == "fighter" and enemy.strike_fighter == guard)
	game.advance_enemy_strike(enemy, enemy.strike_impact + 0.02)
	assert(not game.squad.guards.has(guard) and guard.down == INF and game.squad.role_count("hospital") == 1)
	game.hurt_structure("hq", 99999.0)
	assert(game.squad.guards.size() == 5)
	game.exit_to_menu()
	assert(game.squad.guards.is_empty() and game.squad.waiting.is_empty())
	game.start_game()
	assert(game.squad.guards.is_empty() and game.squad.waiting.size() == Survivors.START_COUNT)
	print("PASS survivors: random day offers, caps, costs, camp gate, separate guards, nighttime combat, casualties and reset")
	quit()

func clear_waiting(game) -> void:
	for unit in game.squad.waiting:
		unit.model.queue_free()
	game.squad.waiting.clear()

func close_to(game, unit: Squad.Fighter) -> void:
	game.place_hero(unit.at + Vector2(0.12, 0))
	game.hero_floor = unit.floor_height

func check_body_and_grip(game, unit: Squad.Fighter) -> void:
	var rig: Skeleton3D = unit.model.find_children("*", "Skeleton3D", true, false)[0]
	for side in ["Left", "Right"]:
		var shoulder := rig.get_bone_global_rest(rig.find_bone(side + "UpperArm")).origin
		var wrist := rig.get_bone_global_rest(rig.find_bone(side + "Hand")).origin
		assert(absf(shoulder.y - wrist.y) < 0.045, "%s %s arm is not horizontal" % [unit.spec.model, side])
	var feet := unit.floor_height
	var radius: float = game.PLAYER_RADIUS
	var point := unit.at + Vector2.RIGHT * 0.3
	assert(game.squad.clip_body(game, point, feet, radius).distance_to(unit.at) >= radius + Squad.RADIUS)
	assert(game.squad.clip_body(game, point, feet + 3.0, radius) == point)
	var socket := rig.get_node("RightHandSocket") as BoneAttachment3D
	var gun := socket.get_child(0) as Node3D
	assert(socket.bone_name == &"RightHand" and gun.transform.is_finite() and absf(gun.transform.basis.determinant() - 1.0) < 0.02)
	assert(gun.position.length() > 0.02 and gun.position.length() < 0.15, "%s grip leaves the palm" % unit.spec.model)

func candidate(game, role: String, index: int) -> Squad.Fighter:
	var house: Array = Homes.HOUSES[index % Homes.HOUSES.size()]
	var spec := Survivors.GUARD_STATS.duplicate()
	spec.name = Survivors.ROLES[role].title
	spec.model = Survivors.GUARD_MODELS[role][index % 2]
	var unit: Squad.Fighter = game.squad.place_recruit(game, house, Homes.RECRUIT_SPOTS[house[0]][index % 2], spec)
	unit.role = role
	close_to(game, unit)
	return unit

## Without the town (ADR-0019) the settlement's guards have no posts: they are never offered. Their bodies
## are the camp people's bodies now. The three forest encounters use the SOS path instead.
func verify_without_guards(game) -> void:
	var timings := {}
	var locations := {}
	for seed_value in [19, 24, 31, 43, 53, 77]:
		game.run_seed = seed_value
		game.start_game()
		assert(game.squad.waiting.is_empty())
		timings[game.squad.sos_wait] = true
		game.squad.step_sos(game, game.squad.sos_wait + 0.01)
		var unit: Squad.Fighter = game.squad.sos_unit()
		assert(unit != null and unit.home_plot.is_empty() and unit.role == "follower")
		assert(Rules.WORLD.has_point(unit.at) and unit.at.distance_to(Rules.CAMP_AT) > 14.0)
		locations[unit.at] = true
	assert(timings.size() > 1 and locations.size() > 1, "SOS timing and placement vary with the seed")
	var camp_people: Array = Array(game.camp_config.guard_models)
	for place in game.camp_model.staff_places():
		camp_people.append(String(place.get_meta(&"model")))
	# level 1 runs its own scene (ADR-0030): the fuller scene's medic/gunsmith bodies warm up behind the menu too
	var full := (load(game.camp_config.scene) as PackedScene).instantiate() as Camp
	for place in full.staff_places():
		camp_people.append(String(place.get_meta(&"model")))
	full.free()
	for person in game.camp_guards.residents:   # the camp's residents are camp people too (ADR-0032)
		camp_people.append(String(person.spec.get("model", "")))
	for models: Array in Survivors.GUARD_MODELS.values():
		for id: String in models:
			if not camp_people.has(id):         # the camp's own people (guards, staff, residents) share these bodies
				assert(not game.world.model_cache.has(id), id + " is not loaded")
	game.start_game()
	assert(game.squad.sos_sent == 0 and game.squad.waiting.is_empty())
	game.squad.step_sos(game, game.squad.sos_wait + 0.01)
	var person: Squad.Fighter = game.squad.sos_unit()
	assert(person != null)
	game.gold = 0
	game.place_hero(person.at)
	assert(game.try_rescue_signal())
	assert(game.squad.fighters == [person] and game.gold == 0, "a successful SOS costs nothing")
	game.exit_to_menu()
	assert(game.squad.guards.is_empty() and game.squad.waiting.is_empty())
	game.start_game()
	assert(game.squad.guards.is_empty() and game.squad.fighters.is_empty() and game.squad.waiting.is_empty())
	assert(game.squad.sos_sent == 0 and game.squad.sos_mask == 0, "new run resets all three SOS opportunities")
	print("PASS survivors: variable SOS timing and position, no town guards, free rescue, new run reset")
	quit()
