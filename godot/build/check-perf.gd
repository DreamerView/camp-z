extends SceneTree
# Performance guards (docs/PERFORMANCE_POLICY.md), headless:
#   * Quality: every level applies; auto steps down after long frames, comes back up after a long run of short ones,
#     and stops trying a level it had to leave twice; graphics never change the game's numbers;
#   * lifetime: several nights in a row leave no growing pile of nodes or objects (pools and drops are capped);
#   * CPU budget: the per-tick hot paths with a big wave stay within generous limits (a 3x regression fails).
#   godot --headless --path . -s build/check-perf.gd
const ENEMIES_90_MS := 15.0          # Game.step_enemies with 90 zombies (desktop ~2.5 ms)
const TARGET_SEARCH_MS := 20.0       # Game.nearest_target with all 90 in range and hidden (desktop ~5 ms)
const NODE_DRIFT := 60               # nodes outside the pools, night to night (loot and HUD rows come and go)
const NODE_GROWTH := 450             # nodes over the day count after 4 nights (pools + drops; a leak keeps growing)
var game

static func LEVELS_BELOW(level: String, than: String) -> bool:
	return Quality.LEVELS.find(level) < Quality.LEVELS.find(than)

func _initialize() -> void:
	run.call_deferred()

## Nodes under `node`, itself included.
func subtree(node: Node) -> int:
	var count := 1
	for child in node.get_children():
		count += subtree(child)
	return count

## Nodes parked in the game's pools (hidden enemy bodies, up to ENEMY_POOL_CAP a kind, more kinds as the nights
## go on; tracers; impact effects) and the bodies of the last dead on their way there: kept on purpose and
## reused, so they are told apart from what a leak would add.
func pooled_nodes(game) -> int:
	var count := 0
	for kind in game.enemy_pool:
		for body in game.enemy_pool[kind]:
			if is_instance_valid(body):
				count += subtree(body)
	# The loading reserve holds hidden bodies outside field until their first use.
	for bucket in game.enemy_reserve.values():
		for body in bucket:
			if is_instance_valid(body) and not body.visible:
				count += subtree(body)
	for body in game.corpses:                          # the night's last dead: back to the pool in seconds
		if is_instance_valid(body.node):
			count += subtree(body.node)
	for pool in [game.tracer_pool, game.effect_pool]:
		for node in pool:
			if is_instance_valid(node):
				count += subtree(node)
	return count

