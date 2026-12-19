extends Control
## Damage feedback for the local player. A single short edge pulse never moves the camera.
const COALESCE_MS := 120
const STRONG_SHARE := 0.20

var direction := Vector2.ZERO
var left := 0.0
var duration := 0.0
var strength := 0.0
var strong := false
var last_pulse := -COALESCE_MS
var is_lethal := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE

## In Godot the camera's +X is right and +Z is behind it, so front maps to screen up.
static func screen_bearing(offset: Vector2, right_xz: Vector2) -> Vector2:
	if not offset.is_finite() or offset.length_squared() <= 0.0001:
		return Vector2.ZERO
	var right := right_xz.normalized()
	if right.is_zero_approx():
		return Vector2.ZERO
	var incoming := offset.normalized()
	return Vector2(incoming.dot(right), incoming.dot(Vector2(-right.y, right.x))).normalized()

func pulse(bearing: Vector2, share: float, lethal: bool, now: int) -> bool:
	if share <= 0.0:
		return false
	var hard := lethal or share >= STRONG_SHARE
	if left > 0.0 and now - last_pulse < COALESCE_MS:
		# One active pulse; a fatal or clearly stronger blow can replace it, but cannot stack audio.
		if lethal or (hard and not strong):
			_show_pulse(bearing, share, hard, lethal)
		return false
	_show_pulse(bearing, share, hard, lethal)
	last_pulse = now
	return true

func _show_pulse(bearing: Vector2, share: float, hard: bool, lethal: bool) -> void:
	direction = bearing
	strong = hard
	is_lethal = lethal
	strength = lerpf(0.50, 0.78, clampf(share / 0.27, 0.0, 1.0))
	duration = 0.44 if hard else 0.34
	left = duration
	queue_redraw()

func advance(delta: float, showing: bool) -> void:
	if left <= 0.0:
		return
	left = maxf(0.0, left - delta) if showing else 0.0
	queue_redraw()

func _draw() -> void:
	if left <= 0.0 or size.x < 4.0 or size.y < 4.0:
		return
	var alpha := strength * pow(left / duration, 1.48)
	if direction.is_zero_approx():
		for edge in 4:
			_draw_edge(edge, 0.50, alpha * 0.47, false)
		return
	var horizontal := absf(direction.x) >= absf(direction.y)
	var edge := (1 if direction.x >= 0.0 else 3) if horizontal else (2 if direction.y >= 0.0 else 0)
	var along := direction.y if horizontal else direction.x
	_draw_edge(edge, 0.5 + along * 0.29, alpha, strong)

func _edge_point(edge: int, along: float, depth: float) -> Vector2:
	match edge:
		0: return Vector2(along, depth)
		1: return Vector2(size.x - depth, along)
		2: return Vector2(along, size.y - depth)
		_: return Vector2(depth, along)

func _draw_edge(edge: int, center_share: float, alpha: float, hard: bool) -> void:
	var along := size.x if edge == 0 or edge == 2 else size.y
	var unit := minf(size.x, size.y)
	var span := minf(along * 0.29, unit * 0.30)
	var depth := unit * (0.117 if hard else 0.077)
	var center := clampf(along * center_share, span, along - span)
	var offsets := [-1.0, -0.48, 0.0, 0.48, 1.0]
	var weights := [0.0, 0.64, 1.0, 0.64, 0.0]
	var red := Color(0.65, 0.025, 0.038, 0.0)
	for i in 4:
		var a := center + span * float(offsets[i])
		var b := center + span * float(offsets[i + 1])
		var edge_a := Color(red, alpha * float(weights[i]))
		var edge_b := Color(red, alpha * float(weights[i + 1]))
		draw_polygon(PackedVector2Array([_edge_point(edge, a, 0.0), _edge_point(edge, b, 0.0),
			_edge_point(edge, b, depth), _edge_point(edge, a, depth)]),
			PackedColorArray([edge_a, edge_b, red, red]))
	if not hard:
		return
	# A small fork anchored at the perimeter, not a full screen texture or camera effect.
	var streak := Color(0.93, 0.40, 0.37, alpha * 0.88)
	var joint := _edge_point(edge, center + depth * 0.14, depth * 0.38)
	var branch := _edge_point(edge, center - depth * 0.16, depth * 0.64)
	draw_polyline(PackedVector2Array([_edge_point(edge, center - depth * 0.08, 0.0), joint,
		branch, _edge_point(edge, center - depth * 0.09, depth * 0.91)]), streak, 1.4, true)
	draw_line(joint, _edge_point(edge, center + depth * 0.49, depth * 0.63), streak, 1.0, true)
	draw_line(branch, _edge_point(edge, center - depth * 0.42, depth * 0.73), streak, 1.0, true)
