## Camp guards: the tent's own watch, apart from the hero's followers (Squad). Their number is the tent level's
## `guards` effect plus the camp level's (the guard post of the survivors' camp); the route is the camp level's. They walk the patrol route, look for the nearest zombie in sight, shoot it, chase no further
## than the leash from the camp and walk back to their route. A fallen guard comes back after
## CampConfig.guard_respawn seconds; while the tent is below CampConfig.guard_pause_below of its health (or in
## ruins) the count pauses, and the living keep fighting.
##
## Bodies, clips, paths and shots are the squad's (Squad.make_fighter, move_toward_goal, can_see, fire_at,
## update_model): nothing is duplicated. Zombies see them through Game.cache_targets like any fighter, and
## Squad.hurt hands a guard's fall back here.
##
## Far from the hero with no zombie near the camp, guards stand where they are and only the respawn timers run
## (the simplified simulation): their state is kept, so nothing resets when the hero comes back.
##
## Sentries (the military outpost's watchtowers, CampLevelSpec.posts) are guards too, on top of that count: one per
## platform. They stand on it (floor height), look farther (CampConfig.sentry_sight) and shoot whatever zombie they
## see; they never walk, chase or come down, so zombies neither hunt nor reach them (they are not in alive()). A
## fallen one (checks, a future ranged enemy) comes back like a guard. New towers' sentries report one after another
## (CampConfig.sentry_stagger), so the level's completion creates no burst of bodies.
##
## Camp staff (the medic, the gunsmith) stand at the camp's NPC places of the camp's level (Camp.staff_places).
## They have no combat AI: no targets, no paths, no shots; zombies do not hunt them. A place's person appears
## once its camp level is built, steps away (hidden) while the structure lies in ruins and comes back when it is
## restored (sync_staff, called when the camp's view changes, never per frame). Near the hero they play the
## idle clip of their pack. A `patient` place (a wounded man on the ward bed, ADR-0031) lies instead: the pack's
## death clip played to its end and held, the marker's height is the bed's top. Another level's scene has its own
## places: a person of the same name moves to the new place, one without a place here steps away (hidden).
class_name CampGuards
extends RefCounted

const Rules = preload("res://scripts/rules.gd")

const Squad = preload("res://scripts/squad.gd")

const ROLE := "camp_guard"

var config: CampConfig
## One entry per slot (the tent's level decides how many): the guard, or null while it waits to come back.
var units: Array = []
## Seconds left before each empty slot's guard comes back.
var respawn: Array[float] = []
var spawned := 0
## The guards' route at the camp's level (camp space).
var route := PackedVector2Array()
## Camp staff: NPC place name -> its person (Squad.Fighter, never in the squad's lists).
var staff := {}
## Sentries: one entry per tower post (the sentry, or null while it waits to come back) and their timers.
var sentries: Array = []
var sentry_respawn: Array[float] = []

func setup(source: CampConfig) -> CampGuards:
	config = source
	route = source.patrol_route(1)
	return self

func reset() -> void:
	for unit in units:
		if unit != null and is_instance_valid(unit.model):
			unit.model.queue_free()
	units.clear()
	respawn.clear()
	spawned = 0
	for person in staff.values():
		if is_instance_valid(person.model):
			person.model.queue_free()
	staff.clear()
	for unit in sentries:
		if unit != null and is_instance_valid(unit.model):
			unit.model.queue_free()
	sentries.clear()
	sentry_respawn.clear()
	route = config.patrol_route(1) if config != null else PackedVector2Array()

## Living guards, for zombies' targets and the doctor's heal.
func alive() -> Array:
	return units.filter(func(unit): return unit != null and unit.down <= 0.0)

func wanted(state: CampState) -> int:
	return int(state.of(CampState.HQ).current().effects.get("guards", 0)) + int(state.camp_effect("guards", 0))

## The tent standing high enough for the fallen to come back.
func respawn_open(state: CampState) -> bool:
	var hq: CampStructure = state.of(CampState.HQ)
	return hq.operational() and hq.hp >= hq.max_hp * config.guard_pause_below

