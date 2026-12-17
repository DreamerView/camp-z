extends SceneTree

const Art = preload("res://scripts/combat_hud_art.gd")
const Rules = preload("res://scripts/rules.gd")
const Supply = preload("res://scripts/supply_drop.gd")
const CampState = preload("res://scripts/camp/camp_state.gd")

class Peer extends CoopClient:
	var other: Peer

	func send_binary(kind: int, data: PackedByteArray, _target := "") -> void:
		if kind == EVENT and is_instance_valid(other):
			var event: Variant = bytes_to_var(data)
			if event is Dictionary:
				other.event_received.emit(me, event)

	func send_direct(id: int, kind: int, data: PackedByteArray) -> void:
		if is_instance_valid(other) and id == other.me:
			send_binary(kind, data)

var failed := false

func _initialize() -> void:
	create_timer(60.0).timeout.connect(func(): quit(2))
	verify.call_deferred()

func expect(ok: bool, detail: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL mobile compass: " + detail)

func trial(peer: Peer = null) -> Node:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	if peer != null:
		game.join_coop(peer)
	game.start_game()
	game.sound_on = false
	game.tutorial = null
	game.set_process(false)
	game.set_physics_process(false)
	game.ui.adapt_layout()
	return game

func make_peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name":"Host", "hero":"engineer"}, 2: {"name":"Guest", "hero":"engineer"}}
	root.add_child(p)
	return p

func tap_at(widget: Control, is_down: bool, index := 1) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.pressed = is_down
	ev.position = widget.size * 0.5
	# Exercise the same held-touch dispatch as a real mobile event, while avoiding window dependence.
	widget._gui_input(ev)

func verify() -> void:
	var hud_script = load("res://scripts/hud.gd")
	hud_script.force_touch = true
	var game = trial()
	var ui = game.ui
	await process_frame
	var ground := Rules.CAMP_AT + Vector2(24.0, 0.0)
	game.place_hero(ground)
	ui.refresh_touch(true, true)
	expect(ui.night_pill.visible and not ui.context_button.visible, "empty day slot displays Start Night")
	expect(ui.night_pill.anchor_top == 1.0 and ui.night_pill.offset_top == ui.context_button.offset_top, "both controls use the same bottom slot")
	expect(ui.compass.is_visible_in_tree(), "mobile compass is visible")
	var strip: Art.Compass = ui.compass
	strip.size = Vector2(252, 40)
	strip.observer = Vector2.ZERO
	strip.heading = 0.0
	expect(is_equal_approx(strip.marker_x(Vector2.UP), strip.size.x / 2.0), "north bearing centered")
	expect(strip.marker_x(Vector2.RIGHT) > strip.size.x / 2.0, "east is right of north")
	strip.heading = PI - 0.02
	expect(absf(strip.marker_x(Vector2.DOWN) - strip.size.x / 2.0) < 2.0, "south bearing wraps correctly")
	var drop: Supply = game.supply_drop
	drop.running = true
	drop.at = ground
	drop.age = Supply.LAND - 0.01
	ui.refresh()
	expect(not strip.supply.is_finite() and ui.night_pill.visible, "airborne crate has no white pin / interaction")
	tap_at(ui.night_pill, true)
	drop.age = Supply.LAND + 0.01
	ui.refresh()
	expect(strip.supply == ground and not ui.night_pill.visible and ui.context_button.visible, "landed crate shows white pin and replaces Start Night")
	expect(ui.night_pill.finger == -1, "replaced Start Night cancels held touch")
	tap_at(ui.night_pill, false)
	expect(game.phase == "day", "release from replaced Start Night does not start the night")
	tap_at(ui.context_button, true)
	tap_at(ui.context_button, false)
	expect(drop.opened and game.phase == "day", "interaction release claims crate but does not start the night")
	ui.refresh()
	expect(not strip.supply.is_finite() and ui.night_pill.visible and not ui.context_button.visible, "claim removes marker and restores Start Night")
	tap_at(ui.night_pill, true, 2)
	tap_at(ui.night_pill, false, 2)
	expect(game.phase == "night" and not ui.night_pill.visible, "new intentional touch starts night")
	game.hero_hp = game.hero_max_hp
	game.invincible = 0.0
	var zombie = game.spawn_enemy("zombie", ground + Vector2(1.0, 0.0))
	expect(not strip.own_attack.is_finite(), "spawn alone never creates an attack pin")
	game.enemy_hurt_hero(zombie, 0.0)
	expect(not strip.own_attack.is_finite(), "zero damage does not make a hero pin")
	game.enemy_hurt_hero(zombie, 5.0)
	expect(strip.own_attack == zombie.at, "actual hero hit indicates source")
	var building := CampState.HQ
	game.hurt_structure(building, 5.0)
	expect(strip.attacks.has(game.camp_structure_point(building)), "damaged HQ indicated")
	var sid: String = game.camp.fence_segment_at(Rules.CAMP_AT + Vector2(10, 0))
	zombie.strike_segment = sid
	game.strike_structure(zombie, CampState.FENCE, 5.0)
	expect(strip.attacks.size() == 2, "separate fence hit marks the impacted segment")
	preload("res://build/check-squad.gd").add_fighters(game)
	var soldier = game.squad.fighters[0]
	soldier.at = ground + Vector2(3, 6)
	game.squad.hurt(game, soldier, 5.0)
	expect(strip.attacks.has(soldier.at), "actual soldier damage also marks its bearing")
	var first: Vector2 = strip.attacks[0]
	ui.note_compass_attack(first + Vector2(0.2, 0.0))
	expect(strip.attacks.size() == 3, "close, repeated strikes group into one pin")
	for i in 10:
		ui.note_compass_attack(ground + Vector2(0.0, i * 3.6))
	expect(strip.attacks.size() == strip.MAX_ATTACKS, "storm of attacks cannot grow marker count")
	for i in strip.expires.size():
		strip.expires[i] = Time.get_ticks_msec() - 1
	strip.own_expires = Time.get_ticks_msec() - 1
	strip.update_markers(ground, Vector2.INF)
	expect(strip.attacks.is_empty() and not strip.own_attack.is_finite(), "red pins expire and release their slots")
	strip.mark_attack(ground, false)
	ui.reset_supply_hud()
	expect(strip.attacks.is_empty() and not strip.supply.is_finite(), "new run removes all marker state")
	game.queue_free()
	await process_frame

	var host_peer := make_peer(1)
	var guest_peer := make_peer(2)
	host_peer.other = guest_peer
	guest_peer.other = host_peer
	var guest = trial(guest_peer)
	var host = trial(host_peer)
	guest.place_hero(ground)
	guest.ui.refresh_touch(true, true)
	expect(not guest.ui.night_pill.visible, "guest cannot start night by touch")
	host.phase = "night"
	guest.phase = "night"
	var point := Rules.CAMP_AT
	var forged := {"e": "compass_attack", "night": guest.night, "points": PackedVector2Array([point])}
	guest.coop_world._on_event(7, forged)
	expect(guest.ui.compass.attacks.is_empty(), "forged non-host cosmetic packet ignored")
	host.note_camp_attack(point)
	host.coop_world._flush_compass_attacks()
	expect(guest.ui.compass.attacks.has(point), "host's actual attack hint mirrored to guest")
	guest.invincible = 0.0
	host.coop_world.send_hero_hit(2, 7.0, Vector2.ZERO, ground + Vector2(1.0, 0.0))
	expect(guest.ui.compass.own_attack == ground + Vector2(1.0, 0.0), "guest shown source for real host melee or acid hit")
	host_peer.other = null
	guest_peer.other = null
	host.queue_free()
	guest.queue_free()
	host_peer.queue_free()
	guest_peer.queue_free()
	await process_frame
	if not failed:
		print("PASS mobile compass: shared touch slot, cancellation/claim/start, bearings, damage and landed cargo, bounded expiry, host-only events.")
	quit(1 if failed else 0)
