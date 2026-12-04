extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	assert(game.base_level == 1 and game.squad.fighters.size() == 1)
	var camp = game.camp_model
	var config := CampConfig.get_shared()
	game.hero_at = Vector2(20, 20)
	game.upgrade_base()
	assert(game.base_level == 1 and game.gold == 95)
	game.hero_at = game.camp_level().interact_point() + Vector2(0.8, 0)
	game.gold = 0
	game.upgrade_base()
	assert(game.base_level == 1)
	game.camp_hp -= 11
	game.gold = 1000
	for rank in range(2, config.count() + 1):
		var before: int = game.gold
		game.hero_at = game.camp_level().interact_point() + Vector2(0.8, 0)
		game.upgrade_base()
		while game.camp_site.transitioning():
			await process_frame
		assert(game.base_level == rank and game.squad.fighters.size() == mini(rank, Rules.SQUAD_MAX))
		assert(game.camp_hp == game.camp_max_hp - 11 and game.camp_hp == config.spec(rank).max_hp - 11)
		assert(game.gold == before - config.spec(rank).cost)
		assert(game.squad.fighters[-1].spec.name == Rules.FIGHTERS[mini(rank, Rules.SQUAD_MAX) - 1].name)
		assert(game.squad.fighters[-1].spec.model == "follower_%d" % mini(rank, Rules.SQUAD_MAX))
	assert(game.camp_model != camp and game.base_upgrade_cost() == 0)
	game.upgrade_base()
	assert(game.squad.fighters.size() == Rules.SQUAD_MAX, "three followers at most")
	game.start_game()
	game.set_physics_process(false)
	assert(game.squad.fighters.size() == 1 and game.base_level == 1)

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
	print("PASS: four camp levels, recruitment, fighter chase and return, navigation around a wall, windup and one impact on buildings and camp")
	quit()
