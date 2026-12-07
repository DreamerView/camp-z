extends RefCounted

const Homes = preload("res://scripts/residence_layout.gd")
const Rules = preload("res://scripts/rules.gd")
const Squad = preload("res://scripts/squad.gd")
const World = preload("res://scripts/world.gd")
const MAX_LEVEL := 5
const TASK_INTERVAL := 0.1
const SERVICE_REACH := 4.3
const GUARDS := ["staff_guard_1", "staff_guard_2"]
const STAFF_MODELS := [
	"staff_doctor_1", "staff_doctor_2", "staff_cop_1", "staff_cop_2",
	"staff_electric_1", "staff_electric_2", "staff_guard_1", "staff_guard_2",
]
const RARE_LEVELS := {"m4_patrol": 1, "m4_marksman": 2, "ak47_veteran": 3, "shotgun_riot": 4, "m14_elite": 5}
const ROLES := {"hospital": "Врач", "police": "Полицейский", "power": "Электрик"}
const TITLES := {"camp": "Лагерь", "hospital": "Больница", "police": "Участок", "power": "Электростанция"}
const BASE_HP := {"camp": 380.0, "hospital": 480.0, "police": 550.0, "power": 640.0}
const ENTRY := {
	"hospital": [Vector2(5.45, -1.02), Vector2(3.85, -1.02), Vector2(0.55, -1.02), Vector2(0.55, 0.02), Vector2(-1.28, 0.02)],
	"police": [Vector2(7.12, 0), Vector2(3.15, 0), Vector2(-1.08, 0)],
	"power": [Vector2(11.95, 0), Vector2(7.25, 0), Vector2(2.55, 0), Vector2(-1.40, 0)],
}
const WORK_PLACES := {
	"hospital": [Vector2(-1.49, -0.62), Vector2(-1.49, 0.48), Vector2(-1.49, 1.08), Vector2(-1.49, -1.23), Vector2(-1.49, 1.75), Vector2(-1.49, -1.88)],
	"police": [Vector2(-1.34, -0.91), Vector2(-1.75, 1.85), Vector2(-2.27, 0.10), Vector2(-2.54, 1.87), Vector2(-1.04, 2.81), Vector2(-1.18, 3.37)],
	"power": [Vector2(-2.6, -0.64), Vector2(-3.65, 1.19), Vector2(-5.0, 0.81), Vector2(-6.45, 0.65), Vector2(-6.46, -0.82), Vector2(-5.1, -1.30)],
}
const CLINIC_BEDS := [Vector2(-2.17, 0.04), Vector2(-2.14, -0.60), Vector2(-2.14, -1.15), Vector2(-2.07, 1.16), Vector2(-2.09, -1.76)]

class Site:
	var id: String
	var level := 1
	var hp: float
	var max_hp: float
	var plot: Array
	var entry := PackedVector2Array()
	var at: Vector2
	var residents := 0
	var next_desk := 0
	var guards_issued := 0
	var local_half := Vector2.ZERO
	var light: OmniLight3D
	var center: Vector2

	func edge(attempt: Vector2) -> Vector2:
		var in_plot := Homes.local_point(plot, attempt)
		return Homes.site_point(plot, in_plot.clamp(-local_half, local_half))

class Worker:
	var unit: Squad.Fighter
	var site: Site
	var state := "rescued"
	var entry_index := 0
	var treatment := 0.0
	var guard := false
	var desk := Vector2.INF
	var bed := -1

var sites: Dictionary[String, Site] = {}
var stations: Array[Site] = []
var workers: Array[Worker] = []
var reserve: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var task_left := 0.0
var supply := 0.0
var searched: Dictionary = {}
var filled_beds := 0

func reset() -> void:
	sites.clear()
	stations.clear()
	workers.clear()
	reserve.clear()
	task_left = TASK_INTERVAL
	supply = 0.0
	searched.clear()
	filled_beds = 0

func start(game, run_seed: int) -> void:
	if run_seed == 0:
		rng.randomize()
	else:
		rng.seed = run_seed ^ 60110
	add_site("camp")
	sites.camp.at = game.camp_level().interact_point()
	for i in Homes.STATIONS.size():
		var id: String = ["hospital", "power", "police"][i]
		var site := add_site(id)
		site.plot = Homes.STATIONS[i]
		site.center = site.plot[1]
		site.local_half = Vector2(site.plot[3]) * 0.5
		for point: Vector2 in ENTRY[id]:
			site.entry.append(Homes.site_point(site.plot, point))
		site.at = site.entry[0]
		stations.append(site)
		site.light = OmniLight3D.new()
		site.light.position = World.to_3d(site.at, 3.8)
		site.light.omni_range = 10.0
		site.light.light_color = Color("#ffe4ab")
		site.light.visible = false
		game.field.add_child(site.light)
	for id: String in ["hospital", "police", "power"]:
		for index in 2:
			reserve.append(staff_spec(id, index))
	for i in stations.size():
		reserve.append(guard_spec(stations[i].id, i))
	place_waiting(game)

