extends SceneTree
var game
const Rules = preload("res://scripts/rules.gd")
func _initialize():
	verify.call_deferred()
func enemy(at: Vector2):
	game.spawn_enemy("zombie")
	var e = game.enemies[-1]
	e.at = at
	e.node.position = game.World.to_3d(at)
	e.speed = 0
	return e
func scan(delta := 0.3):
	game.separate_enemies()
	game.detection.step(game, delta)
func verify():
	seed(719)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.hero_at = Vector2(20, 12)
	game.direction = Vector2.UP
	game.hero_height = 0
	var terrain = game.world.terrain_cells.duplicate()
	game.world.terrain_cells.clear()
	var d = game.detection
	var e = enemy(Vector2(20, 7))
	var behind = enemy(Vector2(20, 18))
	var far = enemy(Vector2(20, -20))
	scan()
	assert(d.known.has(e.detection_id), "front enemy is discovered")
	assert(not d.known.has(behind.detection_id) and not d.known.has(far.detection_id), "back and distance do not reveal enemies")
	var m = d.known[e.detection_id]
	assert(m.state == "visible" and not m.wounded)
	assert(d.last_rays == 1, "distance and FOV are checked before the obstruction query")
	game.damage_enemy(e, 1.0, true)
	assert(m.wounded, "player damage turns known marker orange")
	game.direction = Vector2.DOWN
	scan()
	assert(m.state == "lost")
	var last = m.at
	e.at = Vector2(26, 4)
	scan()
	assert(m.at == last, "hidden wounded enemies cannot move their marker")
	d.step(game, 9.0)
	assert(d.known.has(e.detection_id), "memory remains for ten seconds")
	d.step(game, 1.1)
	assert(not d.known.has(e.detection_id), "memory expires")
	# Real camp geometry (the tent between), then terrain (tree) geometry using the existing segment query.
	game.direction = Vector2.UP
	var tent: Vector2 = game.camp_level().structure_rect("hq").get_center()
	game.hero_at = tent + Vector2(0, 2.6)
	e.at = tent + Vector2(0, -2.4)
	scan()
	assert(not d.known.has(e.detection_id), "the tent hides the enemy")
	game.hero_at = Vector2(20, 12)
	e.at = Vector2(20, 7)
	var tree = {"pos": Vector2(20, 9), "radius": 0.5, "height": 4.0}
	game.world.terrain_cells[game.world.cell(tree.pos)] = [tree]
	scan()
	assert(not d.known.has(e.detection_id), "tree hides the enemy")
	game.world.terrain_cells.clear()
	scan()
	assert(d.known[e.detection_id].at == e.at and d.known[e.detection_id].wounded, "rediscovery updates position and keeps injury")
	# A jumping enemy is absent from collision separation but remains detectable.
	var jumper = enemy(Vector2(24, 7))
	jumper.strike_move = "jump_attack"
	jumper.strike_time = 0.0
	d.airborne[jumper.detection_id] = true
	scan()
	assert(d.known.has(jumper.detection_id), "airborne enemies remain detectable without a world scan")
	jumper.node.hide()
	scan()
	assert(not d.known.has(jumper.detection_id), "inactive model is not detected or retained")
	# Undiscovered sound: approximate area, then exact knowledge only after a sighting.
	behind = enemy(Vector2(21, 18))
	d.hear(behind.detection_id, behind.at, game.hero_at)
	assert(d.known[behind.detection_id].state == "noise")
	assert(d.known[behind.detection_id].at.distance_to(behind.at) > 1.0, "noise never discloses exact coordinates")
	game.damage_enemy(behind, 0.5, true)
	assert(d.known[behind.detection_id].state == "noise", "damage attribution alone cannot reveal position")
	var unknown = enemy(Vector2(25, 18))
	game.damage_enemy(unknown, 0.5, false)
	assert(not d.known.has(unknown.detection_id), "squad and guard damage do not discover enemies")
	# Real projectile attribution: the hero and a fighter can both have source == null.
	game.hero_model.position = game.World.to_3d(game.hero_at)
	game.fire_delay = 0
	game.shoot(0, game.World.to_3d(e.at, 1.0))
	assert(not game.projectiles.is_empty() and game.projectiles[-1].by_player, "hero bullets preserve player ownership")
	game.make_projectile(game.hero_at, Vector2.UP, 25, 0.5, 1.0, null, 0.0, 1.0)
	assert(not game.projectiles[-1].by_player, "fighter bullets with a null source remain non-player")
	# An audible hit from behind provides only an approximate hint.
	game.invincible = 0
	game.enemy_hurt_hero(behind, 1.0)
	assert(d.known[behind.detection_id].state == "noise")
	# Attack information is remote and event-driven; nobody else is revealed.
	d.attack(unknown.detection_id, &"camp", Vector2.ZERO, unknown.at)
	assert(d.known[unknown.detection_id].attacking and d.threats.has(&"camp"))
	assert(not d.known.has(far.detection_id))
	game.damage_enemy(unknown, 0.5, false)
	assert(d.known[unknown.detection_id].wounded, "a wounded attacker is orange regardless of damage source")
	d.attack(unknown.detection_id, &"future_base", Vector2(10, 10), unknown.at)
	assert(d.threats.size() == 2, "one area attack can threaten multiple defended targets")
	d.stop_target(&"camp")
	assert(d.known[unknown.detection_id].attacking and not d.threats.has(&"camp"))
	var remote_at = d.known[unknown.detection_id].at
	d.stop_attack(unknown.detection_id)
	unknown.at += Vector2(5, 0)
	assert(d.known[unknown.detection_id].state == "lost" and d.known[unknown.detection_id].at == remote_at)
	game.damage_enemy(unknown, 999999.0, true)
	assert(not d.known.has(unknown.detection_id) and d.threats.is_empty(), "death removes markers and threat immediately")
	# Actual camp impact integration; mere presence / windup never reveals.
	var assault = enemy(Vector2.ZERO)
	assault.at = game.camp_level().push_off_plate(Rules.CAMP_AT + Vector2(0, 3), assault.radius)
	game.hero_at = Rules.CAMP_AT + Vector2(40, 20)
	assault.strike_kind = "camp"
	assault.strike_structure = "fence"
	assault.strike_move = "strike"
	assert(not d.known.has(assault.detection_id))
	game.land_enemy_strike(assault, Vector2.ZERO)
	assert(d.known.has(assault.detection_id) and d.known[assault.detection_id].attacking, "landed camp damage discovers only the attacker remotely")
	d.stop_attack(assault.detection_id)
	assert(d.known[assault.detection_id].state == "lost")
	# Bounded work and pooling under a full horde, including repeated reset.
	for i in 160:
		enemy(Vector2(18 + (i % 10) * 0.3, 2 + (i / 10) * 0.3))
	game.hero_at = Vector2(20, 12)
	game.direction = Vector2.UP
	var pool_capacity = d.pool.size() + d.known.size()
	for i in 120:
		scan(1.0 / 60.0)
		assert(d.last_rays <= d.config.rays_per_frame and d.last_checks <= d.config.checks_per_frame, "frame budgets are bounded")
	assert(d.pool.size() + d.known.size() == pool_capacity, "marker pool has no growth")
	game.clear_run()
	assert(d.known.is_empty() and d.attacks.is_empty() and d.enemies.is_empty() and d.threats.is_empty() and d.pending.is_empty())
	assert(d.pool.size() == pool_capacity, "reset returns every marker")
	print("PASS detection: FOV, distance, walls, trees, injury ownership, frozen ten-second memory, approximate noise, rediscovery, remote camp impacts, multiple base threats, immediate death, bounded work and pool reset")
	quit()
