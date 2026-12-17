extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	seed(2026)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.run_seed = 20260616
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	assert(game.camp.fence_segments.has("gate"))
	game.start_night()
	assert(game.group_assault.is_empty() and game.group_number == 0, "tutorial keeps old behaviour")
	game.step_phase(0.66)
	assert(game.enemies[0].assault_segment.is_empty())
	game.clear_field()
	game.nights.end()
	game.night = 2
	game.phase = "day"
	game.nights.force(PackedStringArray(["normal"]))
	game.start_night()
	assert(game.group_assault == "gate" and game.group_number == 0)
	var gate_side: int = game.group_edge
	var gate_before := float(game.camp.fence_segments.gate.hp)
	var before: Dictionary = game.camp.fence_segment_hp()
	game.invincible = 100.0 # This fixture observes both siege lanes, not idle hero survival after a breach.
	var flank_seen := ""
	var gate_info := false
	for i in range(890):
		if game.phase != "night" or not game.active:
			break
		game.tick(0.05)
		if game.group_number == 0 and game.group_alerted:
			gate_info = true
			assert(not game.enemies.is_empty() and game.enemies[-1].assault_segment == "gate")
		if game.group_number == 1:
			flank_seen = game.group_assault
			assert(not flank_seen.is_empty() and flank_seen != "gate" and game.group_edge != gate_side)
	assert(gate_info and not flank_seen.is_empty())
	assert(float(game.camp.fence_segments.gate.hp) < gate_before, "normal enemies reach and hurt the gate")
	assert(float(game.camp.fence_segments[flank_seen].hp) < float(before[flank_seen]), "next group damages its own side")
	assert(game.phase == "day" and game.night == 3 and game.kills == 0)
	assert(int(game.economy.totals.get("dawn", 0)) == 64, "same baseline dawn payout")
	game.clear_field()
	if game.dawn_perk_delay > 0.0:
		game.tick(game.dawn_perk_delay + 0.01)
	if not game.perk_choices.is_empty():
		game.pick_perk(game.perk_choices[0])
	game.night = 5
	game.nights.force(PackedStringArray(["siege"]))
	game.start_night()
	assert(game.spawn_sides.size() == 2)
	for i in 5:
		assert(game.spawn_sides.has(game.group_edge))
		if not game.group_assault.is_empty():
			assert(game.perimeter_side(game.camp.fence_segments[game.group_assault].center) == game.group_edge)
		game.start_group()
	var host := CoopWorld.new()
	host.game = game
	game.spawn_enemy()
	var state := host.build_handover_parts()
	assert(state[0].data.phase.group_assault == game.group_assault)
	assert(state[0].data.enemies[0][26] == game.group_assault)
	host.free()
	print("PASS perimeter: tutorial unchanged, gate and flank take real damage, night payout unchanged, siege boundaries, host handover")
	quit()
