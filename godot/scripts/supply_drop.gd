extends RefCounted
## One cosmetic flight and one loot crate; only the host (or a solo run) chooses the spot and pays.
const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const MODELS := ["airdrop_plane", "airdrop_parachute", "airdrop_crate", "airdrop_crate_open"]
const LEAD := 2.8
const FALL := 7.2
const LAND := LEAD + FALL
const TAIL := 2.5
const ALTITUDE := 12.0
const SPEED := 19.0
const DRIFT := 6.0
const CLAIM_RADIUS := 2.4
const CLOSED_LIFE := 82.0
const OPEN_LIFE := 14.0

var rng := RandomNumberGenerator.new()
var remaining := 0.0
var wait_total := 1.0
var remote_wait := -1.0
var running := false
var serial := 0
var age := 0.0
var at := Vector2.ZERO
var heading := 0.0
var opened := false
var open_left := 0.0
var plane: Node3D
var crate: Node3D
var closed_model: Node3D
var opened_model: Node3D
var canopy: Node3D
var marker: Label3D

func reset(seed_value: int) -> void:
	rng.seed = seed_value ^ 0x6B214DEA
	running = false
	serial = 0
	age = 0.0
	opened = false
	open_left = 0.0
	_schedule(rng.randf_range(48.0, 82.0))
	remote_wait = -1.0
	# Game.clear_run frees the node tree: don't retain stale nodes across a run.
	plane = null
	crate = null
	closed_model = null
	opened_model = null
	canopy = null
	marker = null

func step(game, delta: float, authority: bool) -> void:
	if not running:
		if not authority:
			return
		remaining -= delta
		if remaining <= 0.0:
			_begin(game)
		return
	var landed := age >= LAND
	age += delta
	if opened:
		open_left -= delta
		if authority:
			remaining = maxf(0.0, remaining - delta)
	if authority and ((opened and open_left <= 0.0) or age >= LAND + CLOSED_LIFE + OPEN_LIFE
		or (not opened and age >= LAND + CLOSED_LIFE)):
		_end()
		return
	if not landed:
		_draw(game)

func _begin(game) -> void:
	var candidates := 18
	while candidates > 0:
		candidates -= 1
		var point := Rules.CAMP_AT + Vector2.from_angle(rng.randf_range(-PI, PI)) * rng.randf_range(23.0, 41.0)
		if not Rules.WORLD.grow(-4.0).has_point(point):
			continue
		# One vertical test at a prospective drop: clear of camp structures, roofs and trees.
		if game.obstacle_hit(World.to_3d(point, 5.0), World.to_3d(point, 0.04), null, 1.30) <= 1.0:
			continue
		at = point
		heading = rng.randf_range(-PI, PI)
		serial += 1
		running = true
		age = 0.0
		opened = false
		open_left = 0.0
		_draw(game)
		return
	remaining = 6.0 # stay near the end of the bar while finding a safe patch

func _end() -> void:
	running = false
	if not opened:
		_schedule(rng.randf_range(80.0, 145.0))
	if is_instance_valid(plane):
		plane.hide()
		crate.hide()

func ready_at(point: Vector2) -> bool:
	return running and not opened and age >= LAND and age < LAND + CLOSED_LIFE \
		and point.is_finite() and point.distance_squared_to(at) <= CLAIM_RADIUS * CLAIM_RADIUS

func claim(game, point: Vector2) -> int:
	if not ready_at(point):
		return 0
	opened = true
	open_left = OPEN_LIFE
	_draw(game)
	var reward := rng.randi_range(45, 75)
	_schedule(rng.randf_range(80.0, 145.0))
	return reward

func _schedule(wait: float) -> void:
	remaining = wait
	wait_total = wait

## The ETA stays hidden: this is an eased preview with a deliberate plateau, never a countdown.
func wait_progress() -> float:
	var t := clampf(1.0 - remaining / maxf(wait_total, 1.0), 0.0, 1.0)
	return 0.07 + 0.68 * smoothstep(0.0, 0.66, t) + 0.19 * smoothstep(0.78, 1.0, t)

