extends SceneTree
## The whole camp's level (ADR-0018): the survivors' camp (level 2) built from the tent menu on top of the five
## structures. Scenarios: the first level as before; the requirement and the price paid once; a second press and a
## second start do nothing; the timer runs by day and by night and waits while the tent lies in ruins; when it is
## done the territory, palisade, zones, lamps and people come in without a new scene or duplicates, and the wave,
## the hour, money, health, weapons, squad and structures stay (no free repair); the medical ward heals, the
## armory's counter opens the same shop, the guard post adds a guard on the new route, the lamps burn at night;
## the gate is shut (ADR-0025): E or the touch button takes the hero and his followers through, a straggler walks to it
## and comes through by himself; zombies stop at the palisade and come in through the breach; the
## area unloaded and loaded again, a snapshot restored and a new run show exactly their level.
##
## The military outpost (camp level 3, verify_outpost) on top of it, in the same run: the tent at level 3 first, paid
## once, built by night and by day, waiting while someone stands where its buildings appear; the metal fence and
## gate replace the palisade (one perimeter), four watchtowers with sentries on their platforms who see and shoot
## over the fence and the hero climbs by E (verify_towers), the barracks (one more follower) and the workshop (cheaper
## repairs) open the same tent menu, the
## floodlights take over the camp's three electric lights; the wave, the hour, money, health, weapons, squad and
## structures stay; the metal gate is shut and passed by E the same way, zombies stop at the metal fence and come in through
## the breach; the area unloaded and loaded again and a snapshot restored show level 3.

