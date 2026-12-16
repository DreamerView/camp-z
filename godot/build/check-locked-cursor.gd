extends SceneTree
const Cursor = preload("res://scripts/locked_cursor.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var cursor := Cursor.new()
	root.add_child(cursor)
	cursor.show_cursor(true)
	var bounds := root.get_visible_rect()
	assert(cursor.enabled and cursor.art.visible and cursor.point == bounds.get_center())
	var move := InputEventMouseMotion.new()
	move.position = Vector2(-100, -200)
	move.relative = Vector2(90000, -90000)
	var virtual_move := cursor.remap_mouse(move) as InputEventMouseMotion
	assert(virtual_move != move and virtual_move.device == Cursor.DEVICE)
	assert(virtual_move.position == Vector2(bounds.end.x - 1.0, bounds.position.y))
	assert(cursor.art.position == virtual_move.position and move.position == Vector2(-100, -200))
	var left := InputEventMouseButton.new()
	left.button_index = MOUSE_BUTTON_LEFT
	assert(cursor.remap_mouse(left) == null, "no unmatched click release from gameplay")
	left.pressed = true
	assert(cursor.remap_mouse(left).button_mask == MOUSE_BUTTON_MASK_LEFT)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	assert(cursor.remap_mouse(wheel).position == cursor.point)
	left.pressed = false
	assert(cursor.remap_mouse(left).button_mask == 0)
	# The translated events target Godot controls through the normal GUI path.
	cursor.show_cursor(false)
	cursor.show_cursor(true)
	var menu := Button.new()
	menu.position = cursor.point - Vector2(30, 25)
	menu.size = Vector2(60, 50)
	root.add_child(menu)
	var presses := [0]
	menu.pressed.connect(func(): presses[0] += 1)
	left.pressed = true
	root.push_input(cursor.remap_mouse(left), true)
	left.pressed = false
	root.push_input(cursor.remap_mouse(left), true)
	assert(presses[0] == 1, "virtual click reaches a real Button once")
	cursor.show_cursor(false)
	assert(not cursor.art.visible and cursor.drag_mask == 0)
	print("PASS locked cursor: motion clamp, button and scroll coordinates, GUI click and reset")
	quit()
