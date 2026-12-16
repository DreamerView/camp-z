extends SceneTree
## The camp in the forest far from town (ADR-0017): the camp stands at Rules.CAMP_AT, far past the town's last
## street; the forest road is open and painted; the wild wood grows off the road and the clearing; the night's
## waves come out of the forest round the camp; a fighter's grid path leads from town to the camp; the radar
## follows the hero and points to the camp; the day is long enough for the trip.

const Rules = preload("res://scripts/rules.gd")
const Forest = preload("res://scripts/forest_layout.gd")
const World = preload("res://scripts/world.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	game.set_physics_process(false)
	for i in 3:
		await process_frame
	if not Rules.TOWN_ENABLED:
		verify_arena(game)
		return

	# ---- the camp: far from town, in the world, where the scene stands and where the run starts
	assert(Rules.WORLD.encloses(Rules.TOWN) and Rules.WORLD.has_point(Rules.CAMP_AT))
	assert(not Rules.TOWN.has_point(Rules.CAMP_AT), "the camp is not in town")
	assert(Rules.CAMP_AT.distance_to(Rules.TOWN.get_center()) >= 250.0, "far from the town's middle")
	assert(Rules.CAMP_AT.y - Rules.TOWN.end.y >= 200.0, "well past the town's ground")
	var camp: Camp = game.camp_level()
	assert(camp.origin() == Rules.CAMP_AT and camp.plate().has_point(Rules.CAMP_AT))
	assert(game.hero_at.distance_to(Rules.CAMP_AT) < 8.0, "the run starts at the camp")
	assert(game.near_tent() or game.hero_at.distance_to(camp.structure_rect("hq").get_center()) < 10.0)
	assert(Rules.DAY_TIME >= 100.0, "a day long enough to reach town and come back")

	# ---- the forest road: from the town's south street to the camp's entrance, open and painted
	assert(Forest.ROAD[0].distance_to(Vector2(32, 90)) < 0.01, "starts where the town's south street ends")
	assert(Forest.ROAD[-1].distance_to(camp.plate().get_center() + Vector2(0, camp.plate().size.y * 0.5)) < 3.5, "ends at the camp's south entrance")
	var mask: Image = load("res://assets/textures/forest_tracks.png").get_image()
	if mask.is_compressed():
		mask.decompress()
	for segment: Array in Forest.road_segments():
		var from: Vector2 = segment[0]
		var to: Vector2 = segment[1]
		var length := from.distance_to(to)
		for step in ceili(length):
			var at := from.lerp(to, step / length)
			if camp.plate().grow(1.0).has_point(at):
				continue
			assert(game.obstacle_hit(World.to_3d(at, 0.40), World.to_3d(at, 1.82), null, 0.3) > 1.0, "the road is open at %s" % at)
			var pixel := Vector2i(((at - Forest.MASK.position) * Forest.MASK_DENSITY).floor())
			assert(mask.get_pixelv(pixel).r > 0.5, "the road is painted at %s" % at)

	# ---- the wild wood: chunks of trees off the road and the clearing, a thinner wood in the siege border
	var trees := 0
	var near_camp := 0
	# trees are read from their obstacles (a headless run keeps no MultiMesh transforms): tall and thin, in the forest
	var chunks := 0
	for child in game.world.get_children():
		if child is MultiMeshInstance3D and String(child.name).begins_with("forest_"):
			chunks += 1
	assert(chunks > 100, "the forest is cut into chunks: %d batches" % chunks)
	var seen := {}
	for cell in game.world.terrain_cells.values():
		for item in cell:
			if item is World.TerrainBox or seen.has(item) or float(item.height) < 4.0 or float(item.radius) > 0.5:
				continue
			seen[item] = true
			var at: Vector2 = item.pos
			if at.y < Forest.AREA.position.y:
				continue
			trees += 1
			assert(at.distance_to(Rules.CAMP_AT) >= Forest.OPEN - 0.5, "no tree in the camp's clearing")
			assert(not Forest.clear_ground(at, 0.5, Forest.road_segments()), "no tree on the road at %s" % at)
			if Forest.in_siege(at):
				near_camp += 1
	assert(trees > 800, "a forest: %d trees" % trees)
	assert(near_camp > 0 and near_camp < trees / 6, "a thinner wood round the camp: %d of %d" % [near_camp, trees])

	# ---- the night's waves come out of the forest round the camp
	game.night = 3
	game.start_night()
	for i in 24:
		game.spawn_enemy()
		var local: Vector2 = game.enemies[-1].at - Rules.CAMP_AT
		assert(absf(local.x) <= Rules.WAVE_BOUNDS.x + 2.0 and absf(local.y) <= Rules.WAVE_BOUNDS.y + 2.0, "a wave spawns round the camp")
		assert(absf(local.x) >= Rules.WAVE_BOUNDS.x - 4.0 or absf(local.y) >= Rules.WAVE_BOUNDS.y - 4.0, "on the siege border")
	game.clear_field()

	# ---- the way from town to the camp: the fighters' grid finds it
	game.squad.update_navigation(game)
	var path: PackedVector2Array = game.squad.path_between(Vector2(24, 8.7), Rules.CAMP_AT + Vector2(0, 9.2), false)
	assert(path.size() > 20, "a grid path from the town square to the camp")
	assert(path[-1].distance_to(Rules.CAMP_AT + Vector2(0, 9.2)) < 2.0)

	# ---- the radar: a town-sized window round the hero; the camp off the window sits on its rim towards it
	var radar = game.ui.mount_debug_radar()
	radar.size = Vector2(160, 110)
	game.place_hero(Vector2(0, 0))
	var mark: Vector2 = radar.project(Rules.CAMP_AT)
	assert(mark.y > radar.size.y, "from town the camp is off the map, south")
	game.place_hero(Rules.CAMP_AT + Vector2(0, 6))
	assert(radar.project(game.hero_at).distance_to(radar.size * 0.5) < 0.01, "the hero is the radar's middle")
	print("PASS check-world: camp %s in the forest %.0f m from town, road open and painted, %d trees (%d in the siege border), waves round the camp, path from town, radar" % [Rules.CAMP_AT, Rules.CAMP_AT.distance_to(Rules.TOWN.get_center()), trees, near_camp])
	quit()

## Without the town (ADR-0019): a compact arena round the camp, like 1.18.2. The town's houses, stations and vehicles
## are neither placed nor loaded; the forest round the arena is binned into a few culling cells; the waves, the road to the camp,
## the fighters' grid and the radar work inside the arena.
func verify_arena(game) -> void:
	var arena: Rect2 = Rules.WORLD
	assert(arena == Rules.ARENA and arena.has_point(Rules.CAMP_AT), "the world is the arena round the camp")
	assert(not arena.intersects(Rules.TOWN), "no town on the map")
	var siege := Rect2(Rules.CAMP_AT - Rules.WAVE_BOUNDS, Rules.WAVE_BOUNDS * 2.0)
	assert(arena.grow(-8.0).encloses(siege), "the siege border and a strip of forest past it are walkable")
	assert(arena.size.x <= 160.0 and arena.size.y <= 120.0, "a compact arena: %s" % arena.size)
	var camp: Camp = game.camp_level()
	assert(camp.origin() == Rules.CAMP_AT and camp.plate().has_point(Rules.CAMP_AT))
	assert(game.hero_at.distance_to(Rules.CAMP_AT) < 8.0, "the run starts at the camp")
	for id: String in World.SCENERY_BUILDINGS.map(func(site): return site[0]) + preload("res://scripts/residence_layout.gd").PARKED_VEHICLES.keys():
		assert(not game.world.has_node(NodePath(id)), "no %s on the map" % id)
		assert(not game.world.model_cache.has(id), "%s is not loaded" % id)
	for cell in game.world.terrain_cells.values():
		for item in cell:
			assert(not item is World.TerrainBox, "no building or vehicle obstacles: %s" % item)
	# the road: its stretch inside the arena is open and painted up to the camp's entrance
	assert(Forest.ROAD[-1].distance_to(camp.plate().get_center() + Vector2(0, camp.plate().size.y * 0.5)) < 3.5, "ends at the camp's south entrance")
	var mask: Image = load("res://assets/textures/forest_tracks.png").get_image()
	if mask.is_compressed():
		mask.decompress()
	var road_steps := 0
	for segment: Array in Forest.road_segments():
		var from: Vector2 = segment[0]
		var to: Vector2 = segment[1]
		var length := from.distance_to(to)
		for step in ceili(length):
			var at := from.lerp(to, step / length)
			if not arena.has_point(at) or camp.plate().grow(1.0).has_point(at):
				continue
			road_steps += 1
			assert(game.obstacle_hit(World.to_3d(at, 0.40), World.to_3d(at, 1.82), null, 0.3) > 1.0, "the road is open at %s" % at)
			var pixel := Vector2i(((at - Forest.MASK.position) * Forest.MASK_DENSITY).floor())
			assert(mask.get_pixelv(pixel).r > 0.5, "the road is painted at %s" % at)
	assert(road_steps > 60, "the road crosses the arena: %d m" % road_steps)
	# the forest: scattered as one, binned into a few large culling cells (at most one batch per kind and cell, each
	# cell's trees inside it), no loading chunks or forest_range; trees off the road and the clearing, thinner in
	# the siege border
	assert(not Forest.CHUNKED and not game.world.forest_chunks.is_empty(), "the binned forest cells are registered for the drawn range (ADR-0029)")
	var cell_size: Vector2 = Forest.AREA.size / Vector2(Forest.CULL_CELLS)
	var forest_batches := 0
	var batched_trees := 0
	var cell_trees := {}                   # culling cell -> trees in its batches
	for child in game.world.get_children():
		if not (child is MultiMeshInstance3D and String(child.name).begins_with("forest_")):
			continue
		var parts := String(child.name).split("_")
		assert(parts.size() == 4 and int(parts[1]) < Forest.CULL_CELLS.x and int(parts[2]) < Forest.CULL_CELLS.y, "a culling cell: %s" % child.name)
		forest_batches += 1
		if parts[3] in ["pine", "maple"]:
			batched_trees += child.multimesh.instance_count
			var key := Vector2i(int(parts[1]), int(parts[2]))
			cell_trees[key] = int(cell_trees.get(key, 0)) + child.multimesh.instance_count
	assert(forest_batches <= Forest.CULL_CELLS.x * Forest.CULL_CELLS.y * 5 and forest_batches >= Forest.CULL_CELLS.x * Forest.CULL_CELLS.y,
			"one batch per kind and cell: %d" % forest_batches)
	var trees := 0
	var near_camp := 0
	var standing := {}                     # culling cell -> trees standing in it
	var seen := {}
	for cell in game.world.terrain_cells.values():
		for item in cell:
			if seen.has(item) or float(item.height) < 4.0 or float(item.radius) > 0.5:
				continue
			seen[item] = true
			var at: Vector2 = item.pos
			assert(Forest.AREA.has_point(at), "trees grow round the arena only: %s" % at)
			trees += 1
			assert(at.distance_to(Rules.CAMP_AT) >= Forest.OPEN - 0.5, "no tree in the camp's clearing")
			assert(not Forest.clear_ground(at, 0.5, Forest.road_segments()), "no tree on the road at %s" % at)
			if Forest.in_siege(at):
				near_camp += 1
			var own := ((at - Forest.AREA.position) / cell_size).floor()
			var key := Vector2i(clampi(int(own.x), 0, Forest.CULL_CELLS.x - 1), clampi(int(own.y), 0, Forest.CULL_CELLS.y - 1))
			standing[key] = int(standing.get(key, 0)) + 1
	assert(trees > 300, "a forest: %d trees" % trees)
	assert(batched_trees == trees, "every tree is drawn once: %d batched, %d standing" % [batched_trees, trees])
	assert(standing == cell_trees, "each tree is drawn by its own cell's batch: %s / %s" % [cell_trees, standing])
	assert(near_camp > 0 and near_camp < trees / 4, "a thinner wood round the camp: %d of %d" % [near_camp, trees])
	# the night's waves come out of the forest round the camp, inside the arena
	game.night = 3
	game.start_night()
	for i in 24:
		game.spawn_enemy()
		var spawned: Vector2 = game.enemies[-1].at
		var local: Vector2 = spawned - Rules.CAMP_AT
		assert(arena.has_point(spawned), "a wave spawns in the arena")
		assert(absf(local.x) <= Rules.WAVE_BOUNDS.x + 2.0 and absf(local.y) <= Rules.WAVE_BOUNDS.y + 2.0, "a wave spawns round the camp")
		assert(absf(local.x) >= Rules.WAVE_BOUNDS.x - 4.0 or absf(local.y) >= Rules.WAVE_BOUNDS.y - 4.0, "on the siege border")
	game.clear_field()
	# the fighters' grid covers the arena only and leads from its corner to the camp
	game.squad.update_navigation(game)
	var region: Rect2i = game.squad.navigation.region
	assert(region.size.x * region.size.y < 30000, "a small navigation grid: %s" % region.size)
	var corner := arena.position + Vector2(6.0, 6.0)
	var path: PackedVector2Array = game.squad.path_between(corner, Rules.CAMP_AT + Vector2(0, 11.2), false)
	assert(path.size() > 20 and path[-1].distance_to(Rules.CAMP_AT + Vector2(0, 11.2)) < 2.0, "a grid path from the arena's corner to the camp")
	# the radar: the whole arena round the hero
	var radar = game.ui.mount_debug_radar()
	radar.size = Vector2(160, 110)
	game.place_hero(Rules.CAMP_AT + Vector2(0, 6))
	assert(radar.project(game.hero_at).distance_to(radar.size * 0.5) < 0.01, "the hero is the radar's middle")
	var mark: Vector2 = radar.project(Rules.CAMP_AT)
	assert(Rect2(Vector2.ZERO, radar.size).has_point(mark), "the camp is on the map")
	print("PASS check-world: arena %s round the camp %s without the town, road open and painted, %d trees in %d culling batches (%d in the siege border), waves round the camp, grid %s, radar" % [arena.size, Rules.CAMP_AT, trees, forest_batches, near_camp, region.size])
	quit()
