extends SceneTree

const World := preload("res://scripts/world.gd")
const Rules := preload("res://scripts/rules.gd")
const Squad := preload("res://scripts/squad.gd")
const ROUTES := {
	"house": [Vector2(0.55, 5.15), Vector2(0.55, 3.72), 0.594],
	"house_1": [Vector2(-4.23, 2.02), Vector2(-0.80, 2.02), 0.444],
	"house_2": [Vector2(-0.48, 4.93), Vector2(-0.48, 3.21), 0.615],
	"house_3": [Vector2(-1.46, 3.48), Vector2(-1.46, 1.95), 0.555],
	"house_4": [Vector2(0, 5.10), Vector2(0, 2.63), 1.009],
	"house_5": [Vector2(-2.52, 3.37), Vector2(-0.25, 3.37), 0.686],
	"house_6": [Vector2(3.25, 1.40), Vector2(-0.22, 1.40), 0.583],
}

const NEW_ROOMS := [
	["house", [Vector2(0.31, 5.10), Vector2(0.31, 1.55)]],
	["house_2", [Vector2(-0.68, 4.91), Vector2(-0.68, 0.90)]],
	["house_4", [Vector2(0, 5.13), Vector2(0, 2.85), Vector2(-0.70, 2.24), Vector2(-0.70, 0.12)]],
	["med_station", [Vector2(0.55, 0.02), Vector2(-1.65, 0.02)]],
	["electro_station", [Vector2(11.25, 0), Vector2(6.1, 0), Vector2(1.9, 0), Vector2(-2.9, 0),
		Vector2(-2.9, 3.6), Vector2(-6.35, 3.6)]],
	["electro_station", [Vector2(6.1, 0), Vector2(2.55, 0), Vector2(2.55, 3.10), Vector2(2.55, 5.18), Vector2(2.55, 7.44)]],
	["police_station", [Vector2(6.55, 0), Vector2(2.35, 0), Vector2(-1.0, 0),
		Vector2(-1.0, 1.53), Vector2(-4.16, 1.53)]],
]

func _initialize() -> void:
	verify.call_deferred()

func site_point(site: Array, point: Vector2) -> Vector2:
	return site[1] + point.rotated(-float(site[2])) * World.building_scale(site[0])

