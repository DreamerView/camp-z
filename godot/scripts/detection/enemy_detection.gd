## Observer-local knowledge. Never give renderers Enemy references or live hidden positions.
## Called once per rendered simulation frame, not per catch-up tick.
extends RefCounted
signal changed
const Config = preload("res://scripts/detection/detection_config.gd")
class Marker:
	var id := 0
	var at := Vector2.ZERO
	var state := "visible"
	var wounded := false
	var attacking := false
	var born := 0.0
	var confirmed := 0.0
	var seen := -1000.0
	var lost := 0.0
	var expires := 0.0

var config = Config.new()
var now := 0.0
var known: Dictionary = {}
var enemies: Dictionary = {}
var injured: Dictionary = {}
var airborne: Dictionary = {}
var attacks: Dictionary = {} # enemy ID -> set of universal defended target IDs
var threats: Dictionary = {} # defended target ID -> {at, count}
var pool: Array[Marker] = []
var pending: Array[int] = []
var cursor := 0
var next_scan := 0.0
var next_id := 1
var removals: Array[int] = []
var last_rays := 0
var last_checks := 0
var total_rays := 0
var total_checks := 0

func _init(parameters: Resource = null) -> void:
	if parameters != null:
		config = parameters
	for i in config.max_markers:
		pool.append(Marker.new())

func register(enemy) -> int:
	var id := next_id
	next_id += 1
	enemies[id] = enemy
	return id

func remove(id: int) -> void:
	stop_attack(id)
	release_marker(id)
	enemies.erase(id)
	airborne.erase(id)
	injured.erase(id)
	changed.emit()

func reset() -> void:
	for id in known:
		pool.append(known[id])
	known.clear()
	enemies.clear()
	injured.clear()
	airborne.clear()
	attacks.clear()
	threats.clear()
	pending.clear()
	cursor = 0
	now = 0.0
	next_scan = 0.0
	changed.emit()
	# IDs remain monotonic: delayed events from an old run cannot identify a new enemy.

func live(id: int) -> bool:
	if not enemies.has(id):
		return false
	var e = enemies[id]
	return e.hp > 0 and is_instance_valid(e.node) and e.node.is_inside_tree() and not e.node.is_queued_for_deletion() and e.node.visible

func marker(id: int) -> Marker:
	if known.has(id):
		return known[id]
	if pool.is_empty():
		return null
	var m := pool.pop_back() as Marker
	m.id = id
	m.at = Vector2.ZERO
	m.state = "visible"
	m.wounded = injured.has(id)
	m.attacking = false
	m.born = now
	m.confirmed = now
	m.seen = -1000.0
	m.lost = now
	m.expires = now
	known[id] = m
	return m

func release_marker(id: int) -> void:
	if known.has(id):
		pool.append(known[id])
		known.erase(id)

func confirm(id: int, at: Vector2, vision := true) -> void:
	var m := marker(id)
	if m == null:
		return
	if m.state == "noise":
		m.born = now
	m.state = "visible"
	m.at = at
	m.confirmed = now
	if vision:
		m.seen = now
	m.wounded = injured.has(id) or (m.attacking and (enemies[id].hp < enemies[id].max_hp or enemies[id].armor < enemies[id].max_armor))
	m.expires = now + maxf(config.scan_interval * 2.0, 0.35)

func lose(m: Marker) -> void:
	if m.state != "visible":
		return
	m.state = "lost"
	m.lost = now
	m.expires = now + config.memory_seconds

## Damage attribution never reveals a previously unknown location.
func player_wounded(id: int) -> void:
	if not enemies.has(id):
		return
	injured[id] = true
	if known.has(id):
		known[id].wounded = true

## A spatial sound event, not a scan of enemies or an audio volume setting.
## Quantisation + deterministic offset does not consume gameplay RNG or expose exact coordinates.
func hear(id: int, at: Vector2, listener: Vector2) -> void:
	if not live(id) or listener.distance_squared_to(at) > config.hearing_distance * config.hearing_distance:
		return
	if known.has(id) and known[id].state != "noise":
		return
	var m := marker(id)
	if m == null:
		return
	var cell: float = maxf(2.0, config.noise_cell_size)
	m.at = (at / cell).floor() * cell + Vector2.ONE * cell * 0.5
	m.at += Vector2(sin(float(id) * 2.37), cos(float(id) * 1.73)) * cell * 0.18
	if m.at.distance_squared_to(at) < cell * cell * 0.0625:
		m.at += Vector2(cell * 0.3, 0.0)
	m.state = "noise"
	m.expires = now + config.noise_seconds

