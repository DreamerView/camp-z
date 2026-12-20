extends SceneTree

const Squad = preload("res://scripts/squad.gd")
const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Supply = preload("res://scripts/supply_drop.gd")

class Peer extends CoopClient:
	var other: Peer
	func send_to_host(data: PackedByteArray) -> void:
		if is_instance_valid(other):
			other.host_request.emit(me, data)

func _initialize() -> void:
	create_timer(55.0).timeout.connect(func(): quit(8))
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
	game.hero_id = "engineer"
	game.run_seed = 4521
	game.start_game()
	game.tutorial = null
	game.sound_on = false
	game.set_process(false)
	game.set_physics_process(false)
	return game

func next_signal(game) -> Squad.Fighter:
	game.squad.sos_wait = 0.01
	game.squad.step_sos(game, 0.02)
	game.squad.step(game, 0.016)
	var unit: Squad.Fighter = game.squad.sos_unit()
	assert(unit != null and unit.sos_left > 49.0 and game.squad.waiting.size() == 1)
	return unit

func near_point(game, casualty: Squad.Fighter) -> Vector2:
	for offset in [Vector2(1.15,0), Vector2(-1.15,0), Vector2(0,1.15), Vector2(0,-1.15)]:
		var at: Vector2 = game.resolve_ground_actor(casualty.at + offset, 0.44, 0.0)
		if game.can_reach_rescue_point(at, 0.0, casualty.at, casualty.floor_height):
			return at
	assert(false, "no reachable approach")
	return casualty.at

func capture(game, eye: Vector3, target: Vector3, name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	game.world.camera.look_at_from_position(eye, target)
	game.ui.refresh()
	if not name.begins_with("sos-banner-"):
		game.ui.signal_panel.hide()
	game.ui.notice_panel.hide()
	for i in 3:
		await process_frame
		await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png(args[0].path_join(name)) == OK)