func walk(game, goal: Vector2) -> bool:
	var direction: Vector2 = game.hero_at.direction_to(goal)
	game.move_local = Vector2.ZERO
	game.world.camera.yaw = atan2(direction.x, -direction.y)
	game.ui.touch_move = Vector2(0, -0.58)
	for frame in 280:
		game.step_player(1.0 / 60.0)
		if game.hero_at.distance_to(goal) <= 0.11:
			game.ui.touch_move = Vector2.ZERO
			return true
	game.ui.touch_move = Vector2.ZERO
	return false

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	game.set_physics_process(false)
	if not Rules.TOWN_ENABLED:
		# the town is off (ADR-0019): its houses and stations are not on the map, so nobody climbs their stairs;
		# the layouts the routes below are measured on stay in the project for when it comes back
		for site: Array in World.SCENERY_BUILDINGS:
			assert(not game.world.has_node(NodePath(site[0])) and not game.world.model_cache.has(site[0]), site[0] + " is not on the map")
			assert(Rules.TOWN.has_point(site[1]) and not Rules.WORLD.has_point(site[1]), site[0] + " stands in the town, outside the arena")
		for house in World.HOUSES:
			assert(ROUTES.has(house[0]), house[0] + " keeps its stair route")
		assert(Squad.residence_exit(Rules.CAMP_AT).is_empty(), "no house exits round the camp")
		game.queue_free()
		await process_frame
		print("PASS residences: town off (ADR-0019), %d houses and stations kept out of the arena with their routes" % World.SCENERY_BUILDINGS.size())
		quit()
		return
	for house in World.HOUSES:
		var id: String = house[0]
		var route: Array = ROUTES[id]
		var from := site_point(house, route[0])
		var goal := site_point(house, route[1])
		game.place_hero(from)
		assert(walk(game, goal), "%s access stairs: stopped at %s; expected %s" % [id, game.hero_at, goal])
		assert(is_equal_approx(game.hero_floor, float(route[2]) * World.building_scale(id)), id + " floor height")
		assert(game.hero_height == 0.0, id + " climb finished without a jump")
		assert(walk(game, from), id + " stairs back down")
		assert(is_zero_approx(game.hero_floor), id + " return to terrain")
	for route: Array in NEW_ROOMS:
		var site: Array = World.SCENERY_BUILDINGS.filter(func(item): return item[0] == route[0])[0]
		var points: Array = route[1]
		game.place_hero(site_point(site, points[0]))
		for i in range(1, points.size()):
			var arrived := walk(game, site_point(site, points[i]))
			assert(arrived, "entry to %s, waypoint %d: standing at %s, expected %s" % [route[0], i, game.hero_at, site_point(site, points[i])])
		for i in range(points.size() - 2, -1, -1):
			assert(walk(game, site_point(site, points[i])), "exit from %s, waypoint %d" % [route[0], i])

	var garage: Array = World.HOUSES[3]
	var entrance := site_point(garage, Vector2(1.36, 2.59))
	var inside := site_point(garage, Vector2(1.36, -0.25))
	game.place_hero(entrance)
	assert(walk(game, inside), "red house: garage is open")
	assert(game.obstacle_hit(World.to_3d(inside, 1.15),
		World.to_3d(site_point(garage, Vector2(1.36, -5.1)), 1.15), null, 0.02) <= 1.0, "garage wall provides cover")
	assert(walk(game, entrance), "red house: garage exit")

	var police: Array = World.STATIONS[2]
	var yard := site_point(police, Vector2(3.15, 0.0))
	var police_garage := site_point(police, Vector2(-1.36, -3.58))
	game.place_hero(site_point(police, Vector2(6.55, 0.0)))
	assert(walk(game, yard), "police gate")
	assert(walk(game, site_point(police, Vector2(3.15, -3.58))), "police yard")
	assert(walk(game, police_garage), "police garage")
	var shelf := site_point(police, Vector2(-5.11, 1.62))
	assert(game.obstacle_hit(World.to_3d(shelf, 0.8), World.to_3d(site_point(police, Vector2(-5.11, 0.4)), 0.8),
		null, 0.02) <= 1.0, "police shelving has physical cover")

	var white: Array = World.HOUSES[1]
	var outside := site_point(white, ROUTES.house_1[0])
	var room := site_point(white, ROUTES.house_1[1])
	game.squad.update_navigation(game)
	preload("res://build/check-squad.gd").add_fighters(game)
	var fighter = game.squad.fighters[0]
	var fighter_home: Vector2 = fighter.at
	game.squad.place(game, fighter, outside)
	for frame in 150:
		game.squad.move_toward_goal(game, fighter, room, 1.0 / 30.0)
		if fighter.at.distance_to(room) < 0.15:
			break
	assert(fighter.at.distance_to(room) < 0.15 and fighter.floor_height > 0.60, "fighter climbs through the white house doorway")
	game.squad.place(game, fighter, fighter_home)
	game.place_hero(outside)
	assert(walk(game, room), "hero waits inside the white house")
	game.night_mods.hero_focus = 100.0
	game.spawn_enemy("zombie")
	var zombie = game.enemies[-1]
	zombie.at = outside
	zombie.flank = 0.0
	for frame in 150:
		game.step_enemies(1.0 / 30.0)
		if zombie.at.distance_to(room) < 1.0:
			break
	assert(zombie.at.distance_to(room) < 1.0 and zombie.floor_height > 0.60, "zombie can pursue the hero upstairs at the entrance")
	game.clear_run()
	game.queue_free()
	await process_frame
	print("PASS residences: seven stairways, new rooms and station interiors, solid furniture cover, fighter and zombie access")
	quit()
