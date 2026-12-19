extends RefCounted

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const ActorPose = preload("res://scripts/actor_pose.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const Survivors = preload("res://scripts/survivor_config.gd")
const RADIUS := 0.32
const BODY_HEIGHT := 1.8
const RECRUIT_REACH := 2.8
const CELL := 0.82
const STRIKE_TIME := 0.50
const LEASH := 23.0
## An ally this close to the spot in front of a shut gate goes through it (move_toward_goal).
const GATE_USE := 0.9
const SHOOTER_SPEED := 35.0
const SHOOTER_MUZZLE := 1.18
const SHOOTER_PAD := 0.045
const WATCH_DAWN_ARMOR := 0.40

class Fighter:
	var net_id := 0                # host-assigned co-op replication id (0: not yet assigned)
	var spec: Dictionary
	var at: Vector2
	var floor_height := 0.0
	var discovered := false
	var sos_left := 0.0
	var escort_player := 0
	var model: Node3D
	var pose: ActorPose          # fallback when the model has no humanoid rig or there is no library
	var anim: CrowdAnimator
	var bar: StatusBar
	var hp := 100.0
	var max_hp := 100.0
	var armor := 0.0
	var max_armor := 0.0
	var down := 0.0              # seconds until a knocked-out fighter rejoins
	var wound_marker: Label3D
	var wound_tilt := false
	var pace := 0.0              # current walking speed (m/s), eased so following the hero has no stop-go
	var last_home := Vector2.INF # formation slot on the previous tick, to measure how fast it moves
	var enemy
	var returning := false
	var search_delay := 0.0
	var obscured := 0.0
	var cooldown := 0.0
	var phase := 0.0
	var strike := -1.0
	var recoil := 0.0
	var heading := Vector2.UP
	var path := PackedVector2Array()
	var path_goal := Vector2.INF
	var path_delay := 0.0
	var exit_route := PackedVector2Array()
	var exit_index := 0
	var home_plot: Array
	var role := "follower"
	var since_day := 1
	var post := Vector2.INF
	var stationed := false
	var route_sample := Vector2.INF
	## Camp patrol / ambient walking (CampGuards): index of the route point being walked to, a pause at a
	## point, and stuck detection (no progress toward the point for a few seconds: skip to the next one).
	var route_index := 0
	var wait_left := 0.0
	var stuck_time := 0.0
	var stuck_at := Vector2.INF
	## An ambient resident's own walk (world points with the facing to take while pausing at each).
	var route := PackedVector2Array()
	var route_face := PackedVector2Array()
	var pause_at := PackedFloat32Array()

var fighters: Array[Fighter] = []
var guards: Array[Fighter] = []
var waiting: Array[Fighter] = []
var body_groups := [fighters, guards, waiting]
var encounter_rng := RandomNumberGenerator.new()
var combat_rng := RandomNumberGenerator.new()
var navigation := AStarGrid2D.new()
var navigation_dirty := true
## Followers the camp's barracks add to the role's limit (Game.camp_squad_bonus, set when the camp's view changes).
var extra_followers := 0
const SOS_DURATION := 50.0
const SOS_TEAM_LIMIT := 3
const SOS_SIGNAL_LIMIT := 3
var sos_wait := INF
var sos_sent := 0
var sos_mask := 0

func uses_sos(game) -> bool:
	return not Rules.TOWN_ENABLED and game.tutorial == null

func sos_unit() -> Fighter:
	for unit in waiting:
		if unit.sos_left > 0.0:
			return unit
	return null

func step_sos(game, delta: float) -> void:
	if not uses_sos(game) or not game.active or game.coop_is_guest():
		return
	var suspect := sos_unit()
	if suspect != null:
		suspect.sos_left = maxf(0.0, suspect.sos_left - delta)
		if suspect.sos_left <= 0.0:
			waiting.erase(suspect)
			suspect.model.queue_free()
			sos_wait = encounter_rng.randf_range(48.0, 90.0)
			game.ui.notice("SOS: сигнал потерян")
		return
	if sos_sent >= SOS_SIGNAL_LIMIT or fighters.size() >= SOS_TEAM_LIMIT:
		return
	sos_wait -= delta
	if sos_wait > 0.0:
		return
	var count := waiting.size()
	spawn_recruit(game, "follower", false)
	if waiting.size() <= count:
		sos_wait = encounter_rng.randf_range(8.0, 16.0)
		return
	var unit := waiting[-1]
	for i in Rules.FIGHTERS.size():
		if unit.spec.model == Rules.FIGHTERS[i].model:
			sos_mask |= 1 << i
			break
	sos_sent += 1
	unit.hp = 0.0
	unit.armor = 0.0
	unit.sos_left = SOS_DURATION
	show_wound(unit, true)

func can_rescue_sos(game, unit: Fighter, at: Vector2, height: float) -> bool:
	return unit != null and unit.sos_left > 0.0 and fighters.size() < SOS_TEAM_LIMIT \
		and game.can_reach_rescue_point(at, height, unit.at, unit.floor_height)

func rescue_sos(game, unit: Fighter, at: Vector2, height: float, escort_id := 0) -> bool:
	if not can_rescue_sos(game, unit, at, height) or not sign_recruit(game, unit):
		return false
	unit.sos_left = 0.0
	unit.escort_player = escort_id
	unit.hp = unit.max_hp * 0.5
	show_wound(unit, false)
	show_bar(unit)
	sos_wait = encounter_rng.randf_range(48.0, 90.0)
	game.ui.notice("Выживший спасён и вступил в отряд")
	return true

func escort(game, unit: Fighter):
	return game.coop_remotes().get(unit.escort_player, null) if unit.escort_player > 0 else null

func formation_anchor(game, unit: Fighter) -> Vector2:
	var remote = escort(game, unit)
	return remote.at if remote != null and not remote.dead else game.squad_anchor()

func formation_facing(game, unit: Fighter) -> Vector2:
	var remote = escort(game, unit)
	return Vector2(sin(remote.yaw), cos(remote.yaw)) if remote != null and not remote.dead else game.squad_facing()

var occupied_navigation_cells: Dictionary[Vector2i, bool] = {}

func hide_recruits(game, run_seed: int) -> void:
	if run_seed == 0:
		encounter_rng.randomize()
		combat_rng.randomize()
	else:
		encounter_rng.seed = run_seed
		combat_rng.seed = run_seed ^ 0x41A7
	if uses_sos(game):
		sos_wait = encounter_rng.randf_range(18.0, 42.0)
		return
	spawn_recruit(game, "follower", true)
	for slot in range(1, Survivors.START_COUNT):
		spawn_recruit(game, roll_role(), slot > 1 and encounter_rng.randf() < Survivors.INDOOR_CHANCE)

func dawn(game) -> void:
	if uses_sos(game):
		return
	for index in range(waiting.size() - 1, -1, -1):
		var unit := waiting[index]
		if game.night - unit.since_day >= Survivors.DAYS_AVAILABLE:
			waiting.remove_at(index)
			unit.model.queue_free()
	if waiting.size() < Survivors.WAITING_LIMIT and encounter_rng.randf() < Survivors.DAWN_CHANCE:
		var role := roll_role()
		if not role.is_empty():
			spawn_recruit(game, role, encounter_rng.randf() < Survivors.INDOOR_CHANCE)

func hide_waiting() -> void:
	for unit in waiting:
		unit.model.hide()

func roll_role() -> String:
	var candidates: Array[String] = []
	for role: String in Survivors.ROLES:
		if role != "follower" and not Survivors.GUARD_ROLES:
			continue
		var count := 0
		for unit in waiting:
			if unit.role == role:
				count += 1
		if count + role_count(role) >= role_limit(role):
			continue
		for ticket in int(Survivors.ROLES[role].weight):
			candidates.append(role)
	return candidates[encounter_rng.randi_range(0, candidates.size() - 1)] if not candidates.is_empty() else ""

## How many of a role the hero may have: Survivors.ROLES, and for followers the barracks' extra places.
func role_limit(role: String) -> int:
	return int(Survivors.ROLES[role].limit) + (extra_followers if role == "follower" else 0)

func role_count(role: String) -> int:
	if role == "follower":
		return fighters.size()
	var count := 0
	for guard in guards:
		if guard.role == role:
			count += 1
	return count

func free_post(game, role: String) -> Vector2:
	for point: Vector2 in Survivors.POSTS[role]:
		if guards.any(func(unit): return unit.post == point):
			continue
		var safe: Vector2 = game.resolve_ground_actor(point, RADIUS, 0.0)
		if safe.distance_squared_to(point) < 0.09:
			return point
	return Vector2.INF

func spawn_recruit(game, role: String, indoors: bool) -> void:
	var spec: Dictionary
	if role == "follower":
		var variants: Array = []
		for i in Rules.FIGHTERS.size():
			var option: Dictionary = Rules.FIGHTERS[i]
			if uses_sos(game) and sos_mask & (1 << i) != 0:
				continue
			if not fighters.any(func(unit): return unit.spec == option) and not waiting.any(func(unit): return unit.spec == option):
				variants.append(option)
		if not uses_sos(game) and variants.is_empty() and fighters.size() + waiting.size() < role_limit(role):
			# the barracks' extra place: more followers than kinds, so a kind may come twice (its own copy)
			variants = Rules.FIGHTERS.map(func(option: Dictionary) -> Dictionary: return option.duplicate())
		if variants.is_empty():
			return
		spec = variants[encounter_rng.randi_range(0, variants.size() - 1)]
	else:
		spec = Survivors.GUARD_STATS.duplicate()
		spec.name = Survivors.ROLES[role].title
		var models: Array = Survivors.GUARD_MODELS[role].duplicate()
		for unit in guards:
			models.erase(unit.spec.model)
		for unit in waiting:
			models.erase(unit.spec.model)
		if models.is_empty():
			return
		spec.model = models[encounter_rng.randi_range(0, models.size() - 1)]
	if indoors:
		if spawn_indoors(game, spec, role):
			return
		spawn_outdoors(game, spec, role)
	elif not spawn_outdoors(game, spec, role):
		spawn_indoors(game, spec, role)

func spawn_indoors(game, spec: Dictionary, role: String) -> bool:
	if not Rules.TOWN_ENABLED:
		return false                          # no houses on the map (ADR-0019)
	var houses := Homes.HOUSES.duplicate()
	while not houses.is_empty():
		var site: Array = houses.pop_at(encounter_rng.randi_range(0, houses.size() - 1))
		if waiting.any(func(unit): return not unit.home_plot.is_empty() and unit.home_plot[0] == site):
			continue
		var spots: Array = Homes.RECRUIT_SPOTS[site[0]]
		var point: Vector2 = spots[encounter_rng.randi_range(0, spots.size() - 1)]
		if game.hero_at.distance_squared_to(Homes.site_point(site, point)) < Survivors.SPAWN_CLEARANCE * Survivors.SPAWN_CLEARANCE:
			continue
		place_recruit(game, site, point, spec).role = role
		return true
	return false

func spawn_outdoors(game, spec: Dictionary, role: String) -> bool:
	var points := Survivors.outdoor_points()
	while not points.is_empty():
		var at: Vector2 = points.pop_at(encounter_rng.randi_range(0, points.size() - 1))
		if game.hero_at.distance_squared_to(at) < Survivors.SPAWN_CLEARANCE * Survivors.SPAWN_CLEARANCE:
			continue
		if waiting.any(func(unit): return unit.at.distance_squared_to(at) < 4.0) or guards.any(func(unit): return unit.at.distance_squared_to(at) < 4.0):
			continue
		var safe: Vector2 = game.resolve_ground_actor(at, RADIUS, 0.0)
		if safe.distance_squared_to(at) > 0.09:
			continue
		place_outdoors(game, spec, safe, role)
		return true
	return false

## A survivor waiting on open ground (the forest round the camp without the town), hidden until the hero is near.
func place_outdoors(game, spec: Dictionary, at: Vector2, role := "follower") -> Fighter:
	var unit := make_fighter(game, spec, at, 0.0, at.direction_to(Rules.CAMP_AT))
	unit.role = role
	unit.since_day = game.night
	unit.model.hide()
	waiting.append(unit)
	return unit

func place_recruit(game, site: Array, spot: Vector2, spec: Dictionary) -> Fighter:
	var at := Homes.site_point(site, spot)
	var height := World.walk_height(at, 1.5, game.world.terrain_near(at, at, 1.6))
	var door := Homes.site_point(site, Homes.ENTRANCES[site[0]][0])
	var person := make_fighter(game, spec, at, height, at.direction_to(door))
	person.since_day = game.night
	person.home_plot = [site]
	person.model.hide()
	for waypoint: Vector2 in Homes.RECRUIT_EXITS[site[0]]:
		person.exit_route.append(Homes.site_point(site, waypoint))
	waiting.append(person)
	return person

func nearby_recruit(game) -> Fighter:
	if not game.active or game.phase != "day" or game.paused or game.hero_hp <= 0 or game.pinned_by != null or game.camp_menu_open:
		return null
	var nearest: Fighter
	var limit := RECRUIT_REACH * RECRUIT_REACH
	var altitude: float = game.hero_altitude()
	var eye := World.to_3d(game.hero_at, altitude + 1.22)
	for unit in waiting:
		var distance: float = game.hero_at.distance_squared_to(unit.at)
		if distance > limit or absf(altitude - unit.floor_height) > 0.65:
			continue
		if not in_recruit_room(unit, game.hero_at):
			continue
		var chest := World.to_3d(unit.at, unit.floor_height + 1.22)
		if game.obstacle_hit(eye, chest, null, 0.02) > 1.0:
			nearest = unit
			limit = distance
	if nearest != null:
		nearest.discovered = true
		nearest.model.show()
	return nearest

static func in_recruit_room(unit: Fighter, at: Vector2) -> bool:
	if unit.home_plot.is_empty():
		return true
	var site: Array = unit.home_plot[0]
	var room: Rect2 = Homes.RECRUIT_ROOMS[site[0]]
	return room.has_point(Homes.local_point(site, at))

func recruit_block(game, unit: Fighter) -> String:
	if unit.sos_left > 0.0:
		return "Отряд полон" if fighters.size() >= SOS_TEAM_LIMIT else ""
	if game.phase != "day":
		return "Найм доступен днём"
	if not game.camp_operational():
		return "Восстанови лагерь, чтобы нанимать выживших"
	if role_count(unit.role) >= role_limit(unit.role):
		return "Отряд полон" if unit.role == "follower" else "Посты этой охраны заняты"
	if unit.role != "follower" and not free_post(game, unit.role).is_finite():
		return "Подход к постам перекрыт"
	return ""

func sign_recruit(game, unit: Fighter) -> bool:
	if not waiting.has(unit) or not recruit_block(game, unit).is_empty():
		return false
	waiting.erase(unit)
	unit.model.show()
	unit.bar = StatusBar.attach(unit.model, 2.08)
	show_bar(unit)
	if unit.role == "follower":
		fighters.append(unit)
	else:
		unit.post = free_post(game, unit.role)
		guards.append(unit)
	return true

func make_fighter(game, spec: Dictionary, at: Vector2, height: float, heading: Vector2) -> Fighter:
	var unit := Fighter.new()
	unit.spec = spec
	unit.heading = heading
	unit.at = at
	unit.floor_height = height
	unit.max_hp = float(unit.spec.get("hp", 100))
	unit.hp = unit.max_hp
	unit.max_armor = float(unit.spec.get("armor", 0))
	unit.armor = unit.max_armor
	unit.model = game.place_model(unit.spec.model, unit.at)
	unit.model.position.y = height
	unit.model.rotation.y = game.facing(unit.heading)
	# The clip pack of the fighter's weapon (rifles: Shooter Pack), one clip at a time, exactly as authored.
	var gun: Dictionary = Rules.WEAPONS[unit.spec.weapon]
	var pack: Array = game.ANIMATION_SETS.get(String(gun.get("animation", "pistol")), game.ANIMATION_SETS["pistol"])
	unit.anim = CrowdAnimator.attach(unit.model, game.library_at(pack[0]), AnimationProfile.named(pack[1]))
	if unit.anim == null:
		unit.pose = ActorPose.new(unit.model)
	else:
		for mesh in unit.model.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.world.add_shadow(unit.model, Vector2(0.84, 0.69))
	game.world.hold_weapon(unit.model, game.world.instance_model(unit.spec.weapon), bool(gun.get("two_handed", false)), unit.anim, Rules.weapon_grip(gun))
	return unit

func reset() -> void:
	fighters.clear()
	guards.clear()
	waiting.clear()
	sos_wait = INF
	sos_sent = 0
	sos_mask = 0
	navigation_dirty = true

func step(game, delta: float) -> void:
	if navigation_dirty:
		update_navigation(game)
	var altitude: float = game.hero_altitude()
	for person in waiting:
		var close: bool = person.at.distance_squared_to(game.hero_at) < 64.0
		var visible: bool = person.sos_left > 0.0 or (game.phase == "day" and (person.discovered or (close and absf(altitude - person.floor_height) <= 0.65 and in_recruit_room(person, game.hero_at))))
		if person.model.visible != visible:
			person.model.visible = visible
		if visible and (close or person.sos_left > 0.0) and person.anim != null:
			person.anim.move(0.0, delta)
	for slot in fighters.size():
		var unit := fighters[slot]
		var anchor := formation_anchor(game, unit)
		var face := formation_facing(game, unit)
		var home: Vector2 = game.resolve_ground_actor(anchor + face.rotated(2.02 + float(slot) * 2.39996) * (1.68 + float(slot) * 0.25), RADIUS, 0.0)
		if game.camp_gated() and game.inside_gates(home) != game.inside_gates(anchor):
			# the hero stands by the fence and his slot falls on its far side: the place beside him instead
			home = game.resolve_ground_actor(anchor - face * 0.9, RADIUS, 0.0)
		if unit.down > 0:
			# a broken camp takes no one back: the fallen wait (at the end of their count) until it is mended
			unit.down = maxf(unit.down - delta, 0.0 if game.camp_operational() else WAIT_FOR_CAMP)
			if unit.down <= 0:
				rejoin(game, unit, home)
			continue
		unit.cooldown = maxf(0, unit.cooldown - delta)
		unit.recoil = maxf(0, unit.recoil - delta)
		unit.path_delay -= delta
		var previous := unit.at
		if not follow_through_door(game, unit, delta):
			if unit.enemy != null:
				handle_target(game, unit, home, delta)
			else:
				keep_formation(game, unit, home, delta)
		update_model(game, unit, previous, delta)
	for unit in guards:
		step_guard(game, unit, delta)

func step_guard(game, unit: Fighter, delta: float) -> void:
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	unit.recoil = maxf(0.0, unit.recoil - delta)
	unit.path_delay -= delta
	unit.search_delay -= delta
	var previous := unit.at
	if not unit.stationed:
		if not follow_through_door(game, unit, delta, true):
			move_toward_goal(game, unit, unit.post, delta, -1.0, true, true)
			unit.stationed = unit.at.distance_squared_to(unit.post) < 0.25
	elif unit.cooldown <= 0.0 and unit.search_delay <= 0.0 and not game.enemies.is_empty():
		unit.search_delay = Survivors.GUARD_SEARCH_INTERVAL
		for item in game.in_range(unit.at, float(unit.spec.range)):
			var enemy = game.enemies[int(item.y)]
			if can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
				unit.heading = unit.at.direction_to(enemy.at)
				fire_at(game, unit, enemy)
				break
	update_model(game, unit, previous, delta)

func update_model(game, unit: Fighter, previous: Vector2, delta: float) -> void:
	var stride := unit.at.distance_to(previous)
	unit.phase += stride * 4.05
	unit.model.rotation.y = lerp_angle(unit.model.rotation.y, game.facing(unit.heading), minf(1, delta * 17))
	if unit.anim != null:
		unit.model.position = World.to_3d(unit.at, unit.floor_height)
		unit.anim.move(stride / maxf(delta, 0.0001), delta)
		return
	unit.model.position = World.to_3d(unit.at, unit.floor_height + absf(sin(unit.phase)) * minf(0.03, stride))
	unit.model.rotation.x = minf(stride * 1.65, 0.12) - unit.recoil * 0.32
	unit.pose.step(unit.phase, minf(0.53, stride / maxf(delta * 3.5, 0.002)))
	if unit.strike >= 0:
		unit.pose.strike(unit.strike / STRIKE_TIME)

## Left on a fallen fighter's count while the camp is broken: he is still out, and back as soon as it is mended.
const WAIT_FOR_CAMP := 0.001

## Zombie damage: armour soaks it first, like the hero's. At 0 HP the fighter drops out and rejoins later -
## but only to a standing camp: while it is broken, the living fight on and the fallen stay out until it is
## repaired.
func hurt(game, unit: Fighter, amount: float) -> void:
	if unit.down > 0:
		return
	if amount > 0.0:
		game.note_camp_attack(unit.at)
	var absorbed := minf(unit.armor, amount)
	unit.armor -= absorbed
	unit.hp = maxf(0.0, unit.hp - (amount - absorbed))
	show_bar(unit)
	if unit.hp > 0:
		return
	if unit.role == CampGuards.ROLE:
		game.camp_guards.fall(game, unit)
		return
	if unit.role != "follower":
		unit.down = INF
		guards.erase(unit)
		unit.model.hide()
		unit.model.queue_free()
		game.ui.notice("%s погиб" % unit.spec.name)
		return
	unit.down = Rules.FIGHTER_RESPAWN
	unit.enemy = null
	unit.strike = -1
	unit.model.visible = false
	game.spark(unit.at, 0.9, 0.2)
	if game.camp_operational():
		game.ui.notice("%s выбыл — вернётся через %d с" % [unit.spec.name, int(Rules.FIGHTER_RESPAWN)])
	else:
		game.ui.notice("%s выбыл — вернётся, когда палатку восстановят" % unit.spec.name)

func rejoin(game, unit: Fighter, home: Vector2) -> void:
	unit.down = 0.0
	unit.hp = unit.max_hp
	unit.armor = unit.max_armor
	unit.at = home
	unit.floor_height = 0.0
	unit.returning = false
	unit.path.clear()
	unit.exit_route.clear()
	unit.model.position = World.to_3d(home)
	unit.model.visible = true
	show_bar(unit)

## Survivors regroup at dawn and replenish armor. HP is handled by the clinic during play.
func recover_watch(game) -> void:
	var medpost: CampStructure = game.camp.of("medpost")
	if not medpost.operational():
		return
	for group: Array in [game.camp_guards.alive(), game.camp_guards.sentries_alive(), fighters, guards]:
		for unit: Fighter in group:
			if not active(unit) or unit.hp <= 0.0:
				continue
			# A follower still out in the forest must visit the medpost like the hero.
			if unit.role != CampGuards.ROLE and unit.at.distance_squared_to(Rules.CAMP_AT) > 18.0 * 18.0:
				continue
			unit.armor = minf(unit.max_armor, unit.armor + unit.max_armor * WATCH_DAWN_ARMOR)
			show_bar(unit)

## Visual state shared by the authoritative guard and the network mirror.
func show_wound(unit: Fighter, wounded: bool) -> void:
	if not is_instance_valid(unit.model):
		return
	if wounded:
		if is_instance_valid(unit.wound_marker):
			return
		if unit.anim != null and unit.anim.has_role("dead"):
			unit.anim.die()
		else:
			unit.wound_tilt = true
			unit.model.rotation.x = -PI / 2.0
		var label := Label3D.new()
		label.text = "НУЖНА ПОМОЩЬ"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color(1.0, 0.79, 0.29)
		label.outline_size = 6
		label.pixel_size = 0.004
		label.font_size = 30
		label.visibility_range_end = 34.0
		unit.model.add_child(label)
		label.position = Vector3(0.0, 0.0, 1.28) if unit.wound_tilt else Vector3.UP * 1.28
		unit.wound_marker = label
	elif is_instance_valid(unit.wound_marker):
		unit.wound_marker.hide()
		unit.wound_marker.queue_free()
		unit.wound_marker = null
		if unit.wound_tilt:
			unit.model.rotation.x = 0.0
			unit.wound_tilt = false
		if unit.anim != null and unit.anim.dead:
			unit.anim.dead = false
			unit.anim.move(0.0, 0.0)

func show_bar(unit: Fighter) -> void:
	if unit.bar != null:
		unit.bar.show_values(unit.hp / unit.max_hp, unit.armor / unit.max_armor if unit.max_armor > 0 else 0.0)

func active(unit: Fighter) -> bool:
	return unit.down <= 0

## Heals fighters (and `extra` units: the camp's guards) within `radius` by `fraction` of their health.
func heal_near(at: Vector2, radius: float, fraction: float, extra: Array = []) -> float:
	var healed := 0.0
	var reach := radius * radius
	for unit in fighters + guards + extra:
		if unit.at.distance_squared_to(at) <= reach:
			healed += heal_unit(unit, fraction)
	return healed

## Heals one fighter or guard by `fraction` of his maximum health; returns the HP restored.
func heal_unit(unit: Fighter, fraction: float) -> float:
	if not active(unit) or unit.hp <= 0.0:
		return 0.0
	var amount := minf(unit.max_hp - unit.hp, unit.max_hp * fraction)
	if amount > 0.0:
		unit.hp += amount
		show_bar(unit)
	return maxf(amount, 0.0)

## Follows the formation slot. The slot moves with the hero, usually slower than the fighter runs, so the
## fighter matches the slot's speed plus a catch-up term instead of sprinting, stopping and sprinting again.
func keep_formation(game, unit: Fighter, home: Vector2, delta: float) -> void:
	var home_speed := 0.0
	if unit.last_home != Vector2.INF and delta > 0.0:
		home_speed = unit.last_home.distance_to(home) / delta
	unit.last_home = home
	var gap := unit.at.distance_to(home)
	var wanted := 0.0
	if gap > 0.3 or (unit.pace > 0.0 and gap > 0.08):
		wanted = minf(float(unit.spec.speed), home_speed + gap * 2.6)
	unit.pace = move_toward(unit.pace, wanted, delta * 14.0)
	if unit.pace > 0.05:
		move_toward_goal(game, unit, home, delta, unit.pace, true, true)
	else:
		unit.returning = false
	unit.search_delay -= delta
	if unit.returning or unit.search_delay > 0 or game.enemies.is_empty():
		return
	unit.search_delay = 0.22
	# nearest first, sight lines only until one is clear (Game.nearest_target)
	for item in game.in_range(unit.at, float(unit.spec.sight)):
		var enemy = game.enemies[int(item.y)]
		if enemy.hp > 0 and formation_anchor(game, unit).distance_squared_to(enemy.at) < LEASH * LEASH and can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
			unit.enemy = enemy
			return

func handle_target(game, unit: Fighter, home: Vector2, delta: float) -> void:
	var enemy = unit.enemy
	if enemy.hp <= 0 or formation_anchor(game, unit).distance_squared_to(enemy.at) > LEASH * LEASH:
		order_return(unit)
		return
	var visible := can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05))
	unit.obscured = 0.0 if visible else unit.obscured + delta
	if unit.obscured > 2.35:
		order_return(unit)
		move_toward_goal(game, unit, home, delta, -1.0, true, true)
		return
	var reach := float(unit.spec.range) + float(enemy.radius)
	if unit.strike >= 0:
		var before := unit.strike
		unit.strike += delta
		unit.heading = unit.at.direction_to(enemy.at)
		if before < 0.24 and unit.strike >= 0.24 and visible and unit.at.distance_squared_to(enemy.at) <= pow(reach + 0.12, 2):
			game.damage_enemy(enemy, unit.spec.damage)
			game.spark(enemy.at, 0.99, 0.11)
			game.play_sound("hit", -15.0)
		if unit.strike >= STRIKE_TIME:
			unit.strike = -1
		return
	if not visible or unit.at.distance_squared_to(enemy.at) > reach * reach:
		move_toward_goal(game, unit, enemy.at, delta)
		return
	unit.heading = unit.at.direction_to(enemy.at)
	if unit.cooldown > 0:
		return
	fire_at(game, unit, enemy)

