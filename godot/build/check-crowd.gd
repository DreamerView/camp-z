extends SceneTree
# Crowd and economy rules from the playtest (1.18.0):
#   * zombies keep apart and do not walk through trees, they walk round one in their way instead of sticking;
#   * a share of every wave flanks, and the wave comes in groups from one side at a time;
#   * kills pay gold straight to the hero, no coins on the ground;
#   * the M14 bullet goes through zombies in a line;
#   * the field round the camp is open (no trees close to it).
#   godot --headless --path . -s build/check-crowd.gd
const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Layout = preload("res://scripts/residence_layout.gd")
const Forest = preload("res://scripts/forest_layout.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	seed(11)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.invincible = 99999.0

	# --- open field round the camp, a thinner wood on the arena
	for key in game.world.terrain_cells:
		for item in game.world.terrain_cells[key]:
			if float(item.height) > 4.0 and float(item.radius) < 0.5:
				var from_camp: float = item.pos.distance_to(Rules.CAMP_AT)
				assert(from_camp >= Forest.OPEN - 0.5, "a tree %.1f m from the camp" % from_camp)
				if Rules.TOWN_ENABLED:
					assert(item.pos.length() >= World.TREE_CLEAR, "a tree %.1f m from the town square" % item.pos.length())

	# --- zombies keep apart
	game.hero_at = Rules.CAMP_AT + Vector2(30, 20)
	for i in 30:
		game.spawn_enemy("zombie")
		game.enemies[-1].at = Rules.CAMP_AT + Vector2(-30, -20) + Vector2(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2))
	for n in 30:
		game.step_enemies(1.0 / 30.0)
	var closest := INF
	for a in game.enemies.size():
		for b in range(a + 1, game.enemies.size()):
			var pair: float = game.enemies[a].at.distance_to(game.enemies[b].at) / (game.enemies[a].radius + game.enemies[b].radius)
			closest = minf(closest, pair)
	assert(closest > 0.75, "zombies stand in one another: %.2f of their radii" % closest)
	var flankers := 0
	for e in game.enemies:
		if e.flank != 0.0:
			flankers += 1
	assert(flankers > 4 and flankers < 22, "about 40 %% flank: %d of 30" % flankers)
	game.clear_field()

	# --- a tree in the way: never walked through, walked round
	var tree = null
	for key in game.world.terrain_cells:
		for item in game.world.terrain_cells[key]:
			var local: Vector2 = item.pos - Rules.CAMP_AT
			if float(item.height) > 4.0 and float(item.radius) < 0.5 and local.length() > 24.0 and World.in_arena(Rules.CAMP_AT + local * 1.2):
				var alone := true
				for other in game.world.terrain_near(item.pos, item.pos, 3.0):
					if other != item and other.pos.distance_to(item.pos) < 3.0:
						alone = false
				if alone:
					tree = item
					break
		if tree != null:
			break
	assert(tree != null, "a lone tree on the arena")
	var line: Vector2 = (tree.pos - Rules.CAMP_AT).normalized()
	game.hero_at = tree.pos - line * 6.0
	game.spawn_enemy("zombie")
	var z = game.enemies[-1]
	z.flank = 0.0
	z.at = tree.pos + line * 1.2
	var reached := false
	for n in 240:
		game.step_enemies(1.0 / 30.0)
		assert(z.at.distance_to(tree.pos) >= float(tree.radius) + z.radius - 0.01, "the zombie went through the tree")
		if z.at.distance_to(game.hero_at) < 1.6:
			reached = true
			break
	assert(reached, "the zombie got round the tree to the hero (at %.1f m)" % z.at.distance_to(game.hero_at))
	game.clear_field()
	# Cabins and stations are solid for projectiles and enemies can go round them.
	for site in (World.SCENERY_BUILDINGS if Rules.TOWN_ENABLED else []):
		var center := World.to_3d(site[1], 1.0)
		var extent := World.building_footprint(site).x * 0.5 + 2.0
		var across := World.to_3d(Vector2.RIGHT.rotated(-float(site[2])) * extent)
		var batch := game.world.get_node_or_null(NodePath(site[0])) as MultiMeshInstance3D
		assert(batch != null, site[0])
		if DisplayServer.get_name() != "headless":
			var visual_scale := batch.multimesh.get_instance_transform(0).basis.x.length()
			assert(is_equal_approx(visual_scale, World.building_scale(site[0])), site[0] + " visual scale matches terrain")
		assert(game.obstacle_hit(center - across, center + across, null, 0.0) < 1.0, site[0])
	for street: Array in (Layout.STREETS if Rules.TOWN_ENABLED else []):
		var points: Array = street[1]
		for i in range(1, points.size()):
			var span: float = points[i - 1].distance_to(points[i])
			for sample in ceili(span):
				var road: Vector2 = points[i - 1].lerp(points[i], float(sample) / span)
				assert(game.obstacle_hit(World.to_3d(road, 0.49), World.to_3d(road, 1.82), null, 0.22) > 1.0,
					"street is clear at %s" % road)
	game.squad.update_navigation(game)
	# Keep the hero as the pursuit target so the detour ends at the chosen approach.
	var hero_focus: float = game.night_mods.hero_focus
	game.night_mods.hero_focus = 100.0
	for site in (World.SCENERY_BUILDINGS if Rules.TOWN_ENABLED else []):
		for offset in [-1.5, 0.0, 0.3, 2.0]:
			var cabin: Vector2 = site[1]
			var away := Vector2.RIGHT.rotated(-float(site[2]))
			var half := World.building_footprint(site) * 0.5
			var back := half.x + 0.95
			game.hero_at = cabin + away * (back + 0.85)
			game.spawn_enemy("zombie")
			z = game.enemies[-1]
			z.flank = 0.0
			z.at = game.bound(cabin - away * back + away.orthogonal() * offset, z.radius)
			reached = false
			var detour_seconds := ceili(20.0 + 1.4 * half.length())
			for n in 30 * detour_seconds:
				game.step_enemies(1.0 / 30.0)
				if z.at.distance_to(game.hero_at) < 1.6 or (z.strike_time >= 0.0 and z.strike_kind == "hero"):
					reached = true                    # a blow pushes the hero back: reaching him is striking him
					break
			assert(reached, "the zombie got round %s (offset %.1f; stuck at %s, %.1f m from the hero)" % [site[0], offset, z.at, z.at.distance_to(game.hero_at)])
			game.clear_field()
	game.night_mods.hero_focus = hero_focus

	if Rules.TOWN_ENABLED:
		check_station_access(game)         # no stations on the map without the town (ADR-0019)

	# --- the wave comes in groups, each from one side
	game.night = 4
	game.phase = "day"
	game.start_night()
	var group: int = game.group_left
	assert(group == 5 + 4)
	var edges := {}
	for i in group:
		game.spawn_enemy()
		var at: Vector2 = game.enemies[-1].at
		var local: Vector2 = at - Rules.CAMP_AT
		var edge := 0 if local.x > Rules.WAVE_BOUNDS.x - 2 else (1 if local.x < -Rules.WAVE_BOUNDS.x + 2 else (2 if local.y > 0 else 3))
		assert(World.in_arena(at) and local.abs().length() <= Rules.WAVE_BOUNDS.length() + 2.0, "waves arrive around the camp in the forest")
		edges[edge] = true
	assert(edges.size() == 1, "one group, one side: %s" % str(edges.keys()))
	game.remaining = 3
	game.group_left = 1
	game.spawn_delay = 0.0
	game.step_phase(0.01)
	assert(game.spawn_delay >= game.GROUP_GAP * 0.8 and game.group_left == mini(18, 5 + 4), "a breather before the next group")
	game.clear_field()
	game.remaining = 0
	game.bosses_left = 0
	game.mutants_left = 0

	# --- loot goes straight to the hero
	game.spawn_enemy("gromila")
	var gold: int = game.gold
	game.damage_enemy(game.enemies[-1], 99999.0)
	assert(game.gold > gold, "the brute pays gold at once")
	assert(not ("drops" in game), "no coins on the field to pick up")

	# --- the M14 goes through a line of zombies
	assert(Rules.WEAPONS.m14.damage / Rules.WEAPONS.m14.cooldown > Rules.WEAPONS.ak47.damage / Rules.WEAPONS.ak47.cooldown, "the M14 hits hardest per second")
	game.hero_at = Rules.CAMP_AT + Vector2(-8.0, -12.0)          # the open clearing outside the camp's fence
	var line_up: Array = []
	for i in 3:
		game.spawn_enemy("gromila")
		var e = game.enemies[-1]
		e.at = game.hero_at + Vector2(3.0 + i * 1.6, 0)
		e.armor = 0.0
		line_up.append(e)
	game.fire_bullet(World.to_3d(game.hero_at, 1.2), World.to_3d(game.hero_at + Vector2(0.6, 0), 1.2), Vector3(1, 0, 0), 30.0, 0.8, 62.0, null, game.tracer, 2)
	for n in 20:
		game.step_projectiles(1.0 / 60.0)
	for e in line_up:
		assert(e.hp < e.max_hp, "every zombie in the line is hit")
	assert(line_up[2].max_hp - line_up[2].hp < line_up[0].max_hp - line_up[0].hp, "less damage further down the line")
	if Rules.TOWN_ENABLED:
		print("PASS crowd: separation, building detours, three station entrances for player, fighters and zombies, solid walls and equipment, wave groups, loot, M14 penetration")
	else:
		print("PASS crowd: separation, tree detours, wave groups, loot, M14 penetration (town off: building and station checks wait for it)")
	quit()

