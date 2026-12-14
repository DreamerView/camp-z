extends SceneTree
# Dynamic nights: catalog, weighted roll, gating, combos, conflicts, anti-repeat, seed determinism, forcing,
# no reroll, state round trip; then every night kind in the game (spawns, AI focus, light, rewards) and the
# clean-up at dawn, on death and on a new run.

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	seed(12345)
	var catalog := NightCatalog.get_shared()
	check_catalog(catalog)
	check_selection(catalog)
	check_manager(catalog)
	await check_game(catalog)
	print("PASS nights: 8 kinds and weights, weighted roll, night 1 plain, gating, combos by night, conflicts, anti-repeat, seed, disable, force, no reroll, state, every kind in game, rewards, clean-up")
	quit()

func check_catalog(catalog: NightCatalog) -> void:
	var weights := {"normal": 30, "blood": 15, "fog": 15, "wild": 10, "black": 10, "siege": 10, "mutant": 7, "golden": 3}
	assert(catalog.ids() == PackedStringArray(weights.keys()), str(catalog.ids()))
	for id in weights:
		var d := catalog.find(id)
		assert(d.weight == weights[id] and d.title != "" and d.subtitle != "" and d.icon != "" and d.short != "", id)
	assert(not catalog.find("normal").combinable)
	assert(catalog.find("wild").conflicts.has("siege") and catalog.find("black").conflicts.has("mutant"))

func check_selection(catalog: NightCatalog) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# the weights: one pick from everything, no history
	var pool := NightSelector.available(catalog, 30)
	assert(pool.size() == 8)
	var counts := {}
	var picks := 40000
	for i in picks:
		var d := NightSelector.weighted(pool, rng, [], catalog.repeat_penalty)
		counts[d.id] = int(counts.get(d.id, 0)) + 1
	for d in pool:
		var share := float(counts.get(d.id, 0)) / picks
		assert(absf(share - d.weight / 100.0) < 0.012, "%s %.3f" % [d.id, share])
	# night 1 plain, gating by night number, kinds per night, conflicts, difficulty budget
	var seen_two := false
	var seen_three := false
	for night in range(1, 41):
		for s in 60:
			rng.seed = night * 1000 + s
			var kinds := NightSelector.pick(catalog, night, [], rng)
			assert(not kinds.is_empty())
			if night == 1:
				assert(kinds == PackedStringArray(["normal"]))
			for id in kinds:
				assert(night >= catalog.find(id).min_night, "%s on night %d" % [id, night])
			var limit := 1 if night <= 10 else (2 if night <= 20 else 3)
			assert(kinds.size() <= limit, "%d kinds on night %d" % [kinds.size(), night])
			if kinds.size() > 1:
				assert(not kinds.has("normal"))
				assert(not (kinds.has("wild") and kinds.has("siege")) and not (kinds.has("black") and kinds.has("mutant")), str(kinds))
				var load := 0.0
				for id in kinds:
					load += catalog.find(id).difficulty
				assert(load <= catalog.difficulty_base + catalog.difficulty_per_night * night + 0.001)
			seen_two = seen_two or kinds.size() == 2
			seen_three = seen_three or kinds.size() == 3
	assert(seen_two and seen_three, "combos happen late")
	# a disabled kind never comes
	var trimmed := catalog.duplicate(true) as NightCatalog
	trimmed.find("blood").enabled = false
	for s in 400:
		rng.seed = s
		assert(not NightSelector.pick(trimmed, 25, [], rng).has("blood"))
	# combined values: multipliers multiply, limits hold, rewards grow with the combo
	var defs: Array[NightDefinition] = [catalog.find("blood"), catalog.find("siege"), catalog.find("golden")]
	var v := NightContext.combine(defs, catalog.limits)
	assert(is_equal_approx(v.spawn_count, minf(1.6, 1.2 * 1.15 * 1.1)) and is_equal_approx(v.camp_focus, 3.0))
	assert(v.spawn_sides == 2 and is_equal_approx(v.golden_share, 0.1) and v.spawn_interval >= 0.55)
	assert(NightContext.reward_multiplier(3, 1.8) > NightContext.reward_multiplier(1, 1.0))
	assert(NightContext.mutant_hp(900, 15, 3, 3) > NightContext.mutant_hp(900, 5, 1, 1))

