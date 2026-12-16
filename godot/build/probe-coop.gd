extends SceneTree
# Co-op through a running server (Universal Relay, configured WSS endpoint): the menu creates a room,
# a second client joins it by code, the host's "Начать вместе" starts the run for both, states go both ways and
# the friend's hero walks in the host's world, leaving removes it.
# The host is the world authority (CoopWorld): its seed, enemy snapshots, guest damage requests, the death
# event, the camp snapshot, the shared wallet and the night roll are all checked on the wire here.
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
	if menu.profile_page.visible:
		menu.close_profile() # Enter the specific network route this probe exercises.
	await wait_for(func(): return menu.game != null, "game behind the menu")
	menu.open_coop()
	menu.show_coop_view(menu.CoopPage.CREATE)
	menu.coop_create_code.text = "%06d" % (randi() % 1000000)
	menu.create_room()
	if menu.profile_page.visible:
		menu._save_player_name("Host probe")
	await wait_for(func(): return menu.coop.in_room(), "room created")
	var code: String = menu.coop.code
	print("PROBE private room created")
	var late_join := OS.get_cmdline_user_args().has("--late-join")
	if late_join:
		menu.play_selected()
		await wait_for(func(): return menu.game.active, "host started before guest arrival")

	var friend := CoopClient.new()
	root.add_child(friend)
	var got_states := [0]
	friend.state_received.connect(func(_from, _data): got_states[0] += 1)
	var friend_started := [false]
	friend.started.connect(func(): friend_started[0] = true)
	var world_frames := [PackedByteArray()]   # the latest host snapshot the friend received
	friend.world_received.connect(func(_from, data): world_frames[0] = data)
	var world_events := []                    # every host EVENT dictionary the friend received
	friend.event_received.connect(func(_from, event): world_events.append(event))
	friend.join(code.to_lower(), "Друг", "doctor")
	await wait_for(func(): return friend.in_room() and menu.coop.player_name(friend.me) == "Друг", "friend joined with profile")
	assert(menu.coop.players[friend.me].hero == "doctor")

	if not late_join:
		menu.play_selected()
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

	# --- the host's world, mirrored: seed, an enemy snapshot, guest damage, the death event ---
	await wait_for(func(): return world_events.any(func(ev): return str(ev.get("e", "")) == "seed" and int(ev.seed) == game.nights.run_seed), "the host's run seed reaches the friend")
	game.spawn_enemy("zombie")
	var foe = game.enemies.back()
	await wait_for(func(): return CoopWorld.decode_snapshot(world_frames[0]).get("enemies", []).any(func(rec): return int(rec.id) == foe.net_id), "the host's enemy snapshot reaches the friend")
	var foe_hp: float = foe.hp
	friend.send_to_host(var_to_bytes({"e": "damage", "id": foe.net_id, "amount": 5.0}))
	await wait_for(func(): return foe.hp < foe_hp, "the friend's bullet hurts the host's enemy")
	game.damage_enemy(foe, 99999.0, false)
	await wait_for(func(): return world_events.any(func(ev): return str(ev.get("e", "")) == "enemy_dead" and int(ev.id) == foe.net_id), "the enemy's death reaches the friend")
	# the shared wallet and the camp ride the same wire (baseline: the host's own money right now)
	var money_before: int = game.economy.money
	game.economy.earn(50, "kill")
	await wait_for(func(): return int(CoopWorld.decode_snapshot(world_frames[0]).get("money", -1)) == money_before + 50,
		"the shared wallet reaches the friend")
	game.hurt_structure("fence", 10.0)
	await wait_for(func(): return world_events.any(func(ev): return str(ev.get("e", "")) == "camp" and ev.snap is Dictionary and ev.snap.has("fence") and is_equal_approx(float(ev.snap.fence.hp), float(game.camp.of("fence").hp))), "the camp snapshot with the hurt fence reaches the friend")
	game.start_night()
	await wait_for(func(): return world_events.any(func(ev): return str(ev.get("e", "")) == "night_begin" and int(ev.state.night.night) == 1 and int(ev.state.run_seed) == game.nights.run_seed), "the host's rolled night reaches the friend")
	print("PROBE world mirrored: seed, enemy snapshot, guest damage, death, wallet, camp, night")

	friend.send_event({"e": "fire"})
	friend.leave()
	await wait_for(func(): return not game.coop_players.remotes.has(remote.id), "friend left")
	print("PASS probe coop: join by code, start together, states both ways, remote hero walks, leave")
	quit()