const Rules = preload("res://scripts/rules.gd")
const Squad = preload("res://scripts/squad.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "ranger"
	game.request_start()
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	var camp: CampState = game.camp
	var config: CampConfig = game.camp_config
	var view: Camp = game.camp_level()

	# ---- the balance: two camp levels in the config, the second bigger, priced, timed and asking for the tent
	assert(config.max_camp_level() == 3)
	var second: CampLevelSpec = config.camp_level(2)
	assert(second.cost > 0 and second.build_seconds > 0.0 and second.title == "Лагерь выживших")
	assert(second.territory.encloses(config.territory(1)) and second.territory.size.x > config.territory(1).size.x)
	assert(int(second.requires.get("hq", 0)) == 2 and int(second.effects.get("guards", 0)) == 1)

	# ---- the first level as before: 16 x 16 plate, nothing of level 2 shown, its own staff (ADR-0031), no lamps
	assert(camp.camp_level == 1 and not camp.camp_building())
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT - Vector2(8, 8), Vector2(16, 16)))
	var level_two: Array[Node3D] = view.modules().filter(func(module): return Camp.camp_level_of(module) == 2)
	if view.scene_file_path == config.scene_level1:
		assert(level_two.is_empty(), "level 1's own scene has none of level 2's objects (ADR-0030)")
	else:
		assert(level_two.size() >= 30)
		for module in level_two:
			assert(not module.visible, "%s waits for the second level" % module.name)
	assert(game.camp_guards.staff.size() == 3 and game.camp_guards.staff.has("Gunsmith") and game.camp_guards.staff.has("Medic") and game.camp_guards.staff.has("Patient") and view.electric_lights().is_empty() and game.world.electric.is_empty(), "the seller, the medic and the patient stand at level 1 (ADR-0031), no lamps")
	# by the medical ward's cabinet: out of the first medical post's reach
	var ward: Vector2 = Rules.CAMP_AT + Vector2(-7.6, -8.0)
	var counter: Vector2 = Rules.CAMP_AT + Vector2(7.2, -1.0)
	assert(game.menu_spot(counter) == "")
	game.place_hero(ward)
	game.hero_hp = 40.0
	game.step_medpost(1.0)
	assert(game.hero_hp == 40.0, "no ward at the first level")
	var modules_before := view.modules().size()
	var nodes_before := count_nodes(view)

	# ---- the tent first; then the price, paid once
	game.gold = 2000
	assert(camp.camp_block().begins_with("Нужно") and not game.upgrade_camp() and game.gold == 2000, "the tent must be level 2")
	assert(game.upgrade_structure("hq"))
	camp.step(config.spec("hq").level(2).build_seconds + 0.01)
	assert(camp.of("hq").level == 2 and camp.camp_block() == "")
	game.gold = 2000
	assert(game.upgrade_camp() and camp.camp_building() and game.gold == 2000 - second.cost)
	assert(not game.upgrade_camp() and game.gold == 2000 - second.cost, "a second press pays nothing")
	assert(not camp.start_camp_level() and camp.camp_left == second.build_seconds, "a second start changes nothing")
	var paid_gold: int = game.gold

	# ---- the timer runs by day ...
	assert(game.phase == "day")
	for i in 20:
		game.step_camp(second.build_seconds * 0.02)
	assert(is_equal_approx(camp.camp_left, second.build_seconds * 0.6) and camp.camp_level == 1)
	# ... waits while the tent lies in ruins (existing rule), the fence takes damage meanwhile ...
	game.hurt_structure("hq", 99999.0)
	var left: float = camp.camp_left
	camp.step(10.0)
	assert(camp.camp_left == left, "building waits for the tent")
	game.gold = 5000
	assert(game.repair_structure("hq"))
	game.gold = paid_gold
	game.hurt_structure("fence", 100.0)
	var fence_hp: float = camp.of("fence").hp
	var fence_max: float = camp.of("fence").max_hp
	# ... and by night: the wave, the hour, health and weapons stay when it is done
	game.equip("pistol")
	game.start_night()
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	assert(game.phase == "night")
	var night: int = game.night
	var remaining: int = game.remaining
	var phase_time: float = game.phase_time
	game.place_hero(Rules.CAMP_AT + Vector2(0.0, 30.0))      # out of the medical post's reach
	game.hero_hp = game.hero_max_hp * 0.5
	var hero_hp: float = game.hero_hp
	var weapons = game.weapons.duplicate()
	var hq_level: int = camp.of("hq").level
	var grown := []
	camp.camp_grown.connect(func(level: int): grown.append(level))
	for i in 30:
		game.step_camp(second.build_seconds * 0.02)
	assert(camp.camp_level == 2 and not camp.camp_building() and grown == [2])
	assert(game.phase == "night" and game.night == night and game.remaining == remaining and game.phase_time == phase_time, "the wave and the hour stay")
	assert(game.hero_hp == hero_hp and game.weapons == weapons and game.gold == paid_gold and game.active)
	assert(camp.of("hq").level == hq_level and camp.of("fence").level == 1)
	var bonus := float(second.hp_bonus.get("fence", 0.0))
	assert(camp.of("fence").max_hp == fence_max + bonus and camp.of("fence").hp == fence_hp + bonus, "no free repair: the damage stays")
	camp.camp_left = 0.0
	camp.step(5.0)
	assert(camp.camp_level == 2 and grown == [2], "built once")

	# ---- level 2 takes over its scene: the fuller modular scene replaces level 1's own (ADR-0030)
	view = game.camp_level()
	assert(view.scene_file_path == config.scene and game.camp_holder.get_child_count() == 1, "level 2's scene takes over, once")
	assert(view.modules().size() > modules_before, "the fuller scene comes in")
	var modules_full := view.modules().size()
	level_two.clear()
	level_two.append_array(view.modules().filter(func(module): return Camp.camp_level_of(module) == 2))
	for module in level_two:
		var id := Camp.structure_of(module)
		assert(module.visible == (id == "" or Camp.level_of(module) <= camp.of(id).level), "%s shows at camp level 2" % module.name)
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT + second.territory.position, second.territory.size))
	assert(game.camp_shelters(Rules.CAMP_AT + Vector2(-8.5, 8.5)) and not game.camp_shelters(Rules.CAMP_AT + Vector2(0, 9.9)))
	assert(game.camp_guards.staff.size() == 3, "the medic and the gunsmith moved scenes, the level-1 patient waits hidden (ADR-0031)")
	var staff: Array = game.camp_guards.staff.values()
	for person in staff:
		if bool(person.spec.get("patient", false)):
			assert(not person.model.visible, "the patient has no place at level 2")
			continue
		assert(person.model.visible and person.model.is_inside_tree() and person.role == "camp_staff")
		assert(not game.squad.fighters.has(person) and not game.camp_guards.alive().has(person), "staff are nobody's target")
	game.show_camp()
	game.show_camp()
	assert(game.camp_guards.staff.size() == 3 and game.camp_guards.staff.values() == staff, "no second medic")
	assert(view.electric_lights().size() == 3 and game.world.electric.size() == 3)

	# ---- lamps: on at night, off by day, no shadows (all three at high; low lights one, Quality.PRESETS night_lamps)
	var quality_choice: String = game.quality.choice
	game.quality.choose("high")
	for i in 40:
		game.world.light_for_night(true, 0.2)
	for lamp in game.world.electric:
		assert(lamp.visible and lamp.light_energy > 0.5 and not lamp.shadow_enabled)
	game.quality.choose("low")
	game.world.light_for_night(true, 0.2)
	assert(game.world.electric[0].visible and not game.world.electric[1].visible and not game.world.electric[2].visible, "low: one lamp")
	game.quality.choose("high")
	game.world.light_for_night(true, 0.2)
	for i in 40:
		game.world.light_for_night(false, 0.2)
	for lamp in game.world.electric:
		assert(not lamp.visible)
	game.quality.choose(quality_choice)

	# ---- the medical ward heals like the medical post (its radius, its rate), the armory's counter opens the shop
	game.place_hero(ward)
	game.hero_hp = 40.0
	game.step_medpost(1.0)
	assert(game.hero_hp == 40.0 + float(game.camp_effect("medpost", "heal")), "the ward heals")
	assert(view.structure_centers("medpost").size() >= 2)
	game.place_hero(counter)
	assert(game.menu_spot() == "shop" and not game.near_tent())
	game.set_camp_menu(false)
	game.toggle_camp_menu()
	assert(game.camp_menu_open and game.ui.camp_menu.tab == "shop", "the counter opens the same menu on the shop tab")
	game.set_camp_menu(false)
	# the tent's own reach is still the tent's (the guard post does not open the menu)
	assert(not game.near_tent(Rules.CAMP_AT + Vector2(5.5, 5.4)))

	# ---- the guard post: one more guard, on the second level's route
	assert(game.camp_guards.wanted(camp) == int(config.spec("hq").level(2).effects.guards) + 1)
	game.hero_at = Rules.CAMP_AT + Vector2(0, 2)
	game.camp_guards.step(game, camp, 0.1)
	assert(game.camp_guards.alive().size() == game.camp_guards.wanted(camp))
	assert(game.camp_guards.route == second.patrol)
	for point in second.patrol:
		assert(not view.blocked(Rules.CAMP_AT + point, 0.4), "patrol point %s is free" % point)

	# ---- the shut gate (ADR-0025): no way in on foot; E takes the hero and his followers through, both ways
	verify_gate(game, view, Rules.CAMP_AT + Vector2(-0.4, 12.0), [Rules.CAMP_AT + Vector2(0.2, 2.8), Rules.CAMP_AT + Vector2(-5.4, -5.0),
			counter, Rules.CAMP_AT + Vector2(-6.4, 2.4)])
	# zombies: the plate (the palisade line) stops them while the fence stands, the breach lets them in
	game.spawn_enemy("zombie")
	var foe = game.enemies[-1]
	foe.at = Rules.CAMP_AT + Vector2(3.0, 9.8)
	foe.attack = 0.0
	foe.strike_time = -1.0
	game.camp_closed_now = game.camp_closed()
	game.resolve_enemy_hits(foe)
	assert(game.camp_plate_distance(foe.at) >= foe.radius - 0.01 and foe.strike_structure == CampState.FENCE)
	game.hurt_structure("fence", 99999.0)
	assert(not game.camp_closed() and not view.get_node("Defense/Palisade").visible and not game.camp_shelters(Rules.CAMP_AT))
	assert(not game.camp_gated() and view.gates.is_empty() and game.gate_between(Rules.CAMP_AT + Vector2(-0.4, 12.0), Rules.CAMP_AT).is_empty(), "the breach opens the camp")
	game.gold = 99999
	assert(game.repair_structure("fence") and view.get_node("Defense/Palisade").visible)
	game.kill_enemy(game.enemies.find(foe), foe)

	# ---- a ruined structure's person steps away, back once it is restored
	game.hurt_structure("medpost", 99999.0)
	assert(not game.camp_guards.staff["Medic"].model.visible and game.camp_guards.staff.size() == 3)
	assert(game.repair_structure("medpost") and game.camp_guards.staff["Medic"].model.visible)

	# ---- the area unloaded and loaded again shows level 2, once; a snapshot brings the level back
	game.hero_at = Rules.CAMP_AT + Vector2(90, 90)
	game.unload_camp_view()
	assert(game.camp_plate().size == second.territory.size, "the plate keeps its level with the area unloaded")
	game.load_camp_view()
	view = game.camp_level()
	assert(game.camp_holder.get_child_count() == 1 and view.modules().size() == modules_full)
	assert(view.get_node("Defense/Palisade").visible and view.plate().size == second.territory.size)
	assert(game.camp_guards.staff.size() == 3)
	var saved := camp.snapshot()
	camp.reset()
	game.show_camp()
	assert(not view.get_node("Defense/Palisade").visible)
	camp.restore(saved)
	game.show_camp()
	assert(camp.camp_level == 2 and view.get_node("Defense/Palisade").visible)

	verify_outpost(game)
	view = game.camp_level()

	# ---- a new run: the first level again, its own staff back (ADR-0031)
	game.exit_to_menu()
	game.start_game()
	view = game.camp_level()
	assert(game.camp.camp_level == 1 and not game.camp_guards.staff.has("Commander") and not game.camp_guards.staff.has("Engineer"), "a new run: level 1 again, the outpost's people gone (level 1's own staff syncs with its view, check-camp1)")
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT - Vector2(8, 8), Vector2(16, 16)))
	for module in view.modules():
		if Camp.camp_level_of(module) >= 2:
			assert(not module.visible)
	for light in view.electric_lights(true):
		assert(not light.visible)
	assert(game.camp_guards.sentries.is_empty() and game.squad.role_limit("follower") == Rules.SQUAD_MAX, "a new run has no sentries, no barracks")
	print("PASS camp levels (outpost: tent 3 first, paid once, timer by night and day, waits for clear ground, metal fence and gate replace the palisade, 4 towers with sentries shooting over the fence, the hero up a tower by E (deck holds him, camera under the roof, squad waits below) and down again, barracks +1 follower, workshop repairs -15%, menu at the barracks and the workshop, floodlights, wave/hour/money/health/weapons/squad kept, shut metal gate passed by E with the squad, breach, unload/load and snapshot): first level as before, tent first, price paid once, timer by day and night and paused with the tent in ruins, level 2 in the same scene without duplicates, wave/hour/money/health/weapons kept, no free repair, ward heals, counter opens the shop, +1 guard on the new route, lamps at night, shut gate passed by E and the touch button (squad with the hero, a straggler on his own), palisade and breach, staff away while in ruins, unload/load and snapshot, new run at level 1")
	quit()

