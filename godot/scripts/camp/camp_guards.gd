## Camp guards: hired watchmen (CampState's staff roster), apart from the hero's followers (Squad). Nobody
## appears on their own: a patrol slot (the tent's `guards` effect plus the camp level's) or a tower post is
## manned only while its roster entry is hired and alive (Game.hire_staff); a fallen one stays empty until
## rehired in the tent menu. They walk the patrol route point to point, pausing to look outwards, prioritize
## threats to the camp or themselves, move to an open firing line without leaving their sector, and return to patrol.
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
## see; they may shift their stance on the deck but never leave it to chase. They are not in alive(). A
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
# Selection scans the horde once, but only this many expensive geometry checks follow.
const SIGHT_CHECKS := 8
const CLOSE_THREAT := 3.0
const COVER_INSET := 1.15
const POSITION_MARGIN := 0.85
const RESCUE_WINDOW := 24.0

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
var sentry_decks: Array[Rect2] = []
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
	sentry_decks.clear()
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
		if unit.down > 0.0:
			step_wound(game, unit, delta)
		elif near:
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
	unit.search_delay = fmod(float(slot) * 0.11, maxf(0.24, config.guard_search))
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
	var sight := maxf(config.guard_sight, float(unit.spec.range))
	if not target_available(unit, enemy, sight * 1.20):
		if enemy != null:
			clear_engagement(unit)
		enemy = null
	if unit.search_delay <= 0.0:
		unit.search_delay = maxf(0.24, config.guard_search)
		var next = find_target(game, unit)
		if next != enemy:
			unit.enemy = next
			unit.obscured = 0.0
			unit.wait_left = 0.0
			unit.path.clear()
			if next == null:
				clear_engagement(unit)
			enemy = next
		# For patrols last_home is the frozen firing/retreat point for this decision, not a formation slot.
		# Do not move the goal every simulation frame: that bypasses Squad's path-query throttle.
		unit.last_home = maneuver_goal(game, unit, enemy) if enemy != null else Vector2.INF
	if enemy == null:
		patrol(game, unit, delta)
	else:
		if unit.last_home.is_finite() and unit.at.distance_squared_to(unit.last_home) > POSITION_MARGIN * POSITION_MARGIN:
			walk_to(game, unit, unit.last_home, delta)
		unit.heading = unit.at.direction_to(enemy.at)
		if unit.cooldown <= 0.0 and within_fire_range(unit, enemy):
			if Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
				game.squad.fire_at(game, unit, enemy)
	game.squad.update_model(game, unit, previous, delta)

func clear_engagement(unit: Squad.Fighter) -> void:
	unit.enemy = null
	unit.obscured = 0.0
	unit.last_home = Vector2.INF
	unit.path.clear()
	resume_patrol(unit)

func maneuver_goal(game, unit: Squad.Fighter, enemy) -> Vector2:
	var d := unit.at.distance_to(enemy.at)
	var direction := unit.at.direction_to(enemy.at)
	if direction.is_zero_approx():
		direction = unit.heading
	var visible := Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05))
	var plate: Rect2 = game.camp_plate()
	var inside := plate.has_point(unit.at)
	if visible:
		if d < CLOSE_THREAT:
			var safe := clamp_patrol_goal(unit.at - direction * 3.3, inside, plate)
			# When backed against a fence, sidestep along it instead of trying to step through it.
			if safe.distance_squared_to(unit.at) < 1.20:
				var tangent := Vector2(-direction.y, direction.x)
				var left := clamp_patrol_goal(unit.at - direction * 1.6 + tangent * 3.0, inside, plate)
				var right := clamp_patrol_goal(unit.at - direction * 1.6 - tangent * 3.0, inside, plate)
				safe = left if left.distance_squared_to(enemy.at) >= right.distance_squared_to(enemy.at) else right
			return safe if safe.distance_squared_to(enemy.at) > d * d + 0.5 else Vector2.INF
		if within_fire_range(unit, enemy):
			return Vector2.INF
		return clamp_patrol_goal(enemy.at - direction * float(unit.spec.range) * 0.74, inside, plate)
	var line := fence_line_point(game, enemy.at)
	var same_side := inside == plate.has_point(enemy.at)
	var approach: Vector2 = enemy.at - direction * clampf(float(unit.spec.range) * 0.45, 2.8, 6.0) if same_side else line
	var tangent := Vector2(-direction.y, direction.x)
	var base := clamp_patrol_goal(approach, inside, plate)
	if not same_side:
		# Search along the wall rather than toward the centre of the whole camp.
		var outside: Vector2 = enemy.at - enemy.at.clamp(plate.position, plate.end)
		if not outside.is_zero_approx():
			tangent = Vector2.UP if absf(outside.x) > absf(outside.y) else Vector2.RIGHT
	var target := Vector3(enemy.at.x, game.aim_height(enemy, 1.05), enemy.at.y)
	var face := tangent if (unit.at - base).dot(tangent) >= 0.0 else -tangent
	# At most five rays, only on tactical orders. Try plausible holes/angles before holding close to the predicted breach.
	for offset: float in [0.0, 3.3, -3.3, 6.3, -6.3]:
		var point := clamp_patrol_goal(base + face * offset, inside, plate)
		var muzzle := Vector3(point.x, 1.18 + unit.floor_height, point.y)
		if game.obstacle_hit(muzzle, target, null, 0.045, false, true) > 1.0:
			return point
	# An intact opaque wall stops shots. Camp patrols already inside hold their threatened sector even if a breach opened elsewhere.
	return base

