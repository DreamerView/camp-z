extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var peer := CoopClient.new()
	root.add_child(peer)
	peer.me = 1
	peer.host = 1
	peer.legacy = false
	game.join_coop(peer)
	game.hero_id = "engineer"
	game.request_start()
	game.set_physics_process(false)
	game.sound_on = false
	assert(game.active and game.coop_is_host())
	game.browser_pointer_managed = true
	game.apply_browser_pointer_state(true)
	assert(game.mouse_has_capture() and not game.pointer_input_blocked())
	game.firing = true
	game.shoulder_aim = true
	game.move_velocity = Vector2(4, 5)
	game.move_local = Vector2(4, 5)
	game.apply_browser_pointer_state(false)
	assert(game.pointer_input_blocked() and not game.mouse_has_capture())
	assert(not game.firing and not game.shoulder_aim and game.move_local == Vector2.ZERO and game.move_velocity == Vector2.ZERO)
	var pos: Vector2 = game.hero_at
	var clock_before: float = game.phase_time
	var shots: int = game.projectiles.size()
	key(KEY_SPACE)
	var move := InputEventKey.new()
	move.physical_keycode = KEY_W
	move.pressed = true
	Input.parse_input_event(move)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	root.push_input(click, true)
	game.tick(0.05)
	move.pressed = false
	Input.parse_input_event(move)
	assert(game.hero_at.is_equal_approx(pos) and game.jump_speed == 0.0 and game.projectiles.size() == shots)
	assert(not game.paused and not game.world_paused and game.phase_time < clock_before, "host simulation continues without input")
	key(KEY_ESCAPE)
	assert(not game.paused and game.pointer_input_blocked(), "native Escape does not pause the room or auto-grab")
	game.apply_browser_pointer_state(true)
	assert(not game.pointer_input_blocked(), "input returns only after an actual state change")
	key(KEY_P)
	assert(game.paused and game.locked_cursor.enabled, "explicit pause keeps the virtual cursor")
	game.apply_browser_pointer_state(false)
	assert(not game.locked_cursor.enabled, "virtual cursor disappears on release")
	key(KEY_ESCAPE)
	assert(not game.paused and not game.world_paused and game.pointer_input_blocked(), "resume cannot assume a browser grant")
	game.ui.has_touch = true
	assert(not game.pointer_input_blocked(), "a touchscreen is never gated")
	print("PASS pointer recovery: controls blocked on loss, host clock runs, pause/resume and touch preserved")
	quit()
