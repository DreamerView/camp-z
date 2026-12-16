extends SceneTree
# Co-op without a server: the menu's "Сетевая игра" button and room panel, the room link, this player's state
# encoding, and the other players' heroes (RemotePlayers) built from incoming states: spawn with their weapon's
# clip pack and name, smooth moves, a new weapon, death and revival, a shot, leaving. Solo runs have no RemotePlayers.
# With a server: build/probe-coop.gd.
func _initialize() -> void:
	verify.call_deferred()

## A player's state at (x, z) metres from the camp (Rules.CAMP_AT), inside the map with or without the town.
func state(x: float, z: float, yaw: float, vx: float, vz: float, flags: int, weapon: int) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	for v in [x + Rules.CAMP_AT.x, z + Rules.CAMP_AT.y, 0.0, yaw, vx, vz]:
		out.put_float(v)
	out.put_u8(flags)
	out.put_u8(weapon)
	out.put_u8(255)
	return out.data_array

func verify() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	if menu.profile_page.visible:
		menu.close_profile() # Enter the specific network route this probe exercises.
	for i in 5:
		await process_frame
	var coop_button: Button = menu.home.find_child("Coop", true, false)
	assert(coop_button != null and (coop_button.find_children("*", "Label", true, false)[0] as Label).text.to_lower() == "сетевая игра", "the co-op button is on the menu")
	assert(not menu.coop_page.visible)
	menu.open_coop()
	assert(menu.coop_page.is_visible_in_tree() and not menu.start_button.is_visible_in_tree() and menu.coop_entry.visible and not menu.coop_room.visible, "the room panel: create or join")
	assert(CoopClient.clean_code("004281") == "004281", "leading zero is part of the room code")
	assert(CoopClient.clean_code("12-456").is_empty(), "only six digits")
	assert(menu.coop_hub.visible and not menu.coop_catalog.visible and not menu.coop_create_form.visible)
	assert(menu.coop_heading.text == "СЕТЕВАЯ ИГРА")
	var route_labels: Array[String] = []
	for card in menu.coop_hub.get_children():
		if card is Button:
			route_labels.append(card.text)
	assert(route_labels == ["Создать комнату", "Публичные комнаты", "Войти по коду", "По локальной сети"])
	assert(menu.start_button.find_child("Title", true, false).text == "НАЧАТЬ ИГРУ")
	menu.show_coop_view(menu.CoopPage.JOIN)
	menu.join_room("ab")
	assert(menu.coop_status.text.begins_with("Введи код"), "a short code is refused before connecting")
	await process_frame
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	tap.position = menu.coop_code.get_global_rect().get_center()
	menu._input(tap)
	assert(menu.coop_code.has_focus(), "a touch tap focuses the room-code field")
	menu.show_coop_view(menu.CoopPage.CREATE)
	assert(menu.coop_private and not menu.coop_catalog.visible and not menu.coop_code.is_visible_in_tree())
	# Real touch press and release on the visibility control, with mouse emulation off.
	await process_frame
	await process_frame
	tap.position = menu.coop_public_button.get_global_rect().get_center()
	root.push_input(tap, true)
	var release := tap.duplicate() as InputEventScreenTouch
	release.pressed = false
	root.push_input(release, true)
	assert(not menu.coop_private and not menu.coop_create_code.is_visible_in_tree(), "touch changes the creation setting only")
	menu.close_coop()
	assert(not menu.coop_page.visible and menu.start_button.visible)

	# a room as the server would describe it (no socket): this player is 1 and hosts, player 2 joined
	var client: CoopClient = menu.coop
	client.on_text(JSON.stringify({"t": "room", "v": 1, "code": "AB2CD", "you": 1, "host": 1, "started": false, "max": 4,
		"players": [{"id": 1, "name": "Игрок 1", "hero": "engineer"}]}))
	menu.open_coop()
	assert(menu.coop_room.visible and menu.coop_go.visible and not menu.coop_wait.visible, "the host sees the room and «Начать вместе»")
	assert(menu.coop_link.text.ends_with("?room=AB2CD"), menu.coop_link.text)
	client.on_text(JSON.stringify({"t": "joined", "player": {"id": 2, "name": "Боря", "hero": "ranger"}}))
	var row_names: Array = []
	for row_label in menu.coop_players.find_children("*", "Label", true, false):
		row_names.append(row_label.text)
	assert(menu.coop_title.text.contains("2 / 4") and row_names.any(func(t): return t.contains("Боря")), str(row_names))
	# the friend's hero loads behind the menu, not when the friend first shows up in the run
	assert(menu.game.world.model_cache.has("ranger") or menu.game.stream_queue.has("hero:ranger"), "the friend's hero is queued behind the menu")

	var game = menu.game
	assert(game.coop_players == null, "solo: no remote players")
	game.join_coop(client)
	game.start_game()
	assert(game.world.model_cache.has("ranger") and not game.stream_queue.has("hero:ranger"), "the friend's hero is loaded before the run")
	var remotes: RemotePlayers = game.coop_players
	assert(remotes != null and remotes.remotes.is_empty())
	var mine := remotes.own_state()
	assert(mine.size() == 29 and remotes.HERO_WIRE[mine[28]] == game.hero_id, "legacy-compatible state includes the selected hero")

	remotes.on_state(2, state(2.0, 1.0, 0.5, 0.0, 0.0, 2, 0))
	var friend: RemotePlayers.Remote = remotes.remotes.get(2)
	assert(friend != null and is_instance_valid(friend.model) and friend.hero == "ranger", "a state brings the friend's hero")
	assert(friend.animator != null and friend.tag.text == "Боря", "pack clips and the name over the head")
	remotes.on_state(9, state(0, 0, 0, 0, 0, 2, 0))
	assert(not remotes.remotes.has(9), "an unknown player is not drawn")
	remotes.on_state(2, state(NAN, 1.0, 0, 0, 0, 2, 0))
	assert(friend.target == Rules.CAMP_AT + Vector2(2.0, 1.0), "a broken state is ignored")

	remotes.on_state(2, state(4.0, 1.0, 1.2, 3.0, 0.0, 2, 0))
	var before: Vector2 = friend.at
	for i in 10:
		remotes.step(friend, 1.0 / 60.0)
	assert(friend.at.x > before.x and friend.at.x < Rules.CAMP_AT.x + 4.6, "the friend moves smoothly towards the newest state")
	remotes.on_state(2, state(Rules.WORLD.end.x + 15.0 - Rules.CAMP_AT.x, 1.0, 0, 0, 0, 2, 0))
	assert(friend.at.x == Rules.WORLD.end.x, "far jumps snap, positions stay on the map")

	var rifle := Rules.WEAPONS.keys().find("m4")
	remotes.on_state(2, state(4.0, 1.0, 0, 0, 0, 2, rifle))
	assert(friend.weapon == "m4" and friend.animator != null, "a new weapon brings its clip pack")
	var held := 0
	for child in friend.model.find_children("*", "", true, false):
		if child.has_meta("held_weapon"):
			held += 1
	assert(held == 1, "one weapon in hand")
	remotes.on_event(2, {"e": "fire"})
	await process_frame
	await process_frame
	assert(friend.animator.is_playing("fire"), "a shot plays the fire clip")
	remotes.on_state(2, state(4.0, 1.0, 0, 0, 0, 2 | 4, rifle))
	assert(friend.dead, "death comes with the state")
	remotes.on_state(2, state(4.0, 1.0, 0, 0, 0, 2, rifle))
	assert(not friend.dead)

	client.on_text(JSON.stringify({"t": "left", "id": 2}))
	assert(not remotes.remotes.has(2) and not client.players.has(2), "leaving removes the friend")

	# --- the host's world snapshot as the guests receive it (CoopWorld) ---
	var world: CoopWorld = game.coop_world
	assert(world != null, "the world authority is bound with the room")
	game.spawn_enemy("zombie")
	var foe = game.enemies.back()
	var snap := CoopWorld.decode_snapshot(world.build_snapshot())
	assert(snap.money == game.economy.money and snap.night == game.night, "the snapshot header mirrors the host")
	var record := {}
	for rec in snap.enemies:
		if int(rec.id) == foe.net_id:
			record = rec
	assert(not record.is_empty() and CoopWorld.enemy_kind(int(record.kind_idx)) == "zombie",
		"the snapshot carries the host's enemy")
	assert(snap.fighters.size() > 0, "the snapshot carries the host's fighters")
	# a guest's mirror of that enemy: bullets ask the host, nothing dies locally
	world._spawn_enemy_proxy(record)
	var proxy = world.enemy_proxies.get(foe.net_id)
	assert(proxy != null and proxy.proxy and game.enemies.has(proxy), "the proxy stands in the guest's field")
	var proxy_hp: float = proxy.hp
	game.damage_enemy(proxy, 99999.0, true)
	assert(proxy.hp == proxy_hp and game.enemies.has(proxy), "guest damage never kills the mirror locally")
	world._guest_enemy_dead(foe.net_id)
	assert(not game.enemies.has(proxy), "the host's death event removes the mirror (corpse plays out)")
	# the camp snapshot survives the wire and restores whole
	var camp_bytes := var_to_bytes(game.camp.snapshot())
	var camp_back = bytes_to_var(camp_bytes)
	assert(camp_back is Dictionary and camp_back.has("fence"), "the camp snapshot is wire-serializable")
	var fence_hp: float = float(camp_back.fence.hp)
	game.camp.damage("fence", 7.0, Vector2.INF)
	game.camp.restore(camp_back)
	assert(is_equal_approx(float(game.camp.of("fence").hp), fence_hp), "the camp snapshot restores the fence")

	# --- host migration: the mirrors become the simulation when this client is named host ---
	game.spawn_enemy("zombie")
	var foe2 = game.enemies.back()
	var snap2 := CoopWorld.decode_snapshot(world.build_snapshot())
	var rec2 := {}
	for rec in snap2.enemies:
		if int(rec.id) == foe2.net_id:
			rec2 = rec
	assert(not rec2.is_empty() and snap2.fighters.size() > 0, "the snapshot to take over from")
	world._spawn_enemy_proxy(rec2)
	var proxy2 = world.enemy_proxies.get(foe2.net_id)
	assert(proxy2 != null and proxy2.proxy, "a fresh mirror before the takeover")
	for frec in snap2.fighters:
		world._spawn_fighter_proxy(frec)
	client.me = 2
	client.host = 2
	world._on_host_changed(2)
	world.takeover_deadline = 0
	for i in 120:
		if not world.takeover_pending:
			break
		await process_frame
	assert(not world.takeover_pending and proxy2 != null and not proxy2.proxy and game.enemies.has(proxy2),
		"the mirror became a real enemy on takeover")
	var foe2_hp: float = proxy2.hp
	game.damage_enemy(proxy2, 5.0, true)
	assert(proxy2.hp < foe2_hp, "the taken-over enemy takes damage and simulates")
	assert(game.squad.fighters.size() + game.squad.guards.size() + game.squad.waiting.size() >= 1,
		"mirrored fighters rejoined the roster")
	# the handover dump this host would send onward, applied back onto a cleared world
	game.enemies.erase(foe2)   # test artifact: the snapshot was taken from this very enemy, its mirror is the real one now
	var parts: Array = world.build_handover_parts()
	assert(parts.size() >= 1 and parts.size() <= 40 and str(parts[0].e) == "handover", "the handover dump is built")
	world.handover_parts.clear()
	for part in parts:
		world.handover_parts[int(part.part)] = part.data
	world.handover_total = int(parts[0].parts)
	world.apply_dump(world._handover_assembled())
	assert(world.enemy_proxies.has(foe2.net_id) and not world.enemy_proxies[foe2.net_id].proxy,
		"the dump restores the enemy as a real one")
	client.me = 1
	client.host = 1

	# --- host validation: clamped, rate-limited, lag-checked damage; purchases charged once ---
	var victim = world.enemy_proxies.get(foe2.net_id)
	assert(victim != null and not victim.proxy, "the dump enemy is there to validate against")
	world._record_history()
	var hp0: float = victim.hp
	world._on_host_request(2, var_to_bytes({"e": "damage", "id": victim.net_id, "amount": 99999.0,
		"at": [victim.at.x, victim.at.y]}))
	assert(victim.hp < hp0 and victim.hp >= hp0 - 400.0, "the host clamps a guest's damage claim")
	var hp1: float = victim.hp
	world._on_host_request(2, var_to_bytes({"e": "damage", "id": victim.net_id, "amount": 5.0,
		"at": [victim.at.x + 500.0, victim.at.y]}))
	assert(victim.hp == hp1, "a far-away damage claim is refused")
	game.economy.money = 100000
	world._host_charge(2, {"e": "req", "req": 1, "action": "weapon", "id": "shotgun"})
	var money1: int = game.economy.money
	world._host_charge(2, {"e": "req", "req": 2, "action": "weapon", "id": "shotgun"})
	assert(money1 < 100000 and game.economy.money == money1, "a repeated weapon purchase is not charged twice")
	# A full reserve blocks the purchase, but a completed guest reload frees room on the host too.
	client.players[2] = {"id": 2, "name": "Guest", "hero": "ranger"}
	var ledger := world._ledger_for(2)
	var reserve_cap: int = game.reserve_cap("shotgun")
	ledger.reserves["shotgun"] = reserve_cap
	world._host_charge(2, {"req": 3, "action": "ammo", "id": "shotgun"})
	assert(game.economy.money == money1, "a full reserve never charges")
	world._on_host_request(2, var_to_bytes({"e": "ammo_spent", "weapon": "shotgun", "rounds": -2}))
	assert(ledger.reserves.shotgun == reserve_cap)
	world._on_host_request(2, var_to_bytes({"e": "ammo_spent", "weapon": "shotgun", "rounds": 2}))
	assert(ledger.reserves.shotgun == reserve_cap - 2, "guest reload consumes host-tracked reserve")
	world._host_charge(2, {"req": 4, "action": "ammo", "id": "shotgun"})
	assert(game.economy.money == money1 - game.ammo_price("shotgun") and ledger.reserves.shotgun == reserve_cap,
		"the same weapon accepts another paid refill")

	# --- pause queue: blows landing while paused apply on unpause, not unseen ---
	client.me = 2
	var hp_guest: float = game.hero_hp
	game.paused = true
	game.apply_remote_hit(10.0, Vector2.ZERO)
	assert(game.hero_hp == hp_guest and game.pending_hits == 10.0, "a hit during pause queues")
	game.invincible = 0.0
	game.flush_pending_hits()
	assert(game.hero_hp == hp_guest - 10.0 and game.pending_hits == 0.0, "the queued hit lands on unpause")
	client.me = 1

	# --- kit restore (a reconnecting player gets their gear back from the host) ---
	game.apply_kit_restore({"weapons": ["shotgun"], "reserves": {"shotgun": 12}, "mags": {},
		"armor": 30.0, "medkits": 2, "perks": {"vitality": 2}, "ammo": 6, "weapon": "shotgun", "hp": 50.0})
	assert(game.weapons.has("shotgun") and game.armor == 30.0 and game.medkits == 2 and game.hero_max_hp > 100.0,
		"the kit restores gear, perks and health")

	# --- solo again: no room, no world ---
	client.on_text(JSON.stringify({"t": "left", "id": 1}))
	assert(game.coop_world == null or not game.coop_is_guest(), "solo runs are not guests")
	print("PASS coop: menu button and room panel, link, state, remote heroes (clips, name, moves, weapon, shot, death), leave, world snapshot and proxies")
	quit()

const Rules = preload("res://scripts/rules.gd")