## Camp level 3 on top of level 2 in the same run.
func verify_outpost(game) -> void:
	var camp: CampState = game.camp
	var config: CampConfig = game.camp_config
	var view: Camp = game.camp_level()
	var third: CampLevelSpec = config.camp_level(3)
	assert(camp.camp_level == 2 and third.title == "Военный аванпост" and third.cost > 0 and third.build_seconds > 0.0)
	assert(third.territory.encloses(config.territory(2)) and third.territory.size.x >= 22.0 and third.territory.size.x <= 26.0)
	assert(int(third.requires.get("hq", 0)) == 3 and int(third.effects.get("squad", 0)) == 1 and third.posts.size() == 4)
	assert(float(third.hp_bonus.get("fence", 0)) > float(config.camp_level(2).hp_bonus.get("fence", 0)), "metal holds more than wood")
	var outpost: Array[Node3D] = view.modules().filter(func(module): return Camp.camp_level_of(module) == 3)
	assert(outpost.size() >= 30)
	for module in outpost:
		assert(not module.visible, "%s waits for the outpost" % module.name)
	var used := {}
	for module in outpost:
		used[preload("res://build/check-camp.gd").type_of(module)] = true
	for type in preload("res://build/check-camp.gd").LEVEL_3_TYPES:
		assert(used.has(type), "the outpost uses " + type)
	var modules_before := view.modules().size()
	var nodes_before := count_nodes(view)
	var door: Vector2 = Rules.CAMP_AT + Vector2(2.62, -6.6)
	var bench: Vector2 = Rules.CAMP_AT + Vector2(-9.6, 1.6)
	assert(view.menu_marker_near(door, config.menu_reach) == null and game.menu_spot(bench) == "", "no barracks or workshop before the outpost")
	assert(game.squad.role_limit("follower") == Rules.SQUAD_MAX and game.workshop_discount() == 0.0)

	# ---- the tent at level 3 first; then the price, paid once
	game.gold = 5000
	assert(camp.camp_block().begins_with("Нужно") and not game.upgrade_camp() and game.gold == 5000, "the tent must be level 3")
	camp.of("hq").level = 2
	assert(game.upgrade_structure("hq"))
	camp.step(config.spec("hq").level(3).build_seconds + 0.01)
	assert(camp.of("hq").level == 3 and camp.camp_block() == "")
	game.gold = 5000
	assert(game.upgrade_camp() and camp.camp_building() and game.gold == 5000 - third.cost)
	assert(not game.upgrade_camp() and game.gold == 5000 - third.cost, "a second press pays nothing")
	assert(not camp.start_camp_level() and camp.camp_left == third.build_seconds, "a second start changes nothing")
	var paid_gold: int = game.gold

	# ---- by night (a wave on) and then by day; level 2 works meanwhile
	preload("res://build/check-squad.gd").add_fighters(game, 2)
	var squad: Array = game.squad.fighters.duplicate()
	game.start_night()
	assert(game.phase == "night")
	for i in 10:
		game.step_camp(third.build_seconds * 0.05)
	assert(is_equal_approx(camp.camp_left, third.build_seconds * 0.5) and camp.camp_level == 2)
	assert(view.get_node("Defense/Palisade").visible and game.camp_guards.staff.size() == 3, "the survivors' camp works while the outpost is built")
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	game.start_day()
	if not game.perk_choices.is_empty():
		game.pick_perk(game.perk_choices[0])   # dawn offers perks and waits
	assert(game.phase == "day" and not game.paused)
	for i in 9:
		game.step_camp(third.build_seconds * 0.05)
	assert(is_equal_approx(camp.camp_left, third.build_seconds * 0.05) and camp.camp_level == 2)
	var phase: String = game.phase
	var night: int = game.night
	var remaining: int = game.remaining
	var phase_time: float = game.phase_time
	var hero_hp: float = game.hero_hp
	var gold: int = game.gold
	var weapons = game.weapons.duplicate()
	var fence_hp: float = camp.of("fence").hp
	var fence_max: float = camp.of("fence").max_hp

	# ---- the hero stands where the barracks will be: the level waits for the ground to clear, then comes in
	game.place_hero(Rules.CAMP_AT + Vector2(5.0, -8.2))
	assert(game.camp_site_busy(3))
	game.step_camp(third.build_seconds * 0.06)
	assert(camp.camp_level == 2 and camp.camp_building() and camp.camp_site_waiting(), "nothing appears over the hero")
	game.step_camp(1.0)
	assert(camp.camp_level == 2)
	game.place_hero(Rules.CAMP_AT + Vector2(0.2, 2.8))
	assert(not game.camp_site_busy(3))
	var grown := []
	camp.camp_grown.connect(func(level: int): grown.append(level))
	game.step_camp(0.1)
	assert(camp.camp_level == 3 and not camp.camp_building() and grown == [3])
	assert(game.phase == phase and game.night == night and game.remaining == remaining and game.phase_time == phase_time, "the wave and the hour stay")
	assert(game.hero_hp == hero_hp and game.weapons == weapons and game.gold == gold and game.active)
	assert(game.squad.fighters == squad, "the squad stays")
	assert(camp.of("fence").max_hp == fence_max + float(third.hp_bonus.fence) and camp.of("fence").hp == fence_hp + float(third.hp_bonus.fence))
	camp.camp_left = 0.0
	camp.step(5.0)
	assert(camp.camp_level == 3 and grown == [3], "built once")
	# a level that waits too long comes in anyway
	var held := CampState.new().setup(config)
	held.of("hq").level = 3
	held.camp_level = 2
	held.site_busy = func(_level: int) -> bool: return true
	assert(held.start_camp_level())
	held.step(third.build_seconds)
	assert(held.camp_level == 2 and held.camp_site_waiting())
	for i in ceili(config.level_clear_wait) + 1:
		held.step(1.0)
	assert(held.camp_level == 3, "the wait is bounded")

	# ---- the same scene: no new nodes; one perimeter; the outpost's objects, people and lights
	assert(game.camp_level() == view and game.camp_holder.get_child_count() == 1)
	assert(view.modules().size() == modules_before and count_nodes(view) == nodes_before, "nothing created in the scene")
	for module in outpost:
		var id := Camp.structure_of(module)
		assert(module.visible == (id == "" or Camp.level_of(module) <= camp.of(id).level), "%s shows at camp level 3" % module.name)
	assert(not view.get_node("Defense/Palisade").visible and not view.get_node("Defense/MainGate").visible, "the palisade is gone")
	assert(view.get_node("Defense/MetalFence").visible and view.get_node("Defense/MetalGate").visible)
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT + third.territory.position, third.territory.size))
	assert(game.camp_shelters(Rules.CAMP_AT + Vector2(-11.5, 11.5)) and not game.camp_shelters(Rules.CAMP_AT + Vector2(0.0, 12.9)))
	game.show_camp()
	assert(game.camp_guards.staff.size() == 5 and game.camp_guards.staff.has("Commander") and game.camp_guards.staff.has("Engineer"), "the outpost's four stand, the level-1 patient hidden (ADR-0031)")
	for person in game.camp_guards.staff.values():
		if bool(person.spec.get("patient", false)):
			continue
		assert(person.model.visible and person.role == "camp_staff" and not game.squad.fighters.has(person))
	var floods := view.electric_lights()
	assert(floods.size() == 3 and game.world.electric == floods)
	for lamp in floods:
		assert(Camp.camp_level_of(lamp) == 3 and lamp.light_cull_mask == Camp.PROP_LAYER and not lamp.shadow_enabled)
	assert(not view.get_node("Lighting/GateLampLight").visible, "the lamp posts' lights give way to the floodlights")

	# ---- sentries: one a tower, reporting one after another, on the platform; out of the zombies' reach
	game.hero_at = Rules.CAMP_AT + Vector2(0, 2)
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	game.camp_guards.step(game, camp, 0.05)
	assert(game.camp_guards.sentries_alive().size() <= 1, "the sentries do not all appear in one frame")
	for i in 40:
		game.camp_guards.step(game, camp, 0.1)
	var sentries: Array = game.camp_guards.sentries_alive()
	assert(sentries.size() == 4)
	for i in 4:
		var post: Vector3 = third.posts[i]
		assert(sentries[i].at.distance_to(Rules.CAMP_AT + Vector2(post.x, post.z)) < 0.01 and is_equal_approx(sentries[i].floor_height, post.y))
		assert(not game.camp_guards.alive().has(sentries[i]), "zombies do not hunt the sentries")
	assert(game.camp_guards.watch_count() == game.camp_guards.alive().size() + 4)
	# a zombie coming at the fence: a sentry sees it over the fence and shoots
	game.spawn_enemy("zombie")
	var foe = game.enemies[-1]
	foe.at = Rules.CAMP_AT + Vector2(17.0, -5.0)
	var shots: int = game.projectiles.size()
	for i in 20:
		game.camp_guards.step(game, camp, 0.1)
	assert(game.projectiles.size() > shots, "a sentry shoots over the metal fence")
	game.kill_enemy(game.enemies.find(foe), foe)

	# ---- the barracks: one more follower (a kind may come twice), its door opens the tent menu
	assert(game.squad.role_limit("follower") == Rules.SQUAD_MAX + 1)
	game.phase = "day"
	var third_kind = game.squad.place_outdoors(game, Rules.FIGHTERS[2], game.resolve_ground_actor(Rules.CAMP_AT + Vector2(3.0, 4.0), 0.3, 0.0))
	assert(game.squad.sign_recruit(game, third_kind) and game.squad.fighters.size() == Rules.SQUAD_MAX)
	game.phase = "day"
	for unit in game.squad.waiting:
		unit.model.queue_free()
	game.squad.waiting.clear()        # the forest's survivors count against the limit too
	var before: int = game.squad.waiting.size()
	game.squad.spawn_recruit(game, "follower", false)
	assert(game.squad.waiting.size() == before + 1, "a fourth follower can turn up")
	var fourth = game.squad.waiting[-1]
	assert(game.squad.recruit_block(game, fourth) == "")
	game.phase = "night"
	game.place_hero(door)
	assert(game.menu_spot() == "camp" and String(view.menu_marker_near(door, config.menu_reach).get_meta(&"report")) == "squad")
	game.set_camp_menu(false)
	game.toggle_camp_menu()
	assert(game.camp_menu_open and game.ui.camp_menu.tab == "camp", "the barracks' door opens the tent menu")
	game.set_camp_menu(false)
	game.hurt_structure("hq", 99999.0)
	assert(game.squad.role_limit("follower") == Rules.SQUAD_MAX and view.menu_marker_near(door, config.menu_reach) == null, "no barracks while the tent lies in ruins")
	game.gold = 99999
	assert(game.repair_structure("hq") and game.squad.role_limit("follower") == Rules.SQUAD_MAX + 1)

	# ---- the workshop: its bench opens the tent menu; repairs cost less while the supply point stands
	game.place_hero(bench)
	assert(game.menu_spot() == "camp" and not game.near_tent() and String(view.menu_marker_near(bench, config.menu_reach).get_meta(&"report")) == "repair")
	game.toggle_camp_menu()
	assert(game.camp_menu_open and game.ui.camp_menu.tab == "camp", "the workshop's bench opens the tent menu")
	game.set_camp_menu(false)
	game.hurt_structure("armory", 100.0)
	var full := camp.repair_price("armory")
	assert(game.workshop_discount() == float(third.effects.repair_discount))
	assert(game.structure_repair_price("armory") == maxi(1, ceili(full * (1.0 - float(third.effects.repair_discount)))))
	game.hurt_structure("supply", 99999.0)
	assert(game.workshop_discount() == 0.0 and game.structure_repair_price("armory") == maxi(1, ceili(full)), "no discount with the workshop in ruins")
	assert(not game.camp_guards.staff["Engineer"].model.visible, "the engineer steps away from the ruin")
	assert(game.repair_structure("supply") and game.repair_structure("armory"))
	assert(game.camp_guards.staff["Engineer"].model.visible)

	# ---- the shut metal gate: no way in on foot to the barracks' door or the workshop; E through it, both ways;
	# from its inner side the walk goes on to the door and the bench; zombies at the fence
	verify_gate(game, view, Rules.CAMP_AT + Vector2(-1.2, 15.0), [door, bench, Rules.CAMP_AT + Vector2(0.2, 2.8), Rules.CAMP_AT + Vector2(7.2, -1.0)])
	game.squad.update_navigation(game)
	var inner := Camp.gate_spot(view.gates[0], Rules.CAMP_AT, game.GATE_CLEARANCE)
	for goal in [door, bench, Rules.CAMP_AT + Vector2(0.2, 2.8), Rules.CAMP_AT + Vector2(7.2, -1.0)]:
		var path: PackedVector2Array = game.squad.path_between(inner, goal, false)
		assert(path.size() > 1 and path[-1].distance_to(goal) < 1.0, "a path from the gate to %s" % (goal - Rules.CAMP_AT))
		for i in range(1, path.size()):
			for step in 9:
				var at: Vector2 = path[i - 1].lerp(path[i], step / 8.0)
				assert(not view.blocked(at, 0.12), "the path keeps off the boxes at %s" % (at - Rules.CAMP_AT))
	game.spawn_enemy("zombie")
	foe = game.enemies[-1]
	foe.at = Rules.CAMP_AT + Vector2(5.0, 12.5)
	foe.attack = 0.0
	foe.strike_time = -1.0
	game.camp_closed_now = game.camp_closed()
	game.resolve_enemy_hits(foe)
	assert(game.camp_plate_distance(foe.at) >= foe.radius - 0.01 and foe.strike_structure == CampState.FENCE)
	game.hurt_structure("fence", 99999.0)
	assert(not view.get_node("Defense/MetalFence").visible and not game.camp_shelters(Rules.CAMP_AT))
	assert(not view.get_node("Defense/Palisade").visible, "the breach does not bring the palisade back")
	game.gold = 99999
	assert(game.repair_structure("fence") and view.get_node("Defense/MetalFence").visible)
	game.kill_enemy(game.enemies.find(foe), foe)
	verify_towers(game, view)

	# ---- unloaded and loaded again: level 3 once; a snapshot brings it back
	game.hero_at = Rules.CAMP_AT + Vector2(90, 90)
	game.unload_camp_view()
	game.load_camp_view()
	view = game.camp_level()
	assert(game.camp_holder.get_child_count() == 1 and view.modules().size() == modules_before)
	assert(view.get_node("Defense/MetalFence").visible and not view.get_node("Defense/Palisade").visible)
	assert(game.camp_guards.staff.size() == 5 and view.electric_lights().size() == 3)
	var saved := camp.snapshot()
	camp.reset()
	game.show_camp()
	assert(not view.get_node("Defense/MetalFence").visible)
	camp.restore(saved)
	game.show_camp()
	assert(camp.camp_level == 3 and view.get_node("Defense/MetalFence").visible)

