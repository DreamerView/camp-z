extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const World = preload("res://scripts/world.gd")
const Squad = preload("res://scripts/squad.gd")
const Survivors = preload("res://scripts/survivor_config.gd")

# Set up existing combat checks with a squad at the camp without playing the search again.
static func add_fighters(game, count := 1) -> void:
	var phase: String = game.phase
	game.phase = "day"
	for role in count:
		var spec: Dictionary = Rules.FIGHTERS[role]
		var available: Array = game.squad.waiting.filter(func(person): return person.spec == spec)
		var unit: Squad.Fighter
		if not available.is_empty():
			unit = available[0]
		elif Rules.TOWN_ENABLED:
			var site: Array = Homes.HOUSES[role]
			unit = game.squad.place_recruit(game, site, Homes.RECRUIT_SPOTS[site[0]][0], spec)
		else:
			var at: Vector2 = game.resolve_ground_actor(Rules.CAMP_AT + Survivors.OUTDOOR_CAMP[role], Squad.RADIUS, 0.0)
			unit = game.squad.place_outdoors(game, spec, at)
		var joined: bool = game.squad.sign_recruit(game, unit)
		assert(joined)
		game.squad.place(game, unit, game.resolve_ground_actor(Squad.slot_position(game, role), Squad.RADIUS, 0.0))
	game.phase = phase