func add_site(id: String) -> Site:
	var site := Site.new()
	site.id = id
	site.max_hp = BASE_HP[id]
	site.hp = site.max_hp
	sites[id] = site
	return site

func staff_spec(id: String, index: int) -> Dictionary:
	var prefix: String = {"hospital": "doctor", "police": "cop", "power": "electric"}[id]
	return {"name": ROLES[id], "model": "staff_%s_%d" % [prefix, index % 2 + 1], "assignment": id}

func guard_spec(id: String, index: int) -> Dictionary:
	return {
		"name": "Охранник", "model": GUARDS[index % GUARDS.size()], "assignment": id, "guard": true,
		"weapon": "m4", "hp": 100, "armor": 25, "speed": 5.1, "sight": 14.0, "range": 9.0,
		"damage": 24.0, "interval": 0.9, "pellets": 1,
	}

func place_waiting(game) -> void:
	if reserve.is_empty():
		return
	var free_plots := Homes.HOUSES.duplicate()
	for unit in game.squad.waiting:
		free_plots.erase(unit.home_plot[0])
	for plot: Array in free_plots.duplicate():
		var center: Vector2 = plot[1]
		if game.hero_at.distance_squared_to(center) < 100.0:
			free_plots.erase(plot)
	while not free_plots.is_empty() and not reserve.is_empty():
		var site: Array = free_plots.pop_at(rng.randi_range(0, free_plots.size() - 1))
		var spots: Array = Homes.RECRUIT_SPOTS[site[0]]
		game.squad.place_recruit(game, site, spots[rng.randi_range(0, spots.size() - 1)], reserve.pop_front())

func rescue(game, unit: Squad.Fighter) -> void:
	game.squad.waiting.erase(unit)
	var person := Worker.new()
	person.unit = unit
	person.site = sites[String(unit.spec.assignment)]
	person.guard = bool(unit.spec.get("guard", false))
	workers.append(person)
	if person.guard or person.site.id != "hospital":
		person.state = "injured"
		game.ui.notice("%s ранен. Для лечения нужна действующая больница" % unit.spec.name)
	else:
		person.state = "work"
		game.ui.notice("Врач найден и направляется в больницу")

func operational(id: String) -> bool:
	var site: Site = sites.get(id)
	return site != null and site.hp > 0.0 and site.residents >= 2

func electricity() -> float:
	return 1.0 + float(sites.power.level - 1) * 0.25 if operational("power") else 0.0

func power_support() -> float:
	var power := electricity()
	return power * (1.0 + float(sites.power.residents - 2) * 0.06) if power > 0.0 else 0.0

func rate(id: String) -> float:
	var site: Site = sites[id]
	return 1.0 + float(site.level - 1) * 0.17 + float(maxi(0, site.residents - 2)) * 0.11

func step(game, delta: float) -> void:
	for index in range(workers.size() - 1, -1, -1):
		step_worker(game, workers[index], delta)
	task_left -= delta
	if task_left > 0.0:
		return
	task_left += TASK_INTERVAL
	search_house(game)
	var candidate: Squad.Fighter = game.squad.nearby_recruit(game, true)
	if candidate != null:
		rescue(game, candidate)
	place_waiting(game)
	admit_patients()
	step_services(game, TASK_INTERVAL)

func search_house(game) -> void:
	for plot: Array in Homes.HOUSES:
		if searched.has(plot[0]) or game.hero_at.distance_squared_to(plot[1]) > 30.0:
			continue
		var room: Rect2 = Homes.RECRUIT_ROOMS[plot[0]]
		if room.has_point(Homes.local_point(plot, game.hero_at)) and absf(game.hero_altitude() - 0.0) < 1.9:
			searched[plot[0]] = true
			game.gold += 15
			game.ui.notice("Припасы в доме · +15 золота")
			return

func admit_patients() -> void:
	if not operational("hospital") or filled_beds == (1 << sites.hospital.level) - 1:
		return
	for person in workers:
		if person.state != "injured":
			continue
		for bed in sites.hospital.level:
			if (filled_beds & (1 << bed)) == 0:
				filled_beds |= 1 << bed
				person.bed = bed
				person.state = "clinic"
				break

