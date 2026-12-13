extends SceneTree
# Co-op through a running server (Universal Relay, configured WSS endpoint): the menu creates a room,
# a second client joins it by code, the host's "Начать вместе" starts the run for both, states go both ways and
# the friend's hero walks in the host's world, leaving removes it.
#   godot --headless --path . -s build/probe-coop.gd
#   Add -- --late-join to start the host before the friend connects.
func _initialize() -> void:
	verify.call_deferred()

func wait_for(check: Callable, what: String, seconds := 15.0) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < deadline:
		if check.call():
			return
		await process_frame
	push_error("timed out: " + what)
	quit(1)

func verify() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	await wait_for(func(): return menu.game != null, "game behind the menu")
	menu.open_coop(false)
	menu.coop_mode.select(1)
	menu.coop_code.text = "%06d" % (randi() % 1000000)
	menu.create_room()
	await wait_for(func(): return menu.coop.in_room(), "room created")
	var code: String = menu.coop.code
	print("PROBE private room created")
	var late_join := OS.get_cmdline_user_args().has("--late-join")
	if late_join:
		menu.coop_go.pressed.emit()
		await wait_for(func(): return menu.game.active, "host started before guest arrival")

	var friend := CoopClient.new()
	root.add_child(friend)
	var got_states := [0]
	friend.state_received.connect(func(_from, _data): got_states[0] += 1)
	var friend_started := [false]
	friend.started.connect(func(): friend_started[0] = true)
	friend.join(code.to_lower(), "Друг", "doctor")
	await wait_for(func(): return friend.in_room() and menu.coop.player_name(friend.me) == "Друг", "friend joined with profile")
	assert(menu.coop.players[friend.me].hero == "doctor")

	if not late_join:
		menu.coop_go.pressed.emit()
	await wait_for(func(): return menu.game.active and friend_started[0], "run started for both")
	var game = menu.game
	print("PROBE run started, host %d, friend %d" % [menu.coop.host, friend.me])

	# the friend walks east for a second at 15 states a second
	for i in 15:
		var out := StreamPeerBuffer.new()
		for v in [1.0 + i * 0.2, 2.0, 0.0, PI / 2, 3.0, 0.0]:
			out.put_float(v)
		out.put_u8(2)
		out.put_u8(0)
		out.put_u8(255)
		friend.send_state(out.data_array)
		for f in 4:
			await process_frame
	await wait_for(func(): return game.coop_players.remotes.has(friend.me), "friend's hero in the host's world")
	var remote = game.coop_players.remotes[friend.me]
	await wait_for(func(): return remote.at.x > 3.0, "friend's hero walked")
	assert(remote.hero == "doctor" and remote.tag.text == "Друг")
	await wait_for(func(): return got_states[0] >= 5, "host's states reach the friend")
	print("PROBE friend's hero at %s, friend got %d host states" % [remote.at, got_states[0]])

	friend.send_event({"e": "fire"})
	friend.leave()
	await wait_for(func(): return not game.coop_players.remotes.has(remote.id), "friend left")
	print("PASS probe coop: join by code, start together, states both ways, remote hero walks, leave")
	quit()
