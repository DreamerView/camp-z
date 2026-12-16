extends SceneTree
## Real game scenes. Feed the same pause, movement and mouse events that
## reach the game after a browser granted capture.


class Peer:
	extends CoopClient
	var other: Peer
	var transmitted_pauses := 0
	func send_binary(kind: int, data: PackedByteArray, _target := "") -> void:
		if kind == EVENT:
			var event = bytes_to_var(data)
			if event is Dictionary and event.get("e") == "world_pause":
				transmitted_pauses += 1
				if other != null:
					other.event_received.emit(me, event)

func _initialize() -> void:
	verify.call_deferred()

func make_peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name":"Хост", "hero":"engineer"}, 2: {"name":"Гость", "hero":"engineer"}}
	root.add_child(p)
	return p

func make_game(p: Peer = null):
	var g = load("res://main.tscn").instantiate()
	root.add_child(g)
	g.sound_on = false
	if p != null:
		g.join_coop(p)
	g.start_game()
	g.set_physics_process(false)
	g.browser_pointer_managed = true
	g.apply_browser_pointer_state(true)
	return g

func walk(g) -> void:
	var w := InputEventKey.new()
	w.physical_keycode = KEY_D
	w.pressed = true
	Input.parse_input_event(w)
	Input.flush_buffered_events()
	for i in 12:
		g.tick(0.05)
	w = w.duplicate()
	w.pressed = false
	Input.parse_input_event(w)
	Input.flush_buffered_events()

func turn(g) -> void:
	var m := InputEventMouseMotion.new()
	m.screen_relative = Vector2(90, 13)
	g._unhandled_input(m)
	g.tick(0.05)

func verify() -> void:
	var host := make_peer(1)
	var guest := make_peer(2)
	host.other = guest
	guest.other = host
	var hg = make_game(host)
	var gg = make_game(guest)
	var solo = make_game()
	var solo_time: float = solo.phase_time
	solo.set_pause(true)
	solo.tick(0.05)
	assert(solo.phase_time == solo_time, "solo still pauses")
	var at: Vector2 = hg.hero_at
	walk(hg)
	assert(hg.hero_at.distance_to(at) > 0.5, "host starts able to walk")
	var prelook: float = hg.world.camera.yaw
	turn(hg)
	assert(absf(hg.world.camera.yaw - prelook) > 0.03, "host camera responds")
	hg.set_pause(true)
	var clock: float = hg.phase_time
	at = hg.hero_at
	walk(hg)
	assert(hg.hero_at.distance_to(at) < 0.05, "host menu blocks only the host's own movement")
	assert(hg.phase_time < clock and host.transmitted_pauses == 0, "host menu keeps the authoritative clock and sends no world halt")
	at = gg.hero_at
	prelook = gg.world.camera.yaw
	walk(gg)
	turn(gg)
	assert(gg.hero_at.distance_to(at) > 0.5 and absf(gg.world.camera.yaw - prelook) > 0.03, "guest keeps moving and turning during host menu")
	gg.coop_world._on_event(3, {"e":"world_pause","on":true})
	assert(not gg.world_paused, "world pause compatibility accepts only the host")
	gg.coop_world._on_event(1, {"e":"world_pause","on":true})
	at = gg.hero_at
	walk(gg)
	assert(gg.world_paused and gg.hero_at.distance_to(at) > 0.5, "legacy host flag does not block guest movement")
	gg.start_game()
	assert(not gg.world_paused, "a new match cannot inherit an old world pause")
	hg.resume_run()
	at = hg.hero_at
	walk(hg)
	assert(hg.hero_at.distance_to(at) > 0.5, "host moves again after closing menu")
	hg.apply_browser_pointer_state(false)
	at = hg.hero_at
	walk(hg)
	assert(hg.hero_at.distance_to(at) < 0.05, "real pointer lock loss still blocks desktop movement")
	print("PASS match controls: solo pause, host/guest movement and camera, local menu, legacy compatibility, pointer-loss block")
	quit()
