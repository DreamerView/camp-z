extends SceneTree
# Host migration through the running Universal Relay: the first menu hosts a private room and starts the
# run; a second full game joins late as a guest and mirrors the world; a raw third client watches the wire.
# The host then vanishes without a word (socket drop, no handover dump): the relay elects the second game,
# which reconstructs the simulation from its mirrors, keeps feeding the watcher and takes damage. The
# successor then leaves voluntarily (dump path), the watcher inherits, and its leave as the last one
# closes the room at once (the code no longer joins anyone).
#   godot --headless --path . -s build/probe-migration.gd
func _initialize() -> void:
	verify.call_deferred()

func wait_for(check: Callable, what: String, seconds := 20.0) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < deadline:
		if check.call():
			return
		await process_frame
	push_error("timed out: " + what)
	quit(1)

func find_enemy(game, net_id: int):
	for e in game.enemies:
		if e.net_id == net_id:
			return e
	return null

func verify() -> void:
	# Against a local native relay (RELAY_CONFIG with provider=vps) by default — the deployed relay
	# learns host migration only when its new build is published; CAMPZ_RELAY_URL overrides for the prod check.
	ProjectSettings.set_setting("camp_z/coop/server", OS.get_environment("CAMPZ_RELAY_URL")
		if OS.get_environment("CAMPZ_RELAY_URL") != "" else "ws://127.0.0.1:8080/ws")
	var host_menu = load("res://boot.tscn").instantiate()
	root.add_child(host_menu)
	if host_menu.profile_page.visible:
		host_menu.close_profile() # Enter the specific network route this probe exercises.
	await wait_for(func(): return host_menu.game != null, "host game behind the menu")
	host_menu.open_coop()
	host_menu.coop.resume_token = "tok-host"
	host_menu.show_coop_view(host_menu.CoopPage.CREATE)
	host_menu.coop_create_code.text = "%06d" % (randi() % 1000000)
	host_menu.create_room()
	if host_menu.profile_page.visible:
		host_menu._save_player_name("Host probe")
	await wait_for(func(): return host_menu.coop.in_room(), "room created")
	var code: String = host_menu.coop.code
	var host_game = host_menu.game
	host_menu.play_selected()
	await wait_for(func(): return host_game.active, "host run started")
	print("PROBE host started, code %s" % code)

	var guest_menu = load("res://boot.tscn").instantiate()
	root.add_child(guest_menu)
	await wait_for(func(): return guest_menu.game != null, "guest game built")
	guest_menu.open_coop()
	guest_menu.coop.resume_token = "tok-guest"
	guest_menu.coop.join(code, "Наследник", "doctor")
	await wait_for(func(): return guest_menu.coop.in_room() and guest_menu.game.active, "guest joined late and started")
	var guest_game = guest_menu.game
	await wait_for(func(): return guest_game.coop_is_guest(), "guest mirrors the host")
	print("PROBE guest in as mirror, host id %d is me=%d" % [guest_menu.coop.host, guest_menu.coop.me])

	var watcher := CoopClient.new()
	watcher.resume_token = "tok-watch"
	root.add_child(watcher)
	var frames := [PackedByteArray()]
	watcher.world_received.connect(func(_from, data): frames[0] = data)
	watcher.join(code, "Наблюдатель", "ranger")
	await wait_for(func(): return watcher.in_room(), "watcher joined")

	host_game.spawn_enemy("zombie")
	var foe = host_game.enemies.back()
	await wait_for(func(): return guest_game.coop_world.enemy_proxies.has(foe.net_id),
		"the guest mirrors the host's enemy")
	print("PROBE enemy %d mirrored on the guest" % foe.net_id)

	# The host vanishes without a word (crash/network loss): no dump, the successor reconstructs
	# the simulation from its mirrors after the grace period.
	host_menu.coop.auto_rejoin = false
	host_menu.coop.socket.close()
	await wait_for(func(): return guest_menu.coop.is_host(), "the relay named the guest the new host")
	await wait_for(func(): return not guest_game.coop_world.takeover_pending, "the takeover finished")
	var taken = find_enemy(guest_game, foe.net_id)
	assert(taken != null and not taken.proxy, "the mirrored enemy is a real enemy after the takeover")
	var hp_before: float = taken.hp
	guest_game.damage_enemy(taken, 5.0, true)
	assert(taken.hp < hp_before, "the taken-over enemy takes damage")
	await wait_for(func(): return CoopWorld.decode_snapshot(frames[0]).get("enemies", []).any(
		func(rec): return int(rec.id) == foe.net_id), "the new host's snapshots reach the watcher")
	print("PROBE takeover complete: enemy real, damage works, watcher still fed")

	# The successor now leaves politely (dump path); the watcher inherits; its leave closes the room.
	guest_game.exit_to_menu()
	await wait_for(func(): return watcher.is_host(), "the watcher inherits the room")
	watcher.leave()
	var late := CoopClient.new()
	root.add_child(late)
	var failed_text := [""]
	late.failed.connect(func(text): failed_text[0] = text)
	late.join(code, "Поздний", "heavy")
	await wait_for(func(): return failed_text[0] != "", "joining the closed room fails")
	assert(failed_text[0].contains("не найдена"), "the room is gone at once: %s" % failed_text[0])
	print("PASS probe migration: dump handover, takeover, snapshots continue, last leave closes the room")
	quit()