func fire_at(game, unit: Fighter, enemy) -> void:
	unit.cooldown = unit.spec.interval
	if unit.spec.pellets == 0:
		unit.strike = 0.0
		return
	var muzzle := shooter_muzzle(unit)
	var target_at: Vector2 = enemy.at
	var distance := unit.at.distance_to(target_at)
	var rise: float = game.aim_height(enemy, 1.05) - muzzle
	var elevation := rise / maxf(0.20, distance)
	# The gameplay range is horizontal. Compensate for the length of a slanted shot from a tower,
	# and use the same enemy-radius allowance as the targeting logic.
	var reach := float(unit.spec.range) + float(enemy.radius)
	var travel := Vector2(reach, rise).length()
	var life := (travel + 0.1) / SHOOTER_SPEED
	var half_spread := 0.008 if unit.role == CampGuards.ROLE and unit.stationed else 0.014
	var forward := unit.at.direction_to(target_at) if distance > 0.001 else unit.heading
	for i in int(unit.spec.pellets):
		if game.projectiles.size() >= Rules.MAX_PROJECTILES:
			break
		var spread := float(i - 1) * 0.075 if unit.spec.pellets > 1 else combat_rng.randf_range(-half_spread, half_spread)
		game.make_projectile(unit.at, forward.rotated(spread), SHOOTER_SPEED, life, unit.spec.damage, null, elevation, muzzle, minf(0.38, distance * 0.4))
	unit.recoil = 0.16
	if unit.anim != null:
		unit.anim.play("fire")                      # the pack's firing clip, when it has one
	game.spark(unit.at + unit.heading * float(Rules.WEAPONS[unit.spec.weapon].get("muzzle", 0.70)), muzzle, 0.10)
	if unit.role == "follower" or unit.at.distance_squared_to(game.hero_at) < 30.0 * 30.0:
		game.play_sound(unit.spec.weapon, -19.0)