func step(game, state: CampState, delta: float) -> void:
	var count := wanted(state)
	route = config.patrol_route(state.camp_level)
	while units.size() < count:
		units.append(null)
		respawn.append(0.0)        # a new slot's guard reports at once (if the tent allows it)
	var open := respawn_open(state)
	var near: bool = game.hero_at.distance_to(Rules.CAMP_AT) < config.far_distance or zombies_near(game)
	for slot in units.size():
		var unit = units[slot]
		if unit == null:
			if open:
				respawn[slot] = maxf(0.0, respawn[slot] - delta)
				if respawn[slot] == 0.0:
					units[slot] = spawn(game, slot)
			continue
		if near:
			step_guard(game, unit, delta)
	step_sentries(game, state, delta, open, near)
	if near:
		for person in staff.values():
			if bool(person.spec.get("patient", false)):
				continue          # the patient lies held at the clip's end (lay_patient), no idle to play
			if person.model.visible and person.anim != null and person.at.distance_squared_to(game.hero_at) < 900.0:
				person.anim.move(0.0, delta)

func zombies_near(game) -> bool:
	var reach := config.guard_leash + config.guard_sight
	for e in game.enemies:
		if e.at.distance_squared_to(Rules.CAMP_AT) < reach * reach:
			return true
	return false

func spawn(game, slot: int) -> Squad.Fighter:
	var stats: Dictionary = config.guard_stats.duplicate()
	stats["model"] = config.guard_models[slot % config.guard_models.size()]
	stats["name"] = config.guard_names[slot % config.guard_names.size()]
	var point := patrol_point(slot)
	var unit: Squad.Fighter = game.squad.make_fighter(game, stats, point, 0.0, Vector2.DOWN)
	unit.role = ROLE
	unit.post = point
	unit.stationed = false
	unit.phase = float(slot)
	unit.bar = StatusBar.attach(unit.model, 2.08)
	game.squad.show_bar(unit)
	spawned += 1
	return unit

## Slot n starts at a different point of the route so the watch spreads round the camp.
func patrol_point(index: int) -> Vector2:
	var points := route if not route.is_empty() else config.patrol
	return Rules.CAMP_AT + points[posmod(index, points.size())]

## The camp's people as the camp's view has them: a place of the camp's level gets its person once (never a
## second one), who hides while the place's structure lies in ruins. Cheap; called when the view changes.
func sync_staff(game, camp: Camp) -> void:
	if camp == null:
		return
	var seen := {}
	for marker in camp.staff_places():
		seen[marker.name] = true
		var live := camp.marker_live(marker)
		var person = staff.get(marker.name)
		if person == null:
			if not live:
				continue
			person = spawn_staff(game, camp, marker)
			if person == null:
				continue          # the person's model is not in the loaded packs yet (the menu build, see spawn_staff)
			staff[marker.name] = person
		else:
			move_staff(game, camp, marker, person)   # the same name at another level's own place (ADR-0030)
		if person.model.visible != live:
			person.model.visible = live
	for name in staff.keys():
		if not seen.has(name) and is_instance_valid(staff[name].model) and staff[name].model.visible:
			staff[name].model.visible = false   # a person of another level's scene steps away

func spawn_staff(game, camp: Camp, marker: Marker3D) -> Squad.Fighter:
	# On the web the game is built behind the start menu on menu.pck alone, while the staff models (and their
	# shotgun) ride only in content.pck (tools/build_web.py NOT_IN_MENU): the person is skipped here and the
	# next sync spawns them (Game.content_arrived). Loading the missing GLB instead aborts the whole build
	# on the web (a null PackedScene in World.instance_model) and the loading bar freezes where it stands.
	if not ResourceLoader.exists(game.world.model_path(String(marker.get_meta(&"model")))):
		return null
	var place := camp.relative(marker)
	var at := Vector2(place.origin.x, place.origin.z)
	var ahead := place.basis.z                 # a place faces its +Z, as the camp's props do
	var patient := bool(marker.get_meta(&"patient", false))
	var height := place.origin.y if patient else 0.0   # the patient's marker stands at the bed's top
	var stats := {"model": String(marker.get_meta(&"model")), "name": String(marker.get_meta(&"title", "")),
			"weapon": String(marker.get_meta(&"weapon", "shotgun")), "hp": 100, "armor": 0, "speed": 0.0, "range": 0.0,
			"patient": patient}
	var person: Squad.Fighter = game.squad.make_fighter(game, stats, at, height, Vector2(ahead.x, ahead.z).normalized())
	person.role = "camp_staff"
	person.post = at
	person.stationed = true
	if patient:
		lay_patient(person)
	return person