func step_worker(game, person: Worker, delta: float) -> void:
	var unit := person.unit
	if person.state in ["injured", "bed", "stationed"]:
		if unit.anim != null and game.hero_at.distance_squared_to(unit.at) < 144.0:
			unit.anim.move(0.0, delta)
		return
	unit.path_delay -= delta
	var before := unit.at
	if person.state == "clinic_bed" or person.state == "clinic_exit":
		var clinic: Site = sites.hospital
		var goal := Homes.site_point(clinic.plot, CLINIC_BEDS[person.bed]) if person.state == "clinic_bed" else clinic.entry[person.entry_index]
		game.squad.move_toward_goal(game, unit, goal, delta, -1.0, false)
		game.squad.update_model(game, unit, before, delta)
		if unit.at.distance_squared_to(goal) < 0.12:
			if person.state == "clinic_bed":
				person.state = "bed"
			elif person.entry_index == 0:
				person.state = "work"
			else:
				person.entry_index -= 1
		return
	if person.state == "desk":
		game.squad.move_toward_goal(game, unit, person.desk, delta, -1.0, false)
		game.squad.update_model(game, unit, before, delta)
		if unit.at.distance_squared_to(person.desk) < 0.30:
			person.state = "stationed"
			person.site.residents += 1
			if person.site.residents == 2 and person.site.hp > 0.0:
				game.ui.notice("%s работает" % TITLES[person.site.id])
		return
	if game.squad.follow_through_door(game, unit, delta, true):
		game.squad.update_model(game, unit, before, delta)
		return
	var target: Site = sites.hospital if person.state == "clinic" else person.site
	if person.guard and person.state == "work":
		var post := guard_post(target, target.guards_issued)
		game.squad.move_toward_goal(game, unit, post, delta)
		game.squad.update_model(game, unit, before, delta)
		if unit.at.distance_squared_to(post) < 0.64:
			assign_guard(game, target, unit)
			workers.erase(person)
		return
	var point := target.entry[person.entry_index]
	game.squad.move_toward_goal(game, unit, point, delta, -1.0, person.entry_index == 0)
	game.squad.update_model(game, unit, before, delta)
	if unit.at.distance_squared_to(point) > 0.18:
		return
	person.entry_index += 1
	if person.entry_index < target.entry.size():
		return
	person.entry_index = 0
	if person.state == "clinic":
		person.state = "clinic_bed"
	else:
		person.desk = Homes.site_point(target.plot, WORK_PLACES[target.id][target.next_desk])
		target.next_desk += 1
		person.state = "desk"

func step_services(game, delta: float) -> void:
	var power := power_support()
	for site in stations:
		var lit: bool = power > 0.0 and site.hp > 0.0 and game.phase == "night"
		if site.light.visible != lit:
			site.light.visible = lit
		if lit:
			site.light.light_energy = 0.8 * power
	if operational("hospital"):
		var factor := rate("hospital") * (maxf(1.0, power) if power > 0.0 else 0.5)
		var slots: int = sites.hospital.level
		for person in workers:
			if slots == 0:
				break
			if person.state != "bed":
				continue
			slots -= 1
			person.treatment += delta * factor / 30.0
			if person.treatment >= 1.0 - 0.00001:
				if person.bed >= 0:
					filled_beds &= ~(1 << person.bed)
					person.state = "clinic_exit"
					person.entry_index = sites.hospital.entry.size() - 1
				else:
					person.state = "work"
				game.ui.notice("%s восстановился и идёт на пост" % person.unit.spec.name)
		var at: Vector2 = sites.hospital.at
		if at.distance_squared_to(game.hero_at) <= SERVICE_REACH * SERVICE_REACH:
			game.hero_hp = minf(game.hero_max_hp, game.hero_hp + delta * 8.0 * factor)
		game.squad.treat_near(game, at, SERVICE_REACH, delta * factor)
	if operational("police") and sites.police.at.distance_squared_to(game.hero_at) <= SERVICE_REACH * SERVICE_REACH:
		var factor := rate("police") * maxf(1.0, power)
		game.armor = minf(game.ARMOR_CAP, game.armor + delta * 6.0 * factor)
		supply += delta * factor
		if supply >= 0.5:
			supply -= 0.5
			if game.reload_time <= 0.0:
				game.ammo = mini(game.magazine(game.weapon), game.ammo + 1)

func guard_post(site: Site, slot: int) -> Vector2:
	if site.id == "camp":
		return Vector2(5.5, 2.0).rotated(float(slot) * PI * 0.5)
	var side := 1.0 if slot % 2 == 0 else -1.0
	var side_step := site.entry[0].direction_to(site.entry[1]).orthogonal()
	return site.at + side_step * side * (2.7 + float(slot / 2) * 2.6)

