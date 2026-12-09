extends SceneTree
## The whole camp's level (ADR-0018): the survivors' camp (level 2) built from the tent menu on top of the five
## structures. Scenarios: the first level as before; the requirement and the price paid once; a second press and a
## second start do nothing; the timer runs by day and by night and waits while the tent lies in ruins; when it is
## done the territory, palisade, zones, lamps and people come in without a new scene or duplicates, and the wave,
## the hour, money, health, weapons, squad and structures stay (no free repair); the medical ward heals, the
## armory's counter opens the same shop, the guard post adds a guard on the new route, the lamps burn at night;
## allies find the way in through the entrance, zombies stop at the palisade and come in through the breach; the
## area unloaded and loaded again, a snapshot restored and a new run show exactly their level.

const Rules = preload("res://scripts/rules.gd")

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
	assert(config.max_camp_level() == 2)
	var second: CampLevelSpec = config.camp_level(2)
	assert(second.cost > 0 and second.build_seconds > 0.0 and second.title == "Лагерь выживших")
	assert(second.territory.encloses(config.territory(1)) and second.territory.size.x > config.territory(1).size.x)
	assert(int(second.requires.get("hq", 0)) == 2 and int(second.effects.get("guards", 0)) == 1)

	# ---- the first level as before: 10 x 10 plate, nothing of level 2 shown, no staff, no lamps
	assert(camp.camp_level == 1 and not camp.camp_building())
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT - Vector2(5, 5), Vector2(10, 10)))
	var level_two: Array[Node3D] = view.modules().filter(func(module): return Camp.camp_level_of(module) == 2)
	assert(level_two.size() >= 30)
	for module in level_two:
		assert(not module.visible, "%s waits for the second level" % module.name)
	assert(game.camp_guards.staff.is_empty() and view.electric_lights().is_empty() and game.world.electric.is_empty())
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

	# ---- the same scene shows the level: no new camp, no duplicates; territory, staff, lamps
	assert(game.camp_level() == view and game.camp_holder.get_child_count() == 1)
	assert(view.modules().size() == modules_before and count_nodes(view) == nodes_before, "nothing created in the scene")
	for module in level_two:
		var id := Camp.structure_of(module)
		assert(module.visible == (id == "" or Camp.level_of(module) <= camp.of(id).level), "%s shows at camp level 2" % module.name)
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT + second.territory.position, second.territory.size))
	assert(game.camp_shelters(Rules.CAMP_AT + Vector2(-8.5, 8.5)) and not game.camp_shelters(Rules.CAMP_AT + Vector2(0, 9.6)))
	assert(game.camp_guards.staff.size() == 2)
	var staff: Array = game.camp_guards.staff.values()
	for person in staff:
		assert(person.model.visible and person.model.is_inside_tree() and person.role == "camp_staff")
		assert(not game.squad.fighters.has(person) and not game.camp_guards.alive().has(person), "staff are nobody's target")
	game.show_camp()
	game.show_camp()
	assert(game.camp_guards.staff.size() == 2 and game.camp_guards.staff.values() == staff, "no second medic")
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

	# ---- paths: allies walk in through the entrance; the palisade is not crossed
	game.squad.update_navigation(game)
	var outside := Rules.CAMP_AT + Vector2(-0.4, 12.0)
	for goal in [Rules.CAMP_AT + Vector2(0.2, 2.8), Rules.CAMP_AT + Vector2(-5.4, -5.0), counter, Rules.CAMP_AT + Vector2(-6.4, 2.4)]:
		var path: PackedVector2Array = game.squad.path_between(outside, goal, false)
		assert(path.size() > 1 and path[-1].distance_to(goal) < 1.0, "a path in to %s" % (goal - Rules.CAMP_AT))
		for i in range(1, path.size()):
			for step in 9:
				var at: Vector2 = path[i - 1].lerp(path[i], step / 8.0)
				assert(not view.blocked(at, 0.12), "the path keeps off the boxes at %s" % (at - Rules.CAMP_AT))
		var entered := false
		for point in path:
			var local: Vector2 = point - Rules.CAMP_AT
			if absf(local.y - 9.18) < 0.6:
				assert(local.x > -1.9 and local.x < 1.1, "in through the foot entrance, not over the palisade (%s)" % local)
				entered = true
		assert(entered)
	# zombies: the plate (the palisade line) stops them while the fence stands, the breach lets them in
	game.spawn_enemy("zombie")
	var foe = game.enemies[-1]
	foe.at = Rules.CAMP_AT + Vector2(3.0, 9.25)
	foe.attack = 0.0
	foe.strike_time = -1.0
	game.camp_closed_now = game.camp_closed()
	game.resolve_enemy_hits(foe)
	assert(game.camp_plate_distance(foe.at) >= foe.radius - 0.01 and foe.strike_structure == CampState.FENCE)
	game.hurt_structure("fence", 99999.0)
	assert(not game.camp_closed() and not view.get_node("Defense/Palisade").visible and not game.camp_shelters(Rules.CAMP_AT))
	game.gold = 99999
	assert(game.repair_structure("fence") and view.get_node("Defense/Palisade").visible)
	game.kill_enemy(game.enemies.find(foe), foe)

	# ---- a ruined structure's person steps away, back once it is restored
	game.hurt_structure("medpost", 99999.0)
	assert(not game.camp_guards.staff["Medic"].model.visible and game.camp_guards.staff.size() == 2)
	assert(game.repair_structure("medpost") and game.camp_guards.staff["Medic"].model.visible)

	# ---- the area unloaded and loaded again shows level 2, once; a snapshot brings the level back
	game.hero_at = Rules.CAMP_AT + Vector2(90, 90)
	game.unload_camp_view()
	assert(game.camp_plate().size == second.territory.size, "the plate keeps its level with the area unloaded")
	game.load_camp_view()
	view = game.camp_level()
	assert(game.camp_holder.get_child_count() == 1 and view.modules().size() == modules_before)
	assert(view.get_node("Defense/Palisade").visible and view.plate().size == second.territory.size)
	assert(game.camp_guards.staff.size() == 2)
	var saved := camp.snapshot()
	camp.reset()
	game.show_camp()
	assert(not view.get_node("Defense/Palisade").visible)
	camp.restore(saved)
	game.show_camp()
	assert(camp.camp_level == 2 and view.get_node("Defense/Palisade").visible)

	# ---- a new run: the first level again, the staff gone
	game.exit_to_menu()
	game.start_game()
	view = game.camp_level()
	assert(game.camp.camp_level == 1 and game.camp_guards.staff.is_empty())
	assert(game.camp_plate() == Rect2(Rules.CAMP_AT - Vector2(5, 5), Vector2(10, 10)))
	for module in view.modules():
		if Camp.camp_level_of(module) == 2:
			assert(not module.visible)
	for light in view.electric_lights(true):
		assert(not light.visible)
	print("PASS camp levels: first level as before, tent first, price paid once, timer by day and night and paused with the tent in ruins, level 2 in the same scene without duplicates, wave/hour/money/health/weapons kept, no free repair, ward heals, counter opens the shop, +1 guard on the new route, lamps at night, paths in through the entrance, palisade and breach, staff away while in ruins, unload/load and snapshot, new run at level 1")
	quit()

static func count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += count_nodes(child)
	return total
