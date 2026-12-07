extends RefCounted

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const ActorPose = preload("res://scripts/actor_pose.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const RADIUS := 0.32
const RECRUIT_REACH := 2.8
const CELL := 0.82
const STRIKE_TIME := 0.50
const LEASH := 23.0

class Fighter:
	var spec: Dictionary
	var at: Vector2
	var floor_height := 0.0
	var discovered := false
	var model: Node3D
	var pose: ActorPose          # fallback when the model has no humanoid rig or there is no library
	var anim: CrowdAnimator
	var bar: StatusBar
	var hp := 100.0
	var max_hp := 100.0
	var armor := 0.0
	var max_armor := 0.0
	var down := 0.0              # seconds until a knocked-out fighter rejoins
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
	var post := Vector2.INF
	var post_id := ""
	var patrol_time := 0.0

var fighters: Array[Fighter] = []
var guards: Array[Fighter] = []
var waiting: Array[Fighter] = []
var navigation := AStarGrid2D.new()
var navigation_dirty := true
var occupied_navigation_cells: Dictionary[Vector2i, bool] = {}
var camp_footprint := Rect2()

func hide_recruits(game, run_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	if run_seed == 0:
		rng.randomize()
	else:
		rng.seed = run_seed
	var offset := rng.randi_range(0, Rules.FIGHTERS.size() - 1)
	var houses := Homes.HOUSES.duplicate()
	for slot in Rules.SQUAD_MAX:
		var index := rng.randi_range(0, houses.size() - 1)
		var site: Array = houses.pop_at(index)
		var spots: Array = Homes.RECRUIT_SPOTS[site[0]]
		var spec: Dictionary = Rules.FIGHTERS[(offset + slot) % Rules.FIGHTERS.size()]
		place_recruit(game, site, spots[rng.randi_range(0, spots.size() - 1)], spec)

func place_recruit(game, site: Array, spot: Vector2, spec: Dictionary) -> Fighter:
	var at := Homes.site_point(site, spot)
	var height := World.walk_height(at, 1.5, game.world.terrain_near(at, at, 1.6))
	var door := Homes.site_point(site, Homes.ENTRANCES[site[0]][0])
	var person := make_fighter(game, spec, at, height, at.direction_to(door))
	person.home_plot = [site]
	person.model.hide()
	for waypoint: Vector2 in Homes.RECRUIT_EXITS[site[0]]:
		person.exit_route.append(Homes.site_point(site, waypoint))
	waiting.append(person)
	return person

func nearby_recruit(game, specialist := false) -> Fighter:
	if not game.active or game.paused or game.hero_hp <= 0 or game.pinned_by != null or game.build_mode:
		return null
	var nearest: Fighter
	var limit := RECRUIT_REACH * RECRUIT_REACH
	var altitude: float = game.hero_altitude()
	var eye := World.to_3d(game.hero_at, altitude + 1.22)
	for unit in waiting:
		if unit.spec.has("assignment") != specialist:
			continue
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
	var site: Array = unit.home_plot[0]
	var room: Rect2 = Homes.RECRUIT_ROOMS[site[0]]
	return room.has_point(Homes.local_point(site, at))

func sign_recruit(game, unit: Fighter) -> bool:
	if not game.camp_operational() or fighters.size() >= game.squad_capacity() or unit.spec.has("assignment") or not waiting.has(unit):
		return false
	waiting.erase(unit)
	unit.model.show()
	unit.bar = StatusBar.attach(unit.model, 2.08)
	show_bar(unit)
	fighters.append(unit)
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
	var gun: Dictionary = Rules.WEAPONS[unit.spec.get("weapon", "pistol")]
	var pack: Array = game.ANIMATION_SETS.get(String(gun.get("animation", "pistol")), game.ANIMATION_SETS["pistol"])
	unit.anim = CrowdAnimator.attach(unit.model, game.library_at(pack[0]), AnimationProfile.named(pack[1]))
	if unit.anim == null:
		unit.pose = ActorPose.new(unit.model)
	else:
		for mesh in unit.model.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.world.add_shadow(unit.model, Vector2(0.84, 0.69))
	if unit.spec.has("weapon"):
		game.world.hold_weapon(unit.model, game.world.instance_model(unit.spec.weapon), bool(gun.get("two_handed", false)))
	return unit

func assign_guard(unit: Fighter) -> void:
	unit.bar = StatusBar.attach(unit.model, 2.08)
	show_bar(unit)
	guards.append(unit)

func reset() -> void:
	fighters.clear()
	guards.clear()
	waiting.clear()
	navigation_dirty = true

func step(game, delta: float) -> void:
	if navigation_dirty:
		update_navigation(game)
	var altitude: float = game.hero_altitude()
	for person in waiting:
		var close: bool = person.at.distance_squared_to(game.hero_at) < 64.0
		var visible := person.discovered or (close and absf(altitude - person.floor_height) <= 0.65 and in_recruit_room(person, game.hero_at))
		if person.model.visible != visible:
			person.model.visible = visible
		if close and visible and person.anim != null:
			person.anim.move(0.0, delta)
	for slot in fighters.size():
		var unit := fighters[slot]
		var home: Vector2 = game.resolve_ground_actor(slot_position(game, slot), RADIUS, 0.0)
		if unit.down > 0:
			# a broken camp takes no one back: the fallen wait (at the end of their count) until it is mended
			unit.down = maxf(unit.down - delta, 0.0 if game.camp_hp > 0 else WAIT_FOR_CAMP)
			if unit.down <= 0:
				rejoin(game, unit, home)
			continue
		step_fighter(game, unit, home, delta)
	for unit in guards:
		unit.patrol_time = fposmod(unit.patrol_time + delta * 0.28, TAU)
		var home := unit.post + Vector2.from_angle(unit.patrol_time) * 1.2
		step_fighter(game, unit, home, delta)

func step_fighter(game, unit: Fighter, home: Vector2, delta: float) -> void:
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

func update_model(game, unit: Fighter, previous: Vector2, delta: float) -> void:
	var stride := unit.at.distance_to(previous)
	unit.model.rotation.y = lerp_angle(unit.model.rotation.y, game.facing(unit.heading), minf(1, delta * 17))
	unit.model.position = World.to_3d(unit.at, unit.floor_height)
	if unit.anim != null:
		if unit.at.distance_squared_to(game.hero_at) < 48.0 * 48.0:
			unit.anim.move(stride / maxf(delta, 0.0001), delta)
		return
	unit.phase += stride * 4.05
	unit.model.position.y += absf(sin(unit.phase)) * minf(0.03, stride)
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
	var absorbed := minf(unit.armor, amount)
	unit.armor -= absorbed
	unit.hp = maxf(0.0, unit.hp - (amount - absorbed))
	show_bar(unit)
	if unit.hp > 0:
		return
	if unit.post.is_finite():
		guards.erase(unit)
		unit.down = INF
		unit.model.queue_free()
		return
	unit.down = Rules.FIGHTER_RESPAWN
	unit.enemy = null
	unit.strike = -1
	unit.model.visible = false
	game.spark(unit.at, 0.9, 0.2)
	if game.camp_hp > 0:
		game.ui.notice("%s выбыл — вернётся через %d с" % [unit.spec.name, int(Rules.FIGHTER_RESPAWN)])
	else:
		game.ui.notice("%s выбыл — вернётся, только когда лагерь починят" % unit.spec.name)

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

func show_bar(unit: Fighter) -> void:
	if unit.bar != null:
		unit.bar.show_values(unit.hp / unit.max_hp, unit.armor / unit.max_armor if unit.max_armor > 0 else 0.0)

func active(unit: Fighter) -> bool:
	return unit.down <= 0

func heal_near(at: Vector2, radius: float, fraction: float) -> float:
	var healed := 0.0
	var reach := radius * radius
	for unit in fighters:
		if not active(unit) or unit.hp <= 0.0 or unit.at.distance_squared_to(at) > reach:
			continue
		var amount := minf(unit.max_hp - unit.hp, unit.max_hp * fraction)
		if amount > 0.0:
			unit.hp += amount
			healed += amount
			show_bar(unit)
	return healed

func treat_near(game, at: Vector2, radius: float, care: float) -> void:
	heal_near(at, radius, care * 0.08)
	for unit in fighters:
		if unit.down <= 0.0 or unit.at.distance_squared_to(at) > radius * radius:
			continue
		unit.down -= care * 2.0
		if unit.down <= 0.0:
			var floor_height := unit.floor_height
			rejoin(game, unit, unit.at)
			unit.floor_height = floor_height
			unit.model.position.y = floor_height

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
		move_toward_goal(game, unit, home, delta, unit.pace)
	else:
		unit.returning = false
	unit.search_delay -= delta
	if unit.returning or unit.search_delay > 0 or game.enemies.is_empty():
		return
	unit.search_delay = 0.22
	var anchor: Vector2 = unit.post if unit.post.is_finite() else game.hero_at
	# nearest first, sight lines only until one is clear (Game.nearest_target)
	for item in game.in_range(unit.at, float(unit.spec.sight)):
		var enemy = game.enemies[int(item.y)]
		if enemy.hp > 0 and anchor.distance_squared_to(enemy.at) < LEASH * LEASH and can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05)):
			unit.enemy = enemy
			return

