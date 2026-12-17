extends SceneTree

class Peer:
	extends CoopClient
	var other: Peer
	func send_binary(kind: int, data: PackedByteArray, _target := "") -> void:
		if kind == EVENT and is_instance_valid(other):
			var event: Variant = bytes_to_var(data)
			if event is Dictionary:
				other.event_received.emit(me, event)
	func send_direct(id: int, kind: int, data: PackedByteArray) -> void:
		if is_instance_valid(other) and id == other.me:
			send_binary(kind, data)

func _initialize() -> void:
	verify.call_deferred()

func make_peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name":"Host", "hero":"engineer"},2: {"name":"Guest", "hero":"engineer"}}
	root.add_child(p)
	return p

func make_game(peer: Peer):
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.join_coop(peer)
	game.start_game()
	game.tutorial = null
	game.set_physics_process(false)
	game.sound_on = false
	return game

func verify() -> void:
	var host_peer := make_peer(1)
	var guest_peer := make_peer(2)
	host_peer.other = guest_peer
	guest_peer.other = host_peer
	var guest = make_game(guest_peer)
	var host = make_game(host_peer)
	host.night = 10
	host.start_night()
	if not guest.coop_is_guest() or guest.night != 10 or guest.tactical_siege != host.tactical_siege or guest.tactical_siege.size() != 4:
		fail("Guest did not receive the authoritative opening.")
		return
	var guest_before: float = guest.phase_time
	guest.step_phase(20.0)
	if not guest.enemies.is_empty() or guest.phase_time != guest_before:
		fail("Guest spawned or advanced the phase instead of mirroring.")
		return
	var rejected: Array = guest.tactical_siege.duplicate()
	guest.coop_world._on_event(3, {"e":"night_begin", "state":host.nights.state(),"siege":[-2,"a","b",0]})
	if guest.tactical_siege != rejected:
		fail("A different guest changed the host plan.")
		return
	for i in 250:
		host.tick(0.05)
		guest.tick(0.05)
	var parts: Array = host.coop_world.build_handover_parts()
	if (parts[0].data.phase.siege as Array)[3] != 5:
		fail("Handover lost completed opening orders.")
		return
	host.coop_world._on_player_joined(2)
	if (guest.tactical_siege as Array)[3] != 5 or guest.night != 10:
		fail("Late join replayed the already completed opening.")
		return
	print("PASS tactical siege co-op: real host/guest scenes, authority, late-join orders and handover metadata")
	quit()

func fail(message: String) -> void:
	printerr("FAIL tactical siege co-op: " + message)
	quit(1)