func order_return(unit: Fighter) -> void:
	unit.enemy = null
	unit.returning = true
	unit.obscured = 0
	unit.strike = -1
	unit.path.clear()
	unit.path_delay = 0

## The formation target can cut across a wall on the first walk out of a narrow room.
## Use its measured doorway while the hero is outside, then let the usual formation take over.
func follow_through_door(game, unit: Fighter, delta: float, leave_alone := false) -> bool:
	if unit.exit_route.is_empty():
		return false
	var last := unit.exit_route.size() - 1
	var door := unit.exit_route[last]
	var outward := unit.exit_route[last - 1].direction_to(door)
	var cleared_door := (unit.at - door).dot(outward) > 0.20 or unit.at.distance_squared_to(door) < 0.0625
	if cleared_door or not World.near_building(unit.at, 0.12, unit.home_plot):
		unit.exit_route.clear()
		unit.path.clear()
		return false
	if not leave_alone and (game.hero_at - door).dot(outward) < 0.0 and World.near_building(game.hero_at, 0.0, unit.home_plot):
		unit.exit_index = 0
		return false
	var goal := unit.exit_route[unit.exit_index]
	if unit.exit_index < last and unit.at.distance_squared_to(goal) < 0.0225:
		unit.exit_index += 1
		goal = unit.exit_route[unit.exit_index]
	move_toward_goal(game, unit, goal, delta, -1.0, unit.exit_index == 0)
	return true

