extends SceneTree

const Difficulty = preload("res://scripts/run_difficulty.gd")

class Peer:
	extends CoopClient
	var other: Peer
	func send_binary(kind: int, data: PackedByteArray, _target := "") -> void:
		if kind == EVENT and other != null:
			var event: Variant = bytes_to_var(data)
			if event is Dictionary:
				other.event_received.emit(me, event)
	func send_direct(id: int, kind: int, data: PackedByteArray) -> void:
		if other != null and id == other.me:
			send_binary(kind, data)

func _initialize() -> void:
	call_deferred("verify")

func make_peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name": "Хост", "hero": "engineer"}, 2: {"name": "Гость", "hero": "engineer"}}
	root.add_child(p)
	return p

func make_game(peer: Peer):
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.set_physics_process(false)
	game.join_coop(peer)
	return game

func verify() -> void:
	var host_peer := make_peer(1)
	var guest_peer := make_peer(2)
	host_peer.other = guest_peer
	guest_peer.other = host_peer
	var host = make_game(host_peer)
	var guest = make_game(guest_peer)
	host.settings.set_value("options", "difficulty", "hardcore")
	guest.settings.set_value("options", "difficulty", "easy")
	guest.start_game()
	host.start_game()
	if host.run_difficulty != "hardcore" or guest.run_difficulty != "hardcore":
		fail("Guest did not accept the host's chosen preset")
		return
	guest.coop_world._on_event(3, {"e": "seed", "seed": 0, "difficulty": "easy"})
	host.coop_world._on_event(2, {"e": "seed", "seed": 0, "difficulty": "easy"})
	if host.run_difficulty != "hardcore" or guest.run_difficulty != "hardcore":
		fail("A guest changed authoritative difficulty")
		return
	host.start_night()
	if host.phase != "night" or guest.phase != "night":
		fail("Synchronized night did not start")
		return
	var base: Dictionary = host.nights.context.values
	var expected := Difficulty.apply(base, "hardcore")
	for key in ["enemy_hp", "enemy_speed", "spawn_count", "spawn_interval", "attack_rate"]:
		if not is_equal_approx(float(host.night_mods[key]), float(expected[key])) \
			or not is_equal_approx(float(guest.night_mods[key]), float(expected[key])):
			fail("Host/guest did not apply preset exactly once for " + key)
			return
	if guest.settings.get_value("options", "difficulty") != "easy":
		fail("Guest's personal preference got overwritten")
		return
	var parts: Array = host.coop_world.build_handover_parts()
	if parts.is_empty() or parts[0].data.get("difficulty") != "hardcore":
		fail("Host handover dropped difficulty")
		return
	print("PASS difficulty co-op: real game starts, host authority, one modifier application, handover")
	quit()

func fail(message: String) -> void:
	push_error(message)
	quit(1)