func clamp_patrol_goal(goal: Vector2, stay_inside: bool, plate: Rect2) -> Vector2:
	var offset := goal - Rules.CAMP_AT
	if offset.length_squared() > config.guard_leash * config.guard_leash:
		goal = Rules.CAMP_AT + offset.normalized() * config.guard_leash
	if stay_inside:
		var inset := plate.grow(-COVER_INSET)
		if inset.has_area():
			goal = goal.clamp(inset.position, inset.end)
	return goal

static func target_available(unit: Squad.Fighter, enemy, reach: float) -> bool:
	return enemy != null and enemy.hp > 0.0 and not enemy.retreating and unit.at.distance_squared_to(enemy.at) <= reach * reach

static func within_fire_range(unit: Squad.Fighter, enemy) -> bool:
	# Match the nominal weapon reach; the visible collision shape still decides whether a shot lands.
	var reach := float(unit.spec.range)
	return unit.at.distance_squared_to(enemy.at) <= reach * reach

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

## Important enemies are not simply the nearest: the defenders cover different threats and an attacker
## actively swinging at a structure gets priority, except for a zombie in immediate melee range.
func find_target(game, unit: Squad.Fighter, sentry := false, deck := Rect2()):
	if game.enemies.is_empty():
		return null
	var sight := config.sentry_sight if sentry else config.guard_sight
	sight = maxf(sight, float(unit.spec.range))
	var d_max := sight * sight
	var plateau: Rect2 = game.camp_plate()
	var cohort: Array = sentries if sentry else units
	var picks: Array[Vector2] = []
	var cover = null
	var cover_score := -INF
	var home_side: int = game.perimeter_side(unit.post) if sentry else -1
	for i in game.enemies.size():
		var enemy = game.enemies[i]
		if enemy.hp <= 0.0 or enemy.retreating:
			continue
		var d := unit.at.distance_squared_to(enemy.at)
		if d > d_max or (sentry and not within_fire_range(unit, enemy)):
			continue
		var near_wall: bool = enemy.at.distance_squared_to(enemy.at.clamp(plateau.position, plateau.end)) <= 16.0
		var hits_camp: bool = enemy.strike_time >= 0.0 and enemy.strike_kind == "camp"
		var approaches_wall: bool = near_wall and not enemy.assault_segment.is_empty()
		var threat := 25.0 if hits_camp else (11.0 if approaches_wall else 0.0)
		if near_wall and enemy.kamikaze_arming:
			threat += 11.0
		var score := threat - sqrt(d)
		# The selected tower protects its own wall first. Self-defense still wins,
		# and a clear shot on a neighboring flank is useful when this one is quiet.
		if sentry and near_wall:
			var objective: Dictionary = game.camp.fence_segments.get(enemy.assault_segment, {})
			var anchor: Vector2 = objective.get("center", enemy.at)
			if not anchor.is_finite():
				anchor = enemy.at
			if game.perimeter_side(anchor) == home_side:
				score += 20.0
		if d < CLOSE_THREAT * CLOSE_THREAT:
			score += 30.0
		if enemy.strike_time >= 0.0 and enemy.strike_kind == "fighter" and enemy.strike_fighter == unit:
			score += 30.0
		if enemy == unit.enemy:
			score += 1.75
		for peer in cohort:
			if peer != null and peer != unit and peer.down <= 0.0 and peer.enemy == enemy:
				score -= 7.0
		if not sentry and (hits_camp or approaches_wall) and score > cover_score:
			cover = enemy
			cover_score = score
		var insert_at := picks.size()
		while insert_at > 0 and picks[insert_at - 1].x < score:
			insert_at -= 1
		if insert_at < SIGHT_CHECKS:
			if picks.size() == SIGHT_CHECKS:
				picks.pop_back()
			picks.insert(insert_at, Vector2(score, i))
	var probes := SIGHT_CHECKS
	for index in picks.size():
		var enemy = game.enemies[int(picks[index].y)]
		probes -= 1
		if Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
			if sentry:
				unit.last_home = unit.at
			return enemy
		if sentry and deck.has_area() and index < 2:
			for offset: float in [0.0, -0.48, 0.48]:
				# Leave at least two ordinary visibility checks for other targets; never exceed the scan budget.
				if probes <= 2:
					break
				probes -= 1
				var point := sentry_firing_point(game, unit, enemy, deck, offset)
				if point.is_finite():
					unit.last_home = point
					return enemy
		if probes <= 0:
			break
	return cover