## Universal interface for an existing camp or future player-owned base.
## Called on an actual landed attack; no proximity-based revelation.
func attack(id: int, target_id: StringName, target_at: Vector2, enemy_at: Vector2) -> void:
	if not live(id):
		return
	if not attacks.has(id):
		attacks[id] = {}
	if not attacks[id].has(target_id):
		attacks[id][target_id] = true
		if not threats.has(target_id):
			threats[target_id] = {"at": target_at, "count": 0}
		threats[target_id].count += 1
	var m := marker(id)
	if m == null:
		return
	m.attacking = true
	confirm(id, enemy_at, false)
	changed.emit()

func stop_attack(id: int) -> void:
	if not attacks.has(id):
		return
	for target in attacks[id]:
		if threats.has(target):
			threats[target].count -= 1
			if threats[target].count <= 0:
				threats.erase(target)
	attacks.erase(id)
	finish_attack_marker(id)

func finish_attack_marker(id: int) -> void:
	if known.has(id):
		var m: Marker = known[id]
		m.attacking = false
		if now - m.seen > config.scan_interval * 1.5:
			lose(m)
	changed.emit()

func stop_target(target_id: StringName) -> void:
	removals.clear()
	for id in attacks:
		if attacks[id].has(target_id):
			attacks[id].erase(target_id)
			if attacks[id].is_empty():
				removals.append(id)
	threats.erase(target_id)
	for id in removals:
		attacks.erase(id)
		finish_attack_marker(id)

func damaged(id: int, by_player: bool) -> void:
	if by_player:
		player_wounded(id)
	if known.has(id) and known[id].attacking:
		known[id].wounded = true
	changed.emit()

func gather(game) -> void:
	pending.clear()
	cursor = 0
	var radius: Vector2 = Vector2.ONE * config.view_distance
	var cell: float = game.SEPARATION_CELL
	var lower := Vector2i((game.hero_at - radius) / cell)
	var upper := Vector2i((game.hero_at + radius) / cell)
	lower -= Vector2i.ONE # floor correctly on the negative side too
	for x in range(lower.x, upper.x + 1):
		for y in range(lower.y, upper.y + 1):
			var bucket: Variant = game.separation_grid.get(Vector2i(x, y))
			if bucket == null:
				continue
			for index in bucket:
				if index < game.enemies.size():
					var e = game.enemies[index]
					if live(e.detection_id) and game.hero_at.distance_squared_to(e.at) <= config.view_distance * config.view_distance:
						pending.append(e.detection_id)
	# Airborne bosses are deliberately absent from the collision-separation grid.
	# Jump events maintain this small exception set without scanning the world.
	for id in airborne:
		if live(id) and game.hero_at.distance_squared_to(enemies[id].at) <= config.view_distance * config.view_distance:
			pending.append(id)
	next_scan = now + maxf(0.05, config.scan_interval)

func step(game, delta: float) -> void:
	now += maxf(0.0, delta)
	last_checks = 0
	last_rays = 0
	if cursor >= pending.size() and now >= next_scan:
		gather(game)
	var facing: Vector2 = game.direction.normalized()
	var cosine := cos(deg_to_rad(config.field_of_view * 0.5))
	while cursor < pending.size() and last_checks < maxi(1, config.checks_per_frame) and last_rays < maxi(1, config.rays_per_frame):
		var id := pending[cursor]
		cursor += 1
		last_checks += 1
		if not live(id):
			continue
		var e = enemies[id]
		var offset: Vector2 = e.at - game.hero_at
		var visible: bool = offset.length_squared() <= config.view_distance * config.view_distance and (offset.length_squared() < 0.0001 or facing.dot(offset.normalized()) >= cosine)
		if visible:
			last_rays += 1
			var from := Vector3(game.hero_at.x, config.eye_height + game.hero_altitude(), game.hero_at.y)
			var to := Vector3(e.at.x, minf(config.target_height, e.height * 0.7), e.at.y)
			visible = game.obstacle_hit(from, to, null, 0.02) > 1.0
		if visible:
			confirm(id, e.at)
		elif known.has(id) and not known[id].attacking:
			lose(known[id])
	total_checks += last_checks
	total_rays += last_rays
	removals.clear()
	for id in known:
		var m: Marker = known[id]
		if not live(id):
			removals.append(id)
		elif not m.attacking and now >= m.expires:
			if m.state == "visible":
				lose(m)
			else:
				removals.append(id)
	for id in removals:
		if not live(id):
			stop_attack(id)
		release_marker(id)

func alpha(m: Marker) -> float:
	var fade: float = maxf(0.01, config.fade_seconds)
	var value := clampf((now - m.born) / fade, 0.0, 1.0)
	if m.state != "visible":
		value *= clampf((m.expires - now) / fade, 0.0, 1.0)
	return value * (0.55 if m.state == "lost" else 1.0)
