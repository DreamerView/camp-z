extends SceneTree

const Hybrid = preload("res://scripts/net/hybrid_transport.gd")
const Wire = preload("res://scripts/net/relay_wire.gd")

class Room:
	extends Node
	const STATE := 1
	const WORLD := 8
	var me := 1
	var host := 1
	var players := {1: {}, 2: {}, 3: {}, 4: {}}
	var relay_ids := {"2": 2, "3": 3, "4": 4}
	var outgoing: Array = []
	var delivered: Array = []

	func in_room() -> bool: return true
	func is_host() -> bool: return host == me
	func wire_id_of(id: int) -> String: return str(id)
	func _send_relay(kind: int, data: PackedByteArray, to := "") -> bool:
		outgoing.append([kind, data, to])
		return true
	func _dispatch_game(kind: int, sender: int, data: PackedByteArray) -> void:
		delivered.append([kind, sender, data])

var errors := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	var c := Room.new()
	var transport := Hybrid.new(c)
	var state := PackedByteArray()
	state.resize(29)
	var world := PackedByteArray()
	world.resize(24)
	check(transport.send_fast(c.STATE, state, "") == false, "large old lobby stays on broadcast")
	for id in [2, 3, 4]:
		transport.enrolled(id, {"hybrid": 1, "rtc": false})
	check(transport.transport() == "RELAY" and transport.latency() < 0, "no false direct route or Worker RTT")
	check(transport.send_fast(c.STATE, state, ""), "new peers get sequenced state")
	check(c.outgoing.size() == 1 and c.outgoing[0][0] == Hybrid.FAST and c.outgoing[0][2] == "",
		"fallback keeps <=1 broadcast with several relay peers")
	c.outgoing.clear()
	check(transport.send_fast(c.STATE, state, "2"), "targeted fallback")
	if c.outgoing.size() == 1:
		check(c.outgoing[0][2] == "2", "targeted fallback is not broadcast")
	transport.receive(Hybrid.FAST, 2, Hybrid._fast_packet(c.STATE, 3, state).slice(1), true)
	transport.receive(Hybrid.FAST, 2, Hybrid._fast_packet(c.STATE, 2, state).slice(1), false)
	transport.receive(Hybrid.FAST, 2, Hybrid._fast_packet(c.STATE, 3, state).slice(1), false)
	transport.receive(Hybrid.FAST, 2, Hybrid._fast_packet(c.WORLD, 4, world).slice(1), true)
	check(c.delivered.size() == 1, "duplicates, stale frames and guest world rejected")
	transport.receive(Hybrid.FAST, 2, Hybrid._fast_packet(c.STATE, 4, state).slice(1), false)
	check(c.delivered.size() == 2, "new fallback frames reach same gameplay receiver")
	c.host = 2
	transport.role_changed()
	transport.receive(Hybrid.FAST, 2, Hybrid._fast_packet(c.WORLD, 5, world).slice(1), true)
	check(c.delivered.size() == 3, "new host world authorized")
	var now := Time.get_ticks_msec()
	if now > 14:
		var nonce := now - 10
		transport._sample(2).relay.sent = nonce
		var probe := Wire.number(1, Hybrid.PONG)
		probe.append_array(Wire.number(2, nonce))
		transport.receive(Hybrid.PROBE, 2, probe, false)
		check(transport.latency() >= 10 and transport.latency() < 700, "measured host RTT via same relay path")
	transport.forget(2)
	check(not transport.received.has(2) and transport.latency() < 0, "leaving cleans sequence and RTT")
	transport.reset()
	c.free()
	if errors == 0:
		print("PASS hybrid framing, fallback, compatibility, deduplication, host authority, game RTT")
	quit(0 if errors == 0 else 1)
