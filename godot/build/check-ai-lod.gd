extends SceneTree
# Enemy AI tick scaling (ADR-0028), headless against main.tscn (the check-enemies.gd harness):
#   * near enemies decide every tick, mid ones about 10x a second, far ones about 4x a second;
#   * coming into combat reach, taking a hit and a pending pounce all force a decision at once;
#   * movement integrates every tick at every distance (smoothness and speed counts are unchanged);
#   * strikes advance and land on their usual timing while the enemy is far from the hero;
#   * the rates are logic, not graphics: no quality level changes them.
#   godot --headless --path . -s build/check-ai-lod.gd
const GROUND := Vector2(58.0, 326.0)

static func ground(at: Vector2) -> Vector2:
	return GROUND + at - Vector2(35.0, 12.0)

func _initialize() -> void:
	run.call_deferred()

func fresh(game, kind: String, at: Vector2):
	for e in game.enemies:
		if is_instance_valid(e.node):
			e.node.queue_free()
	game.enemies.clear()
	game.spawn_enemy(kind)
	var e = game.enemies[-1]
	e.at = at
	e.flank = 0.0
	return e

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.hero_height = 0.0
	seed(11)
	var dt := 1.0 / 30.0

	# near: a zombie 5 m from the hero decides on every tick
	game.hero_at = ground(Vector2(30, 10))
	var near_zombie = fresh(game, "zombie", game.hero_at + Vector2(5, 0))
	var near_speed: float = near_zombie.speed
	var near_damage: float = near_zombie.damage
	for i in 30:
		game.step_enemies(dt)
	assert(near_zombie.ai_decisions >= 29, "near enemy decides every tick (%d in 30)" % near_zombie.ai_decisions)

	# mid: hero and camp target both in the mid band for the whole walk -> about 10 decisions a second
	var mid_zombie = fresh(game, "zombie", ground(Vector2(41, 12)))
	game.hero_at = mid_zombie.at + Vector2(0, 25)
	for i in 60:
		game.step_enemies(dt)
	assert(mid_zombie.ai_decisions >= 12 and mid_zombie.ai_decisions <= 26,
		"mid enemy decides about 10x a second (%d in 60 ticks)" % mid_zombie.ai_decisions)

	# far: decisions about 4x a second, but the walk itself advances every tick at the usual speed
	var far_zombie = fresh(game, "zombie", Vector2(90, 326))
	game.hero_at = Vector2(-30, 326)
	var start: Vector2 = far_zombie.at
	var moved_ticks := 0
	for i in 60:
		var before: Vector2 = far_zombie.at
		game.step_enemies(dt)
		if far_zombie.at.distance_to(before) > 0.001:
			moved_ticks += 1
	assert(far_zombie.ai_decisions >= 4 and far_zombie.ai_decisions <= 12,
		"far enemy decides about 4x a second (%d in 60 ticks)" % far_zombie.ai_decisions)
	assert(moved_ticks >= 42, "far enemy still moves on most ticks (%d of 60)" % moved_ticks)
	var travelled: float = far_zombie.at.distance_to(start)
	var expected: float = far_zombie.speed * game.ENEMY_MOVE_SCALE * 2.0
	assert(travelled > expected * 0.7 and travelled < expected * 1.05,
		"far enemy covers the usual ground: %.2f of %.2f m" % [travelled, expected])
	assert(is_equal_approx(far_zombie.speed, near_speed) and is_equal_approx(far_zombie.damage, near_damage),
		"distance does not change an enemy's numbers")

	# coming into combat reach forces a decision on the very next tick, whatever the timer says
	var decided: int = far_zombie.ai_decisions
	game.hero_at = far_zombie.at + Vector2(3, 0)
	game.step_enemies(dt)
	assert(far_zombie.ai_decisions > decided, "entering combat reach forces a decision at once")

	# a fresh hit forces a decision at once too, from the far band
	far_zombie = fresh(game, "zombie", Vector2(90, 326))
	game.hero_at = Vector2(-30, 326)
	for i in 5:
		game.step_enemies(dt)
	decided = far_zombie.ai_decisions
	game.damage_enemy(far_zombie, 1.0, false)
	assert(far_zombie.ai_timer <= 0.0, "a hit zeroes the decision timer")
	game.step_enemies(dt)
	assert(far_zombie.ai_decisions > decided, "a hit enemy re-decides on the next tick")

	# in combat the strike still advances every tick and lands on time, far from the hero it started at
	var striker = fresh(game, "zombie", Vector2(90, 326))
	game.hero_at = striker.at + Vector2(0.7, 0)
	game.hero_height = 0.0
	game.invincible = 0.0
	game.armor = 0.0
	var hp: float = game.hero_hp
	var struck := false
	var last_strike := -1.0
	for i in 150:
		game.step_enemies(dt)
		if striker.strike_time >= 0.0:
			struck = true
			assert(last_strike < 0.0 or striker.strike_time > last_strike, "strike time never stalls mid-blow")
			last_strike = striker.strike_time
		if game.hero_hp < hp:
			break
	assert(struck and game.hero_hp < hp, "the blow lands on its usual timing")

	# the hunter's pounce follows his scream within a tick of the hold ending (windup decides every tick)
	var hunter = fresh(game, "zombie_hunter", ground(Vector2(36, 10)))
	game.hero_at = ground(Vector2(30, 10))
	var saw_windup := false
	var ticks_after_hold := -1
	for i in 300:
		var holding: bool = hunter.hold > 0.0 and hunter.windup
		game.step_enemies(dt)
		if hunter.windup:
			saw_windup = true
		if saw_windup and holding and hunter.hold <= 0.0:
			ticks_after_hold = 0
		elif ticks_after_hold >= 0:
			ticks_after_hold += 1
		if hunter.strike_kind == "jump" and hunter.strike_time >= 0.0:
			break
	assert(saw_windup, "the hunter screams first")
	assert(hunter.strike_kind == "jump" and hunter.strike_time >= 0.0, "the hunter pounces")
	assert(ticks_after_hold >= 0 and ticks_after_hold <= 3,
		"the pounce follows the scream at once (%d ticks)" % ticks_after_hold)

	# the rates are logic: no quality level moves them
	far_zombie = fresh(game, "zombie", Vector2(90, 326))
	game.hero_at = Vector2(-30, 326)
	game.step_enemies(dt)
	var interval: float = game.ai_interval(far_zombie)
	for level in Quality.LEVELS:
		game.quality.choose(level)
		assert(is_equal_approx(game.ai_interval(far_zombie), interval), "quality %s changed the AI rates" % level)
	game.quality.choose("auto")
	print("PASS ai-lod: near decides every tick, mid ~10/s, far ~4/s with the walk still every tick, combat reach / hits / windup force decisions, strikes land on time, quality leaves the rates alone")
	quit()