func check_station_access(game) -> void:
	var routes := {
		"med_station": [Vector2(4.85, -1.02), Vector2(0.53, -1.02), Vector2(1.58, -2.85), Vector2(-4.86, 0.40), Vector2(-2.26, 0.40)],
		"electro_station": [Vector2(11.25, 0.0), Vector2(7.25, 0.0), Vector2(7.37, -6.90), Vector2(-11.50, 1.12), Vector2(-8.10, 1.12)],
		"police_station": [Vector2(6.55, 0.0), Vector2(3.10, 0.0), Vector2(4.74, 3.93), Vector2(-7.12, 0.40), Vector2(-5.39, 0.40)],
	}
	var yard_rails := {
		"med_station": [Vector2(4.05, 0.95), Vector2(1.95, 0.95)],
		"electro_station": [Vector2(11.35, 4.95), Vector2(9.37, 4.95)],
	}
	preload("res://build/check-squad.gd").add_fighters(game)
	var fighter = game.squad.fighters[0]
	# Keep the test fighter away from the stations except while testing its own route.
	game.squad.place(game, fighter, Vector2(2.0, 4.0))
	var fighter_home: Vector2 = fighter.at
	game.squad.update_navigation(game)
	for station in World.STATIONS:
		var name: String = station[0]
		var yaw: float = station[2]
		var center: Vector2 = station[1]
		var scale := World.building_scale(name)
		var walk_steps := ceili(130 * scale)
		var points: Array[Vector2] = []
		for point: Vector2 in routes[name]:
			points.append(center + point.rotated(-yaw) * scale)
		var entrance := points[0]
		var inside := points[1]
		assert(game.obstacle_hit(World.to_3d(entrance, 1.0), World.to_3d(inside, 1.0), null, 0.045) > 1.0, name + " clear doorway")
		assert(game.obstacle_hit(World.to_3d(points[3], 1.0), World.to_3d(points[4], 1.0), null, 0.045) <= 1.0, name + " solid wall")
		assert(game.obstacle_hit(World.to_3d(inside, 0.65), World.to_3d(points[2], 0.65), null, 0.045) <= 1.0, name + " solid equipment")

		var actor := entrance
		for step in walk_steps:
			actor = game.resolve_ground_actor(actor.move_toward(inside, 0.06), game.PLAYER_RADIUS, 0.0)
		assert(actor.distance_to(inside) < 0.12, name + " player can enter")
		for step in walk_steps:
			actor = game.resolve_ground_actor(actor.move_toward(entrance, 0.06), game.PLAYER_RADIUS, 0.0)
		assert(actor.distance_to(entrance) < 0.12, name + " player can leave")
		actor = points[3]
		for step in walk_steps:
			actor = game.resolve_ground_actor(actor.move_toward(points[4], 0.06), game.PLAYER_RADIUS, 0.0)
		assert(actor.distance_to(points[4]) > 0.9, name + " player cannot pass through the wall")
		actor = inside
		for step in walk_steps:
			actor = game.resolve_ground_actor(actor.move_toward(points[2], 0.06), game.PLAYER_RADIUS, 0.0)
		assert(actor.distance_to(points[2]) > 0.35, name + " player cannot pass through the equipment")
		if yard_rails.has(name):
			var outside_rail := center + Vector2(yard_rails[name][0]).rotated(-yaw) * scale
			var beyond_rail := center + Vector2(yard_rails[name][1]).rotated(-yaw) * scale
			assert(game.obstacle_hit(World.to_3d(outside_rail, 0.42), World.to_3d(beyond_rail, 0.42), null, 0.045) <= 1.0, name + " solid yard rail")
			actor = outside_rail
			for step in walk_steps:
				actor = game.resolve_ground_actor(actor.move_toward(beyond_rail, 0.06), game.PLAYER_RADIUS, 0.0)
			assert(actor.distance_to(beyond_rail) > 0.9, name + " player cannot pass through the yard rail")

		game.hero_at = entrance + entrance.direction_to(inside).orthogonal() * 2.5
		game.squad.place(game, fighter, entrance)
		for step in walk_steps:
			game.squad.move_toward_goal(game, fighter, inside, 1.0 / 30.0)
			if fighter.at.distance_to(inside) < 0.28:
				break
		assert(fighter.at.distance_to(inside) < 0.28, name + " fighter can enter")
		game.squad.place(game, fighter, fighter_home)

		game.hero_at = inside
		game.spawn_enemy("zombie")
		var enemy = game.enemies[-1]
		enemy.at = entrance
		enemy.flank = 0.0
		for step in ceili(140 * scale):
			game.step_enemies(1.0 / 30.0)
			if enemy.at.distance_to(inside) < 1.05:
				break
		assert(enemy.at.distance_to(inside) < 1.05, name + " zombie can enter")
		game.clear_field()