func sentry_firing_point(game, unit: Squad.Fighter, enemy, deck: Rect2, offset: float) -> Vector2:
	# Move the actor, not the ray. Every candidate leaves room for the body inside the actual deck.
	var interior := deck.grow(-0.27)
	if not interior.has_area():
		return Vector2.INF
	var center := deck.get_center()
	var heading: Vector2 = center.direction_to(enemy.at)
	if heading.is_zero_approx():
		return Vector2.INF
	var outward := (center + heading * deck.size.length()).clamp(interior.position, interior.end)
	var candidate := (outward + heading.orthogonal() * offset).clamp(interior.position, interior.end)
	if candidate.distance_squared_to(enemy.at) > pow(float(unit.spec.range), 2):
		return Vector2.INF
	var from := Vector3(candidate.x, Squad.shooter_muzzle(unit), candidate.y)
	var target := Vector3(enemy.at.x, game.aim_height(enemy, 1.05), enemy.at.y)
	return candidate if game.obstacle_hit(from, target, null, Squad.SHOOTER_PAD, false, true) > 1.0 else Vector2.INF

# --- sentries on the watchtowers --------------------------------------------------------------------------

## Living sentries.
func sentries_alive() -> Array:
	return sentries.filter(func(unit): return unit != null and unit.down <= 0.0 and unit.model.visible)

## One stable slot per perimeter anchor. An upgrade moves the living unit to the new floor. A sentry stands
## only while its post is hired (CampState) and its tower segment still stands.
func sync_sentries(game, camp: Camp) -> void:
	state = game.camp
	sentry_markers = camp.watch_markers.duplicate()
	sentry_decks.resize(sentry_markers.size())
	sentry_decks.fill(Rect2())
	for tower in camp.towers:
		if tower.has("watch_slot") and int(tower.watch_slot) < sentry_decks.size():
			sentry_decks[int(tower.watch_slot)] = tower.get("guard_deck", tower.deck)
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
		if unit.post != at or not is_equal_approx(unit.floor_height, place.origin.y):
			unit.at = at
			unit.post = at
			unit.floor_height = place.origin.y
			unit.last_home = Vector2.INF
			unit.model.position = place.origin
		unit.model.visible = standing and camp.post_standing(slot) and state.staff_sentry_at(slot) == "alive"