func check_manager(catalog: NightCatalog) -> void:
	# anti-repeat and determinism over long runs
	for run in [11, 222, 3333]:
		var a := NightManager.new(catalog)
		var b := NightManager.new(catalog)
		a.new_run(run)
		b.new_run(run)
		for night in range(1, 121):
			var ka := a.begin(night).ids
			assert(a.begin(night) == a.context, "no reroll while the night is on")
			var kb := b.begin(night).ids
			assert(ka == kb, "same seed, same night")
			a.end()
			b.end()
		for i in range(2, a.history.size()):
			for id in a.history[i]:
				assert(not (a.history[i - 1].has(id) and a.history[i - 2].has(id)), "%s three nights running" % id)
	# forcing, state round trip
	var m := NightManager.new(catalog)
	m.new_run(5)
	m.force(PackedStringArray(["fog", "golden"]))
	var c := m.begin(9)
	assert(c.ids == PackedStringArray(["fog", "golden"]) and c.value("fog_end") == 15.0 and c.reward > 1.2)
	var copy := NightManager.new(catalog)
	copy.apply_state(m.state())
	assert(copy.context != null and copy.context.ids == c.ids and copy.context.seed_value == c.seed_value)
	assert(copy.context.values.tint is Color and is_equal_approx(copy.context.reward, c.reward))
	assert(copy.history.size() == 1 and copy.run_seed == 5)
	var round := NightContext.from_dict(JSON.parse_string(JSON.stringify(c.to_dict())))
	assert(round.ids == c.ids and is_equal_approx(float(round.values.loot_amount), float(c.values.loot_amount)))
	m.end()
	assert(not m.active())
	m.clear_force()

func base_wave(night: int) -> int:
	return mini(Rules.MAX_ENEMIES, floori(8 + night * 5 + pow(night, 1.25) * 2.2))

func night_of(game, night: int, kinds: Array) -> NightContext:
	if game.phase == "night":
		game.start_day()
		if not game.perk_choices.is_empty(): game.pick_perk(game.perk_choices[0])
	game.clear_field()
	game.night = night
	game.phase = "day"
	game.nights.force(PackedStringArray(kinds))
	game.start_night()
	return game.nights.context

