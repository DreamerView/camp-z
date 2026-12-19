extends SceneTree
## The modular camp (ADR-0016): five independent structures with their own level, health, timed upgrade and
## repair; the camp's guards; the money loop; the camp as an advantage, never a condition of the run.
## Scenarios: independent upgrades, an upgrade finishing far away with the camp's area unloaded, guard death and
## respawn (paused while the tent is low), tent damage, the whole camp destroyed while waves go on, a ruined
## tent restored, the area unloaded and loaded again, money from kills/streaks/bounties/dawn, rounds and medkits,
## no zombies by day, the tent menu only by the button, auto-fire while it is open.

const Rules = preload("res://scripts/rules.gd")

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
	var config: CampConfig = game.camp_config

	# ---- the balance lives in Resources: five structures, four levels each, the tent's guards 1..4 (the first
	# level already fields its watch: a living camp from the first minute, ADR-0032)
	assert(config.ids() == PackedStringArray(["hq", "medpost", "armory", "supply", "fence"]))
	for id in config.ids():
		var spec: StructureSpec = config.spec(id)
		assert(spec.max_level() == 4 and spec.title != "" and spec.level(1).max_hp > 0, id)
		for n in range(2, 5):
			assert(spec.level(n).cost > 0 and spec.level(n).build_seconds > 0 and spec.level(n).benefit != "", "%s %d" % [id, n])
	for n in 4:
		assert(int(config.spec("hq").level(n + 1).effects.get("guards", -1)) == n + 1)
	assert(game.economy.config.resource_path == EconomyConfig.PATH)

	# ---- independent upgrades: two at once, each its own price and timer; the others stay as they are
	game.gold = 5000
	assert(game.upgrade_structure("armory") and game.upgrade_structure("medpost"))
	assert(game.gold == 5000 - config.spec("armory").level(2).cost - config.spec("medpost").level(2).cost)
	assert(camp.of("armory").upgrading() and camp.of("medpost").upgrading() and not camp.of("supply").upgrading())
	assert(not game.upgrade_structure("armory"), "one upgrade at a time per structure")
	var armory_time: float = config.spec("armory").level(2).build_seconds
	var fence_time: float = config.spec("medpost").level(2).build_seconds
	assert(armory_time != fence_time)
	camp.step(minf(armory_time, fence_time) + 0.01)
	var first := "armory" if armory_time < fence_time else "medpost"
	var second := "medpost" if first == "armory" else "armory"
	assert(camp.of(first).level == 2 and not camp.of(first).upgrading())
	assert(camp.of(second).level == 1 and camp.of(second).upgrading())
	assert(game.upgraded == 1 and game.ability.xp > 0.0, "the engineer earns XP for a finished upgrade")
	camp.step(absf(armory_time - fence_time) + 0.01)
	assert(camp.of(second).level == 2 and game.upgraded == 2)
	assert(camp.of("medpost").max_hp == config.spec("medpost").level(2).max_hp and camp.of("medpost").hp == camp.of("medpost").max_hp)
	assert(camp.of("hq").level == 1 and camp.of("fence").level == 1 and camp.of("supply").level == 1)
	# the armory's level puts weapons on sale — at its counter, where the seller stands (ADR-0031)
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	assert(game.weapon_block("m4") == "" and game.weapon_block("ak47") != "")
	# the scene shows each structure's own level (the fence still at its first level)
	var view: Camp = game.camp_level()
	assert(view.scene_file_path == game.camp_config.scene)
	for module in view.modules_of("armory"):
		assert(module.visible == Camp.at_structure_level(module, camp.of("armory").level),
				"the armory reflects the completed CampState upgrade")
	assert(view.get_node("Structures/GunStation2").visible and not view.get_node("Structures/WeaponStall").visible)
	for module in view.modules_of("fence"):
		assert(module.visible == (view.level_of(module) <= 1 and Camp.camp_level_of(module) <= 1))

	# ---- an upgrade finishing far away, the camp's area unloaded meanwhile; loaded again it shows the new level
	assert(game.upgrade_structure("supply"))
	game.hero_at = Rules.CAMP_AT + Vector2(80, 80)
	game.unload_camp_view()
	assert(game.camp_level() == null and not game.near_tent() and not game.camp_shelters(Rules.CAMP_AT))
	for i in 200:
		game.step_camp(0.5)
	assert(camp.of("supply").level == 2, "upgrades run wherever the hero is")
	game.load_camp_view()
	view = game.camp_level()
	assert(view != null and view.plate().has_point(Rules.CAMP_AT))
	for module in view.modules_of("supply", 2):
		assert(module.visible or Camp.camp_level_of(module) > 1)
	assert(game.camp_shelters(Rules.CAMP_AT))

	# ---- guards: hired into the tent's slots (never automatic), they fall for good until rehired
	assert(game.camp_guards.wanted(camp) == 1)
	assert(game.camp_guards.alive().is_empty(), "no guard is posted until hired")
	game.hero_at = Rules.CAMP_AT + Vector2(1, 6)
	assert(game.upgrade_structure("hq"))
	camp.step(config.spec("hq").level(2).build_seconds + 0.01)
	assert(camp.of("hq").level == 2 and game.camp_guards.wanted(camp) == 2)
	assert(game.hire_staff("guard", 0) and game.hire_staff("guard", 1))
	game.camp_guards.step(game, camp, 0.1)
	var guards: Array = game.camp_guards.alive()
	assert(guards.size() == 2 and guards[0].role == CampGuards.ROLE and not game.squad.fighters.has(guards[0]), "guards are not followers")
	assert(guards[0].model.is_inside_tree())
	# a guard goes for a zombie in sight and comes back to the route
	var foe_spot := Vector2(guards[0].at.x + 6.0, guards[0].at.y)
	game.spawn_enemy("zombie")
	var foe = game.enemies[-1]
	foe.at = foe_spot
	foe.hp = 9999.0
	for i in 20:
		game.camp_guards.step(game, camp, 0.1)
	assert(guards[0].enemy == foe, "the guard picks the zombie in sight")
	foe.hp = 0.0
	game.kill_enemy(game.enemies.find(foe), foe)
	for i in 4:
		game.camp_guards.step(game, camp, 0.1)
	assert(guards[0].enemy == null)
	# death: the roster entry falls with the guard; the slot stays empty until rehired in the tent menu
	game.squad.hurt(game, guards[0], 9999.0)
	assert(game.camp_guards.alive().size() == 1 and camp.staff_patrol_at(0) == "alive")
	game.camp_guards.step(game, camp, CampGuards.RESCUE_WINDOW + 0.1)
	assert(camp.staff_patrol_at(0) == "dead", "the guard dies only after time to rescue expires")
	game.camp_guards.step(game, camp, 1.0)
	assert(game.camp_guards.units[0] == null, "no replacement without hiring")
	# a rehired guard reports only once the tent stands high enough (the old pause, now on reporting)
	camp.damage("hq", camp.of("hq").max_hp * (1.0 - config.guard_pause_below) + 5.0)
	assert(not game.camp_guards.respawn_open(camp))
	assert(game.hire_staff("guard", 0))
	game.camp_guards.step(game, camp, 1.0)
	assert(game.camp_guards.units[0] == null, "a hired guard waits while the tent is low")
	assert(game.camp_status.health_label.text == "%d / %d" % [ceili(game.camp_hp), int(game.camp_max_hp)], "the fire card carries the whole camp's health")
	# every structure has its own status in the world, but only a hurt one shows: at full health nothing is drawn
	game.refresh_structure_status()
	assert(game.structure_statuses.size() == camp.order.size(), "one status per structure")
	for id in camp.order:
		var status = game.structure_statuses[id]
		assert(status.visible == (camp.of(id).hp < camp.of(id).max_hp), "%s status shows only while hurt: %s" % [id, status.label.text])
	game.set_camp_menu(true)
	assert(not game.camp_status.visible, "the fire billboard does not overlap the armory or journal")
	game.refresh_camp_status()
	assert(not game.camp_status.visible, "HUD refresh does not re-show the billboard during shopping")
	assert(game.structure_statuses["hq"].visible, "structure labels are independent of the fire billboard")
	game.set_camp_menu(false)
	assert(game.camp_status.visible, "the fire card returns immediately after leaving the store")
	game.set_pause(true)
	assert(not game.camp_status.visible, "pause UI also hides the billboard")
	game.set_pause(false)
	assert(game.camp_status.visible)
	var hq_status = game.structure_statuses["hq"]
	assert(hq_status.visible and hq_status.label.text.contains("%d / %d" % [ceili(camp.of("hq").hp), int(camp.of("hq").max_hp)]), "the tent shows its own health: %s" % hq_status.label.text)
	assert(hq_status.bar.health < 1.0, "the tent's bar dropped with its health")
	var seg_before: Dictionary = camp.fence_segments.values()[0]
	camp.damage("fence", 12.0, (seg_before.get("center", Vector2.INF) as Vector2))
	game.refresh_structure_status()
	var hurt_segments := 0
	for sid in game.segment_statuses:
		if game.segment_statuses[sid].visible:
			hurt_segments += 1
	assert(hurt_segments >= 1, "a damaged fence segment shows its own health where it stands")
	# the hurt segment is repaired in place, by walking up and pressing E (no fence repair in the tent menu)
	var hurt_sid := ""
	for sid in camp.fence_segments:
		if float(camp.fence_segments[sid].hp) < float(camp.fence_segments[sid].max_hp):
			hurt_sid = sid
			break
	assert(hurt_sid != "")
	var seg_center: Vector2 = camp.fence_segments[hurt_sid].center
	var seg_price: int = game.fence_segment_price(hurt_sid)
	assert(seg_price > 0)
	game.place_hero(seg_center + Vector2(0.0, -1.2))
	assert(game.fence_segment_at_hero() != "", "standing at the hurt segment offers its repair")
	var gold_before_seg_repair: int = game.gold
	assert(game.use_fence_repair(), "E repairs the segment in place")
	assert(float(camp.fence_segments[hurt_sid].hp) >= float(camp.fence_segments[hurt_sid].max_hp), "the segment is whole again")
	assert(game.gold == gold_before_seg_repair - seg_price, "the segment repair costs its price")
	game.repair_structure("hq")
	assert(camp.of("hq").hp == camp.of("hq").max_hp and game.camp_guards.respawn_open(camp))
	game.camp_guards.step(game, camp, 0.1)
	assert(game.camp_guards.alive().size() == 2, "the rehired guard comes once the tent stands")

	# ---- the tent destroyed: upgrades pause, the others cannot be repaired, guards stay down; it is restorable
	assert(game.upgrade_structure("medpost"))
	var left: float = camp.of("medpost").upgrade_left
	game.hurt_structure("hq", 99999.0)
	assert(camp.of("hq").destroyed() and not game.camp_operational())
	camp.step(5.0)
	assert(camp.of("medpost").upgrade_left == left, "upgrades wait for the tent")
	assert(game.upgrade_structure("supply") == false)
	camp.damage("supply", 10.0)
	assert(camp.repair_block("supply") != "" and camp.repair_block("hq") == "")
	var ruin_price: int = game.structure_repair_price("hq")
	assert(ruin_price > 0)
	game.gold = 5000
	assert(game.repair_structure("hq") and game.gold == 5000 - ruin_price and camp.of("hq").level == 2)
	camp.step(left + 0.1)
	assert(camp.of("medpost").level == 3)
	assert(game.repair_structure("supply"))

	# ---- damage removes a structure's benefit, repair brings it back at the same level
	game.hurt_structure("armory", 99999.0)
	assert(game.weapon_block("m4") != "" and camp.of("armory").level == 2)
	game.repair_structure("armory")
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	assert(game.weapon_block("m4") == "")
	# the fence down: the plate opens, zombies go for the nearest structure
	game.hurt_structure("fence", 99999.0)
	assert(not game.camp_closed() and not game.camp_shelters(Rules.CAMP_AT))
	assert(game.camp_target_structure(Rules.CAMP_AT + Vector2(0, 9)) != "" and game.camp_target_structure(Rules.CAMP_AT + Vector2(0, 9)) != "fence")
	# every segment took its own ruin (the positionless test blow walks them in order): all of them are breaches
	assert(camp.fence_segments.size() > 0 and camp.fence_breaches().size() == camp.fence_segments.size(),
			"each segment is destroyed on its own")
	for module in game.camp_level().modules_of("fence"):
		if module.has_meta(&"pieces"):
			assert(camp.fence_segments.size() > 0, "the fence has segments")
	var repair_before: int = game.fence_segment_price(camp.fence_segments.keys()[0])
	assert(repair_before > 0)
	for sid in camp.fence_segments.keys():
		assert(game.repair_fence_segment(sid), "segment %s rebuilt in place" % sid)
	assert(game.camp_closed(), "every segment repaired in place closes the camp again")

	# ---- the whole camp destroyed: the run goes on, waves come, the hero keeps everything
	game.equip("shotgun")
	var gold_kept: int = game.gold
	for id in camp.order:
		game.hurt_structure(id, 99999.0)
	assert(camp.all_destroyed() and game.active)
	game.start_night()
	assert(game.phase == "night" and game.remaining > 0)
	for i in 30:
		game.step_phase(0.7)
	assert(game.enemies.size() > 0 and game.active and game.weapons.has("shotgun") and game.gold == gold_kept)
	assert(game.camp_target_structure(Rules.CAMP_AT + Vector2(0, 9)) == "", "nothing left to strike")
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	game.remaining = 0
	game.phase_time = 0.0
	game.step_phase(0.0)
	assert(game.phase == "day", "dawn comes with no camp")
	if not game.perk_choices.is_empty():
		game.pick_perk(game.perk_choices[0])
	game.gold = 99999
	for id in camp.order:
		if id == "fence":
			continue   # the fence has no menu repair any more: its segments are rebuilt in place, below
		assert(game.repair_structure(id), id)
	for sid in camp.fence_segments.keys():
		assert(game.repair_fence_segment(sid), sid)
	assert(not camp.all_destroyed())

	# ---- money: streaks, bounties, dawn; spent on rounds and medkits
	var economy: Economy = game.economy
	assert(economy.streak_bonus(economy.config.streak_every) == economy.config.streak_reward)
	assert(economy.streak_bonus(economy.config.streak_every * 2) == economy.config.streak_reward + economy.config.streak_step)
	assert(economy.streak_bonus(economy.config.streak_every + 1) == 0)
	assert(economy.bounty("tank") == 150 and economy.bounty("zombie") == 0)
	assert(economy.dawn_bonus(1, 1.0, 1.0) == economy.config.dawn_base + economy.config.dawn_per_night)
	assert(economy.dawn_bonus(99, 1.0, 1.0) == economy.config.dawn_base + economy.config.dawn_night_cap)
	var earned_before: int = economy.money
	economy.earn(7, "kill")
	assert(economy.money == earned_before + 7 and int(economy.totals.kill) >= 7)
	# rounds: the reserve fills from the supply point, the cap rises with its level
	game.equip("shotgun")
	game.reserves["shotgun"] = 0
	var price: int = game.ammo_price("shotgun")
	game.gold = 1000
	game.buy_ammo("shotgun")
	assert(game.reserve("shotgun") == game.magazine("shotgun") * economy.config.pack_magazines and game.gold == 1000 - price)
	var cap_two: int = game.reserve_cap("shotgun")
	camp.of("supply").level = 4
	assert(game.reserve_cap("shotgun") > cap_two)
	# reload draws from the reserve; the pistol is endless
	game.ammo = 0
	game.reload_time = 0
	var spare: int = game.reserve("shotgun")
	game.start_reload()
	game.reload_time = 0.001
	game.tick(0.01)
	assert(game.ammo == game.magazine("shotgun") and game.reserve("shotgun") == spare - game.magazine("shotgun"))
	assert(game.reserve("pistol") < 0)
	# medkits: medical post level 3, used by themselves below the threshold
	camp.of("medpost").level = 2
	assert(game.medkit_block() != "")
	camp.of("medpost").level = 3
	game.buy_medkit()
	assert(game.medkits == 1)
	game.invincible = 0
	game.hero_hp = game.hero_max_hp * 0.35
	game.hurt_hero(game.hero_max_hp * 0.1, 0.0)
	assert(game.medkits == 0 and game.hero_hp > game.hero_max_hp * 0.3, "the medkit is used by itself")

	# ---- no zombies by day: the day is for the camp and hiring, the waves come at night
	assert(game.phase == "day")
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	game.phase_time = 999.0
	for i in 80:
		game.step_phase(1.0)
	assert(game.enemies.is_empty(), "no zombies by day")

	# ---- the tent menu opens only by the button, never by walking up; walking away closes it
	game.set_camp_menu(false)
	for entry in [["camp", Vector2(0, -3.35)], ["shop", Vector2(-4.05, -0.5)],
			["medpost", Vector2(4.45, 0.5)], ["supply", Vector2(-3.35, -5.25)]]:
		var point: Vector2 = Rules.CAMP_AT + entry[1]
		assert(not game.camp_level().blocked(point, 0.35), "clear approach to " + entry[0])
		game.place_hero(point)
		assert(game.menu_spot() == entry[0])
		game.interact_nearby()
		assert(game.camp_menu_open and game.ui.camp_menu.tab == entry[0])
		game.set_camp_menu(false)
	assert(game.menu_spot(Rules.CAMP_AT + Vector2(0, -3.9)) == "", "no camp interaction outside the door")
	game.place_hero(Rules.CAMP_AT + Vector2(0, -3.35))
	assert(game.near_tent())
	for i in 10:
		game.step_camp(0.1)
	assert(not game.camp_menu_open, "walking up does not open the menu")
	game.toggle_camp_menu()
	assert(game.camp_menu_open)

	# ---- auto-fire while the menu is open, the player's own setting back once it closes
	game.auto_aim = false
	assert(game.firing_by_itself(), "the hero fires by himself while the menu is open")
	game.reload_time = 0.0
	game.fire_delay = 0.0
	game.aim_search = 0.0
	game.ammo = game.magazine(game.weapon)
	game.spawn_enemy("zombie")
	var near_foe = game.enemies[-1]
	near_foe.at = game.hero_at + Vector2(0.0, 4.0)
	near_foe.hp = 9999.0
	var rounds: int = game.ammo
	for i in 10:
		game.step_player(0.05)
	assert(game.ammo < rounds, "auto-fire with the menu open")
	game.toggle_camp_menu()
	assert(not game.camp_menu_open and not game.auto_aim and not game.firing_by_itself(), "manual again after the menu")
	game.auto_aim = true
	assert(game.firing_by_itself())
	game.toggle_camp_menu()
	game.place_hero(Rules.CAMP_AT + Vector2(0, 40.0))
	game.step_camp(0.1)
	assert(not game.camp_menu_open, "walking away closes the menu")
	game.kill_enemy(game.enemies.find(near_foe), near_foe)

	# ---- a new run: the camp starts again at level 1, guards gone
	game.start_game()
	for id in camp.order:
		assert(camp.of(id).level == 1 and camp.of(id).hp == camp.of(id).max_hp and not camp.of(id).upgrading())
	assert(game.camp_guards.units.is_empty() and game.medkits == 0)
	print("PASS check-structures: independent upgrades, far upgrade with the area unloaded, guards fight/die/respawn/pause, tent damage and restore, benefits lost and kept levels, breach, whole camp destroyed with waves, money, rounds, medkits, day wanderers, new run")
	quit()
