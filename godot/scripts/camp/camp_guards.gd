## Camp guards: hired watchmen (CampState's staff roster), apart from the hero's followers (Squad). Nobody
## appears on their own: a patrol slot (the tent's `guards` effect plus the camp level's) or a tower post is
## manned only while its roster entry is hired and alive (Game.hire_staff); a fallen one stays empty until
## rehired in the tent menu. They walk the patrol route point to point, pausing to look outwards, shoot the
## nearest zombie they can see (over level 1's low fence included), close in on it no further
## than the leash from the camp and walk back to the route.
##
## Bodies, clips, paths and shots are the squad's (Squad.make_fighter, move_toward_goal, can_see, fire_at,
## update_model): nothing is duplicated. Zombies see them through Game.cache_targets like any fighter, and
## Squad.hurt hands a guard's fall back here.
##
## Far from the hero with no zombie near the camp, guards stand where they are and only the respawn timers run
## (the simplified simulation): their state is kept, so nothing resets when the hero comes back.
##
## Sentries (the military outpost's watchtowers, CampLevelSpec.posts) are guards too, on top of that count: one per
## platform, hired per post like the patrol. They stand on it (floor height), look farther (CampConfig.sentry_sight) and shoot whatever zombie they
## see; they never walk, chase or come down, so zombies neither hunt nor reach them (they are not in alive()). A
## fallen one's post stays empty until rehired; a fallen post segment steps its sentry away until repaired. New towers' sentries report one after another
## (CampConfig.sentry_stagger), so the level's completion creates no burst of bodies.
##
## Camp staff (the medic, the gunsmith) stand at the camp's NPC places of the camp's level (Camp.staff_places).
## They have no combat AI: no targets, no paths, no shots; zombies do not hunt them. A place's person appears
## once its camp level is built, steps away (hidden) while the structure lies in ruins and comes back when it is
## restored (sync_staff, called when the camp's view changes, never per frame). Near the hero they play the
## idle clip of their pack. A `patient` place (a wounded man on the ward bed, ADR-0031) lies instead: the pack's
## death clip played to its end and held, the marker's height is the bed's top. Another level's scene has its own
## places: a person of the same name moves to the new place, one without a place here steps away (hidden).
##
## Ambient residents (the camp's neighbours: the cook, the radio operator, people walking their errands
## between the fire, the shelter, the supply corner and the posts) are visual only, from the scene's
## `Residents` places (Camp.ambient_routes): they walk their route with the squad's paths and clips, pause
## facing each place, and are in nobody's target lists — they never shoot and zombies never hunt them.
## While a zombie is near the camp they stop and watch instead of walking past a fight. A scene without
## `Residents` (levels 2+) has none; sync_staff rebuilds them when the camp's view changes.
class_name CampGuards
extends RefCounted

const Rules = preload("res://scripts/rules.gd")

const Squad = preload("res://scripts/squad.gd")

const ROLE := "camp_guard"

var config: CampConfig
## The last state seen (step/sync_staff): a fall marks its roster entry dead there (rehire in the tent menu).
var state: CampState
## One entry per slot (the tent's level decides how many): the guard, or null while the slot waits to be hired
## (or to report once hired, while the tent is low).
var units: Array = []
## Seconds left before each empty slot's guard comes back.
var respawn: Array[float] = []
var spawned := 0
## The guards' route at the camp's level (camp space).
var route := PackedVector2Array()
## Camp staff: NPC place name -> its person (Squad.Fighter, never in the squad's lists).
var staff := {}
## Ambient residents: the scene's Residents people (Squad.Fighter, visual only). The array object is
## registered in Squad.body_groups once, so fighters and residents step round one another.
var residents: Array = []
var residents_linked := false
## The camp scene the residents were built for ("" while a model is still missing from the loaded packs).
var residents_key := ""
## Sentries: one entry per tower post (the sentry, or null while it waits to come back) and their timers.
var sentries: Array = []
var sentry_markers: Array[Marker3D] = []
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
	free_residents()
	residents_key = ""
	for unit in sentries:
		if unit != null and is_instance_valid(unit.model):
			unit.model.queue_free()
	sentries.clear()
	sentry_markers.clear()
	sentry_respawn.clear()
	route = config.patrol_route(1) if config != null else PackedVector2Array()

## Living guards, for zombies' targets and the doctor's heal.
func alive() -> Array:
	return units.filter(func(unit): return unit != null and unit.down <= 0.0)