## Node counts by the name of their parent (numbers stripped), for telling what grows.
func census(node: Node, into: Dictionary) -> void:
	for child in node.get_children():
		var key := "%s/%s" % [node.name.rstrip("0123456789@"), child.get_class()]
		into[key] = int(into.get(key, 0)) + 1
		census(child, into)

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
	# where the scaled pass is the slow path (Chrome over ANGLE Direct3D) every level renders at full size
	q.scaling_allowed = false
	for level in Quality.LEVELS:
		q.choose(level)
		assert(is_equal_approx(root.scaling_3d_scale, 1.0), "no 3D scaling of %s where it stalls the GPU process" % level)
		assert(game.world.sun.shadow_enabled == (int(Quality.PRESETS[level].shadows) > 0), "shadows still differ at " + level)
	q.scaling_allowed = true
	# a night fight holds the sun's shadow switch back to its end (switching compiles every material's other variant)
	q.choose("high")
	q.set_fight(true)
	q.choose("low")
	assert(game.world.sun.shadow_enabled and q.shadows_pending, "the shadow switch waits for the fight's end")
	assert(is_equal_approx(CrowdAnimator.detail_distance, float(Quality.PRESETS.low.crowd_detail)), "the rest of the level applies at once")
	q.set_fight(false)
	assert(not game.world.sun.shadow_enabled and not q.shadows_pending, "the shadow switch is made at the fight's end")
	q.hold_live_shadows = true
	q.choose("high")
	q.set_fight(true)
	q.set_fight(false)
	assert(not game.world.sun.shadow_enabled and q.shadows_pending, "browser match holds its sun variant across dawn")
	assert(is_equal_approx(CrowdAnimator.detail_distance, float(Quality.PRESETS.high.crowd_detail)), "the other quality controls still apply")
	q.hold_live_shadows = false
	assert(not game.world.sun.shadow_enabled, "leaving a run does not switch sun shaders on the result frame")
	q.choose("high")
	assert(game.world.sun.shadow_enabled and not q.shadows_pending, "explicit choice outside a run can select a new profile")
	# night lights, fire cards and grass density follow the level (graphics only), at once, in a fight too
	var w = game.world
	assert(not w.decor_batches.is_empty(), "grass, flowers and brush batches are known")
	var full := 0
	for mesh: MultiMesh in w.decor_batches:
		full += mesh.instance_count
	for level in Quality.LEVELS:
		q.set_fight(level == "low")
		q.choose(level)
		var preset: Dictionary = Quality.PRESETS[level]
		assert(w.lamp_limit == int(preset.night_lamps) and w.lantern_allowed == bool(preset.lantern), "night lights of " + level)
		assert(w.flames.amount == maxi(1, roundi(12 * float(preset.fire_particles))) and w.embers.amount == maxi(1, roundi(18 * float(preset.fire_particles))), "fire cards of " + level)
		var shown := 0
		for mesh: MultiMesh in w.decor_batches:
			shown += mesh.instance_count if mesh.visible_instance_count < 0 else mesh.visible_instance_count
		assert(absf(float(shown) / full - float(preset.decor_density)) < 0.02, "grass density of %s: %d of %d" % [level, shown, full])
	q.set_fight(false)
	# a lamp over the level's limit stays dark at night
	var lamps: Array[OmniLight3D] = [OmniLight3D.new(), OmniLight3D.new(), OmniLight3D.new()]
	for lamp in lamps:
		w.add_child(lamp)
	q.choose("low")
	w.set_electric(lamps)
	w.light_for_night(true, 10.0)
	assert(lamps[0].visible and not lamps[1].visible and not lamps[2].visible, "low lights one lamp")
	var empty: Array[OmniLight3D] = []
	w.set_electric(empty)
	for lamp in lamps:
		lamp.free()
	w.light_for_night(false, 10.0)
	# night shortens the sun's shadow reach (ADR-0029): invisible in fog and dark, but casters still cost a pass
	q.choose("medium")
	var base_shadow: float = w.sun.directional_shadow_max_distance
	w.light_for_night(true, 10.0)
	assert(is_equal_approx(w.sun.directional_shadow_max_distance, base_shadow * 0.55), "night shadow reach")
	w.light_for_night(false, 10.0)
	assert(is_equal_approx(w.sun.directional_shadow_max_distance, base_shadow), "dawn shadow reach restored")
	# simulation steps: one a frame from 20 FPS up, equal steps below, never more than MAX_STEP long
	assert(game.sim_steps(1.0 / 60.0) == 1 and game.sim_steps(1.0 / 30.0) == 1 and game.sim_steps(0.034) == 1 and game.sim_steps(0.05) == 1, "one step a frame from 20 FPS up")
	assert(game.sim_steps(0.051) == 2 and game.sim_steps(0.1) == 2 and game.sim_steps(0.5) == 2, "a long frame: two equal steps, the rest is slowed down")
	q.choose("auto")
	q.level = "high"
	q.reset_window()
	q.apply()
	var feed := func(ms: float, seconds: float, playing := true) -> void:
		for i in int(seconds * 1000.0 / ms) + 1:
			q.observe(ms / 1000.0, playing)
	var settle := Quality.SETTLE + 0.1
	feed.call(30.0, settle + Quality.WINDOW * Quality.SLOW_WINDOWS + 0.2)   # 33 ms frames: 60 FPS missed
	assert(q.level == "medium", "auto steps down after slow windows (is %s)" % q.level)
	feed.call(30.0, 20.0, false)                          # menus and pauses are not judged
	assert(q.level == "medium", "frames outside play are not judged")
	feed.call(16.7, settle + Quality.RAISE_AFTER + Quality.WINDOW * 2.0)   # vsync-locked 60 Hz: keeps up
	assert(q.level == "high", "auto comes back up on a 60 Hz screen (is %s)" % q.level)
	feed.call(30.0, settle + Quality.WINDOW * Quality.SLOW_WINDOWS + 0.2)  # fails right after the raise
	assert(q.level == "medium" and q.ceiling == "medium", "a failed raise locks high out at once (ceiling %s)" % q.ceiling)
	assert(q.reported == "medium", "the locked level is reported for the next session")
	feed.call(16.7, settle + Quality.RAISE_AFTER * 2.0)
	assert(q.level == "medium", "no flip-flop above the ceiling")
	# P95, not the average: one long frame in eight (avg ~19 ms, P95 50 ms) is a stutter
	q.choose("auto"); q.level = "high"; q.reset_window(); q.apply()
	for i in int((settle + Quality.WINDOW * Quality.SLOW_WINDOWS + 0.5) * 60):
		q.observe((50.0 if i % 8 == 0 else 14.0) / 1000.0, true)
	assert(LEVELS_BELOW(q.level, "high"), "stutter with a fine average steps down (is %s)" % q.level)
	# low only has to hold 30 FPS: 30 ms frames stay at low, 45 ms frames go to minimal
	q.choose("auto"); q.level = "low"; q.reset_window(); q.apply()
	feed.call(30.0, settle + Quality.WINDOW * 6.0)
	assert(q.level == "low", "30 FPS is enough at low (is %s)" % q.level)
	feed.call(45.0, Quality.WINDOW * Quality.SLOW_WINDOWS + 0.3)
	assert(q.level == "minimal", "under 30 FPS at low: minimal (is %s)" % q.level)
	# a very slow window steps down at once
	q.choose("auto"); q.level = "high"; q.reset_window(); q.apply()
	feed.call(70.0, settle + Quality.WINDOW + 0.2)
	assert(q.level == "medium", "one very slow window steps down at once (is %s)" % q.level)
	# start level by the device
	assert(Quality.device_level("NVIDIA GeForce RTX 3050 Laptop GPU", 16, 16.0) == "high")
	assert(Quality.device_level("ANGLE (Intel, Intel(R) UHD Graphics 620 Direct3D11 vs_5_0 ps_5_0, D3D11)", 8, 8.0) == "medium")
	assert(Quality.device_level("ANGLE (Intel, Intel(R) Arc(TM) A770 Graphics Direct3D11)", 16, 16.0) == "high")
	assert(Quality.device_level("AMD Radeon(TM) Graphics", 4, 8.0) == "low")
	assert(Quality.device_level("Google SwiftShader", 8, 8.0) == "minimal")
	assert(Quality.device_level("", 4, 0.0) == "medium" and Quality.device_level("", 0, 0.0) == "high")
	q.choose("medium")
	for i in 600:
		q.observe(0.05, true)
	assert(q.level == "medium", "a chosen level is never changed by auto")
	# graphics never touch the game's numbers
	menu.settings.set_value("story", menu.hero_id() + "_intro", true)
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
	var outside_pools: Array[int] = []
	var censuses := []
	for night in 4:
		var night_before: int = game.night
		for i in 600:                                      # until dusk, on condition, not a fixed frame count
			if game.phase == "night":
				break
			if not game.perk_choices.is_empty():
				game.pick_perk(game.perk_choices[0])
			game.phase_time = 0.0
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
		# Until the next day, on condition: the night ends on game time (delta-driven) and dying bodies leave the
		# list over their clips, so a fixed frame count was flaky on a slow or busy machine.
		for i in 60 * 40:
			if game.night > night_before and game.phase == "day":
				break
			if not game.perk_choices.is_empty():
				game.pick_perk(game.perk_choices[0])     # dawn waits for a perk
			if game.phase == "night":
				game.remaining = 0                     # nothing may hold the night open meanwhile
				game.bosses_left = 0
				game.mutants_left = 0
				game.phase_time = 0.0                  # every phase sets its own time; keep the night's at its end
			await process_frame
		assert(game.night > night_before and game.phase == "day", "the night ended and the next day began: night %d->%d %s remaining %d enemies %d paused %s bosses %d active %s" % [night_before, game.night, game.phase, game.remaining, game.enemies.size(), game.paused, game.bosses_left, game.active])
		counts.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		outside_pools.append(counts[-1] - pooled_nodes(game))
		var now := {}
		census(root, now)
		censuses.append(now)
	if counts.max() - day_nodes > NODE_GROWTH:
		return fail("nodes keep growing over nights: day %d, after nights %s" % [day_nodes, counts])
	print("perf: nodes after nights %s, outside the pools %s (day %d)" % [counts, outside_pools, day_nodes])
	if outside_pools.max() - outside_pools.min() > NODE_DRIFT:
		var grew := []
		for key in censuses[-1]:
			var change := int(censuses[-1][key]) - int(censuses[0].get(key, 0))
			if change != 0:
				grew.append("%s %+d" % [key, change])
		return fail("nodes outside the pools drift over nights: %s; %s" % [outside_pools, ", ".join(grew)])
	if Node.get_orphan_node_ids().size() > orphans:
		return fail("orphan nodes grew: %d -> %d" % [orphans, Node.get_orphan_node_ids().size()])
	assert(game.effects.size() <= 90 and game.projectiles.size() <= game.Rules.MAX_PROJECTILES)
	# --- CPU budget of the hot paths
	game.remaining = 0
	for i in 90:
		game.spawn_enemy()
	for e in game.enemies:
		e.at = game.Rules.CAMP_AT + Vector2.from_angle(randf() * TAU) * randf_range(6.0, 16.0)   # round the camp, inside the world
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
	# --- enemy bodies come back from the pool: the same node, shown, alive, no second animator
	game.clear_field()
	game.spawn_enemy("zombie")
	var first = game.enemies[-1]
	var body: Node3D = first.node
	game.kill_enemy(game.enemies.size() - 1, first)
	for corpse in game.corpses:
		corpse.life = 0.0
	game.step_enemies(1.0 / 60.0)
	if not (game.enemy_pool.get("zombie", []) as Array).has(body) or body.visible:
		return fail("a dead zombie's body is not back in the pool, hidden")
	game.spawn_enemy("zombie")
	var again = game.enemies[-1]
	if again.node != body or not body.visible or again.anim == null or again.anim.dead or again.bar == null:
		return fail("a pooled body does not walk in again as a live zombie")
	if body.find_children("*", "CrowdAnimator", true, false).size() != 1 or body.find_children("*", "AnimationPlayer", true, false).size() != 1:
		return fail("a pooled body got a second animator")
	print("PASS perf: quality levels, auto down / up / lock, graphics leave the game's numbers alone, nodes after 4 nights %s (day %d), outside the pools %s, orphans steady, shadow switch after the fight, night lights / fire cards / grass by level, one step a frame from 20 FPS, enemy pool, step_enemies(90) %.1f ms, nearest_target(90) %.1f ms" % [counts, day_nodes, outside_pools, enemies_ms, search_ms])
	quit()
