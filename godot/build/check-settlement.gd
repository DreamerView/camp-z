extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const Layout = preload("res://scripts/residence_layout.gd")
const World = preload("res://scripts/world.gd")
const Squad = preload("res://scripts/squad.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	game.set_physics_process(false)
	if not Rules.TOWN_ENABLED:
		verify_without_town(game)
		return
	var world: Rect2 = Rules.WORLD
	assert(world.encloses(Rules.TOWN) and Rules.TOWN.size.x >= 220.0 and Rules.TOWN.size.y >= 140.0, "the full town is playable")
	for corner: Vector2 in [world.position, Vector2(world.end.x, world.position.y), Vector2(world.position.x, world.end.y), world.end]:
		var far: Vector2 = corner + (corner - world.get_center()) * 2.0
		var limit: Vector2 = game.bound(far, 0.3)
		assert(limit.is_equal_approx(corner - (corner - world.get_center()).sign() * 0.9), "movement is bounded on each corner")
	for road: Array in Layout.roads():
		var from: Vector2 = road[0]
		var to: Vector2 = road[1]
		var length := from.distance_to(to)
		for step in ceili(length * 2.0):
			var at := from.lerp(to, step / (length * 2.0))
			assert(game.obstacle_hit(World.to_3d(at, 0.40), World.to_3d(at, 1.82), null, 0.18) > 1.0,
				"open street and paths to doors at %s" % at)
	for site: Array in World.SCENERY_BUILDINGS:
		assert(World.in_arena(site[1]), "plot inside the play area")
		var entry: Array = Layout.ENTRANCES[site[0]]
		var actual: Vector2 = Layout.site_point(site, entry[0])
		assert(game.resolve_ground_actor(actual, 0.31, 0.0).distance_to(actual) < 0.05, site[0] + " approach is open")
	for id: String in Layout.PARKED_VEHICLES:
		var at: Vector2 = Layout.PARKED_VEHICLES[id][0]
		assert(World.in_arena(at) and game.world.has_node(id), id + " is visible in the playable settlement")
		assert(game.resolve_ground_actor(at, 0.31, 0.0).distance_to(at) > 0.6, id + " blocks an actor at ground level")
		var across := Vector2.RIGHT.rotated(-float(Layout.PARKED_VEHICLES[id][1])) * 3.0
		assert(game.obstacle_hit(World.to_3d(at - across, 0.65), World.to_3d(at + across, 0.65), null, 0.0) < 1.0,
			id + " stops a shot through the body")
		assert(game.obstacle_hit(World.to_3d(at, 3.3), World.to_3d(at, 4.0), null, 0.0) > 1.0,
			id + " has no invisible tall collision")

	game.squad.update_navigation(game)
	var grid: AStarGrid2D = game.squad.navigation
	var far_corner := Vector2(108.0, 73.0)
	assert(grid.region.has_point(Vector2i(far_corner / Squad.CELL)), "fighter navigation reaches the expanded map")
	assert(not game.squad.path_between(far_corner, Vector2(42, 19)).is_empty(), "a route crosses the new terrain")
	var plot := Vector2(88.2, 1.4)
	var wall_at := Vector2i((plot / Squad.CELL).round())
	assert(not grid.is_point_solid(wall_at), "the new terrain is open")
	game.place_hero(plot + Vector2(0, 2.8))
	game.ui.refresh()
	assert(game.ui.map_position_label.text == "X 58   Y 316", "HUD reports metres east and north of the camp: %s" % game.ui.map_position_label.text)
	# the camp's fence is in the routing while it stands; its breach opens the cells
	var camp: Camp = game.camp_level()
	var part: Array = camp.solid_parts(camp.get_node("Defense/Fence"))[0]
	var bounds: AABB = (part[0] as Transform3D) * (part[1] as AABB)
	var center := bounds.get_center()
	var fence_cell := Vector2i((Vector2(center.x, center.z) / Squad.CELL).round())
	game.squad.update_navigation(game)
	assert(grid.is_point_solid(fence_cell), "the standing fence affects routing")
	game.hurt_structure("fence", 99999.0)
	assert(game.squad.navigation_dirty, "the breach asks for new routes")
	game.squad.update_navigation(game)
	assert(not grid.is_point_solid(fence_cell), "the breach restores the open routing")
	game.repair_structure("fence")
	game.place_hero(Vector2(-23.25, -41.12))
	game.ui.refresh()
	assert(game.ui.map_position_label.text == "X -53   Y 361", "the town lies north of the camp: positive Y")
	game.clear_run()
	game.queue_free()
	await process_frame
	print("PASS settlement: clear streets and doors, parked vehicles and cover, navigation on the expanded map, the camp fence and its breach in the routing")
	quit()

## The town is off (Rules.TOWN_ENABLED, ADR-0019): its layout stays in the project, consistent, but nothing of it is on
## the map, loaded, in the obstacles or in the fighters' grid; movement is bounded by the arena round the camp.
func verify_without_town(game) -> void:
	var world: Rect2 = Rules.WORLD
	assert(world == Rules.ARENA and not world.intersects(Rules.TOWN), "the play area is the arena round the camp")
	for corner: Vector2 in [world.position, Vector2(world.end.x, world.position.y), Vector2(world.position.x, world.end.y), world.end]:
		var far: Vector2 = corner + (corner - world.get_center()) * 2.0
		var limit: Vector2 = game.bound(far, 0.3)
		assert(limit.is_equal_approx(corner - (corner - world.get_center()).sign() * 0.9), "movement is bounded on each corner")
	for site: Array in World.SCENERY_BUILDINGS:
		assert(Layout.ENTRANCES.has(site[0]) and Rules.TOWN.has_point(site[1]), site[0] + " layout kept for the town")
		assert(not game.world.has_node(NodePath(site[0])) and not game.world.model_cache.has(site[0]), site[0] + " is not placed or loaded")
	for id: String in Layout.PARKED_VEHICLES:
		assert(not game.world.has_node(NodePath(id)) and not game.world.model_cache.has(id), id + " is not placed or loaded")
	var boxes := 0
	for cell in game.world.terrain_cells.values():
		for item in cell:
			if item is World.TerrainBox:
				boxes += 1
	assert(boxes == 0, "no building or vehicle collisions: %d" % boxes)
	game.squad.update_navigation(game)
	var grid: AStarGrid2D = game.squad.navigation
	assert(grid.region.has_point(Vector2i((Rules.CAMP_AT / Squad.CELL).floor())), "fighter navigation covers the camp")
	assert(not grid.region.has_point(Vector2i((Rules.TOWN.get_center() / Squad.CELL).floor())), "and not the town")
	game.place_hero(Rules.CAMP_AT + Vector2(28.0, -4.0))
	game.ui.refresh()
	assert(game.ui.map_position_label.text == "X 28   Y 4", "HUD reports metres east and north of the camp: %s" % game.ui.map_position_label.text)
	# the camp's fence is in the routing while it stands; its breach opens the cells
	var camp: Camp = game.camp_level()
	var part: Array = camp.solid_parts(camp.get_node("Defense/Fence"))[0]
	var bounds: AABB = (part[0] as Transform3D) * (part[1] as AABB)
	var center := bounds.get_center()
	var fence_cell := Vector2i((Vector2(center.x, center.z) / Squad.CELL).round())
	game.squad.update_navigation(game)
	assert(grid.is_point_solid(fence_cell), "the standing fence affects routing")
	game.hurt_structure("fence", 99999.0)
	assert(game.squad.navigation_dirty, "the breach asks for new routes")
	game.squad.update_navigation(game)
	assert(not grid.is_point_solid(fence_cell), "the breach restores the open routing")
	game.repair_structure("fence")
	game.clear_run()
	game.queue_free()
	await process_frame
	print("PASS settlement: town off (ADR-0019): layout kept, no houses, stations or vehicles placed, loaded or colliding; arena bounds, the camp fence and its breach in the routing")
	quit()