## The same person at this scene's place for their name (another camp level, ADR-0030): take the new spot.
func move_staff(game, camp: Camp, marker: Marker3D, person: Squad.Fighter) -> void:
	var place := camp.relative(marker)
	var at := Vector2(place.origin.x, place.origin.z)
	var height := place.origin.y if bool(marker.get_meta(&"patient", false)) else 0.0
	if person.at.distance_squared_to(at) < 0.0001 and absf(person.floor_height - height) < 0.001:
		return
	person.at = at
	person.floor_height = height
	person.post = at
	var ahead := place.basis.z
	person.heading = Vector2(ahead.x, ahead.z).normalized()
	if is_instance_valid(person.model):
		person.model.position = Vector3(at.x, height, at.y)
		person.model.rotation.y = game.facing(person.heading)

## A wounded man on the ward bed: no weapon in hand, the pack's death clip to its end and held still there.
static func lay_patient(person: Squad.Fighter) -> void:
	for socket in person.model.find_children("*", "BoneAttachment3D", true, false):
		for child in socket.get_children():
			child.free()
	if person.anim != null:
		person.anim.die()
		var player: AnimationPlayer = person.anim.player
		if player != null and player.current_animation != &"":
			player.seek(player.current_animation_length, true)
			player.speed_scale = 0.0

func step_guard(game, unit: Squad.Fighter, delta: float) -> void:
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	unit.recoil = maxf(0.0, unit.recoil - delta)
	unit.path_delay -= delta
	unit.search_delay -= delta
	var previous := unit.at
	var enemy = unit.enemy
	if enemy != null and (enemy.hp <= 0 or enemy.at.distance_to(Rules.CAMP_AT) > config.guard_leash):
		unit.enemy = null
		enemy = null
		unit.path.clear()
	if enemy == null and unit.search_delay <= 0.0 and not game.enemies.is_empty():
		unit.search_delay = config.guard_search
		enemy = find_target(game, unit)
		unit.enemy = enemy
	if enemy != null:
		var reach := float(unit.spec.range) + float(enemy.radius)
		var visible := Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05))
		if not visible or unit.at.distance_squared_to(enemy.at) > reach * reach:
			walk_to(game, unit, enemy.at, delta)
		else:
			unit.heading = unit.at.direction_to(enemy.at)
			if unit.cooldown <= 0.0:
				game.squad.fire_at(game, unit, enemy)
	else:
		if unit.at.distance_squared_to(unit.post) < 0.16:
			# next point of the route
			var index := route.find(unit.post - Rules.CAMP_AT)
			unit.post = patrol_point(index + 1)
			unit.path.clear()
		walk_to(game, unit, unit.post, delta, float(unit.spec.speed) * 0.55)
	game.squad.update_model(game, unit, previous, delta)

## The guards' paths use the squad's throttled grid paths; `post` stays the patrol point it returns to.
func walk_to(game, unit: Squad.Fighter, goal: Vector2, delta: float, speed := -1.0) -> void:
	game.squad.move_toward_goal(game, unit, goal, delta, speed)

## The nearest zombie in sight within the leash (nearest first, sight lines only until one is clear).
func find_target(game, unit: Squad.Fighter):
	for item in game.in_range(unit.at, config.guard_sight):
		var enemy = game.enemies[int(item.y)]
		if enemy.hp > 0 and enemy.at.distance_to(Rules.CAMP_AT) <= config.guard_leash and Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
			return enemy
	return null

# --- sentries on the watchtowers --------------------------------------------------------------------------

## Living sentries.
func sentries_alive() -> Array:
	return sentries.filter(func(unit): return unit != null and unit.down <= 0.0)