func loot_left() -> float:
	return clampf(LAND + CLOSED_LIFE - age, 0.0, CLOSED_LIFE) if running and not opened and age >= LAND else 0.0

func state() -> Dictionary:
	if not running:
		return {}
	return {"id": serial, "x": at.x, "z": at.y, "heading": heading, "age": age,
		"opened": opened, "open_left": open_left}

func apply_state(game, data: Dictionary, _announce := true) -> void:
	if data.is_empty():
		if running:
			_end()
		return
	var id := int(data.get("id", 0))
	var point := Vector2(float(data.get("x", INF)), float(data.get("z", INF)))
	var elapsed := float(data.get("age", -1.0))
	var direction := float(data.get("heading", INF))
	var until := float(data.get("open_left", 0.0))
	if id <= 0 or not point.is_finite() or not Rules.WORLD.has_point(point) or not is_finite(direction) \
		or not is_finite(elapsed) or elapsed < 0.0 or elapsed > LAND + CLOSED_LIFE + OPEN_LIFE + 0.3 \
		or not is_finite(until):
		return
	var fresh := serial != id or not running
	var previously_landed := age >= LAND
	running = true
	serial = id
	at = point
	heading = direction
	if fresh or absf(age - elapsed) > 0.28 or (not previously_landed and elapsed >= LAND):
		age = elapsed
	var was_open := opened
	opened = bool(data.get("opened", false))
	open_left = clampf(until, 0.0, OPEN_LIFE)
	if fresh or was_open != opened or not previously_landed:
		_draw(game)

func _create_views(game) -> void:
	plane = game.world.instance_model(MODELS[0])
	plane.name = "SupplyPlane"
	game.field.add_child(plane)
	crate = Node3D.new()
	crate.name = "SupplyCrate"
	game.field.add_child(crate)
	canopy = game.world.instance_model(MODELS[1])
	closed_model = game.world.instance_model(MODELS[2])
	opened_model = game.world.instance_model(MODELS[3])
	for visual in [canopy, closed_model, opened_model]:
		crate.add_child(visual)
	for visual in [plane, canopy]:
		for node in visual.find_children("*", "GeometryInstance3D", true, false):
			(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker = Label3D.new()
	marker.text = "ПРИПАСЫ"
	marker.position.y = 1.55
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.modulate = Color("#ffce79")
	marker.outline_modulate = Color("#20160d")
	marker.font_size = 32
	marker.outline_size = 8
	marker.pixel_size = 0.0045
	crate.add_child(marker)

func _draw(game) -> void:
	if not is_instance_valid(plane):
		_create_views(game)
	var forward := Vector2.from_angle(heading)
	var release := at - forward * DRIFT
	var traveling := age <= LEAD + TAIL
	plane.visible = traveling
	if traveling:
		plane.position = World.to_3d(release + forward * ((age - LEAD) * SPEED), ALTITUDE)
		plane.look_at(plane.global_position + World.to_3d(forward), Vector3.UP, true)
	crate.visible = age >= LEAD
	if not crate.visible:
		return
	var t := clampf((age - LEAD) / FALL, 0.0, 1.0)
	crate.position = World.to_3d(release.lerp(at, t), (ALTITUDE - 0.95) * (1.0 - t))
	crate.rotation.y = atan2(forward.x, forward.y)
	# The canopy's model origin is at its lowest point, lined up with the top of the crate.
	canopy.position.y = 0.93
	canopy.rotation.z = sin(t * TAU * 1.5) * 0.07 * (1.0 - t)
	var deployment := clampf((age - LEAD - 0.42) / 0.52, 0.0, 1.0)
	canopy.scale = Vector3.ONE * lerpf(0.28, 1.0, deployment)
	canopy.visible = t < 1.0 and deployment > 0.0
	closed_model.visible = not opened
	opened_model.visible = opened
	marker.visible = t >= 1.0 and not opened