## Patrol slots the camp may hire for (the tent's `guards` effect plus the camp level's).
func wanted(state: CampState) -> int:
	return state.patrol_slots()

## The tent standing high enough for the fallen to come back.
func respawn_open(state: CampState) -> bool:
	var hq: CampStructure = state.of(CampState.HQ)
	return hq.operational() and hq.hp >= hq.max_hp * config.guard_pause_below

func step(game, state: CampState, delta: float) -> void:
	self.state = state
	var count := wanted(state)
	route = config.patrol_route(state.camp_level)
	while units.size() < count:
		units.append(null)
		respawn.append(0.0)
	var open := respawn_open(state)
	var threat := zombies_near(game)
	var near: bool = game.hero_at.distance_to(Rules.CAMP_AT) < config.far_distance or threat
	for slot in units.size():
		var unit = units[slot]
		if unit != null and (slot >= count or state.staff_patrol_at(slot) != "alive"):
			# the roster says this slot is no longer manned (it fell, or the tent lost the slot): step away
			if is_instance_valid(unit.model):
				unit.model.queue_free()
			units[slot] = null
			unit = null
		if unit == null:
			# a hired guard reports at once once the tent allows it; an unhired slot stays empty
			if open and slot < count and state.staff_patrol_at(slot) == "alive":
				units[slot] = spawn(game, slot)
			continue
		if near:
			step_guard(game, unit, delta)
	step_sentries(game, delta, open, near)
	if near:
		step_residents(game, delta, threat)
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
	var points := route if not route.is_empty() else config.patrol
	var start_index := posmod(slot, points.size())
	var point := patrol_point(start_index)
	var unit: Squad.Fighter = game.squad.make_fighter(game, stats, point, 0.0, Vector2.DOWN)
	unit.route_index = start_index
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
## second one), who hides while the place's structure lies in ruins. Places with a hired role (CampConfig.
## staff_places_role: the medic, the gunsmith, the engineer) get their person only while that role is hired;
## other places (the patient) are scenery and always stand. Cheap; called when the view changes.
func sync_staff(game, camp: Camp) -> void:
	if camp == null:
		return
	state = game.camp
	var seen := {}
	for marker in camp.staff_places():
		seen[marker.name] = true
		var role := String(config.staff_places_role.get(marker.name, ""))
		var hired: bool = role == "" or state.staff_single(role) == "alive"
		var live := hired and camp.marker_live(marker)
		var person = staff.get(marker.name)
		if not hired:
			if person != null:
				if is_instance_valid(person.model):
					person.model.queue_free()
				staff.erase(marker.name)
			continue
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
	sync_residents(game, camp)   # the scene's ambient people (Residents), rebuilt with the view
	sync_sentries(game, camp)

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

# --- ambient residents: the camp's neighbours, visual only --------------------------------------------------

## The scene's `Residents` people for this view: built once per camp scene (a level without the node has
## none), rebuilt when the view changes. A model that is not in the loaded packs yet (the web menu build)
## leaves the key unset so the next sync (content arrived) tries again, as with the staff.
func sync_residents(game, camp: Camp) -> void:
	var routes := camp.ambient_routes()
	var key := camp.scene_file_path
	if key == residents_key and residents.size() == routes.size():
		return
	free_residents()
	residents_key = key
	if routes.is_empty():
		return
	for def in routes:
		var person := spawn_resident(game, def)
		if person == null:
			residents_key = ""
			free_residents()
			return
		residents.append(person)
	if not residents_linked:
		game.squad.body_groups.append(residents)
		residents_linked = true

func free_residents() -> void:
	for person in residents:
		if is_instance_valid(person.model):
			person.model.queue_free()
	residents.clear()

func spawn_resident(game, def: Dictionary) -> Squad.Fighter:
	if not ResourceLoader.exists(game.world.model_path(String(def.model))):
		return null
	var stats := {"model": String(def.model), "name": String(def.title), "weapon": String(def.weapon),
			"hp": 100, "armor": 0, "speed": config.resident_speed, "range": 0.0, "damage": 0.0, "interval": 1.0, "pellets": 0}
	var at: Array = def.at
	var face: Array = def.face
	var first_face: Vector2 = face[0]
	var person: Squad.Fighter = game.squad.make_fighter(game, stats, at[0], 0.0,
			first_face if first_face != Vector2.ZERO else Vector2.DOWN)
	person.role = "resident"
	person.route = PackedVector2Array(at)
	person.route_face = PackedVector2Array(face)
	person.pause_at = PackedFloat32Array(def.pause)
	person.post = at[0]
	person.stationed = person.route.size() < 2
	person.route_index = 1 if person.route.size() > 1 else 0
	return person