func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	if Rules.TOWN_ENABLED:
		assert(game.squad.fighters.is_empty() and game.squad.waiting.size() == 3)
		var initial_gold: int = game.gold
		game.recruit_nearby()
		assert(game.gold == initial_gold and game.squad.fighters.is_empty(), "camp is too far from the recruits")
		var key := InputEventKey.new()
		key.physical_keycode = KEY_J
		key.pressed = true
		var distributions := {}
		for run_seed in ([19, 24, 31, 43, 53, 77] if Rules.TOWN_ENABLED else []):
			game.run_seed = run_seed
			game.start_game()
			var houses := {}
			for unit in game.squad.waiting:
				assert(not unit.discovered and not unit.model.visible)
				if unit.home_plot.is_empty():
					continue
				var house: Array = unit.home_plot[0]
				assert(not houses.has(house[0]))
				assert(Homes.RECRUIT_SPOTS[house[0]].any(func(spot): return Homes.site_point(house, spot).is_equal_approx(unit.at)))
				houses[house[0]] = true
			assert(not houses.is_empty())
			var ordered := houses.keys()
			ordered.sort()
			distributions[str(ordered)] = true
		assert(distributions.size() > 1 or not Rules.TOWN_ENABLED, "occupied houses change with the run seed")
		for site in (Homes.HOUSES if Rules.TOWN_ENABLED else []):
			for point: Vector2 in Homes.RECRUIT_SPOTS[site[0]]:
				game.start_game()
				for generated in game.squad.waiting:
					generated.model.queue_free()
				game.squad.waiting.clear()
				var person: Squad.Fighter = game.squad.place_recruit(game, site, point, Rules.FIGHTERS[0])
				var porch := Homes.site_point(site, Homes.ENTRANCES[site[0]][0])
				game.place_hero(porch)
				game.hero_floor = person.floor_height
				game.squad.step(game, 1.0 / 30.0)
				assert(not person.discovered and not person.model.visible and game.squad.nearby_recruit(game) == null,
					site[0] + " gives no recruit marker or model at the entrance")
				assert(game.resolve_ground_actor(person.at, Squad.RADIUS, person.floor_height).distance_to(person.at) < 0.12,
					site[0] + " has space for the waiting fighter")
				walk_inside(game, person, site[0])
				game.gold = Rules.RECRUIT_COST - 1
				assert(game.squad.nearby_recruit(game) == person and person.discovered, site[0] + " offers a recruit in the house")
				game._unhandled_input(key)
				assert(game.gold == Rules.RECRUIT_COST - 1 and game.squad.fighters.is_empty())
				game.gold = Rules.RECRUIT_COST
				game._unhandled_input(key)
				assert(game.gold == 0 and game.squad.fighters == [person] and not game.squad.waiting.has(person))
				game._unhandled_input(key)
				assert(game.squad.fighters.size() == 1, "the same fighter cannot be bought twice")
				var outside: Vector2 = Homes.ENTRANCES[site[0]][1]
				game.place_hero(outside)
				for frame in 480:
					game.squad.step(game, 1.0 / 30.0)
					if person.at.distance_to(outside) < 3.0:
						break
				assert(person.at.distance_to(outside) < 3.0, "%s fighter exits from %s: %s -> %s" % [site[0], point, person.at, outside])
		game.start_game()
		var first: Squad.Fighter = game.squad.waiting[0]
		var role := (Rules.FIGHTERS.find(first.spec) + 1) % Rules.FIGHTERS.size()
		game.gold = 200
		move_inside(game, first)
		game._unhandled_input(key)
		assert(game.squad.fighters == [first])
		var second: Squad.Fighter
		if Rules.TOWN_ENABLED:
			var house: Array = first.home_plot[0]
			second = game.squad.place_recruit(game, house, Homes.RECRUIT_SPOTS[house[0]][0], Rules.FIGHTERS[role])
		else:
			second = game.squad.place_outdoors(game, Rules.FIGHTERS[role], game.resolve_ground_actor(Rules.CAMP_AT + Survivors.OUTDOOR_CAMP[5], Squad.RADIUS, 0.0))
		game.hurt_structure("hq", 99999.0)
		move_inside(game, second)
		var before_repair: int = game.gold
		game._unhandled_input(key)
		assert(second.discovered and game.squad.waiting.has(second) and game.gold == before_repair)
		assert(game.squad.fighters == [first] and game.squad.active(first), "fall of the camp keeps the current fighter")
		assert(not game.squad.sign_recruit(game, second), "camp gate applies to the squad transaction as well")
		game.place_hero(game.camp_level().interact_point())
		game.repair_structure("hq")
		assert(game.camp_operational())
		var before_second: int = game.gold
		move_inside(game, second)
		game._unhandled_input(key)
		assert(game.squad.fighters == [first, second] and game.gold == before_second - Rules.RECRUIT_COST)
		game.start_game()
		assert(game.squad.fighters.is_empty() and game.squad.waiting.size() == 3)
	add_fighters(game, Rules.SQUAD_MAX)
	assert(game.squad.fighters.size() == 3)
	game.start_game()
	add_fighters(game)

	game.hero_at = Rules.CAMP_AT + Vector2(0.0, 5.25)
	game.direction = Vector2.UP
	var scout = game.squad.fighters[0]
	scout.at = game.squad.slot_position(game, 0)
	var starting_at: Vector2 = scout.at
	game.spawn_enemy("zombie")
	var enemy = game.enemies[0]
	enemy.at = Rules.CAMP_AT + Vector2(0.5, -2.5)
	enemy.hp = 40
	var gave_chase := false
	var returned := false
	for tick in 330:
		game.step_projectiles(1.0 / 60.0)
		game.squad.step(game, 1.0 / 60.0)
		if scout.enemy != null and scout.at.distance_to(starting_at) > 0.9:
			gave_chase = true
		if game.enemies.is_empty() and not scout.returning and scout.at.distance_to(starting_at) < 0.48:
			returned = true
			break
	assert(gave_chase and game.enemies.is_empty() and returned)

	# Paths go round a solid camp module between two connected points inside the fence.
	var obstacle := Rect2()
	var nav_start := Vector2.ZERO
	var nav_goal := Vector2.ZERO
	var view: Camp = game.camp_level()
	var inner := view.plate().grow(-0.6)
	game.squad.update_navigation(game)
	for index in view.box_count():
		var rect := view.box_rect(index)
		for margin in [0.6, 1.0, 1.6, 2.2]:
			for pair in [[Vector2(rect.position.x - margin, rect.get_center().y), Vector2(rect.end.x + margin, rect.get_center().y)],
					[Vector2(rect.get_center().x, rect.position.y - margin), Vector2(rect.get_center().x, rect.end.y + margin)]]:
				if obstacle.size != Vector2.ZERO or not inner.has_point(pair[0]) or not inner.has_point(pair[1]):
					continue
				if view.blocked(pair[0], 0.4) or view.blocked(pair[1], 0.4):
					continue
				if not game.squad.path_between(pair[0], pair[1], false).is_empty():
					obstacle = rect
					nav_start = pair[0]
					nav_goal = pair[1]
	assert(obstacle.size != Vector2.ZERO, "a solid module with a connected route around it")
	scout.at = nav_start
	var went_around := false
	for tick in 400:
		scout.path_delay -= 1.0 / 60.0
		game.squad.move_toward_goal(game, scout, nav_goal, 1.0 / 60.0)
		assert(not game.camp_level().blocked(scout.at, 0.05), "never through a solid module")
		var off: Vector2 = (scout.at - obstacle.get_center()).abs()
		if (nav_start.y == nav_goal.y and off.y > obstacle.size.y * 0.5) or (nav_start.x == nav_goal.x and off.x > obstacle.size.x * 0.5):
			went_around = true
		if scout.at.distance_to(nav_goal) < 0.40:
			break
	assert(went_around and scout.at.distance_to(nav_goal) < 0.40, "%s → %s at %s, round %s" % [nav_start, nav_goal, scout.at, went_around])

	# a zombie at the closed plate strikes the fence; the blow lands at the clip's impact time
	game.hero_at = Vector2(30, 30)
	game.spawn_enemy("zombie")
	enemy = game.enemies[0]
	var plate: Rect2 = game.camp_plate()
	enemy.at = Vector2(plate.get_center().x, plate.end.y + enemy.radius - 0.05)
	enemy.attack = 0
	var fence_hp: float = game.camp.of("fence").hp
	game.resolve_enemy_hits(enemy)
	assert(enemy.strike_kind == "camp" and enemy.strike_structure == "fence" and game.camp.of("fence").hp == fence_hp)
	game.advance_enemy_strike(enemy, float(enemy.strike_impact) - 0.04)
	assert(game.camp.of("fence").hp == fence_hp)
	if enemy.anim != null:
		assert(enemy.anim.is_playing("strike"))
	game.advance_enemy_strike(enemy, 0.05)
	assert(game.camp.of("fence").hp < fence_hp and game.camp_shake > 0)
	fence_hp = game.camp.of("fence").hp
	game.advance_enemy_strike(enemy, enemy.strike_duration)
	assert(enemy.strike_time < 0 and is_equal_approx(game.camp.of("fence").hp, fence_hp))
	# the fence down: the zombie walks in and strikes the structure it touches
	game.hurt_structure("fence", 99999.0)
	var supply: Rect2 = game.camp_level().structure_rect("supply")
	enemy.at = Vector2(supply.get_center().x, supply.end.y + enemy.radius + 0.05)
	enemy.attack = 0
	game.targets_cached = false
	game.resolve_enemy_hits(enemy)
	assert(enemy.strike_kind == "camp" and enemy.strike_structure != "fence" and enemy.strike_structure != "", enemy.strike_structure)
	var struck: String = enemy.strike_structure
	var struck_hp: float = game.camp.of(struck).hp
	game.advance_enemy_strike(enemy, float(enemy.strike_impact) + 0.01)
	assert(game.camp.of(struck).hp < struck_hp)
	print("PASS squad: " + ("random houses," if Rules.TOWN_ENABLED else "forest recruits round the camp,") + " concealment, all exits, tent outage and repair, gold and keyboard recruitment, combat and following, paths round the tent, fence strike, strike through the breach")
	quit()

