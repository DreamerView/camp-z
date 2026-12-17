extends SceneTree

const Balance = preload("res://scripts/night/siege_balance.gd")
const Rules = preload("res://scripts/rules.gd")
const CampState = preload("res://scripts/camp/camp_state.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var scene := load("res://main.tscn") as PackedScene
	var game = scene.instantiate()
	root.add_child(game)
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	game.dev_run_on = false
	game.night = Balance.FIRST_NIGHT
	game.hero_hp = game.hero_max_hp
	game.invincible = 0.0
	game.armor = 0.0
	var at: Vector2 = game.camp_plate().end + Vector2(4.0, 4.0)
	game.place_hero(at + Vector2(0.8, 0.0))
	var bomber = game.spawn_enemy(Balance.KAMIKAZE, at)
	bomber.floor_height = game.hero_altitude()
	bomber.attack = 0.0
	game.start_enemy_strike(bomber, "hero")
	assert(bomber.kamikaze_arming and bomber.strike_kind == "kamikaze")
	var health := float(game.hero_hp)
	game.advance_enemy_strike(bomber, Balance.FUSE - 0.1)
	assert(game.hero_hp == health and game.enemies.has(bomber), "fuse leaves time to react")
	var kills := int(game.kills)
	game.advance_enemy_strike(bomber, 0.2)
	game.flush_kamikaze_detonations()
	assert(game.hero_hp < health and not game.enemies.has(bomber), "burst damages once and consumes the zombie")
	assert(game.kills == kills, "a self-destruct does not pay a kill reward")

	game.invincible = 0.0
	var stopped = game.spawn_enemy(Balance.KAMIKAZE, at)
	stopped.attack = 0.0
	game.start_enemy_strike(stopped, "hero")
	var after_blast := float(game.hero_hp)
	game.damage_enemy(stopped, stopped.hp + stopped.armor + 1.0, true)
	assert(not game.enemies.has(stopped) and game.hero_hp == after_blast, "shooting a fusing zombie cancels the burst")

	assert(Rules.ENEMIES.keys().find(Balance.KAMIKAZE) + 1 == Rules.ENEMIES.keys().find("zombie_spitter") and Balance.kamikaze_chance(3) == 0.0)
	var hitter = game.spawn_enemy("zombie", at)
	game.gold = 9999
	var prior := INF
	for level in range(1, 5):
		if level > 1:
			assert(game.upgrade_structure(CampState.FENCE), "the real upgrade changes the active segment IDs")
			game.camp.step(150.0)
		assert(game.camp.of(CampState.FENCE).level == level)
		assert(game.camp.fence_def_order.size() >= 2)
		var hit_id: String = game.camp.fence_def_order[0]
		var safe_id: String = game.camp.fence_def_order[1]
		hitter.strike_segment = hit_id
		var before := float(game.camp.fence_segments[hit_id].hp)
		var adjacent := float(game.camp.fence_segments[safe_id].hp)
		game.strike_structure(hitter, CampState.FENCE, 4.0)
		var taken := before - float(game.camp.fence_segments[hit_id].hp)
		assert(is_equal_approx(taken, 4.0 * Balance.fence_damage_scale(level)) and taken < prior)
		assert(game.camp.fence_segments[safe_id].hp == adjacent and game.camp.fence_segments[hit_id].hp > 0.0)
		prior = taken
	print("PASS siege: warning, single burst, cancel on kill, and isolated fence damage across all four levels")
	quit()