## A resident walks its route point to point (the squad's throttled grid paths), pauses facing each place
## and walks on; a one-point route stands at its place. While a zombie is near the camp everyone stops
## and looks outwards — neighbours do not stroll past a fight at the fence.
func step_residents(game, delta: float, threat: bool) -> void:
	for person in residents:
		if not is_instance_valid(person.model) or not person.model.visible:
			continue
		var previous: Vector2 = person.at
		if threat:
			var outward: Vector2 = person.at - Rules.CAMP_AT
			if outward.length_squared() > 0.25:
				person.heading = outward.normalized()
		elif person.wait_left > 0.0:
			person.wait_left -= delta
		elif person.stationed:
			var face0: Vector2 = person.route_face[0]
			if face0 != Vector2.ZERO:
				person.heading = face0
		else:
			var goal: Vector2 = person.route[person.route_index]
			person.post = goal
			if person.at.distance_squared_to(goal) < 0.25:
				arrive_resident(person)
			else:
				game.squad.move_toward_goal(game, person, goal, delta, config.resident_speed)
				if stuck_skip(person, delta):
					arrive_resident(person)
		game.squad.update_model(game, person, previous, delta)

## At a route point: pause facing the place (its own `pause` meta, else the configured range), then on.
func arrive_resident(person: Squad.Fighter) -> void:
	var index := person.route_index
	var pause := person.pause_at[index] if index < person.pause_at.size() else -1.0
	person.wait_left = pause if pause >= 0.0 else randf_range(config.resident_pause_min, config.resident_pause_max)
	var face: Vector2 = person.route_face[index]
	if face != Vector2.ZERO:
		person.heading = face
	person.route_index = (index + 1) % person.route.size()
	person.path.clear()
	person.stuck_time = 0.0
	person.stuck_at = person.at

## No progress toward the goal for a few seconds (a point blocked by a body, a path that ends short):
## report it so the caller moves on instead of pushing at the same spot forever.
func stuck_skip(unit: Squad.Fighter, delta: float) -> bool:
	if unit.at.distance_squared_to(unit.stuck_at) > 0.04:
		unit.stuck_at = unit.at
		unit.stuck_time = 0.0
		return false
	unit.stuck_time += delta
	if unit.stuck_time > 2.5:
		unit.stuck_time = 0.0
		unit.stuck_at = unit.at
		return true
	return false

func step_guard(game, unit: Squad.Fighter, delta: float) -> void:
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	unit.recoil = maxf(0.0, unit.recoil - delta)
	unit.path_delay -= delta
	unit.search_delay -= delta
	var previous := unit.at
	var enemy = unit.enemy
	var far := config.guard_sight * 1.4
	if enemy != null and (enemy.hp <= 0 or unit.at.distance_squared_to(enemy.at) > far * far):
		unit.enemy = null
		enemy = null
		unit.obscured = 0.0
		unit.path.clear()
		resume_patrol(unit)
	if enemy == null and unit.search_delay <= 0.0 and not game.enemies.is_empty():
		unit.search_delay = config.guard_search
		enemy = find_target(game, unit)
		unit.enemy = enemy
		if enemy != null:
			unit.wait_left = 0.0
			unit.path.clear()
	if enemy != null:
		var visible := Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05))
		unit.obscured = 0.0 if visible else unit.obscured + delta
		if visible:
			unit.heading = unit.at.direction_to(enemy.at)
			var reach := float(unit.spec.range) + float(enemy.radius)
			if unit.at.distance_squared_to(enemy.at) <= reach * reach:
				if unit.cooldown <= 0.0:
					game.squad.fire_at(game, unit, enemy)
			else:
				# close in to just inside the weapon's reach, never past the leash round the camp: a zombie
				# at the fence is shot over it (level 1) or taken at the fence line, not run down in the forest
				var aim: Vector2 = enemy.at - unit.heading * reach * 0.8
				var from_camp: Vector2 = aim - Rules.CAMP_AT
				if from_camp.length() > config.guard_leash:
					aim = Rules.CAMP_AT + from_camp.normalized() * config.guard_leash
				walk_to(game, unit, aim, delta)
		elif unit.obscured > config.guard_lose_sight:
			unit.enemy = null
			unit.obscured = 0.0
			unit.path.clear()
			resume_patrol(unit)
		else:
			if unit.obscured > 0.6 and unit.search_delay <= 0.0 and not game.enemies.is_empty():
				unit.search_delay = config.guard_search
				var other = find_target(game, unit)
				if other != null and other != enemy:
					enemy = other
					unit.enemy = other
					unit.obscured = 0.0
					unit.path.clear()
					game.squad.update_model(game, unit, previous, delta)
					return
			if game.inside_gates(unit.at) == game.inside_gates(enemy.at):
				walk_to(game, unit, enemy.at, delta)        # the same side of the fence: go and find it
			else:
				walk_to(game, unit, fence_line_point(game, enemy.at), delta)   # across the fence: its line, on our side
	else:
		patrol(game, unit, delta)
	game.squad.update_model(game, unit, previous, delta)