func assign_guard(game, site: Site, unit: Squad.Fighter) -> void:
	unit.post = guard_post(site, site.guards_issued)
	unit.post_id = site.id
	site.guards_issued += 1
	game.squad.assign_guard(unit)

func spawn_guard(game, site: Site) -> void:
	var slot := site.guards_issued
	var at: Vector2 = game.resolve_ground_actor(guard_post(site, slot), Squad.RADIUS, 0.0)
	var unit: Squad.Fighter = game.squad.make_fighter(game, guard_spec(site.id, slot), at, 0.0, Vector2.UP)
	assign_guard(game, site, unit)

func nearest(at: Vector2) -> Site:
	var reach := SERVICE_REACH * SERVICE_REACH
	var found: Site
	for site in sites.values():
		var squared: float = site.at.distance_squared_to(at)
		if squared < reach and (site.id != "camp" or squared < 3.8 * 3.8):
			reach = squared
			found = site
	return found

func upgrade_cost(site: Site) -> int:
	return 90 + 55 * site.level

func interact(game, site: Site) -> void:
	if site.id == "camp" and game.camp_hp < game.camp_max_hp:
		if game.can_repair_camp():
			game.repair_camp()
		return
	if site.id != "camp" and site.hp < site.max_hp:
		var restored := minf(site.max_hp - site.hp, 90.0)
		var cost: int = game.repair_cost(restored / 9.0)
		if game.gold < cost:
			game.ui.notice("Для ремонта нужно %d золота" % cost)
			return
		game.gold -= cost
		site.hp += restored
		game.ui.notice("%s · %d HP" % [TITLES[site.id], ceili(site.hp)])
		return
	if site.id != "camp" and not operational(site.id):
		game.ui.notice("%s: нужны два специалиста" % TITLES[site.id])
		return
	if site.level >= MAX_LEVEL:
		return
	var price := upgrade_cost(site)
	if game.gold < price:
		game.ui.notice("Для улучшения нужно %d золота" % price)
		return
	game.gold -= price
	site.level += 1
	if site.id == "camp":
		game.camp_max_hp += 90.0
		game.camp_hp += 90.0
		if site.level <= 3:
			for spec in Rules.FIGHTERS:
				reserve.append(spec)
	else:
		site.max_hp += 100.0
		site.hp += 100.0
		reserve.append(staff_spec(site.id, site.level))
	if site.id == "camp" or site.level < 5:
		spawn_guard(game, site)
	game.ui.notice("%s · уровень %d" % [TITLES[site.id], site.level])

func status(game, site: Site) -> String:
	var hp: float = game.camp_hp if site.id == "camp" else site.hp
	var suffix: String
	if hp <= 0.0:
		suffix = "разрушен"
	elif site.id == "camp":
		suffix = "%d HP" % ceili(hp)
	else:
		suffix = "%d HP · %d/%d" % [ceili(hp), site.residents, site.level + 1]
		if site.id == "power" and operational("power"):
			suffix += " · %d%%" % roundi(electricity() * 100.0)
	return "%s · ур. %d · %s" % [TITLES[site.id], site.level, suffix]

func can_interact(game, site: Site) -> bool:
	if site.id == "camp":
		return game.can_repair_camp() or (game.camp_operational() and site.level < MAX_LEVEL)
	return site.hp < site.max_hp or (operational(site.id) and site.level < MAX_LEVEL)

func action(game, site: Site) -> String:
	if site.id == "camp" and game.can_repair_camp():
		return "Ремонт · %d" % game.camp_repair().y
	if site.id != "camp" and site.hp < site.max_hp:
		return "Ремонт · %d" % game.repair_cost(minf(site.max_hp - site.hp, 90.0) / 9.0)
	if site.id != "camp" and not operational(site.id):
		return "Нужны специалисты"
	return "Улучшить · %d" % upgrade_cost(site) if site.level < MAX_LEVEL else "Максимальный уровень"

func hurt(game, site: Site, amount: float, enemy) -> void:
	site.hp = maxf(0.0, site.hp - amount)
	var id := StringName(site.id)
	if site.hp > 0.0:
		game.detection.attack(enemy.detection_id, id, site.at, enemy.at)
	else:
		game.detection.stop_target(id)
		game.ui.notice("%s разрушен" % TITLES[site.id])

func can_buy(id: String) -> bool:
	return not RARE_LEVELS.has(id) or (operational("police") and sites.police.level >= int(RARE_LEVELS[id]))

func weapon_price(id: String) -> int:
	var cost := int(Rules.WEAPONS[id].cost)
	return roundi(cost * (1.0 - float(sites.police.level - 1) * 0.05)) if RARE_LEVELS.has(id) and operational("police") else cost