func handle_target(game, unit: Fighter, home: Vector2, delta: float) -> void:
	var enemy = unit.enemy
	var anchor: Vector2 = unit.post if unit.post.is_finite() else game.hero_at
	if enemy.hp <= 0 or anchor.distance_squared_to(enemy.at) > LEASH * LEASH:
		order_return(unit)
		return
	var visible := can_see(game, unit, enemy.at, game.aim_height(enemy, 1.05))
	unit.obscured = 0.0 if visible else unit.obscured + delta
	if unit.obscured > 2.35:
		order_return(unit)
		move_toward_goal(game, unit, home, delta)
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
	unit.cooldown = unit.spec.interval
	if unit.spec.pellets == 0:
		unit.strike = 0.0
		return
	var muzzle := 1.18 + unit.floor_height
	for i in int(unit.spec.pellets):
		if game.projectiles.size() >= Rules.MAX_PROJECTILES:
			break
		var spread := float(i - 1) * 0.075 if unit.spec.pellets > 1 else randf_range(-0.02, 0.02)
		var elevation: float = (game.aim_height(enemy, 1.05) - muzzle) / maxf(0.4, unit.at.distance_to(enemy.at))
		game.make_projectile(unit.at, unit.heading.rotated(spread), 25.0, 0.58, unit.spec.damage, null, elevation, muzzle)
	unit.recoil = 0.16
	if unit.anim != null:
		unit.anim.play("fire")                      # the pack's firing clip, when it has one
	game.spark(unit.at + unit.heading * float(Rules.WEAPONS[unit.spec.weapon].get("muzzle", 0.70)), muzzle, 0.10)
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

