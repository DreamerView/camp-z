extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const TRACE = preload("res://scripts/perf/perf_overlay.gd").RunTrace

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	game.profile_path = "user://cz-opt-in-qa-fixture.cfg"
	root.add_child(game)
	game.set_physics_process(false)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	if not OS.get_cmdline_user_args().has("--qa"):
		assert(game.qa_trace == null, "normal runs must not allocate event buffers")
		print("PASS default run trace disabled")
		quit()
		return
	assert(game.qa_trace is TRACE)
	var trace: TRACE = game.qa_trace
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	game.gold = 0
	game.buy_ammo("shotgun")
	assert(not trace.counts.has(&"purchase"), "blocked purchase is not measured")
	game.gold = 1000
	game.equip("shotgun")
	assert(game.weapons.has("shotgun") and trace.counts.get(&"purchase") == 1)
	game.start_night()
	assert(trace.counts.get(&"night_start") == 1)
	var tank = game.spawn_enemy("tank")
	assert(trace.counts.get(&"boss_spawn") == 1)
	game.kill_enemy(game.enemies.find(tank), tank)
	assert(trace.counts.get(&"boss_defeat") == 1)
	game.camp.damage_fence_segment("gate", 99999.0)
	assert(trace.counts.get(&"breach") == 1)
	assert(game.repair_fence_segment("gate") and trace.counts.get(&"repair_segment") == 1)
	game.start_day()
	assert(trace.latest_dawn == 1 and trace.counts.get(&"dawn") == 1)
	assert(not game.perk_choices.is_empty())
	game.pick_perk(game.perk_choices[0])
	assert(trace.counts.get(&"perk") == 1)
	var previous := trace.events.size()
	for i in 300:
		trace.record(&"test", game.night)
	assert(trace.events.size() == TRACE.EVENT_LIMIT and trace.dropped == previous + 300 - TRACE.EVENT_LIMIT)
	assert(trace.counts.get(&"test") == 300, "totals survive a full event buffer")
	game.qa_finish(&"fixture_exit")
	assert(game.qa_trace == null)
	game.qa_finish(&"fixture_duplicate")
	print("PASS opt-in trace real night, boss, breach, repair, purchase, dawn, perk, cap and single export")
	quit()
