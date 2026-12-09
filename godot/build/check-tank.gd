extends SceneTree
# Tank boss: rules, wave schedule, Creature Pack clips, roar hold, heavy strike, armour, loot and corpse.
const Rules = preload("res://scripts/rules.gd")
## Open ground east of the camp by the forest road (no tree within ~20 m, inside the arena, ADR-0019).
const GROUND := Vector2(58.0, 326.0)
func _initialize() -> void:
	verify.call_deferred()
func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	assert(Rules.bosses(1) == 0 and Rules.bosses(2) == 0 and Rules.bosses(3) == 1 and Rules.bosses(4) == 0 and Rules.bosses(9) == 2)
	game.night = 3
	game.start_night()
	assert(game.bosses_left == 1 and game.boss_at == game.remaining / 2)
	game.remaining = game.boss_at
	game.spawn_delay = 99.0
	game.step_phase(0.01)
	assert(game.bosses_left == 0 and game.enemies.size() == 1)
	var tank = game.enemies[0]
	assert(tank.kind == "tank" and tank.anim != null and tank.anim.profile == AnimationProfile.named("tank"))
	for role in ["idle", "walk", "run", "strike", "scream", "dead"]:
		assert(tank.anim.has_role(role), role)
	assert(tank.hold > 1.0 and tank.anim.is_playing("scream"), "roars on arrival")
	assert(tank.armor == 160 and tank.height > 2.0 and is_equal_approx(tank.strike_duration, 1.05))
	var sk: Skeleton3D = tank.node.find_children("*", "Skeleton3D", true, false)[0]
	assert(sk.find_bone("LeftUpperArm") >= 0)
	assert(not tank.bar.visible and not tank.bar.is_processing(), "full-health bar sleeps")
	tank.hp -= 1
	game.show_enemy_bar(tank)
	for i in 3:
		await process_frame
	var head := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Head")).origin
	assert(tank.bar.is_processing() and tank.bar.global_position.distance_to(head + Vector3(0, 0.5, 0)) < 0.05, "bar rides on the head")
	tank.hp = tank.max_hp
	game.show_enemy_bar(tank)
	var zombie_bar = StatusBar.attach(Node3D.new(), 2.0)
	assert(not zombie_bar.follow(Node3D.new(), "Head", 0.4))
	var start: Vector2 = tank.at
	game.step_enemies(0.5)
	assert(tank.at == start, "stands still while roaring")
	while tank.hold > 0.0:
		game.step_enemies(0.1)
	tank.at = GROUND + Vector2(-8, -8)
	game.hero_at = GROUND + Vector2(8, 12)
	for i in 30:
		game.step_enemies(1.0 / 30.0)
	assert(tank.at.distance_to(GROUND + Vector2(-8, -8)) > 0.5 and tank.anim.current in ["walk", "run"], "moves with a Creature Pack gait: %s" % tank.anim.current)
	# heavy strike on the hero: lands late, knocks back
	game.hero_at = tank.at + Vector2(0.9, 0)
	game.hero_height = 0.0
	tank.attack = 0.0
	var hp_before: float = game.hero_hp
	game.armor = 0
	game.invincible = 0.0
	game.start_enemy_strike(tank, "hero")
	while tank.strike_move != "strike":           # the punch (60 %); the swipe is checked below
		tank.strike_time = -1.0
		tank.attack = 0.0
		game.start_enemy_strike(tank, "hero")
	assert(tank.anim.is_playing("strike"))
	game.advance_enemy_strike(tank, 0.3)
	assert(game.hero_hp == hp_before, "not yet")
	var hero_before: Vector2 = game.hero_at
	game.advance_enemy_strike(tank, 0.3)
	assert(game.hero_hp < hp_before and game.hero_at.distance_to(hero_before) > 0.3, "lands at 0.5 s and knocks back")
	# swipe: lands at 1.17 s, hits the hero and a fighter in front of the tank, knocks both back
	for i in 40:
		game.step_enemies(0.05)
	tank.strike_time = -1.0
	tank.attack = 0.0
	tank.jump_cooldown = 99.0
	tank.node.rotation.y = 0.0                     # facing +Z (game +Y)
	game.hero_at = tank.at + Vector2(0, 1.2)
	game.invincible = 0.0
	preload("res://build/check-squad.gd").add_fighters(game)
	var unit = game.squad.fighters[0]
	unit.at = tank.at + Vector2(0.9, 1.0)
	var unit_hp: float = unit.hp + unit.armor
	hp_before = game.hero_hp
	seed(1)
	var tries := 0
	while true:
		tank.strike_time = -1.0
		tank.attack = 0.0
		game.start_enemy_strike(tank, "hero")
		if tank.strike_move == "swipe":
			break
		tries += 1
		assert(tries < 50)
	assert(tank.anim.is_playing("swipe") and is_equal_approx(tank.strike_duration, 2.2))
	game.advance_enemy_strike(tank, 1.0)
	assert(game.hero_hp == hp_before, "swipe not yet")
	game.advance_enemy_strike(tank, 0.3)
	assert(game.hero_hp < hp_before and unit.hp + unit.armor < unit_hp, "swipe hits hero and fighter")
	game.advance_enemy_strike(tank, 1.0)
	assert(tank.strike_time < 0)
	# jump attack: leaps 6 m at the hero, flies, lands at 1.7 s and hits around the landing spot
	tank.attack = 0.0
	tank.jump_cooldown = 0.0
	tank.at = GROUND + Vector2(0.0, -6.0)   # away from the camp's buildings, so the hero is its prey
	game.hero_at = tank.at + Vector2(6.0, 0)
	unit.at = tank.at + Vector2(-15, 10)
	game.hero_height = 0.0
	game.invincible = 0.0
	hp_before = game.hero_hp
	var from: Vector2 = tank.at
	game.step_enemies(0.01)
	assert(tank.strike_kind == "jump" and tank.anim.is_playing("jump_attack") and tank.jump_cooldown > 7.0)
	game.advance_enemy_strike(tank, 1.0)
	assert(tank.at.distance_to(from) > 1.0 and game.hero_hp == hp_before, "in the air")
	game.advance_enemy_strike(tank, 0.75)
	assert(tank.at.distance_to(game.hero_at) < 2.5 and game.hero_hp < hp_before, "lands on the hero")
	game.advance_enemy_strike(tank, 1.3)
	assert(tank.strike_time < 0)
	# jumping hero dodges the landing
	tank.jump_cooldown = 0.0
	game.hero_at = tank.at + Vector2(-6.0, 0)
	game.step_enemies(0.01)
	game.advance_enemy_strike(tank, 1.6)
	game.hero_height = 1.0
	game.invincible = 0.0
	hp_before = game.hero_hp
	game.advance_enemy_strike(tank, 0.2)
	assert(game.hero_hp == hp_before, "dodged in the air")
	game.hero_height = 0.0
	game.advance_enemy_strike(tank, 1.2)
	# armour soaks first, then death with loot and a long corpse
	game.damage_enemy(tank, 100.0)
	assert(tank.armor == 60 and tank.hp == tank.max_hp)
	var drops_before: int = game.coins_paid
	game.damage_enemy(tank, 99999.0)
	assert(game.enemies.is_empty() and game.coins_paid - drops_before == 12 and game.corpses.size() == 1)
	assert(game.corpses[0].life > 3.5)
	print("PASS tank: schedule, creature clips, roar, walk, punch, swipe, jump attack and dodge, armour, loot, corpse")
	quit()