## Walking the patrol route: the next point is the guard's own index (never looked up by position, which
## float drift turned into "back to the first point"), a pause at each point looking outwards, and a point
## that cannot be reached (a body standing on it, a path ending short) is skipped after a few seconds
## instead of being pushed at forever.
func patrol(game, unit: Squad.Fighter, delta: float) -> void:
	if route.is_empty():
		return
	unit.route_index = posmod(unit.route_index, route.size())
	if unit.wait_left > 0.0:
		unit.wait_left -= delta
		return
	var goal := Rules.CAMP_AT + route[unit.route_index]
	unit.post = goal
	if unit.at.distance_squared_to(goal) < 0.49:
		var point: Vector2 = route[unit.route_index]
		unit.wait_left = randf_range(config.guard_pause_min, config.guard_pause_max)
		if point.length_squared() > 0.09:
			unit.heading = point.normalized()
		unit.route_index = posmod(unit.route_index + 1, route.size())
		unit.path.clear()
		unit.stuck_time = 0.0
		unit.stuck_at = unit.at
		return
	walk_to(game, unit, goal, delta, float(unit.spec.speed) * config.guard_patrol_mult)
	if stuck_skip(unit, delta):
		unit.route_index = posmod(unit.route_index + 1, route.size())
		unit.path.clear()

## Back on the route at the point nearest to where the guard stands (no traipsing across the camp).
func resume_patrol(unit: Squad.Fighter) -> void:
	if route.is_empty():
		return
	var best := 0
	var best_d := INF
	for i in route.size():
		var d := unit.at.distance_squared_to(Rules.CAMP_AT + route[i])
		if d < best_d:
			best_d = d
			best = i
	unit.route_index = best
	unit.wait_left = 0.0
	unit.stuck_time = 0.0
	unit.stuck_at = unit.at

## The camp's fence line (just inside the plate) nearest the way to `enemy_at`.
func fence_line_point(game, enemy_at: Vector2) -> Vector2:
	var inset: Rect2 = game.camp_plate().grow(-0.7)
	return Vector2(clampf(enemy_at.x, inset.position.x, inset.end.x), clampf(enemy_at.y, inset.position.y, inset.end.y))

## The guards' paths use the squad's throttled grid paths; `post` stays the patrol point it returns to.
func walk_to(game, unit: Squad.Fighter, goal: Vector2, delta: float, speed := -1.0) -> void:
	game.squad.move_toward_goal(game, unit, goal, delta, speed)

## The nearest zombie in sight (nearest first, sight lines only until one is clear). Engaging is bounded
## by the guard's own sight; the chase stops at the leash (step_guard's intercept clamp).
func find_target(game, unit: Squad.Fighter):
	for item in game.in_range(unit.at, config.guard_sight):
		var enemy = game.enemies[int(item.y)]
		if enemy.hp > 0 and Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
			return enemy
	return null

# --- sentries on the watchtowers --------------------------------------------------------------------------

## Living sentries.
func sentries_alive() -> Array:
	return sentries.filter(func(unit): return unit != null and unit.down <= 0.0 and unit.model.visible)