func clip_body(game, at: Vector2, feet: float, radius: float, mover: Fighter = null) -> Vector2:
	var touching := radius + RADIUS
	for group in body_groups:
		for unit: Fighter in group:
			if unit != mover and unit.down <= 0.0 and unit.model.visible and absf(unit.floor_height - feet) < BODY_HEIGHT:
				at = game.push_circle(at, unit.at, touching)
	return at

## `through_gate`: a shut camp gate between the unit and its goal (Game.gate_between) is passed the hero's way - the
## unit walks to the spot in front of it and comes out on the far side (ADR-0025). Followers going back to the hero
## and hired guards going to their posts use it; nobody chases a zombie through it, and the camp's own guards stay in.
func move_toward_goal(game, unit: Fighter, goal: Vector2, delta: float, speed := -1.0, use_navigation := true, through_gate := false) -> void:
	if through_gate:
		var gate: Dictionary = game.gate_between(unit.at, goal)
		if not gate.is_empty():
			var front := Camp.gate_spot(gate, unit.at, game.GATE_CLEARANCE)
			if game.inside_gates(front) != game.inside_gates(unit.at):
				# approaching diagonally from past a corner, the inward projection picks the far side's spot:
				# the front must be on the unit's own side of the fence
				front = Camp.gate_spot(gate, unit.at, game.GATE_CLEARANCE, true)
			if unit.at.distance_squared_to(front) < GATE_USE * GATE_USE:
				var through: Vector2 = game.resolve_ground_actor(Camp.gate_spot(gate, unit.at, game.GATE_CLEARANCE, true), RADIUS, 0.0)
				if game.inside_gates(through) != game.inside_gates(unit.at):
					place(game, unit, through)
					return
			goal = front
	var target := goal
	if use_navigation and unit.post.is_finite():
		if unit.path_delay <= 0.0 or unit.path_goal != goal:
			unit.path_delay = Survivors.GUARD_MOVE_INTERVAL
			if unit.path.is_empty() or unit.path_goal != goal or unit.at.distance_squared_to(unit.route_sample) < 0.09:
				unit.path_goal = goal
				var blocked: bool = game.obstacle_hit(World.to_3d(unit.at, 0.25), World.to_3d(goal, 0.25), null, RADIUS * 0.72, true) <= 1.0
				unit.path = path_between(unit.at, goal) if blocked else PackedVector2Array()
				if blocked and (unit.path.is_empty() or unit.path[-1].distance_squared_to(goal) > 2.25):
					unit.path_delay = 1.25
			unit.route_sample = unit.at
	elif use_navigation and game.obstacle_hit(World.to_3d(unit.at, 0.25), World.to_3d(goal, 0.25), null, RADIUS * 0.72, true) <= 1.0:
		if unit.path_delay <= 0 or unit.path_goal.distance_squared_to(goal) > 1.25:
			unit.path_delay = 0.37
			unit.path_goal = goal
			unit.path = path_between(unit.at, goal)
	else:
		unit.path.clear()
	while not unit.path.is_empty() and unit.at.distance_squared_to(unit.path[0]) < 0.15:
		unit.path.remove_at(0)
	if not unit.path.is_empty():
		target = unit.path[0]
	var heading := unit.at.direction_to(target)
	if heading.is_zero_approx():
		return
	unit.heading = heading
	var step_distance := minf((speed if speed >= 0.0 else float(unit.spec.speed)) * delta, unit.at.distance_to(target))
	var next: Vector2 = unit.at + heading * step_distance
	# fighters step round the hero and one another instead of walking into them
	if absf(unit.floor_height - game.hero_altitude()) < BODY_HEIGHT:
		next = game.push_circle(next, game.hero_at, RADIUS + game.PLAYER_RADIUS)
	next = clip_body(game, next, unit.floor_height, RADIUS, unit)
	var movement: Vector3 = game.terrain_movement(next, RADIUS, unit.floor_height, unit.floor_height + game.STEP_HEIGHT, false)
	unit.at = Vector2(movement.x, movement.z)
	unit.floor_height = movement.y