func move_inside(game, person: Squad.Fighter) -> void:
	game.place_hero(person.at + Vector2(0.10, 0))
	game.hero_floor = person.floor_height

func walk_inside(game, person: Squad.Fighter, house: String) -> void:
	var waypoints := person.exit_route.duplicate()
	waypoints.reverse()
	var entrance := waypoints[0]
	game.place_hero(entrance)
	game.hero_floor = World.walk_height(entrance, 1.5, game.world.terrain_near(entrance, entrance, 1.6))
	waypoints.append(person.at + Vector2(0.10, 0))
	for goal in waypoints:
		var direction: Vector2 = game.hero_at.direction_to(goal)
		game.move_local = Vector2.ZERO
		game.world.camera.yaw = atan2(direction.x, -direction.y)
		game.ui.touch_move = Vector2(0, -0.58)
		for frame in 360:
			if game.hero_at.distance_to(goal) < 0.18:
				break
			game.step_player(1.0 / 60.0)
		game.ui.touch_move = Vector2.ZERO
		assert(game.hero_at.distance_to(goal) < 0.18, "%s hero walks from the entrance to the survivor: %s -> %s" % [house, game.hero_at, goal])

## Without the town (ADR-0019): survivors wait in the forest round the camp, hidden until the hero comes close,
## and their places change with the run seed; hiring works there with the same price and keys.
func check_forest_recruits(game, key: InputEventKey) -> void:
	var layouts := {}
	for run_seed in [19, 24, 31, 43, 53, 77]:
		game.run_seed = run_seed
		game.start_game()
		var spots := []
		for unit in game.squad.waiting:
			assert(not unit.discovered and not unit.model.visible and unit.home_plot.is_empty())
			assert(Rules.WORLD.has_point(unit.at) and unit.at.distance_to(Rules.CAMP_AT) > 14.0, "waits in the forest: %s" % unit.at)
			spots.append(unit.at.round())
		spots.sort()
		layouts[str(spots)] = true
	assert(layouts.size() > 1, "the survivors' places change with the run seed")
	game.start_game()
	var person: Squad.Fighter = game.squad.waiting[0]
	game.place_hero(game.resolve_ground_actor(person.at + Vector2(6.0, 0.0), 0.31, 0.0))
	game.squad.step(game, 1.0 / 30.0)
	assert(game.squad.nearby_recruit(game) == null, "no offer from afar")
	move_inside(game, person)
	game.squad.step(game, 1.0 / 30.0)
	game.gold = Rules.RECRUIT_COST - 1
	assert(game.squad.nearby_recruit(game) == person and person.discovered and person.model.visible, "found up close")
	game._unhandled_input(key)
	assert(game.squad.fighters.is_empty())
	game.gold = Rules.RECRUIT_COST
	game._unhandled_input(key)
	assert(game.gold == 0 and game.squad.fighters == [person] and not game.squad.waiting.has(person), "hired in the forest")
	game.place_hero(Rules.CAMP_AT + Vector2(0.0, 8.0))
	for frame in 600:
		game.squad.step(game, 1.0 / 30.0)
		if person.at.distance_to(game.hero_at) < 4.0:
			break
	assert(person.at.distance_to(game.hero_at) < 4.0, "the new fighter follows the hero back to the camp: %s" % person.at)
