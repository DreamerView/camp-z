extends SceneTree
# Performance guards (docs/PERFORMANCE_POLICY.md), headless:
#   * Quality: every level applies; auto steps down after long frames, comes back up after a long run of short ones,
#     and stops trying a level it had to leave twice; graphics never change the game's numbers;
#   * lifetime: several nights in a row leave no growing pile of nodes or objects (pools and drops are capped);
#   * CPU budget: the per-tick hot paths with a big wave stay within generous limits (a 3x regression fails).
#   godot --headless --path . -s build/check-perf.gd
const ENEMIES_90_MS := 15.0          # Game.step_enemies with 90 zombies (desktop ~2.5 ms)
const TARGET_SEARCH_MS := 20.0       # Game.nearest_target with all 90 in range and hidden (desktop ~5 ms)
const NODE_GROWTH := 450             # nodes over the day count after 4 nights (pools + drops; a leak keeps growing)
var game

func _initialize() -> void:
	run.call_deferred()

func fail(message: String) -> void:
	print("FAIL perf: " + message)
	quit(1)

func run() -> void:
	seed(5)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	var q: Quality = game.quality
	# --- quality levels and auto
	for level in Quality.LEVELS:
		q.choose(level)
		assert(q.level == level and q.choice == level)
		assert(is_equal_approx(root.scaling_3d_scale, float(Quality.PRESETS[level].scale) * q.density_cap), "3D scale of " + level)
		assert(game.world.sun.shadow_enabled == (int(Quality.PRESETS[level].shadows) > 0), "shadows of " + level)
		assert(is_equal_approx(CrowdAnimator.detail_distance, float(Quality.PRESETS[level].crowd_detail)))
	q.choose("auto")
	q.level = "high"
	q.apply()
	for i in int(Quality.WINDOW * Quality.SLOW_WINDOWS / 0.03) + 2:
		q.observe(0.03, true)                              # 33 ms frames: too slow
	assert(q.level == "medium", "auto steps down after slow windows (is %s)" % q.level)
	for i in 400:
		q.observe(0.03, false)                             # menus and pauses are not judged
	assert(q.level == "medium", "frames outside play are not judged")
	for i in int(Quality.RAISE_AFTER / 0.008) + int(Quality.WINDOW / 0.008) + 2:
		q.observe(0.008, true)                             # 8 ms frames for long enough: room to spare
	assert(q.level == "high", "auto comes back up (is %s)" % q.level)
	for i in int(Quality.WINDOW * Quality.SLOW_WINDOWS / 0.03) + 2:
		q.observe(0.03, true)
	assert(q.level == "medium" and q.ceiling == "medium", "left high twice: high is locked out (ceiling %s)" % q.ceiling)
	for i in int(Quality.RAISE_AFTER / 0.008) + int(Quality.WINDOW / 0.008) + 2:
		q.observe(0.008, true)
	assert(q.level == "medium", "no flip-flop above the ceiling")
	q.choose("medium")
	for i in 600:
		q.observe(0.05, true)
	assert(q.level == "medium", "a chosen level is never changed by auto")
	# graphics never touch the game's numbers
	menu.start()
	for i in 30:
		await process_frame
	var numbers := func() -> Array:
		return [game.hero_speed, game.hero_max_hp, float(game.Rules.WEAPONS[game.weapon].range), game.camp_max_hp, game.gold, game.night]
	var before: Array = numbers.call()
	for level in Quality.LEVELS:
		q.choose(level)
		assert(numbers.call() == before, "quality %s changed the game's numbers" % level)
	q.choose("auto")
	# --- lifetime over several nights
	game.invincible = 999999.0
	game.camp.fortify(99999.0)
	var day_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := Node.get_orphan_node_ids().size()
	var counts: Array[int] = []
	for night in 4:
		var night_before: int = game.night
		game.phase_time = 0.0
		for i in 60:
			await process_frame
		game.remaining = 50
		game.spawn_interval = 0.05
		game.auto_aim = true
		for i in 400:
			await process_frame
		game.remaining = 0
		game.bosses_left = 0                               # a tank would hold the night open
		game.mutants_left = 0
		for i in range(game.enemies.size() - 1, -1, -1):
			game.kill_enemy(i, game.enemies[i])
		game.phase_time = 0.0
		for i in 60 * 13:
			if not game.perk_choices.is_empty():
				game.pick_perk(game.perk_choices[0])     # dawn waits for a perk
			await process_frame
		assert(game.night > night_before and game.phase == "day", "the night ended and the next day began: night %d->%d %s remaining %d enemies %d paused %s bosses %d active %s" % [night_before, game.night, game.phase, game.remaining, game.enemies.size(), game.paused, game.bosses_left, game.active])
		counts.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	if counts.max() - day_nodes > NODE_GROWTH:
		return fail("nodes keep growing over nights: day %d, after nights %s" % [day_nodes, counts])
	if Node.get_orphan_node_ids().size() > orphans:
		return fail("orphan nodes grew: %d -> %d" % [orphans, Node.get_orphan_node_ids().size()])
	assert(game.effects.size() <= 90 and game.projectiles.size() <= game.Rules.MAX_PROJECTILES)
	# --- CPU budget of the hot paths
	game.remaining = 0
	for i in 90:
		game.spawn_enemy()
	for e in game.enemies:
		e.at = Vector2.from_angle(randf() * TAU) * randf_range(6.0, 16.0)
	game.set_physics_process(false)
	var keep: Array = []
	for e in game.enemies:
		keep.append(e.at)
	var t := Time.get_ticks_usec()
	for n in 30:
		for i in game.enemies.size():
			game.enemies[i].at = keep[i]
			game.enemies[i].attack = 9.0
		game.step_enemies(1.0 / 60.0)
	var enemies_ms := (Time.get_ticks_usec() - t) / 30000.0
	t = Time.get_ticks_usec()
	for n in 10:
		game.nearest_target(game.hero_at, 40.0, null, 0.15)
	var search_ms := (Time.get_ticks_usec() - t) / 10000.0
	if enemies_ms > ENEMIES_90_MS:
		return fail("step_enemies with 90 zombies took %.1f ms (limit %.1f)" % [enemies_ms, ENEMIES_90_MS])
	if search_ms > TARGET_SEARCH_MS:
		return fail("nearest_target over 90 zombies took %.1f ms (limit %.1f)" % [search_ms, TARGET_SEARCH_MS])
	print("PASS perf: quality levels, auto down / up / lock, graphics leave the game's numbers alone, nodes after 4 nights %s (day %d), orphans steady, step_enemies(90) %.1f ms, nearest_target(90) %.1f ms" % [counts, day_nodes, enemies_ms, search_ms])
	quit()
