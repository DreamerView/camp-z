extends SceneTree

const Infrastructure = preload("res://scripts/infrastructure.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const Rules = preload("res://scripts/rules.gd")
const Squad = preload("res://scripts/squad.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.run_seed = 43
	game.start_game()
	game.set_physics_process(false)
	game.gold = 10000
	var infra: Infrastructure = game.infrastructure
	var plots := {}
	var specialists := 0
	for unit: Squad.Fighter in game.squad.waiting:
		var plot: Array = unit.home_plot[0]
		assert(not plots.has(plot[0]) and not unit.model.visible)
		plots[plot[0]] = true
		if unit.spec.has("assignment"):
			specialists += 1
			assert(unit.anim != null, "provided skeleton uses the shared clips")
	assert(specialists + infra.reserve.size() == 9)
	assert(not infra.can_buy("m4_patrol") and infra.can_buy("m4"))
	var follower: Squad.Fighter = game.squad.waiting[0]
	assert(game.squad.sign_recruit(game, follower))
	var doctors: Array[Squad.Fighter] = []
	for unit: Squad.Fighter in game.squad.waiting:
		if unit.spec.get("assignment", "") == "hospital":
			doctors.append(unit)
	assert(doctors.size() == 2)
	for doctor in doctors:
		discover(game, doctor)
	game.place_hero(Vector2.ZERO)
	run_until(game, func(): return infra.operational("hospital"), 70)
	assert(infra.operational("hospital"), worker_positions(infra))
	var injured: Array[Squad.Fighter] = []
	for unit: Squad.Fighter in game.squad.waiting:
		if unit.spec.has("assignment"):
			injured.append(unit)
	for unit in injured:
		discover(game, unit)
	game.place_hero(Vector2.ZERO)
	run_until(game, func(): return infra.operational("power") and infra.operational("police"), 380)
	assert(infra.operational("power") and infra.operational("police"), worker_positions(infra))
	print("PASS infrastructure routes: both doctors, police and electricians reach their stations")
	assert(infra.electricity() == 1.0 and infra.can_buy("m4_patrol") and not infra.can_buy("m4_marksman"))
	game.equip("m4_patrol")
	assert(game.weapon == "m4_patrol" and is_instance_valid(game.weapon_model))
	var clinic: Infrastructure.Site = infra.sites.hospital
	var police: Infrastructure.Site = infra.sites.police
	var power: Infrastructure.Site = infra.sites.power
	game.place_hero(clinic.at)
	game.hero_hp = 25.0
	game.squad.place(game, follower, clinic.at + Vector2.RIGHT)
	follower.hp = 15.0
	infra.step_services(game, 1.0)
	assert(game.hero_hp > 25.0 and follower.hp > 15.0)
	game.place_hero(police.at)
	game.armor = 0.0
	game.ammo = 0
	infra.step_services(game, 1.0)
	assert(game.armor > 0.0 and game.ammo > 0)
	game.interact_nearby()
	assert(police.level == 2 and infra.can_buy("m4_marksman") and infra.weapon_price("m4_patrol") == 271)
	assert(infra.reserve.any(func(spec): return spec.get("assignment") == "police"))
	game.spawn_enemy("zombie")
	var enemy = game.enemies[0]
	enemy.at = Homes.site_point(police.plot, Vector2(6.66, 1.0))
	enemy.attack = 0.0
	enemy.damage = 10000.0
	game.place_hero(Vector2.ZERO)
	game.resolve_enemy_hits(enemy)
	assert(enemy.strike_kind == "site", "a zombie can attack the station perimeter")
	game.advance_enemy_strike(enemy, enemy.strike_impact + 0.02)
	assert(police.hp == 0.0 and not infra.can_buy("m4_marksman") and infra.operational("hospital") and infra.electricity() == 1.0)
	game.place_hero(police.at)
	game.interact_nearby()
	assert(police.level == 2 and infra.can_buy("m4_marksman"))
	game.place_hero(power.at)
	game.interact_nearby()
	assert(infra.electricity() == 1.25)
	var patient := Infrastructure.Worker.new()
	patient.unit = follower
	patient.site = police
	patient.state = "bed"
	infra.workers.insert(0, patient)
	for seconds in [29.9, 0.1]:
		power.level = 1
		infra.step_services(game, seconds)
		assert((patient.state == "work") == (seconds < 1.0))
	power.level = 2
	patient.state = "bed"
	patient.treatment = 0.0
	infra.hurt(game, power, power.max_hp, enemy)
	infra.step_services(game, 59.9)
	assert(patient.state == "bed" and infra.electricity() == 0.0)
	infra.step_services(game, 0.1)
	assert(patient.state == "work")
	infra.workers.erase(patient)
	var camp: Infrastructure.Site = infra.sites.camp
	game.place_hero(camp.at)
	for level in range(2, 6):
		game.interact_nearby()
		assert(camp.level == level and game.squad_capacity() == mini(level, 3) * Rules.SQUAD_MAX)
		assert(game.squad.guards.filter(func(unit): return unit.post_id == "camp").size() == level - 1)
	for site in infra.stations:
		game.place_hero(site.at)
		while site.hp < site.max_hp:
			game.interact_nearby()
		while site.level < Infrastructure.MAX_LEVEL:
			game.interact_nearby()
	for round in 10:
		game.place_hero(Vector2.ZERO)
		infra.step(game, 0.1)
		var waiting: Array = game.squad.waiting.duplicate()
		for unit: Squad.Fighter in waiting:
			if unit.spec.has("assignment"):
				discover(game, unit)
			else:
				assert(game.squad.sign_recruit(game, unit))
	game.place_hero(Vector2.ZERO)
	run_until(game, func(): return infra.workers.size() == 18 and game.squad.guards.size() == 16 and infra.stations.all(func(site): return site.residents == 6), 180)
	assert(infra.workers.size() == 18 and infra.stations.all(func(site): return site.residents == 6), worker_positions(infra))
	assert(game.squad.guards.size() == 16, worker_positions(infra))
	assert(infra.electricity() == 2.0 and infra.power_support() > 2.0)
	assert(infra.can_buy("m14_elite") and infra.weapon_price("m14_elite") == 452)
	assert(game.squad.fighters.size() == 9)
	var guard: Squad.Fighter = game.squad.guards[0]
	game.squad.hurt(game, guard, 1000.0)
	assert(not game.squad.guards.has(guard) and game.squad.fighters.size() == 9)
	game.place_hero(camp.at)
	game.hurt_camp(game.camp_max_hp)
	assert(game.squad.fighters.has(follower) and infra.operational("hospital"))
	game.interact_nearby()
	assert(game.camp_operational() and camp.level == 5)
	game.start_game()
	assert(infra.sites.camp.level == 1 and game.squad.guards.is_empty() and not infra.operational("hospital"))
	print("PASS infrastructure: hidden specialists, autonomous arrivals, treatment, power, supply, gated weapons, siege, repair and camp levels")
	quit()

func discover(game, unit: Squad.Fighter) -> void:
	game.place_hero(unit.at + Vector2(0.14, 0.0))
	game.hero_floor = unit.floor_height
	assert(game.squad.nearby_recruit(game, true) == unit)
	game.infrastructure.step(game, 0.1)
	assert(not game.squad.waiting.has(unit))

func run_until(game, reached: Callable, seconds: int) -> void:
	for tick in seconds * 30:
		if reached.call():
			return
		game.infrastructure.step(game, 1.0 / 30.0)

func worker_positions(infra: Infrastructure) -> String:
	var result := PackedStringArray()
	for person in infra.workers:
		result.append("%s %s %s %s door %d" % [person.unit.spec.name, person.state, person.unit.at, person.unit.floor_height, person.entry_index])
	return "; ".join(result)
