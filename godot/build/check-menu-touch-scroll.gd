extends SceneTree
const Swipe = preload("res://scripts/menu_touch_scroll.gd")
const Hud = preload("res://scripts/hud.gd")
var taps := 0
var selections := 0

func _initialize() -> void:
	verify.call_deferred()

func touch(point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)

func drag(point: Vector2, delta: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = 3
	event.position = point
	event.relative = delta
	root.push_input(event, true)

func verify() -> void:
	var panel := ScrollContainer.new()
	panel.size = Vector2(190, 130)
	root.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	for i in 12:
		var button := Hud.TapButton.new()
		button.text = str(i)
		button.custom_minimum_size = Vector2(155, 42)
		button.pressed.connect(func(): taps += 1)
		column.add_child(button)
	Swipe.attach(panel)
	var list := ItemList.new()
	list.position = Vector2(205, 0)
	list.size = Vector2(190, 130)
	root.add_child(list)
	for i in 24:
		list.add_item("Room " + str(i))
	list.item_selected.connect(func(_index): selections += 1)
	Swipe.attach(list)
	for i in 3:
		await process_frame
	touch(Vector2(40, 25), true)
	touch(Vector2(40, 25), false)
	assert(taps == 1, "a short touch still clicks the journal action")
	touch(Vector2(45, 95), true)
	drag(Vector2(45, 30), Vector2(0, -65))
	touch(Vector2(45, 30), false)
	assert(panel.scroll_vertical > 0, "finger scrolls the journal")
	assert(taps == 1, "dragging does not tap a journal action")
	touch(Vector2(235, 100), true)
	drag(Vector2(235, 30), Vector2(0, -70))
	touch(Vector2(235, 30), false)
	assert(list.get_v_scroll_bar().value > 0 and selections == 0, "drag scrolls rooms without selecting")
	touch(Vector2(235, 25), true)
	touch(Vector2(235, 25), false)
	assert(selections == 1, "tap still selects a room")
	print("PASS menu touchscreen scrolling, journal taps and co-op selection")
	quit()