## One sentry per post of the camp's level: new posts are filled one after another, posts a lower level (a new
## run, a restored snapshot) does not have send their sentry away.
func step_sentries(game, state: CampState, delta: float, open: bool, near: bool) -> void:
	var posts := config.sentry_posts(state.camp_level)
	while sentries.size() > posts.size():
		var gone = sentries.pop_back()
		sentry_respawn.pop_back()
		if gone != null and is_instance_valid(gone.model):
			gone.model.queue_free()
	while sentries.size() < posts.size():
		sentries.append(null)
		sentry_respawn.append(config.sentry_stagger * sentries.size())
	for slot in sentries.size():
		var unit = sentries[slot]
		if unit == null:
			if open:
				sentry_respawn[slot] = maxf(0.0, sentry_respawn[slot] - delta)
				if sentry_respawn[slot] == 0.0:
					sentries[slot] = spawn_sentry(game, slot, posts[slot])
		elif near:
			step_sentry(game, unit, delta)

func spawn_sentry(game, slot: int, post: Vector3) -> Squad.Fighter:
	var stats: Dictionary = config.guard_stats.duplicate()
	stats["model"] = config.guard_models[(slot + 1) % config.guard_models.size()]
	stats["name"] = "Часовой на вышке"
	stats["range"] = config.sentry_range
	var at := Rules.CAMP_AT + Vector2(post.x, post.z)
	var outward := Vector2(post.x, post.z).normalized() if Vector2(post.x, post.z) != Vector2.ZERO else Vector2.DOWN
	var unit: Squad.Fighter = game.squad.make_fighter(game, stats, at, post.y, outward)
	unit.role = ROLE
	unit.post = at
	unit.stationed = true
	unit.phase = float(slot)
	unit.bar = StatusBar.attach(unit.model, 2.08)
	game.squad.show_bar(unit)
	spawned += 1
	return unit

## A sentry looks round from its platform and shoots the nearest zombie it sees; it stays where it stands.
func step_sentry(game, unit: Squad.Fighter, delta: float) -> void:
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	unit.recoil = maxf(0.0, unit.recoil - delta)
	unit.search_delay -= delta
	var enemy = unit.enemy
	if enemy != null and (enemy.hp <= 0 or enemy.at.distance_squared_to(unit.at) > config.sentry_sight * config.sentry_sight):
		enemy = null
		unit.enemy = null
	if enemy == null and unit.search_delay <= 0.0 and not game.enemies.is_empty():
		unit.search_delay = config.guard_search
		for item in game.in_range(unit.at, config.sentry_sight):
			var near = game.enemies[int(item.y)]
			if near.hp > 0 and Squad.can_see(game, unit, near.at, game.aim_height(near, 1.05)):
				enemy = near
				break
		unit.enemy = enemy
	if enemy != null:
		unit.heading = unit.at.direction_to(enemy.at)
		var reach := float(unit.spec.range) + float(enemy.radius)
		if unit.cooldown <= 0.0 and unit.at.distance_squared_to(enemy.at) <= reach * reach:
			if Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
				game.squad.fire_at(game, unit, enemy)
			else:
				unit.enemy = null
	game.squad.update_model(game, unit, unit.at, delta)

## Squad.hurt: a guard down. Its slot waits CampConfig.guard_respawn seconds (paused while the tent is low).
func fall(game, unit: Squad.Fighter) -> void:
	var post := sentries.find(unit)
	if post >= 0:
		unit.down = INF
		unit.enemy = null
		if is_instance_valid(unit.model):
			unit.model.queue_free()
		sentries[post] = null
		sentry_respawn[post] = config.guard_respawn
		return
	var slot := units.find(unit)
	unit.down = INF
	unit.enemy = null
	if is_instance_valid(unit.model):
		unit.model.hide()
		unit.model.queue_free()
	game.spark(unit.at, 0.9, 0.2)
	if slot < 0:
		return
	units[slot] = null
	respawn[slot] = config.guard_respawn
	game.ui.notice("%s погиб — замена через %d с" % [unit.spec.name, int(config.guard_respawn)])

## Seconds until the next guard comes back (INF: nobody is waiting), for the tent menu.
func next_return() -> float:
	var best := INF
	for slot in units.size():
		if units[slot] == null:
			best = minf(best, respawn[slot])
	return best

## Every camp person standing for the tent's watch: guards on patrol and sentries (the menu, checks).
func watch_count() -> int:
	return alive().size() + sentries_alive().size()