func move_toward_goal(game, unit: Fighter, goal: Vector2, delta: float, speed := -1.0, use_navigation := true) -> void:
	var target := goal
	if use_navigation and game.obstacle_hit(World.to_3d(unit.at, 0.31), World.to_3d(goal, 0.31), null, RADIUS * 0.72, true) <= 1.0:
		if unit.path_delay <= 0 or unit.path_goal.distance_squared_to(goal) > 1.25:
			unit.path_delay = 0.37
			unit.path_goal = goal
			unit.path = path_between(unit.at, goal)
			if unit.path.is_empty() or unit.path[-1].distance_squared_to(goal) > 2.25:
				unit.path_delay = 1.25
		while not unit.path.is_empty() and unit.at.distance_squared_to(unit.path[0]) < 0.15:
			unit.path.remove_at(0)
		if not unit.path.is_empty():
			target = unit.path[0]
	else:
		unit.path.clear()
	var heading := unit.at.direction_to(target)
	if heading.is_zero_approx():
		return
	unit.heading = heading
	var step_distance := minf((speed if speed >= 0.0 else float(unit.spec.get("speed", 5.6))) * delta, unit.at.distance_to(target))
	var next: Vector2 = unit.at + heading * step_distance
	# fighters step round the hero and one another instead of walking into them
	next = game.push_circle(next, game.hero_at, RADIUS + game.PLAYER_RADIUS)
	for other in fighters:
		if other != unit and other.down <= 0:
			next = game.push_circle(next, other.at, RADIUS * 2.0)
	var movement: Vector3 = game.terrain_movement(next, RADIUS, unit.floor_height, unit.floor_height + game.STEP_HEIGHT, false)
	unit.at = Vector2(movement.x, movement.z)
	unit.floor_height = movement.y

static func can_see(game, unit: Fighter, target: Vector2, height := 1.05) -> bool:
	return game.obstacle_hit(World.to_3d(unit.at, 1.18 + unit.floor_height), World.to_3d(target, height), null, 0.065) > 1.0

static func slot_position(game, slot: int) -> Vector2:
	return game.hero_at + game.direction.rotated(2.02 + float(slot) * 2.39996) * (1.68 + float(slot) * 0.25)

func update_navigation(game) -> void:
	camp_footprint = game.camp_level().footprint
	var edge := Vector2i((Rules.BOUNDS / CELL).floor())
	var region := Rect2i(-edge, edge * 2 + Vector2i.ONE)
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
	var camp: CampLevel = game.camp_level()
	if camp != null:
		for index in camp.box_count():
			mark_rect(camp.box_rect(index).grow(RADIUS))
	for building in game.buildings:
		if building.kind != "gate" and building.hp > 0:
			mark_obstacle(building.at, 0.65 + RADIUS, building.kind == "wall", null, true)
	for unit in fighters:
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
	var start := open_cell(at)
	var end := open_cell(goal)
	if camp_footprint.has_point(goal) and not camp_footprint.has_point(at):
		# If the camp is sealed, search from its small interior instead of traversing the entire exterior.
		var route := navigation.get_point_path(end, start)
		route.reverse()
		return route
	return navigation.get_point_path(start, end, partial)
