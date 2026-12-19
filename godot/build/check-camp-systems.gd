extends SceneTree

const Rules = preload("res://scripts/rules.gd")
## Camp-Z systems (2026 rework): individual fence segments (a blow hurts only the segment under it, a breach
## there only, zombies walk through it, repair restores it in place), hired-only staff (guards/sentries fall
## for good until rehired; the medic/gunsmith/engineer stand only while hired), the sequential quest chain
## (paid once, in order, no doubles), the rebalanced kill/dawn economy, and every run starting fresh at
## level 1 (ADR-0042: an earlier run's camp, money, quests and night never carry into a new run).

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.settings.set_value("ability.engineer", "xp", 0.0)
	game.request_start()
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	var camp: CampState = game.camp
	var view: Camp = game.camp_level()
	var economy: Economy = game.economy

	# ---- economy: the coin follows the kind and the wave; dawn and bounties grew with the prices
	assert(is_equal_approx(economy.loot_value("zombie", 1), 3.0), "a zombie's coin at night 1")
	assert(economy.loot_value("zombie", 11) > economy.loot_value("zombie", 1) * 1.4, "the coin grows with the wave")
	assert(economy.loot_value("tank", 1) > economy.loot_value("zombie", 1) * 4.0, "a boss pays far more per roll")
	assert(economy.dawn_bonus(10, 1.0, 1.0) > economy.dawn_bonus(1, 1.0, 1.0) * 2.0, "dawn scales with the night")
	game.gold = 1000
	game.spawn_enemy("tank")
	var tank = game.enemies[-1]
	var gold_before: int = game.gold
	game.kill_enemy(game.enemies.find(tank), tank)
	assert(game.gold - gold_before >= 300, "a tank pays its rolls plus the bounty (got %d)" % (game.gold - gold_before))
	assert(int(economy.totals.get("bounty", 0)) >= 150, "the bounty lands in the totals")

	# ---- fence segments: one blow, one segment; the rest of the perimeter never notices
	assert(camp.fence_segments.size() >= 30, "the perimeter is many segments, got %d" % camp.fence_segments.size())
	assert(game.camp_closed(), "the fence starts whole")
	var panel_id := ""
	var panel_center := Vector2.INF
	var other_id := ""
	var other_center := Vector2.INF
	for sid in camp.fence_def_order:
		var seg: Dictionary = camp.fence_segments[sid]
		if String(seg.kind) != "panel":
			continue
		if panel_id == "":
			panel_id = sid
			panel_center = seg.center
		elif other_id == "":
			other_id = sid
			other_center = seg.center
	assert(panel_id != "" and other_id != "")
	var panel_hp: float = camp.fence_segments[panel_id].hp
	var other_hp: float = camp.fence_segments[other_id].hp
	var aggregate_before: float = camp.of(CampState.FENCE).hp
	game.hurt_structure("fence", 5.0, panel_center)
	assert(is_equal_approx(float(camp.fence_segments[panel_id].hp), panel_hp - 5.0), "only the struck segment is hurt")
	assert(is_equal_approx(float(camp.fence_segments[other_id].hp), other_hp), "the neighbour is untouched")
	assert(is_equal_approx(camp.of(CampState.FENCE).hp, aggregate_before - 5.0), "the aggregate follows the one segment")
	assert(game.camp_closed(), "a dented segment is no breach yet")
	var gate: Dictionary = view.gates[0]
	var outside_gate := Camp.gate_spot(gate, gate.centre - gate.inward, 1.0)
	game.place_hero(outside_gate)
	game.interact_nearby()
	assert(game.inside_gates(game.hero_at), "dented panel does not block E at the gate")
	game.interact_nearby()
	assert(not game.inside_gates(game.hero_at))
	# destroy it: a breach exactly there — its box gone, the neighbour's standing, the camp open there only
	game.hurt_structure("fence", 9999.0, panel_center)
	assert(float(camp.fence_segments[panel_id].hp) <= 0.0 and camp.fence_breaches() == [panel_id], "one breach, where it fell")
	assert(is_equal_approx(float(camp.fence_segments[other_id].hp), other_hp), "the rest of the fence still stands")
	assert(not game.camp_closed() and not game.camp_shelters(Rules.CAMP_AT), "the camp is open at the breach")
	assert(view.seg_destroyed(panel_id) and not view.seg_destroyed(other_id), "the view hides that piece alone")
	assert(not camp_model_blocked(view, panel_center), "no collision left in the breach")
	assert(camp_model_blocked(view, other_center), "the standing neighbour still blocks")
	assert(view.gates.size() == 1 and game.camp_gated(), "a separate breach does not disable a standing gate")
	game.place_hero(outside_gate)
	game.interact_nearby()
	assert(game.inside_gates(game.hero_at), "E still enters through the standing gate")
	game.interact_nearby()
	assert(not game.inside_gates(game.hero_at), "E still exits through the standing gate")
	assert(game.gate_between(outside_gate, Rules.CAMP_AT)  .get("centre") == gate.centre, "followers can still pass through the gate")
	var push: Dictionary = view.push_out_of_fence(panel_center, 0.4)
	assert(String(push.id) == "", "nothing pushes back inside the breach")
	# a zombie outside walks through the gap into the camp
	var outward: Vector2 = (panel_center - view.plate().get_center()).normalized()
	game.place_hero(panel_center - outward * 3.0)
	game.spawn_enemy("zombie")
	var walker = game.enemies[-1]
	walker.at = panel_center + outward * 2.2
	walker.ai_timer = 0.0
	for i in 160:
		game.step_enemies(0.05)
		if view.plate().has_point(walker.at):
			break
	assert(view.plate().has_point(walker.at), "the zombie came through the breach (at %s, breach %s)" % [walker.at, panel_center])
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	# repair puts the segment back whole, in place; the camp closes again
	game.hurt_structure("fence", 5.0, other_center)
	var full_price: int = game.structure_repair_price("fence")
	assert(full_price > 0, "a breach costs money to mend")
	var journal = game.ui.camp_menu
	journal.show()
	journal.show_tab("camp")
	var whole_button: Button = journal.rows["fence"].repair
	var wallet: int = game.gold
	game.gold = full_price - 1
	journal.refresh()
	assert(whole_button.is_visible_in_tree() and whole_button.disabled, "show but disable unaffordable full repair")
	assert(journal.press_shortcut(KEY_V) and not camp.fence_breaches().is_empty(), "shortcut cannot bypass cost")
	game.gold = wallet
	journal.refresh()
	assert(not whole_button.disabled and whole_button.text.contains(str(full_price)), "journal offers the full price")
	whole_button.pressed.emit()
	assert(game.gold == wallet - full_price, "one action charges the full price once")
	assert(is_equal_approx(float(camp.fence_segments[other_id].hp), other_hp), "full repair also fixes dents")
	journal.hide()
	assert(camp.fence_breaches().is_empty() and game.camp_closed(), "repaired: whole again")
	assert(is_equal_approx(float(camp.fence_segments[panel_id].hp), float(camp.fence_segments[panel_id].max_hp)), "the segment is whole")
	assert(camp_model_blocked(view, panel_center), "its collision is back")
	# A dented gate still passes on E; destroying just the gate opens its own walking gap.
	camp.damage_fence_segment("gate", 5.0)
	game.place_hero(outside_gate)
	game.interact_nearby()
	assert(game.inside_gates(game.hero_at), "a damaged but standing gate functions")
	camp.damage_fence_segment("gate", 99999.0)
	assert(view.gates.is_empty() and not game.camp_gated(), "destroyed gate cannot be interacted with as a door")
	assert(not camp_model_blocked(view, gate.centre), "destroyed gate leaves a walkable gap")
	assert(game.repair_fence_segment("gate") and view.gates.size() == 1, "repair restores the door")
	game.place_hero(outside_gate)
	game.interact_nearby()
	assert(game.inside_gates(game.hero_at), "restored gate works again")
	# a watch post is a segment too: lose it and its sentry steps away; mend it and he returns
	assert(game.hire_staff("sentry", 0))
	game.camp_guards.step(game, camp, 0.1)
	assert(game.camp_guards.sentries_alive().size() == 1, "the hired sentry mans the post")
	var post_id := "w1:0"
	var post_center: Vector2 = camp.fence_segments[post_id].center
	game.hurt_structure("fence", 9999.0, post_center)
	assert(not view.post_standing(0), "the post segment is down")
	assert(game.camp_guards.sentries_alive().is_empty(), "with no post the sentry steps away")
	assert(game.repair_structure("fence") and view.post_standing(0), "mended posts stand again")
	game.camp_guards.step(game, camp, 0.1)
	assert(game.camp_guards.sentries_alive().size() == 1, "the sentry returns to his post")

	# ---- E at the gate goes through it, even under a dented gate segment (and with no money to repair it):
	# repairing must never lock the hero in while something works on the gate
	var gate_center: Vector2 = view.gates[0].centre
	game.hurt_structure("fence", 5.0, gate_center)
	var gate_hp: float = float(camp.fence_segments["gate"].hp)
	assert(gate_hp < float(camp.fence_segments["gate"].max_hp), "the gate segment is dented")
	game.gold = 0
	game.place_hero(Camp.gate_spot(view.gates[0], gate_center - Vector2(0, 2), 1.0))
	assert(game.inside_gates(game.hero_at), "the hero starts inside")
	game.interact_nearby()
	assert(not game.inside_gates(game.hero_at), "E at the gate takes the hero out, dent or not")
	game.interact_nearby()
	assert(game.inside_gates(game.hero_at), "and back in through the same gate")
	assert(is_equal_approx(float(camp.fence_segments["gate"].hp), gate_hp), "going through spends no repair money")
	# a hurt ordinary panel away from the gate still repairs in place with E
	var other_outward: Vector2 = (other_center - view.plate().get_center()).normalized()
	game.hurt_structure("fence", 5.0, other_center)
	game.gold = 1000
	game.place_hero(other_center - other_outward * 1.0)
	assert(game.use_fence_repair(), "E repairs the hurt panel")
	assert(is_equal_approx(float(camp.fence_segments[other_id].hp), float(camp.fence_segments[other_id].max_hp)), "the panel is whole again")
	assert(game.gold < 1000, "the panel repair cost money")

	# ---- hired staff only: nobody appears on their own; the fallen are rehired, not respawned
	assert(not game.camp_guards.staff.has("Medic"), "no medic until hired")
	assert(game.camp_guards.staff.has("Patient"), "the wounded man is scenery, always there")
	assert(game.staff_block("guard", 5) != "", "no post beyond the tent's count")
	assert(game.camp_guards.alive().is_empty(), "no guard until hired")
	assert(game.hire_staff("guard", 0))
	game.camp_guards.step(game, camp, 0.1)
	assert(game.camp_guards.alive().size() == 1 and camp.staff_patrol_at(0) == "alive")
	game.squad.hurt(game, game.camp_guards.alive()[0], 99999.0)
	assert(game.camp_guards.alive().is_empty() and camp.staff_patrol_at(0) == "alive", "the wounded keep their roster spot")
	game.camp_guards.step(game, camp, CampGuards.RESCUE_WINDOW + 0.1)
	assert(camp.staff_patrol_at(0) == "dead", "an unrescued guard stays dead")
	game.camp_guards.step(game, camp, 5.0)
	assert(game.camp_guards.alive().is_empty(), "no timer brings him back")
	assert(game.hire_staff("guard", 0), "rehire the fallen")
	game.camp_guards.step(game, camp, 0.1)
	assert(game.camp_guards.alive().size() == 1, "rehired and reporting")
	assert(game.hire_staff("medic"))
	assert(game.camp_guards.staff.has("Medic") and game.camp_guards.staff["Medic"].model.visible, "the medic stands at the medpost")
	game.hurt_structure("medpost", 9999.0)
	assert(game.staff_block("medic") != "", "no hiring into a ruin (already hired reads the same block there)")
	assert(game.repair_structure("medpost"))
	assert(game.hire_staff("gunsmith"))
	assert(game.weapon_price("shotgun") == 111, "the gunsmith discount is wired (got %d)" % game.weapon_price("shotgun"))
	assert(game.staff_block("engineer") != "", "the engineer needs the workshop at level 2")

	# ---- quests: sequential, measured from the live state, paid exactly once
	assert(game.quest_def() != null and game.quest_def().id == "first_night")
	assert(game.quest_text().contains("первую ночь") or game.quest_text().contains("ночь"), game.quest_text())
	var quest_gold: int = game.gold
	game.counters["nights"] = 1
	game.check_quests()
	assert(game.gold == quest_gold + 50 and game.quest_done.has("first_night"), "the first night pays once")
	game.check_quests()
	assert(game.gold == quest_gold + 50, "no double payout")
	camp.of("medpost").level = 2
	game.check_quests()
	assert(game.quest_done.has("medpost2") and game.gold == quest_gold + 120, "an already-met next quest pays in the same breath")
	assert(game.quest_def().id == "kills30")
	game.counters["kills"] = 30
	game.check_quests()
	assert(game.quest_def().id == "armory2" and int(economy.totals.get("quest", 0)) == 180, "the chain walks in order")

	# ---- a new run always starts fresh (ADR-0042): upgraded structures, a breach, paid money, quests and
	# the night from an earlier run never carry into the next start
	game.hurt_structure("fence", 9999.0, panel_center)
	assert(not game.camp_closed(), "the old run's camp stands breached")
	camp.of(CampState.FENCE).level = 3
	camp.of("armory").level = 2
	game.gold = 777
	game.night = 3
	game.counters["kills"] = 42
	game.quest_index = 3
	game.quest_done["first_night"] = true
	game.start_game()
	for id in camp.order:
		assert(camp.of(id).level == 1 and camp.of(id).operational(), "fresh run: %s at level 1" % id)
	assert(game.gold == 95, "fresh run: starting money (%d)" % game.gold)
	assert(game.night == 1 and int(game.counters.kills) == 0, "fresh run: night 1, counters at zero")
	assert(game.quest_index == 0 and game.quest_done.is_empty() and game.perks.is_empty(), "fresh run: the quest chain starts over")
	assert(camp.staff_patrol_at(0) == "none" and camp.staff_single("medic") == "none", "fresh run: nobody hired")
	assert(camp.fence_breaches().is_empty() and game.camp_closed(), "fresh run: the fence stands whole")

	print("PASS check-camp-systems: segment damage/breach/repair, E through the gate under a dented gate segment, zombie through the breach, post+sentry, hired-only staff and rehire, quest chain without doubles, kill/dawn economy, fresh level 1 run")
	quit()

func camp_model_blocked(view: Camp, at: Vector2) -> bool:
	return view.blocked(at, 0.3)
