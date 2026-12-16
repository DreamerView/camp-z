extends SceneTree

# Two real game worlds, with a tiny synchronous link to deliberately lose the
# first readiness message instead of depending on a particular Wi-Fi timing.
class TestPeer:
	extends CoopClient
	var partner: TestPeer
	var start_calls := 0
	var readiness_calls := 0
	var drop_first := false

	func control(message: Dictionary) -> void:
		if message.get("t") == "start":
			start_calls += 1
			on_control({"t": "started"})

	func send_binary(kind: int, data: PackedByteArray, target := "") -> void:
		if partner == null or (not target.is_empty() and target != wire_id_of(partner.me)):
			return
		if kind == EVENT:
			var event = bytes_to_var(data)
			if event is Dictionary and event.get("e") == "join_ready":
				readiness_calls += 1
				if drop_first and readiness_calls == 1:
					return
		partner._dispatch_game(kind, me, data)

var failures := 0
func _initialize() -> void:
	Engine.max_fps = 60
	_verify.call_deferred()

func check(condition: bool, reason: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", reason)

func _peer(id: int) -> TestPeer:
	var c := TestPeer.new()
	root.add_child(c)
	c.lan_active = true
	c.me = id
	c.host = 1
	c.relay_ids = {"host": 1, "guest": 2}
	c.room_id = "test-lan-late"
	c.players = {id: {"id": id, "name": "Test", "hero": "ranger"}}
	c.lan_join_sync_peers[3 - id] = true
	return c

func _game():
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	for _i in 120:
		if menu.game != null:
			return menu.game
		await process_frame
	return null

func _verify() -> void:
	var host := _peer(1)
	host.start_run()
	check(host.room_started and host.start_calls == 1 and host.players.size() == 1,
		"LAN host must start while alone with no DataChannel")
	var hg = await _game()
	hg.join_coop(host)
	hg.start_game()
	hg.set_physics_process(false)
	hg.coop_world.set_process(false)
	hg.start_night()
	hg.phase_time = 42.0
	hg.remaining = 7
	hg.economy.money = 321
	var damaged: String = hg.camp.fence_segments.keys()[0]
	var full_hp: float = hg.camp.fence_segments[damaged].hp
	hg.camp.damage_fence_segment(damaged, 3.0)
	check(hg.phase == "night" and float(hg.camp.fence_segments[damaged].hp) < full_hp, "host fixture is underway")
	var clock: int = hg.coop_world.snap_seq
	var guest := _peer(2)
	guest.drop_first = true
	host.partner = guest
	guest.partner = host
	host.players[2] = guest.players[2]
	guest.players[1] = host.players[1]
	host.player_joined.emit(2)
	guest.room_started = true
	var gg = await _game()
	gg.join_coop(guest)
	gg.start_game()
	gg.set_physics_process(false)
	check(gg.coop_world.lan_sync_pending and guest.readiness_calls == 1 and gg.pointer_input_blocked(),
		"a lost readiness message does not grant unsynchronized controls")
	guest.event_received.emit(1, {"e": "lan_join_synced", "lan_sync": gg.coop_world.lan_sync_request})
	check(gg.coop_world.lan_sync_pending, "ack before camp and world is ignored")
	var limit := Time.get_ticks_msec() + 4000
	while gg.coop_world.lan_sync_pending and Time.get_ticks_msec() < limit:
		await process_frame
	check(guest.readiness_calls >= 2 and not gg.coop_world.lan_sync_pending,
		"guest retries and obtains an acknowledged snapshot")
	check(gg.phase == "night" and gg.night == hg.night and gg.nights.context != null,
		"guest sees the host's already active night")
	check(is_equal_approx(gg.phase_time, hg.phase_time) and gg.remaining == hg.remaining
		and gg.economy.money == hg.economy.money, "guest receives the current timer, remaining enemies and wallet")
	check(is_equal_approx(float(gg.camp.fence_segments[damaged].hp), float(hg.camp.fence_segments[damaged].hp)),
		"guest receives existing fence damage")
	check(hg.active and hg.phase == "night" and host.start_calls == 1 and hg.coop_world.snap_seq == clock,
		"late guest neither restarts host nor consumes a broadcast sequence number")
	if failures == 0:
		print("PASS LAN host starts alone; late guest retries, receives the live night, clock, wallet and damaged fence")
	quit(0 if failures == 0 else 1)