## The outpost's watchtowers (ADR-0025): E at a stairs' foot puts the hero on the deck beside the sentry, the deck
## holds him and keeps him inside its railing, the camera stays under the roof, he shoots over the fence from there,
## zombies cannot reach him, the squad waits at the stairs' foot; E (or the touch button) brings him down; a tower
## gone from under him drops him at its foot.
func verify_towers(game, view: Camp) -> void:
	assert(view.towers.size() == 4)
	for follower in game.squad.fighters:
		assert(follower != null)
	for tower: Dictionary in view.towers:
		var deck: Rect2 = tower.deck
		assert(not view.blocked(tower.foot, 0.32), "the stairs' foot is free at %s" % (tower.foot - Rules.CAMP_AT))
		assert(view.blocked(deck.get_center(), 0.32), "the tower's legs block the ground under its deck")
		assert(absf(float(tower.floor) - 2.92) < 0.01 and float(tower.ceiling) - float(tower.floor) >= 1.6, "headroom on the deck")
		game.place_hero(game.resolve_hero(tower.foot))
		assert(not game.tower_at_hero().is_empty() and game.ui.context_action().get("do", "") == "tower")
		assert(game.ui.tower_prompt(true) == "E  Подняться на вышку")
		game.interact_nearby()
		assert(not game.hero_tower.is_empty() and deck.has_point(game.hero_at), "E takes the hero up")
		assert(is_equal_approx(game.hero_floor, float(tower.floor)) and game.ui.tower_prompt(true) == "E  Спуститься")
		assert(game.gate_at_hero().is_empty(), "no gate from the deck")
		for sentry in game.camp_guards.sentries:
			if sentry != null and deck.grow(1.0).has_point(sentry.at):
				assert(game.hero_at.distance_to(sentry.at) >= game.PLAYER_RADIUS + Squad.RADIUS - 0.01, "the hero stands beside the sentry")
		# the deck holds him: no fall, no walking off it however he runs
		game.move_velocity = (deck.get_center() - tower.foot).normalized() * 30.0
		for i in 40:
			game.move_local = Vector2(0, -6.0)
			game.step_player(0.05)
			assert(deck.grow(0.01).has_point(game.hero_at) and absf(game.hero_altitude() - float(tower.floor)) < 0.01, "the deck holds the hero")
		# the camera looks at him from under the roof, never from inside or above it
		for pitch in [0.2, 0.8, 1.3]:
			game.world.camera.pitch = pitch
			game.update_camera(0.0, true)
			var eye: Vector3 = game.world.camera.global_position
			assert(eye.y < float(tower.ceiling) - 0.05 or not (tower.roof as Rect2).has_point(Vector2(eye.x, eye.z)), "the camera stays under the roof (pitch %s)" % pitch)
		game.world.camera.pitch = deg_to_rad(15)
		# he sees over the fence from the deck; a zombie at the tower's foot cannot hit him
		var out: Vector2 = (deck.get_center() - Rules.CAMP_AT).normalized()
		var far := deck.get_center() + out * 12.0
		assert(game.obstacle_hit(Vector3(game.hero_at.x, game.muzzle_height(), game.hero_at.y), Vector3(far.x, 1.0, far.y), null, 0.065) > 1.0, "the hero shoots over the fence from the deck")
		assert(absf(game.hero_altitude() - 0.0) >= 0.66, "a zombie on the ground does not reach the deck")
		# the squad waits below, at the stairs' foot
		assert(game.squad_anchor() == tower.foot and Squad.slot_position(game, 0).distance_to(tower.foot) < 2.5)
		game.ui.use_context()
		assert(game.hero_tower.is_empty() and game.hero_altitude() == 0.0 and game.hero_at.distance_to(tower.foot) < 0.5, "the touch button brings him down")
	# a tower gone from under him (the camp level gone, a new run): he lands at its foot
	var first: Dictionary = view.towers[0]
	game.place_hero(game.resolve_hero(first.foot))
	game.use_tower()
	assert(not game.hero_tower.is_empty())
	first.module.visible = false
	view.rebuild_towers()
	game.step_player(0.05)
	assert(game.hero_tower.is_empty() and game.hero_altitude() < 0.01 and game.hero_at.distance_to(first.foot) < 0.5, "a tower gone drops him at its foot")
	first.module.visible = true
	view.rebuild_towers()
	game.place_hero(Rules.CAMP_AT + Vector2(0.2, 2.8))