func verify() -> void:
	var game = trial()
	assert(game.squad.waiting.is_empty() and game.squad.sos_wait >= 18.0 and game.squad.sos_wait <= 42.0)
	game.squad.step_sos(game, 1.0)
	assert(game.squad.sos_unit() == null, "no SOS at the beginning")
	var first := next_signal(game)
	var first_model: String = first.spec.model
	game.squad.step_sos(game, 1.0)
	assert(game.squad.waiting.size() == 1 and game.squad.sos_unit() == first)
	game.ui.refresh()
	assert(game.ui.sos_panel.visible and game.ui.sos_title.text == "SOS · Выживший" and game.ui.compass.survivor_sos == first.at)
	assert(game.ui.sos_detail.text.begins_with(game.ui.coordinates_text(first.at)))
	var base: Vector2 = game.hero_at
	var facing := base.direction_to(first.at)
	assert(game.ui.sos_seen == 0, "day title holds the banner slot")
	game.ui._process(3.0)
	game.ui.refresh()
	assert(game.ui.sos_seen == 1 and game.ui.signal_panel.visible and game.ui.signal_title.text == "СИГНАЛ SOS")
	assert(game.ui.signal_title.get_theme_color("font_color") == game.ui.SOS_ACCENT)
	await capture(game, World.to_3d(base - facing * 3.5, 3.2), World.to_3d(base + facing * 5, 1.2), "sos-banner-desktop.png")
	game.ui._process(3.0)
	game.ui.refresh()
	assert(not game.ui.signal_panel.visible and game.ui.sos_panel.visible and game.ui.compass.survivor_sos == first.at)
	game.ui.announce("ДЕНЬ 2", "Проверка")
	assert(game.ui.signal_title.get_theme_color("font_color") != game.ui.SOS_ACCENT, "ordinary phase tint is restored")
	game.ui._process(3.0)
	await capture(game, World.to_3d(base - facing * 3.5, 3.2), World.to_3d(base + facing * 5, 1.2), "camp-z-sos-1.png")
	game.squad.step_sos(game, Squad.SOS_DURATION)
	assert(game.squad.sos_unit() == null and game.squad.waiting.is_empty())
	game.ui.refresh()
	assert(not game.ui.sos_panel.visible and not game.ui.compass.survivor_sos.is_finite(), "expired SOS clears UI and green marker")

	var second := next_signal(game)
	assert(second.spec.model != first_model and game.squad.sos_sent == 2, "missed survivor never returns")
	var coins: int = game.gold
	game.place_hero(near_point(game, second))
	assert(game.sos_in_reach() and game.ui.context_action().get("do") == "sos")
	if second.anim != null:
		for i in 95:
			second.anim.move(0.0, 1.0 / 30.0)
	var eye := World.to_3d(second.at + Vector2(2.9, 3.25), 2.7)
	var look := World.to_3d(second.at, 0.5)
	await capture(game, eye, look, "camp-z-sos-2.png")
	var e := InputEventKey.new()
	e.physical_keycode = KEY_E
	e.pressed = true
	game._unhandled_input(e)
	assert(game.squad.fighters.is_empty() and game.own_field_task().left == 7.0)
	game.step_field_tasks(2.75)
	game._unhandled_input(e)
	assert(is_equal_approx(game.own_field_task().left, 4.25), "repeated E does not restart the timer")
	game.ui.refresh()
	await capture(game, eye, look, "field-sos-progress.png")
	assert(game.ui.field_panel.visible and game.ui.field_bar.value > 0.0)
	game.place_hero(base)
	game.step_field_tasks(0.1)
	assert(game.own_field_task().is_empty() and game.squad.fighters.is_empty(), "walking away cancels rescue")
	game.place_hero(near_point(game, second))
	game._unhandled_input(e)
	assert(is_equal_approx(game.own_field_task().left, 7.0))
	game.step_field_tasks(6.95)
	assert(game.squad.fighters.is_empty(), "rescue may not complete early")
	game.step_field_tasks(0.05)
	assert(game.squad.fighters == [second] and game.gold == coins and second.hp == second.max_hp * 0.5)
	game._unhandled_input(e)
	assert(game.squad.fighters.size() == 1)
	var third := next_signal(game)
	assert(third.spec.model not in [first_model, second.spec.model])
	assert(game.squad.sos_sent == 3)
	game.squad.step_sos(game, Squad.SOS_DURATION)
	game.squad.sos_wait = 0.0
	game.squad.step_sos(game, 200.0)
	assert(game.squad.sos_unit() == null and game.squad.sos_sent == 3 and game.squad.fighters.size() == 1)
	print("PASS three unique SOS per run: one at a time, missed survivor gone, E free, no fourth")
	game.queue_free()
	await process_frame

	var h := peer(1)
	var g := peer(2)
	g.other = h
	var host = trial(h)
	var guest = trial(g)
	var casualty := next_signal(host)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	guest.coop_world._step_guest(0.016)
	guest.ui.refresh()
	assert(guest.remote_sos.at == casualty.at and guest.remote_sos.number == 1 and guest.ui.compass.survivor_sos == casualty.at)
	guest.ui._process(3.0)
	guest.ui.refresh()
	assert(guest.ui.sos_seen == 1 and guest.ui.signal_panel.visible, "replicated SOS also announces once")
	var good := near_point(host, casualty)
	guest.place_hero(good)
	var bytes: PackedByteArray = guest.coop_players.own_state()
	var altered := StreamPeerBuffer.new()
	altered.data_array = bytes
	altered.put_float(good.x + 14.0)
	host.coop_players.on_state(2, altered.data_array)
	guest.interact_nearby()
	assert(host.squad.waiting.has(casualty), "host rejects remote rescue from far away")
	host.coop_players.on_state(2, bytes)
	var before: int = host.gold
	var rescue_left := casualty.sos_left
	casualty.sos_left = 6.0
	assert(guest.try_rescue_signal(), "the previous snapshot can still offer the action")
	assert(host.field_tasks.is_empty(), "host rejects the guest's stale SOS offer")
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.ui.context_action().disabled and not guest.try_rescue_signal())
	casualty.sos_left = rescue_left
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	guest.interact_nearby()
	assert(host.squad.fighters.is_empty() and host.field_tasks.sos.who == 2)
	host.step_field_tasks(3.0)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.own_field_task().kind == "sos" and is_equal_approx(guest.own_field_task().left, 4.0))
	host.coop_players.on_state(2, altered.data_array)
	host.step_field_tasks(0.1)
	assert(host.field_tasks.is_empty() and host.squad.fighters.is_empty(), "guest can also interrupt by leaving")
	host.coop_players.on_state(2, bytes)
	guest.claim_supply_nearby() # no landed loot yet
	assert(guest.try_rescue_signal())
	host.step_field_tasks(6.9)
	assert(host.squad.fighters.is_empty())
	host.step_field_tasks(0.1)
	assert(host.squad.fighters == [casualty] and casualty.escort_player == 2 and host.gold == before)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.remote_sos.is_empty() and guest.coop_world.latest_sos_progress.sent == 1)
	host.supply_drop.remaining = 0.0
	host.supply_drop.step(host, 0.05, true)
	host.supply_drop.step(host, Supply.LAND + 0.1, true)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	guest.place_hero(host.supply_drop.at)
	host.coop_players.on_state(2, guest.coop_players.own_state())
	var wallet: int = host.gold
	var drop_age: float = host.supply_drop.age
	host.supply_drop.age = Supply.LAND + Supply.CLOSED_LIFE - 2.0
	assert(guest.claim_supply_nearby(), "the previous snapshot can still offer the crate")
	assert(host.field_tasks.is_empty(), "host rejects the guest's stale crate offer")
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.ui.context_action().disabled and not guest.claim_supply_nearby())
	host.supply_drop.age = drop_age
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.claim_supply_nearby())
	assert(host.field_tasks.supply.who == 2 and is_equal_approx(host.field_tasks.supply.left, 3.0))
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.own_field_task().kind == "supply")
	host.step_field_tasks(2.95)
	assert(host.gold == wallet and not host.supply_drop.opened)
	host.step_field_tasks(0.05)
	assert(host.supply_drop.opened and host.gold > wallet)
	assert(guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	assert(guest.own_field_task().is_empty() and guest.supply_drop.opened)
	print("PASS co-op: SOS and crate run on host and replicate countdowns; leaving cancels")
	var room_second := next_signal(host)
	assert(room_second.spec.model != casualty.spec.model)
	host.squad.step_sos(host, Squad.SOS_DURATION)
	var room_third := next_signal(host)
	assert(room_third.spec.model not in [casualty.spec.model, room_second.spec.model])
	host.squad.step_sos(host, Squad.SOS_DURATION)
	assert(host.squad.sos_sent == 3 and guest.coop_world.apply_snapshot(host.coop_world.build_snapshot()))
	g.host = g.me
	guest.coop_world.reconstruct_takeover()
	assert(guest.squad.sos_sent == 3 and guest.squad.sos_mask == host.squad.sos_mask)
	guest.squad.step_sos(guest, 500.0)
	assert(guest.squad.sos_unit() == null and guest.squad.sos_sent == 3, "new host cannot spawn a fourth signal")
	print("PASS co-op host migration preserves room-wide limit and used survivor identities")
	host.queue_free()
	guest.queue_free()
	await process_frame

	var hud_script = load("res://scripts/hud.gd")
	hud_script.force_touch = true
	var phone = trial()
	var rescue := next_signal(phone)
	phone.place_hero(near_point(phone, rescue))
	phone.ui.adapt_layout()
	await process_frame
	phone.paused = false
	phone.ui.refresh_touch(true, true)
	phone.ui._process(3.0)
	phone.ui.refresh()
	assert(phone.ui.signal_panel.visible and phone.ui.signal_title.text == "СИГНАЛ SOS")
	assert(phone.ui.signal_title.get_theme_font_size("font_size") == 28, "touch uses the large banner")
	var aim: Vector2 = phone.hero_at.direction_to(rescue.at)
	var at: Vector2 = phone.hero_at
	await capture(phone, World.to_3d(at - aim * 3.2, 2.45), World.to_3d(rescue.at, 0.8), "sos-banner-touch.png")
	assert(phone.ui.context_button.visible and phone.ui.context_action().get("do") == "sos")
	for pressed in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 9
		tap.pressed = pressed
		tap.position = phone.ui.context_button.size * 0.5
		phone.ui.context_button._gui_input(tap)
	assert(phone.squad.fighters.is_empty() and is_equal_approx(phone.own_field_task().left, 7.0))
	phone.step_field_tasks(2.0)
	phone.ui.refresh()
	await capture(phone, World.to_3d(at - aim * 3.2, 2.45), World.to_3d(rescue.at, 0.8), "field-sos-touch.png")
	assert(phone.ui.field_panel.visible and not phone.ui.context_button.visible)
	phone.step_field_tasks(5.0)
	assert(phone.squad.fighters == [rescue], "touch rescue uses the same delayed free transaction")
	print("PASS mobile rescue")
	phone.queue_free()
	await process_frame
	quit()