static func shooter_muzzle(unit: Fighter) -> float:
	return unit.floor_height + (1.38 if unit.role == CampGuards.ROLE and unit.stationed and unit.floor_height > 0.65 else SHOOTER_MUZZLE)

static func can_see(game, unit: Fighter, target: Vector2, height := 1.05) -> bool:
	return game.obstacle_hit(World.to_3d(unit.at, shooter_muzzle(unit)), World.to_3d(target, height), null, SHOOTER_PAD, false, true) > 1.0

## A follower's place in the formation: round the hero, or round the stairs' foot while he is up a watchtower
## (Game.squad_anchor: they wait below).
static func slot_position(game, slot: int) -> Vector2:
	var facing: Vector2 = game.squad_facing()
	return game.squad_anchor() + facing.rotated(2.02 + float(slot) * 2.39996) * (1.68 + float(slot) * 0.25)

func update_navigation(game) -> void:
	var low := Vector2i((Rules.WORLD.position / CELL).floor())
	var region := Rect2i(low, Vector2i((Rules.WORLD.end / CELL).ceil()) - low + Vector2i.ONE)
	if navigation.region != region:
		navigation.region = region
		navigation.cell_size = Vector2.ONE * CELL
		navigation.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		navigation.update()
		for cell in game.world.terrain_cells.values():
			for obstacle in cell:
				var box: World.TerrainBox = obstacle if obstacle is World.TerrainBox else null
				if box == null or box.bottom < 1.88:
					mark_obstacle(obstacle.pos, float(obstacle.radius) + RADIUS, false, box)
	else:
		for id in occupied_navigation_cells:
			navigation.set_point_solid(id, occupied_navigation_cells[id])
	occupied_navigation_cells.clear()
	var camp: Camp = game.camp_level()
	if camp != null:
		for index in camp.box_count():
			mark_rect(camp.box_rect(index).grow(RADIUS))
	for unit in fighters:
		unit.path_delay = 0
	for unit in guards:
		unit.path.clear()
		unit.path_delay = 0
	navigation_dirty = false