## A camp level's shut gate (ADR-0025): no path from `outside` to any of `goals`; E at its inner side takes the hero
## and the followers with him out, the touch button brings them back in; a follower left outside walks to the gate
## and comes through on his own; nobody chases a zombie through it; away from it there is no prompt.
func verify_gate(game, view: Camp, outside: Vector2, goals: Array) -> void:
	game.squad.update_navigation(game)
	for goal: Vector2 in goals:
		assert(game.squad.path_between(outside, goal, false).is_empty(), "no way in past the shut gate to %s" % (goal - Rules.CAMP_AT))
	assert(game.camp_gated() and view.gates.size() == 1)
	for e in game.enemies.duplicate():
		game.kill_enemy(game.enemies.find(e), e)
	var had: Array = game.squad.fighters.duplicate()
	if had.is_empty():
		preload("res://build/check-squad.gd").add_fighters(game, 2)    # sent away again at the end
	var gate: Dictionary = view.gates[0]
	var inner := Camp.gate_spot(gate, Rules.CAMP_AT, game.GATE_CLEARANCE)
	var outer := Camp.gate_spot(gate, Rules.CAMP_AT, game.GATE_CLEARANCE, true)
	assert(game.inside_gates(inner) and not game.inside_gates(outer))
	assert(not game.gate_between(inner, outer).is_empty() and game.gate_between(inner, Rules.CAMP_AT).is_empty())
	game.place_hero(inner + Vector2(0.0, 0.0))
	game.direction = -gate.inward
	for slot in game.squad.fighters.size():
		game.squad.place(game, game.squad.fighters[slot], game.resolve_ground_actor(inner - gate.inward * 1.4 + gate.along * (slot - 0.5) * 1.2, 0.32, 0.0))
	game.ui.refresh()
	assert(game.ui.context_action().get("do", "") == "gate" and game.ui.gate_prompt(true) == "E  Выйти из лагеря")
	game.interact_nearby()
	assert(not game.inside_gates(game.hero_at) and game.hero_at.distance_to(outer) < 0.6, "E takes the hero out (%s)" % (game.hero_at - Rules.CAMP_AT))
	for unit in game.squad.fighters:
		assert(not game.inside_gates(unit.at) and not view.blocked(unit.at, 0.3), "%s comes out with the hero" % unit.spec.name)
	assert(game.ui.gate_prompt(false) == "Войти в лагерь")
	game.ui.use_context()
	assert(game.inside_gates(game.hero_at) and game.hero_at.distance_to(inner) < 0.6, "the touch button brings the hero in")
	for unit in game.squad.fighters:
		assert(game.inside_gates(unit.at), "%s comes in with the hero" % unit.spec.name)
	# a follower left outside finds the gate and comes in to the hero by himself
	var straggler = game.squad.fighters[0]
	game.place_hero(Rules.CAMP_AT + Vector2(0.2, 2.8))
	game.squad.place(game, straggler, game.resolve_ground_actor(outer + Vector2(3.5, 2.5), 0.32, 0.0))
	assert(not game.inside_gates(straggler.at))
	for i in 240:
		game.squad.step(game, 0.05)
	assert(game.inside_gates(straggler.at) and straggler.at.distance_to(game.hero_at) < 4.0, "the straggler comes through the gate (%s)" % (straggler.at - Rules.CAMP_AT))
	assert(game.gate_at_hero().is_empty() and game.ui.context_action().get("do", "") != "gate", "no gate prompt away from it")
	# the camp's own guards stay inside (they never pass the gate)
	for unit in game.camp_guards.alive():
		assert(game.inside_gates(unit.at), "%s keeps inside" % unit.spec.name)
	for unit in game.squad.fighters.duplicate():
		if not had.has(unit):
			game.squad.fighters.erase(unit)
			unit.model.queue_free()

static func count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += count_nodes(child)
	return total
