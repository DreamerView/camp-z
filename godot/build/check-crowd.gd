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
	game.quest = {}

	# --- open field round the camp, a thinner wood on the arena
	for key in game.world.terrain_cells:
		for item in game.world.terrain_cells[key]:
			if float(item.height) > 4.0 and float(item.radius) < 0.5:
				assert(item.pos.length() >= World.TREE_CLEAR, "a tree %.1f m from the camp" % item.pos.length())

	# --- zombies keep apart
	game.hero_at = Vector2(30, 20)
	for i in 30:
		game.spawn_enemy("zombie")
		game.enemies[-1].at = Vector2(-30, -20) + Vector2(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2))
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
			if float(item.height) > 4.0 and float(item.radius) < 0.5 and item.pos.length() > 24.0 and World.in_arena(item.pos * 1.2):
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
	var line: Vector2 = tree.pos.normalized()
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
	# a cabin in the way (9.5 m across): it does not stick against the wall
	for house in [1, 4, 5]:
		for offset in [-1.5, 0.0, 0.3, 2.0]:
			var cabin: Vector2 = World.HOUSES[house][1]
			var away: Vector2 = -cabin.normalized()           # the hero on the camp's side, the zombie behind the cabin
			game.hero_at = cabin + away * 8.5
			game.spawn_enemy("zombie")
			z = game.enemies[-1]
			z.flank = 0.0
			z.at = game.bound(cabin - away * 5.8 + away.orthogonal() * offset, z.radius)
			reached = false
			for n in 30 * 15:
				game.step_enemies(1.0 / 30.0)
				if z.at.distance_to(game.hero_at) < 1.6 or (z.strike_time >= 0.0 and z.strike_kind == "hero"):
					reached = true                    # a blow pushes the hero back: reaching him is striking him
					break
			assert(reached, "the zombie got round cabin %d (offset %.1f; stuck at %s, %.1f m from the hero)" % [house, offset, z.at, z.at.distance_to(game.hero_at)])
			game.clear_field()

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
		var edge := 0 if at.x > Rules.BOUNDS.x - 2 else (1 if at.x < -Rules.BOUNDS.x + 2 else (2 if at.y > 0 else 3))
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
	game.hero_at = Vector2(-20, 10)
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
	print("PASS crowd: open field round the camp, zombies keep apart, 40 % flank, round a tree not through it, groups from one side with a breather, gold straight to the hero, M14 goes through a line")
	quit()