## One stable slot per perimeter anchor. An upgrade moves the living unit to the new floor. A sentry stands
## only while its post is hired (CampState) and its tower segment still stands.
func sync_sentries(game, camp: Camp) -> void:
	state = game.camp
	sentry_markers = camp.watch_markers.duplicate()
	while sentries.size() > sentry_markers.size():
		var gone = sentries.pop_back()
		sentry_respawn.pop_back()
		if gone != null and is_instance_valid(gone.model):
			gone.model.queue_free()
	while sentries.size() < sentry_markers.size():
		sentries.append(null)
		sentry_respawn.append(config.sentry_stagger * sentries.size())
	state.ensure_sentry_slots(sentry_markers.size())
	var standing := is_instance_valid(camp.watch_batch) and camp.watch_batch.visible
	for slot in sentries.size():
		var unit: Squad.Fighter = sentries[slot]
		if unit == null:
			continue
		var place := camp.relative(sentry_markers[slot])
		var at := Vector2(place.origin.x, place.origin.z)
		if unit.at != at or not is_equal_approx(unit.floor_height, place.origin.y):
			unit.at = at
			unit.post = at
			unit.floor_height = place.origin.y
			unit.model.position = place.origin
		unit.model.visible = standing and camp.post_standing(slot) and state.staff_sentry_at(slot) == "alive"

func step_sentries(game, delta: float, open: bool, near: bool) -> void:
	var camp: Camp = game.camp_model
	if not is_instance_valid(camp) or not is_instance_valid(camp.watch_batch) or not camp.watch_batch.visible:
		return
	for slot in sentries.size():
		var unit = sentries[slot]
		if unit == null:
			if open and state != null and state.staff_sentry_at(slot) == "alive" and camp.post_standing(slot):
				sentries[slot] = spawn_sentry(game, slot, camp.relative(sentry_markers[slot]).origin)
		elif near and camp.post_standing(slot):
			step_sentry(game, unit, delta)

func spawn_sentry(game, slot: int, post: Vector3) -> Squad.Fighter:
	var stats: Dictionary = config.guard_stats.duplicate()
	stats["model"] = config.guard_models[(slot + 1) % config.guard_models.size()]
	stats["name"] = "Часовой на вышке"
	stats["range"] = config.sentry_range
	var at := Vector2(post.x, post.z)
	var outward := (at - Rules.CAMP_AT).normalized()
	var unit: Squad.Fighter = game.squad.make_fighter(game, stats, at, post.y, outward)
	unit.role = ROLE
	unit.post = at
	unit.stationed = true
	unit.phase = float(slot)
	if unit.anim != null and unit.anim.player.current_animation != &"":
		var player: AnimationPlayer = unit.anim.player
		player.seek(player.current_animation_length * float(slot) / sentries.size(), true)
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
	var far := config.sentry_sight * 1.3
	if enemy != null and (enemy.hp <= 0 or unit.at.distance_squared_to(enemy.at) > far * far):
		enemy = null
		unit.enemy = null
		unit.obscured = 0.0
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
		var visible := Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05))
		unit.obscured = 0.0 if visible else unit.obscured + delta
		if unit.obscured > config.guard_lose_sight:
			unit.enemy = null
		elif visible and unit.cooldown <= 0.0:
			var reach := float(unit.spec.range) + float(enemy.radius)
			if unit.at.distance_squared_to(enemy.at) <= reach * reach:
				game.squad.fire_at(game, unit, enemy)
	else:
		unit.heading = (unit.at - Rules.CAMP_AT).normalized()
	game.squad.update_model(game, unit, unit.at, delta)

## Squad.hurt: a guard down. Its roster entry falls with it: the slot stays empty until rehired in the tent
## menu (CampState.staff), never on a timer.
func fall(game, unit: Squad.Fighter) -> void:
	var post := sentries.find(unit)
	if post >= 0:
		unit.down = INF
		unit.enemy = null
		if is_instance_valid(unit.model):
			unit.model.queue_free()
		sentries[post] = null
		sentry_respawn[post] = config.guard_respawn
		if state != null:
			state.staff_set_sentry(post, "dead")
		game.mark_progress_dirty()
		game.ui.notice("%s погиб — наймите замену в палатке" % unit.spec.name)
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
	if state != null:
		state.staff_set_patrol(slot, "dead")
	game.mark_progress_dirty()
	game.ui.notice("%s погиб — наймите замену в палатке" % unit.spec.name)

## Nobody comes back on a timer any more (the roster decides): kept for the checks that ask.
func next_return() -> float:
	return INF

## Every camp person standing for the tent's watch: guards on patrol and sentries (the menu, checks).
func watch_count() -> int:
	return alive().size() + sentries_alive().size()