func mark_obstacle(at: Vector2, size: float, square: bool, box: World.TerrainBox = null, temporary := false) -> void:
	var span := Vector2.ONE * size
	var start := Vector2i(((at - span) / CELL).floor())
	var end := Vector2i(((at + span) / CELL).ceil())
	for x in range(start.x, end.x + 1):
		for y in range(start.y, end.y + 1):
			var id := Vector2i(x, y)
			if not navigation.region.has_point(id):
				continue
			var point := navigation.get_point_position(id)
			if box != null and box.walkable:
				# Prefer a route around elevated walkways when the destination is on the ground.
				if box.overlaps(point, RADIUS) and box.surface_at(point) > 0.26:
					navigation.set_point_weight_scale(id, 8.0)
				continue
			var offset := (point - at).abs()
			var occupied := box.overlaps(point, RADIUS) if box != null else (
				maxf(offset.x, offset.y) < size if square else offset.length_squared() < size * size)
			if occupied:
				if temporary:
					occupy_navigation_cell(id)
				else:
					navigation.set_point_solid(id)

func mark_rect(rect: Rect2) -> void:
	# a thin box (a palisade panel: 0.15 m, 0.8 m with the body's radius) could slip between two rows of cell
	# centres and leave a path through the wall: it is widened to a cell so it always closes its row
	for axis in 2:
		if rect.size[axis] < CELL * 1.05:
			rect = rect.grow_side(axis, (CELL * 1.05 - rect.size[axis]) * 0.5).grow_side(axis + 2, (CELL * 1.05 - rect.size[axis]) * 0.5)
	var start := Vector2i((rect.position / CELL).floor())
	var end := Vector2i((rect.end / CELL).ceil())
	for x in range(start.x, end.x + 1):
		for y in range(start.y, end.y + 1):
			var id := Vector2i(x, y)
			if navigation.region.has_point(id) and rect.has_point(navigation.get_point_position(id)):
				occupy_navigation_cell(id)

