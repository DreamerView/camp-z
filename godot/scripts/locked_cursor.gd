extends CanvasLayer
## Translate captured relative mouse events into GUI coordinates without warping or unlocking the mouse.
const DEVICE := 539
var point := Vector2.ZERO
var enabled := false
var drag_mask := 0
var art: Node2D

class Arrow extends Node2D:
	func _draw() -> void:
		var outline := PackedVector2Array([Vector2.ZERO, Vector2(4, 20), Vector2(8, 13),
			Vector2(14, 19), Vector2(17, 16), Vector2(11, 10), Vector2(19, 9)])
		draw_colored_polygon(outline, Color("#f2ede0"))
		outline.append(Vector2.ZERO)
		draw_polyline(outline, Color("#14181b"), 2.0, true)

func _ready() -> void:
	layer = 120
	art = Arrow.new()
	add_child(art)
	art.hide()

func show_cursor(value: bool) -> void:
	if value == enabled:
		return
	enabled = value
	drag_mask = 0
	if value:
		point = get_viewport().get_visible_rect().get_center()
		art.position = point
	art.visible = value

func translate(event: InputEventMouse) -> void:
	var mapped := remap_mouse(event)
	if mapped != null:
		_forward.call_deferred(mapped)

func remap_mouse(event: InputEventMouse) -> InputEventMouse:
	var mapped := event.duplicate() as InputEventMouse
	mapped.device = DEVICE
	if mapped is InputEventMouseMotion:
		var old := point
		var bounds := get_viewport().get_visible_rect()
		point = (point + mapped.relative).clamp(bounds.position, bounds.end - Vector2.ONE)
		mapped.relative = point - old
		art.position = point
	elif mapped is InputEventMouseButton:
		if mapped.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			var bit: int = 1 << (mapped.button_index - 1)
			if mapped.pressed:
				drag_mask |= bit
			elif (drag_mask & bit) != 0:
				drag_mask &= ~bit
			else:
				return null
	mapped.position = point
	mapped.global_position = point
	mapped.button_mask = drag_mask as MouseButtonMask
	return mapped

func _forward(event: InputEventMouse) -> void:
	if enabled:
		get_viewport().push_input(event, true)
