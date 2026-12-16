extends Node
## Swipe support for menu controls without globally turning touches into mouse events.
const DRAG_THRESHOLD := 18.0

var target: Control
var bar: VScrollBar
var finger := -1
var previous := Vector2.ZERO
var distance := 0.0
var scroll_position := 0.0
var dragging := false

static func attach(control: Control) -> void:
	var swipe = new()
	swipe.target = control
	if control is ScrollContainer:
		swipe.bar = control.get_v_scroll_bar()
	elif control is ItemList:
		swipe.bar = control.get_v_scroll_bar()
	control.add_child(swipe)
	control.visibility_changed.connect(swipe._reset_touch)

func _reset_touch() -> void:
	finger = -1

func _input(event: InputEvent) -> void:
	if bar == null or not target.is_visible_in_tree():
		finger = -1
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var point: Vector2 = target.get_global_transform_with_canvas().affine_inverse() * event.position
	var is_list := target is ItemList
	if event is InputEventScreenTouch and event.pressed:
		if finger == -1 and Rect2(Vector2.ZERO, target.size).has_point(point):
			finger = event.index
			previous = point
			distance = 0.0
			scroll_position = bar.value
			dragging = false
			if is_list:
				get_viewport().set_input_as_handled()
		return
	if event.index != finger:
		return
	if event is InputEventScreenDrag:
		var motion := point - previous
		previous = point
		distance += motion.length()
		if distance >= DRAG_THRESHOLD:
			dragging = true
		if dragging:
			scroll_position = clampf(scroll_position - motion.y, bar.min_value, maxf(bar.min_value, bar.max_value - bar.page))
			bar.value = scroll_position
	elif event is InputEventScreenTouch:
		finger = -1
		if is_list and not event.canceled and not dragging and Rect2(Vector2.ZERO, target.size).has_point(point):
			var list := target as ItemList
			var index := list.get_item_at_position(point, true)
			if index >= 0 and list.is_item_selectable(index) and not list.is_item_disabled(index):
				list.select(index)
				list.item_selected.emit(index)
	# Keep camp card GUI events intact: TapButton rejects the drag instead of buying anything.
	if is_list:
		get_viewport().set_input_as_handled()