func occupy_navigation_cell(id: Vector2i) -> void:
	if not occupied_navigation_cells.has(id):
		occupied_navigation_cells[id] = navigation.is_point_solid(id)
	navigation.set_point_solid(id)

## The hero went through a gate (Game.use_gate) from `from`: the followers who were with him on the side he left
## (up and within the leash) come out round him on the other side; a slot that falls behind the fence takes the
## spot in front of the gate instead. Those elsewhere find the way later through the same gate (move_toward_goal).
func cross_with_hero(game, gate: Dictionary, from: Vector2, was_inside: bool) -> void:
	var out_of := Camp.gate_spot(gate, game.hero_at, 0.0)
	var away: Vector2 = (game.hero_at - out_of).normalized() if game.hero_at != out_of else -gate.inward
	for slot in fighters.size():
		var unit := fighters[slot]
		if not active(unit) or game.inside_gates(unit.at) != was_inside or unit.at.distance_squared_to(from) > LEASH * LEASH:
			continue
		var spot: Vector2 = game.resolve_ground_actor(slot_position(game, slot), RADIUS, 0.0)
		if game.inside_gates(spot) == was_inside:
			spot = game.resolve_ground_actor(game.hero_at + away * (0.8 + 0.5 * slot) + gate.along * (0.9 if slot % 2 == 0 else -0.9), RADIUS, 0.0)
		if game.inside_gates(spot) != was_inside:
			place(game, unit, spot)

