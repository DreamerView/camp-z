extends SceneTree
const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Squad = preload("res://scripts/squad.gd")

class Peer extends CoopClient:
	var other: Peer
	func send_to_host(data: PackedByteArray) -> void:
		if is_instance_valid(other):
			other.host_request.emit(me, data)
	func send_direct(id: int, kind: int, data: PackedByteArray) -> void:
		if is_instance_valid(other) and id == other.me and kind == EVENT:
			other.event_received.emit(me, bytes_to_var(data))

func _initialize() -> void:
	create_timer(50.0).timeout.connect(func(): quit(9))
	verify.call_deferred()

func peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name":"Host", "hero":"engineer"}, 2: {"name":"Guest", "hero":"engineer"}}
	root.add_child(p)
	return p

func trial(client: Peer = null) -> Node:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	if client != null:
		game.join_coop(client)
	game.start_game()
	game.tutorial = null
	game.sound_on = false
	game.set_process(false)
	game.set_physics_process(false)
	game.gold = 9999
	return game

func tap(control: Control, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 12
	event.pressed = down
	event.position = control.size * 0.5
	control._gui_input(event)

func capture(game, at: Vector2, floor_y: float, path: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	game.ui.refresh()
	game.ui.signal_panel.hide()
	game.ui.notice_panel.hide()
	game.ui.relay_indicator.hide()
	var camera: Camera3D = game.world.camera
	camera.look_at_from_position(World.to_3d(at + Vector2(2.45, 3.65), floor_y + 2.4), World.to_3d(at, floor_y + 0.55))
	for i in 3:
		await process_frame
		await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png(args[0].path_join(path))
	assert(result == OK)

func verify() -> void:
	var hud_script = load("res://scripts/hud.gd")
	hud_script.force_touch = false
	var game = trial()
	assert(game.hire_staff("guard", 0))
	game.camp_guards.step(game, game.camp, 0.04)
	var unit: Squad.Fighter = game.camp_guards.units[0]
	var ground := Rules.CAMP_AT + Vector2(0.0, -24.0)
	unit.at = ground
	unit.model.position = World.to_3d(unit.at)
	game.squad.hurt(game, unit, 999.0)
	assert(unit.hp == 0.0 and unit.down > 23.9)
	assert(unit.model.visible and is_instance_valid(unit.wound_marker))
	assert(not game.camp_guards.alive().has(unit) and game.camp.staff_patrol_at(0) == "alive")
	assert(not game.hire_staff("guard", 0), "cannot replace a guard who is still rescuable")
	game.place_hero(ground + Vector2(2.05, 0.0))
	assert(game.wounded_nearby() == null)
	game.place_hero(ground + Vector2(1.15, 0.0))
	assert(not game.can_reach_wounded(unit, game.hero_at, 2.1))
	assert(game.wounded_nearby() == unit and game.ui.context_action().get("do") == "revive")
	if unit.anim != null:
		for i in 90:
			unit.anim.move(0.0, 1.0 / 30.0)
	await capture(game, unit.at, unit.floor_height, "camp-z-rescue-guard-desktop.png")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_E
	game._unhandled_input(key)
	assert(unit.down == 0.0 and unit.hp == unit.max_hp * 0.5 and unit.armor == 0.0, "E rescues at exactly 50%, no armor refill")
	assert(not is_instance_valid(unit.wound_marker))
	unit.at = game.camp_plate().get_center()
	game.step_medpost(1.0)
	assert(unit.hp > unit.max_hp * 0.5 and unit.hp < unit.max_hp, "medpost treats a rescued guard inside the camp")
	unit.at = ground
	game.squad.hurt(game, unit, 999.0)
	game.camp_guards.step(game, game.camp, 24.1)
	assert(game.camp.staff_patrol_at(0) == "dead" and game.camp_guards.units[0] == null)
	game.camp_guards.step(game, game.camp, 100.0)
	assert(game.camp_guards.units[0] == null, "expired guard never respawns for free")
	assert(game.hire_staff("guard", 0))
	game.camp_guards.step(game, game.camp, 0.04)
	assert(game.camp_guards.units[0] != null and game.camp_guards.units[0] != unit)
	print("PASS desktop E, health, recovery, expiry, paid rehire")
	game.queue_free()
	await process_frame

	hud_script.force_touch = true
	var mobile = trial()
	assert(mobile.hire_staff("sentry", 0))
	mobile.camp_guards.step(mobile, mobile.camp, 0.04)
	var sentry: Squad.Fighter = mobile.camp_guards.sentries[0]
	assert(sentry != null)
	mobile.squad.hurt(mobile, sentry, 999.0)
	mobile.place_hero(sentry.at)
	mobile.hero_floor = sentry.floor_height
	assert(mobile.wounded_nearby() == sentry, "watch post can actually be reached at the guard altitude")
	mobile.ui.adapt_layout()
	await process_frame
	mobile.ui.refresh_touch(true, true)
	assert(mobile.ui.context_button.visible and mobile.ui.context_action().get("do") == "revive")
	assert(not mobile.ui.night_pill.visible)
	if sentry.anim != null:
		for i in 90:
			sentry.anim.move(0.0, 1.0 / 30.0)
	await capture(mobile, sentry.at, sentry.floor_height, "camp-z-rescue-guard-touch.png")
	tap(mobile.ui.context_button, true)
	tap(mobile.ui.context_button, false)
	assert(sentry.down == 0.0 and sentry.hp == sentry.max_hp * 0.5)
	mobile.ui.refresh()
	assert(mobile.ui.context_action().get("do", "") != "revive")
	print("PASS mobile press/release on an actual sentry post")
	mobile.queue_free()
	await process_frame
	hud_script.force_touch = false

	var host_peer := peer(1)
	var guest_peer := peer(2)
	guest_peer.other = host_peer
	host_peer.other = guest_peer
	var host = trial(host_peer)
	var guest = trial(guest_peer)
	assert(host.hire_staff("guard", 0))
	host.camp_guards.step(host, host.camp, 0.04)
	var h: Squad.Fighter = host.camp_guards.units[0]
	h.at = ground
	h.model.position = World.to_3d(ground)
	host.squad.hurt(host, h, 999.0)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	guest.coop_world._step_guest(0.016)
	var mirror: Squad.Fighter = guest.coop_world.fighter_proxies.get(h.net_id)
	assert(mirror != null and mirror.down > 0.0 and mirror.model.visible and is_instance_valid(mirror.wound_marker))
	var bytes := StreamPeerBuffer.new()
	for value in [ground.x + 2.4, ground.y, 0.0, 0.0, 0.0, 0.0]:
		bytes.put_float(value)
	for value in [2, 0, 255]:
		bytes.put_u8(value)
	host.coop_players.on_state(2, bytes.data_array)
	guest.place_hero(ground + Vector2(1.0, 0.0))
	assert(guest.wounded_nearby() == mirror)
	guest.interact_nearby()
	assert(h.down > 0, "host rejects rescue when its guest is too far")
	bytes.seek(0)
	bytes.put_float(ground.x + 1.0)
	host.coop_players.on_state(2, bytes.data_array)
	guest.interact_nearby()
	assert(h.down == 0.0 and h.hp == h.max_hp * 0.5, "valid guest request rescues host guard")
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	guest.coop_world._step_guest(0.016)
	assert(mirror.down == 0.0 and not is_instance_valid(mirror.wound_marker))
	print("PASS host snapshot and guest request, range validated on host")
	h.at = ground + Vector2(14.0, 0.0)
	h.model.position = World.to_3d(h.at)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	guest.coop_world._step_guest(0.016)
	host.place_hero(ground)
	guest.place_hero(ground + Vector2(1.1, 0.0))
	host.coop_players.on_state(2, guest.coop_players.own_state())
	guest.coop_players.on_state(1, host.coop_players.own_state())
	host.invincible = 0.0
	host.hurt_hero(999.0)
	assert(host.hero_hp == 0.0 and host.active and host.player_wound_left > 23.9)
	guest.coop_players.on_state(1, host.coop_players.own_state())
	assert(guest.coop_remotes()[1].wound_token == host.player_wound_id and guest.rescue_player_nearby() == 1)
	host.hide()
	host.ui.hide()
	var casualty = guest.coop_remotes()[1]
	if casualty.animator != null and casualty.animator.tree != null:
		for i in 90:
			casualty.animator.tree.advance(1.0 / 30.0)
	await capture(guest, ground, 0.0, "camp-z-rescue-coop.png")
	host.show()
	host.ui.show()
	var left: float = host.player_wound_left
	host.tick(0.035)
	assert(host.active and host.player_wound_left < left and host.hero_hp == 0.0)
	var token: int = host.player_wound_id
	guest.interact_nearby()
	assert(host.hero_hp == host.hero_max_hp * 0.5 and host.player_wound_left == 0.0)
	assert(not host.apply_player_rescue(token))

	guest.place_hero(ground + Vector2(2.6, 0.0))
	guest.coop_players.on_state(1, host.coop_players.own_state())
	guest.invincible = 0.0
	guest.hurt_hero(999.0)
	host.coop_players.on_state(2, guest.coop_players.own_state())
	var remote = host.coop_remotes()[2]
	assert(remote.wound_token == guest.player_wound_id and guest.hero_hp == 0.0)
	assert(not host.coop_world.approve_player_rescue(1, 2, guest.player_wound_id))
	host.place_hero(ground + Vector2(1.45, 0.0))
	assert(not host.coop_world.approve_player_rescue(1, 2, guest.player_wound_id+1))
	guest_peer.event_received.emit(9, {"e":"player_rescued", "token":guest.player_wound_id})
	assert(guest.hero_hp == 0.0)
	assert(host.rescue_player_nearby() == 2)
	host.interact_nearby()
	assert(guest.hero_hp == guest.hero_max_hp * 0.5 and guest.player_wound_left == 0.0)
	assert(not host.coop_world.approve_player_rescue(1, 2, guest.player_wound_id))
	guest.invincible = 0.0
	guest.hurt_hero(999.0)
	assert(guest.player_wound_left > 0.0)
	guest.player_wound_left = 0.01
	guest.tick(0.035)
	assert(not guest.active)
	print("PASS co-op player rescue both directions, time expiry, range and token")
	host.queue_free()
	guest.queue_free()
	await process_frame
	print("PASS guard rescue all cases")
	quit()