func step_sentries(game, delta: float, open: bool, near: bool) -> void:
	var camp: Camp = game.camp_model
	if not is_instance_valid(camp):
		return
	var posts_visible := is_instance_valid(camp.watch_batch) and camp.watch_batch.visible
	for slot in sentries.size():
		var unit = sentries[slot]
		if unit != null and unit.down > 0.0:
			step_wound(game, unit, delta)
			continue
		if not posts_visible:
			continue
		if unit == null:
			if open and state != null and state.staff_sentry_at(slot) == "alive" and camp.post_standing(slot):
				sentries[slot] = spawn_sentry(game, slot, camp.relative(sentry_markers[slot]).origin)
		elif near and camp.post_standing(slot):
			step_sentry(game, unit, delta, sentry_decks[slot])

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
	unit.search_delay = fmod((float(slot) + 0.5) * 0.11, maxf(0.24, config.guard_search))
	if unit.anim != null and unit.anim.player.current_animation != &"":
		var player: AnimationPlayer = unit.anim.player
		player.seek(player.current_animation_length * float(slot) / sentries.size(), true)
	unit.bar = StatusBar.attach(unit.model, 2.08)
	game.squad.show_bar(unit)
	spawned += 1
	return unit

## A sentry stays on its platform. Only reachable targets are retained; a blocked target cannot tie it
## up for the old 2.2 second timeout while another zombie is exposed.
func step_sentry(game, unit: Squad.Fighter, delta: float, deck := Rect2()) -> void:
	var previous := unit.at
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	unit.recoil = maxf(0.0, unit.recoil - delta)
	unit.search_delay -= delta
	if not target_available(unit, unit.enemy, float(unit.spec.range)):
		unit.enemy = null
	if unit.search_delay <= 0.0:
		unit.search_delay = maxf(0.24, config.guard_search)
		unit.last_home = Vector2.INF
		unit.enemy = find_target(game, unit, true, deck)
	var enemy = unit.enemy
	if deck.has_area():
		var stance := unit.last_home if enemy != null and unit.last_home.is_finite() else unit.post
		var safe := deck.grow(-0.26)
		if safe.has_area():
			unit.at = unit.at.move_toward(stance.clamp(safe.position, safe.end), delta * 2.2)
	if enemy != null:
		unit.heading = unit.at.direction_to(enemy.at)
		if unit.cooldown <= 0.0 and within_fire_range(unit, enemy) and Squad.can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
			game.squad.fire_at(game, unit, enemy)
	else:
		unit.heading = (unit.at - Rules.CAMP_AT).normalized()
	game.squad.update_model(game, unit, previous, delta)

## Squad.hurt: a guard down. Its roster entry falls with it: the slot stays empty until rehired in the tent
## menu (CampState.staff), never on a timer.
func fall(game, unit: Squad.Fighter) -> void:
	if unit.down > 0.0:
		return
	unit.down = RESCUE_WINDOW
	unit.enemy = null
	unit.strike = -1.0
	unit.recoil = 0.0
	unit.pace = 0.0
	unit.path.clear()
	unit.last_home = Vector2.INF
	game.squad.show_wound(unit, true)
	game.ui.notice("%s: нужна помощь!" % unit.spec.name)
	var side: int = game.perimeter_side(unit.at)
	if side >= 0:
		game.ui.note_compass_guard_help(side, unit.at)

func step_wound(game, unit: Squad.Fighter, delta: float) -> void:
	unit.down = maxf(0.0, unit.down - delta / maxf(0.05, game.frame_time_scale))
	if unit.down <= 0.0:
		expire_wound(game, unit)
	elif unit.anim != null and unit.model.visible and unit.anim.dead:
		unit.anim.move(0.0, delta)

func rescue(game, unit: Squad.Fighter) -> bool:
	if unit.down <= 0.0 or not is_finite(unit.down) or unit.hp > 0.0:
		return false
	if not units.has(unit) and not sentries.has(unit):
		return false
	unit.hp = unit.max_hp * 0.5
	unit.down = 0.0
	unit.cooldown = maxf(unit.cooldown, 0.55)
	unit.search_delay = 0.0
	game.squad.show_wound(unit, false)
	game.squad.show_bar(unit)
	return true

func expire_wound(game, unit: Squad.Fighter) -> void:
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
	game.ui.notice("%s погиб — наймите замену в палатке" % unit.spec.name)

## Nobody comes back on a timer any more (the roster decides): kept for the checks that ask.
func next_return() -> float:
	return INF

## Every camp person standing for the tent's watch: guards on patrol and sentries (the menu, checks).
func watch_count() -> int:
	return alive().size() + sentries_alive().size()
