extends SceneTree

const Rules = preload("res://scripts/rules.gd")
var output := ""

func _initialize() -> void:
	if not OS.get_cmdline_user_args().is_empty():
		output = OS.get_cmdline_user_args()[0]
	verify.call_deferred()

func expect(value: bool, description: String) -> void:
	if not value:
		printerr("FAIL defense: " + description)
		quit(1)
		assert(value, description)

func fresh() -> Node:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.tutorial = null
	game.nights.force(PackedStringArray(["normal"]))
	game.start_night()
	return game

func hit_three(game: Node, place: Vector2, player: bool) -> void:
	for i in 3:
		var enemy = game.spawn_enemy(Rules.COMMON_ZOMBIES[0], place)
		game.damage_enemy(enemy, 1000, player)

func on_flank(game: Node, side: int) -> Vector2:
	var plate: Rect2 = game.camp_plate()
	var directions := [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]
	return plate.get_center() + directions[side] * (plate.size[side / 2] * 0.5 + 4.0)

func check_dawn(game: Node, earns_defense: bool, expected_reason := "") -> void:
	game.start_day()
	var basic: int = int(game.economy.totals.get("dawn", 0))
	var paid: int = int(game.economy.totals.get("defense", 0))
	expect(game.night == 2 and int(game.counters.get("nights", 0)) == 1, "survival record remains independent")
	expect(basic > 0 and not game.perk_choices.is_empty(), "standard dawn reward and perk retained")
	expect(paid == (clampi(roundi(basic * 0.30), 0, 45) if earns_defense else 0), "single bounded defense reward")
	expect(game.defense_progress_text().is_empty(), "the persistent goal hides in daytime")
	if earns_defense:
		expect(game.dawn_defense_reason.is_empty(), "success has no failure string")
	else:
		expect(not expected_reason.is_empty() and game.dawn_defense_reason.contains(expected_reason),
			"dawn retained the correct reason through reset_nights")
		expect(game.ui.signal_subtitle.text.contains(expected_reason), "reason displayed in the dawn banner")
	expect(game.defense_kills == PackedInt32Array([0,0,0,0]) and game.defense_intact == 0, "the next night starts fresh")
	var balance: int = game.economy.money
	game.start_day()
	expect(game.economy.money == balance, "duplicate day transition cannot pay twice")

func verify() -> void:
	seed(179)
	var game := fresh()
	var east := on_flank(game, 0)
	game.hero_at = east
	expect(game.defense_progress_text().contains("Восток 0/3"), "zero goal favors the nearby intact flank")
	var first = game.spawn_enemy(Rules.COMMON_ZOMBIES[0], east)
	game.damage_enemy(first, 1000, true)
	expect(game.defense_progress_text().contains("Восток 1/3"), "credited kill updates the displayed goal")
	hit_three(game, east, true)
	expect(game.defense_progress_text().contains("Восток 3/3"), "the achieved count remains capped")
	hit_three(game, on_flank(game, 1), true)
	expect(game.defense_kills[0] == 3 and game.defense_kills[1] == 3, "actual credited kills accrue on each defended side")
	expect(game.defense_bonus(10000) == 45, "night bonus has an upper bound")
	var host := CoopWorld.new()
	host.game = game
	var parts := host.build_handover_parts()
	expect(parts[0].data.phase.defense_intact == game.defense_intact and parts[0].data.phase.defense_kills == [3,3,0,0], "graceful handover carries defense progress")
	host.free()
	check_dawn(game, true)
	if not output.is_empty():
		game.pick_perk(game.perk_choices[0])
		for i in 4:
			await RenderingServer.frame_post_draw
		expect(root.get_texture().get_image().save_png(output) == OK, "genuine defense reward screenshot saved")
	game.free()

	game = fresh()
	east = on_flank(game, 0)
	hit_three(game, east + Vector2.RIGHT * 50.0, true)
	hit_three(game, east, false)
	expect(game.defense_kills[0] == 0, "fighting far away or letting NPCs do it does not earn a player defense award")
	check_dawn(game, false, "0/3 личных")
	game.pick_perk(game.perk_choices[0])
	expect(game.ui.signal_title.text == "ОБОРОНА НЕ ЗАСЧИТАНА", "failure is visible again after the perk")
	expect(game.ui.signal_subtitle.text.contains("0/3 личных"), "post-perk banner explains failure")
	expect(game.dawn_defense_reason.is_empty(), "the follow-up reason is consumed once")
	game.free()

	game = fresh()
	east = on_flank(game, 0)
	hit_three(game, east, true)
	var sid: String = game.perimeter_panel(0, east)
	expect(not sid.is_empty(), "east flank has a real panel")
	game.camp.damage_fence_segment(sid, 99999.0)
	expect((int(game.defense_intact) & 1) == 0, "a real breach clears flank eligibility")
	var old: float = game.camp.fence_segments[sid].max_hp
	# Put back that panel as repaired; eligibility must still be lost for the night.
	game.camp.fence_segments[sid].hp = old
	game.camp.sync_fence_aggregate()
	game.show_camp()
	expect(game.camp.fence_segment_standing(sid), "test restored the same panel")
	expect(not game.defense_progress_text().contains("Восток"), "progress moves away from a breached flank, even after repair")
	check_dawn(game, false, "Восток: фланг был прорван")
	game.free()

	game = fresh()
	game.defense_intact = 0
	expect(game.defense_progress_text().contains("фланги потеряны"), "all previously eligible flanks cleared")
	check_dawn(game, false, "Ни один фланг не остался целым")
	game.free()

	game = fresh()
	var wallet: int = game.economy.money
	var night: int = game.night + 1
	var event := {"night": night, "bonus": 30, "defense": 9}
	game.apply_remote_day(event)
	expect(game.economy.money == wallet and game.dawn_defense_banner == 9, "guest reads defense award without minting gold")
	game.pick_perk(game.perk_choices[0])
	game.apply_remote_day(event)
	expect(game.economy.money == wallet and game.dawn_defense_banner == 0, "duplicate dawn ignored")
	game.free()
	print("PASS defense: kills, modest capped payout, passive behavior, breaches/rebuild, shared wallet, graceful handover, no duplicate payout")
	quit()
