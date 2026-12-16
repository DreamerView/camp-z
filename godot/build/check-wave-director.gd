extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const Director = preload("res://scripts/night/wave_director.gd")
const STEP := 0.05

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.hero_id = "engineer"
	game.run_seed = 2026
	game.start_game()
	game.sound_on = false
	var host := CoopWorld.new()
	host.game = game
	var pacing := PackedStringArray()
	for n in range(1, 11):
		game.clear_field()
		game.night = n
		game.nights.force(PackedStringArray(["mutant" if n == 5 else ("siege" if n == 8 else "normal")]))
		game.start_night()
		assert(is_equal_approx(game.phase_time, Director.duration(n)))
		var stages := {}
		var spawned := 0
		var tanks := 0
		var mutants := 0
		var peak := 0
		var prior := 0
		# Spawn-only integration: no kills, so live pressure limits matter.
		for i in range(ceili(Director.duration(n) / STEP) + 3):
			if game.phase != "night":
				break
			stages[Director.stage(n, game.phase_time)] = true
			prior = game.enemies.size()
			game.step_phase(STEP)
			var new_count: int = game.enemies.size() - prior
			if new_count > 0:
				assert(game.phase_time > Director.SPAWN_STOP)
				spawned += new_count
				for e in game.enemies.slice(prior):
					tanks += int(e.kind == "tank")
					mutants += int(e.kind == "mutant")
			peak = maxi(peak, game.enemies.size())
			assert(peak <= Rules.MAX_ENEMIES)
		assert(stages.size() == 3 and game.phase == "day" and game.night == n + 1)
		assert(tanks == Rules.bosses(n) and mutants == int(n == 5))
		assert(game.enemies.is_empty() and game.retreats.size() == spawned and spawned > 0)
		assert(game.kills == 0 and game.dawn_perk_delay > 0.0 and not game.paused)
		pacing.append("%d:%d/%d" % [n, spawned, tanks + mutants])
		if n == 3:
			var snap := CoopWorld.decode_snapshot(host.build_snapshot())
			assert(not snap.night_phase and snap.night == 4 and snap.enemies.size() == spawned)
			for e in snap.enemies:
				assert((int(e.flags) & CoopWorld.ENEMY_RETREAT) != 0 and (int(e.flags) & 2) == 0)
			var parts := host.build_handover_parts()
			assert(parts[0].data.phase.dawn_perk_delay > 0.0 and parts[0].data.enemies[0][22])
			var e = game.retreats.front()
			var distance: float = e.at.distance_to(e.exit_goal)
			var hp: float = game.hero_hp
			game.damage_enemy(e, 20000, true)
			for i in 8:
				game.step_retreats(STEP)
			assert(e.hp > 0.0 and game.kills == 0 and is_equal_approx(game.hero_hp, hp))
			assert(e.at.distance_to(e.exit_goal) < distance)
			var pay: int = game.gold
			game.start_day()
			assert(game.gold == pay and game.night == 4, "dawn is idempotent")
		game.tick(Director.PERK_BEAT + 0.02)
		assert(game.paused and not game.perk_choices.is_empty())
		game.pick_perk(game.perk_choices[0])
	# Finishing the early plan no longer skips or empties the night.
	game.clear_field()
	game.night = 2
	game.nights.force(PackedStringArray(["normal"]))
	game.start_night()
	game.phase_time = 12.0
	game.remaining = 0
	game.spawn_delay = 0.0
	game.step_phase(STEP)
	assert(game.phase == "night" and game.enemies.size() == 1, "reinforcement within time")
	game.clear_field()
	game.phase_time = Director.SPAWN_STOP
	game.remaining = 20
	game.spawn_delay = 0.0
	game.step_phase(STEP)
	assert(game.enemies.is_empty() and game.phase == "night", "no last-instant ambush")
	game.hero_hp = 0
	game.tick(STEP)
	assert(not game.active and game.night == 2, "a dead player does not win a wave")
	host.free()
	print("PASS wave director: first ten nights, groups and bosses, no-kill dawn, retreat, co-op wire, one payout, reinforcements: ", ", ".join(pacing))
	quit()
