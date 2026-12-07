extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const World = preload("res://scripts/world.gd")
const Squad = preload("res://scripts/squad.gd")

# Set up existing combat checks with a squad at the camp without playing the search again.
static func add_fighters(game, count := 1) -> void:
	for role in count:
		var spec: Dictionary = Rules.FIGHTERS[role]
		var unit: Squad.Fighter = game.squad.waiting.filter(func(person): return person.spec == spec)[0]
		var joined: bool = game.squad.sign_recruit(unit)
		assert(joined)
		game.squad.place(game, unit, game.resolve_ground_actor(Squad.slot_position(game, role), Squad.RADIUS, 0.0))


func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	assert(game.squad.fighters.is_empty() and game.squad.waiting.size() == Homes.HOUSES.size())
	var initial_gold: int = game.gold
	game.recruit_nearby()
	assert(game.gold == initial_gold and game.squad.fighters.is_empty(), "camp is too far from the recruits")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J
	key.pressed = true
	for site in Homes.HOUSES:
		for point: Vector2 in Homes.RECRUIT_SPOTS[site[0]]:
			game.start_game()
			game.set_physics_process(false)
			var index := Homes.HOUSES.find(site)
			var person: Squad.Fighter = game.squad.waiting[index]
			assert(not person.discovered)
			assert(Homes.RECRUIT_SPOTS[site[0]].any(func(spot): return Homes.site_point(site, spot).is_equal_approx(person.at)))
			person.at = Homes.site_point(site, point)
			person.floor_height = World.walk_height(person.at, 1.5, game.world.terrain_near(person.at, person.at, 1.6))
			person.model.position = World.to_3d(person.at, person.floor_height)
			assert(game.resolve_ground_actor(person.at, Squad.RADIUS, person.floor_height).distance_to(person.at) < 0.12,
				site[0] + " has space for the waiting fighter")
			var approach := person.at + Vector2(0.10, 0)
			game.place_hero(approach)
			game.hero_floor = person.floor_height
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
			assert(person.at.distance_to(outside) < 3.0, "%s follower exits the house: %s -> %s" % [site[0], person.at, outside])
	game.start_game()
	game.set_physics_process(false)
	add_fighters(game, Rules.SQUAD_MAX)
	var extra: Squad.Fighter = game.squad.waiting[0]
	game.place_hero(extra.at + Vector2(0.10, 0))
	game.hero_floor = extra.floor_height
	game.gold = 100
	game._unhandled_input(key)
	assert(game.gold == 100 and game.squad.fighters.size() == Rules.SQUAD_MAX and game.squad.waiting.has(extra))
	game.start_game()
	game.set_physics_process(false)
	assert(game.squad.fighters.is_empty() and game.squad.waiting.size() == Homes.HOUSES.size())
	add_fighters(game)

	game.hero_at = Vector2(0.0, 5.25)
	game.direction = Vector2.UP
	var scout = game.squad.fighters[0]
	scout.at = game.squad.slot_position(game, 0)
	var starting_at: Vector2 = scout.at
	game.spawn_enemy()
	var enemy = game.enemies[0]
	enemy.at = Vector2(9.4, 5.85)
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

	game.make_building("wall", Vector2(0.0, 8.4))
	scout.at = Vector2(-2.4, 8.4)
	var nav_goal := Vector2(2.4, 8.4)
	game.squad.update_navigation(game)
	var went_around := false
	for tick in 170:
		scout.path_delay -= 1.0 / 60.0
		game.squad.move_toward_goal(game, scout, nav_goal, 1.0 / 60.0)
		if absf(scout.at.y - 8.4) > 0.70:
			went_around = true
	assert(went_around and scout.at.distance_to(nav_goal) < 0.40)

	game.spawn_enemy()
	enemy = game.enemies[0]
	var wall = game.buildings[0]
	enemy.at = wall.at + Vector2(0, -0.625 - enemy.radius + 0.04)
	enemy.attack = 0
	var wall_hp: float = wall.hp
	game.resolve_enemy_hits(enemy)
	assert(enemy.strike_kind == "building" and wall.hp == wall_hp)
	game.advance_enemy_strike(enemy, 0.21)
	assert(wall.hp == wall_hp)
	if enemy.anim != null:
		assert(enemy.anim.is_playing("strike"))
	else:
		assert(enemy.pose.right_arm >= 0)
		assert(not enemy.pose.skeleton.get_bone_pose_rotation(enemy.pose.right_arm).is_equal_approx(Quaternion.IDENTITY))
	game.advance_enemy_strike(enemy, 0.09)
	assert(wall.hp < wall_hp and wall.shake > 0)
	wall_hp = wall.hp
	game.advance_enemy_strike(enemy, 0.3)
	assert(enemy.strike_time < 0 and is_equal_approx(wall.hp, wall_hp))
	enemy.at = Vector2(-0.1, 0.0)
	enemy.attack = 0
	game.resolve_enemy_hits(enemy)
	assert(enemy.strike_kind == "camp" and game.camp_hp == 380)
	game.advance_enemy_strike(enemy, 0.3)
	assert(game.camp_hp < 380)
	print("PASS: seven houses, gold and keyboard recruitment, leaving each house, squad cap, fighter chase and return, navigation around a wall, windup and one impact on buildings and camp")
	quit()