## Put a fighter somewhere at once: no path, no pace, standing.
func place(game, unit: Fighter, at: Vector2) -> void:
	unit.at = at
	unit.floor_height = 0.0
	unit.path.clear()
	unit.exit_route.clear()
	unit.path_goal = Vector2.INF
	unit.pace = 0.0
	unit.last_home = Vector2.INF
	unit.enemy = null
	unit.returning = false
	unit.model.position = World.to_3d(at)
	if unit.anim != null:
		unit.anim.move(0.0, 0.0)

func open_cell(at: Vector2) -> Vector2i:
	var lower := navigation.region.position
	var upper := navigation.region.end - Vector2i.ONE
	var id := Vector2i((at / CELL).round()).clamp(lower, upper)
	if not navigation.is_point_solid(id):
		return id
	var nearest := INF
	var result := id
	for x in range(-3, 4):
		for y in range(-3, 4):
			var test := id + Vector2i(x, y)
			if navigation.region.has_point(test) and not navigation.is_point_solid(test):
				var distance := at.distance_squared_to(navigation.get_point_position(test))
				if distance < nearest:
					result = test
					nearest = distance
	return result

func path_between(at: Vector2, goal: Vector2, partial := true) -> PackedVector2Array:
	return navigation.get_point_path(open_cell(at), open_cell(goal), partial)

## The coarse grid can miss a narrow entrance even when an actor fits through it. Reuse the measured
## threshold and approach points from indoor recruitment, and use the grid for the outdoor stretch.
func path_through_residences(at: Vector2, goal: Vector2) -> PackedVector2Array:
	var from := residence_exit(at)
	var to := residence_exit(goal)
	if not from.is_empty() and from == to:
		return path_between(at, goal, false)
	var outside := path_between(from[-1] if not from.is_empty() else at, to[-1] if not to.is_empty() else goal, false)
	if outside.is_empty():
		return outside
	if from.is_empty() and to.is_empty():
		return outside if outside.size() > 1 else PackedVector2Array()
	from.append_array(outside)
	to.reverse()
	from.append_array(to)
	from.append(goal)
	return from

static func residence_exit(at: Vector2) -> PackedVector2Array:
	var route := PackedVector2Array()
	if not Rules.TOWN_ENABLED:
		return route
	for site: Array in Homes.HOUSES:
		if (at - Vector2(site[1])).length_squared() > 81.0:
			continue
		if (Homes.RECRUIT_ROOMS[site[0]] as Rect2).has_point(Homes.local_point(site, at)):
			for waypoint: Vector2 in Homes.RECRUIT_EXITS[site[0]]:
				route.append(Homes.site_point(site, waypoint))
			break
	return route