func check_game(catalog: NightCatalog) -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.run_seed = 4242
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	assert(game.nights.run_seed == 4242 and not game.nights.active())
	# night 1: the plain night, the wave as before
	game.start_night()
	assert(game.nights.context.ids == PackedStringArray(["normal"]) and game.remaining == base_wave(1))
	var rolled = game.nights.context
	game.start_night()
	assert(game.nights.context == rolled, "pressing start again changes nothing")
	assert(game.ui.night_view.banner.visible and game.ui.night_view.chips.get_child_count() == 0)

	# blood: bigger, faster, quicker to strike, after the hero
	var c := night_of(game, 6, ["blood"])
	assert(game.remaining == roundi(base_wave(6) * 1.2))
	assert(is_equal_approx(game.spawn_interval, maxf(0.2, maxf(0.24, 1.18 - 6 * 0.085) * 0.8)))
	await process_frame
	assert(game.ui.night_view.chips.get_child_count() == 1 and game.ui.night_view.banner_title.text == "КРОВАВАЯ НОЧЬ")
	game.spawn_enemy("zombie")
	var z = game.enemies[-1]
	var plain_speed := (float(Rules.ENEMIES.zombie.speed) + 5 * float(Rules.ENEMIES.zombie.speed_step)) * (1 + minf(0.28, 5 * 0.018)) / 40.0
	assert(is_equal_approx(z.speed, plain_speed * 1.25))
	z.attack = 0
	game.start_enemy_strike(z, "hero")
	assert(is_equal_approx(z.attack, float(Rules.ENEMIES.zombie.attack) / 1.3))
	game.hero_at = Vector2(9, 0)
	assert(game.enemy_target(Vector2(12, 0)) == game.hero_at)
	# the light goes red as night falls and comes back at dawn
	for i in 60:
		game.world.light_for_night(true, 0.2)
	assert(game.world.environment.ambient_light_color.r > game.world.environment.ambient_light_color.b, "red night")

	# fog: the fog closes in and the camera draws less
	night_of(game, 6, ["fog"])
	for i in 60:
		game.world.light_for_night(true, 0.2)
	assert(game.world.environment.fog_depth_end < 20.0 and game.world.camera.far < 40.0)

	# black: the fire goes out, the headlamp is brighter
	night_of(game, 6, ["black"])
	for i in 60:
		game.world.light_for_night(true, 0.2)
	assert(game.world.fire.light_energy < 0.2 and game.world.headlamp.light_energy > 2.3)

	# wild: dog packs from the same spot
	night_of(game, 6, ["wild"])
	var dogs := 0
	for i in 40:
		game.spawn_enemy()
		game.remaining -= 1
		if Rules.DOGS.has(game.enemies[-1].kind):
			dogs += 1
	assert(dogs >= 18, "mostly dogs: %d" % dogs)

	# siege: two sides only, the camp is the target
	night_of(game, 6, ["siege"])
	assert(game.spawn_sides.size() == 2)
	game.hero_at = Rules.CAMP_AT + Vector2(16, 6)
	assert(game.enemy_target(Rules.CAMP_AT + Vector2(24, 0)) != game.hero_at, "goes for the camp, not the hero")
	game.night_mods = NightContext.neutral()
	assert(game.enemy_target(Rules.CAMP_AT + Vector2(24, 0)) == game.hero_at, "on a plain night the hero is nearer")
	game.night_mods = game.nights.context.values
	var bounds: Vector2 = game.Rules.WAVE_BOUNDS - Vector2(0.6, 0.6)
	for i in 30:
		game.spawn_enemy("zombie")
		var at: Vector2 = game.enemies[-1].at - game.Rules.CAMP_AT
		var edges := [absf(at.x - bounds.x), absf(at.x + bounds.x), absf(at.y - bounds.y), absf(at.y + bounds.y)]
		assert(game.spawn_sides.any(func(side): return edges[side] < 1.2), "siege spawn stays on an allowed side")

	# mutant: one big glowing boss in the wave, and the night only ends once it is down
	night_of(game, 8, ["mutant"])
	assert(game.mutants_left == 1)
	game.remaining = game.mutant_at
	game.spawn_delay = 99.0
	game.step_phase(0.01)
	var mutant = game.enemies[-1]
	assert(mutant.kind == "mutant" and game.mutants_left == 0 and mutant.node.scale.x > 1.2)
	assert(mutant.max_hp == roundf(NightContext.mutant_hp(900, 8, game.camp.of("hq").level, game.weapons.size())))
	assert(mutant.anim != null and mutant.anim.has_role("jump_attack"))
	var meshes: Array = mutant.node.find_children("*", "MeshInstance3D", true, false)
	assert(meshes.any(func(m): return m.material_overlay != null), "glows")
	game.ui.refresh()
	assert(game.ui.night_view.boss_panel.visible)

	# golden: glowing zombies, more and bigger coins, a bigger dawn bonus
	c = night_of(game, 6, ["golden"])
	var golden_count := 0
	for i in 200:
		game.spawn_enemy()
		if game.enemies[-1].golden:
			golden_count += 1
	assert(golden_count > 6 and golden_count < 45, "about one in ten: %d" % golden_count)
	game.clear_field()
	game.spawn_enemy("zombie")
	var rich = game.enemies[-1]
	rich.golden = true
	var score_before: int = game.score
	var coins_before: int = game.coins_paid
	var gold_paid: int = game.gold
	game.kill_enemy(game.enemies.size() - 1, rich)
	assert(game.score - score_before == roundi(int(Rules.ENEMIES.zombie.score) * 1.5 * c.reward * 3.0))
	var rolls: int = game.coins_paid - coins_before
	var coins: int = game.gold - gold_paid
	assert(rolls >= 2 and coins >= rolls * 2, "more coins: %d in %d" % [coins, rolls])
	game.clear_field()
	var gold_before: int = game.gold
	game.remaining = 0
	game.bosses_left = 0
	game.phase_time = 0
	game.step_phase(0.01)
	assert(game.phase == "day" and game.gold - gold_before == roundi((game.economy.config.dawn_base + mini(game.economy.config.dawn_night_cap, 6 * game.economy.config.dawn_per_night)) * 2.0 * c.reward))
	game.pick_perk(game.perk_choices[0])
	# dawn: everything off
	assert(not game.nights.active() and is_equal_approx(game.night_mods.spawn_count, 1.0))
	assert(not game.ui.night_view.banner.visible and game.ui.night_view.boss_panel.visible == false)
	await process_frame
	assert(game.ui.night_view.chips.get_child_count() == 0)
	for i in 80:
		game.world.light_for_night(false, 0.2)
	assert(is_equal_approx(game.world.camera.far, 76.0) and game.world.mood.fire == 1.0, "dawn: far stops past the fog wall, not at FAR (ADR-0029)")

	# a combo: everything at once within the limits, paid more
	c = night_of(game, 25, ["blood", "fog", "golden"])
	assert(c.reward > 1.5 and game.remaining == mini(Rules.MAX_WAVE, roundi(base_wave(25) * minf(1.6, 1.2 * 1.1))))
	await process_frame
	assert(game.ui.night_view.chips.get_child_count() == 3)

	# death: the night ends; a new run starts clean with a new history
	game.finish()
	assert(not game.nights.active())
	game.nights.clear_force()
	game.run_seed = 0
	game.start_game()
	assert(game.nights.history.is_empty() and game.night == 1 and game.mutants_left == 0)
	assert(game.night_mods.hero_focus == 1.0 and game.spawn_sides.size() == 4)
	game.start_night()
	assert(game.nights.context.ids == PackedStringArray(["normal"]))
	game.queue_free()
	await process_frame
