extends SceneTree
const Hybrid = preload("res://scripts/net/hybrid_transport.gd")

class Room:
	extends Node
	const STATE := 1
	const EVENT := 2
	const TO_HOST := 3
	const TO_PLAYER := 4
	const WORLD := 8
	var me := 1
	var host := 1
	var room_started := true
	var players := {1: {}, 2: {}, 3: {}}
	var relay_me := "host"
	var relay_ids := {"host": 1, "guest": 2, "third": 3}
	var events: Array = []
	func in_room() -> bool: return true
	func is_host() -> bool: return me == host
	func wire_id_of(id: int) -> String: return str(relay_ids.find_key(id))
	func is_room_id(id: String) -> bool: return relay_ids.has(id)
	func _dispatch_game(kind: int, from: int, bytes: PackedByteArray) -> void:
		events.append([kind, from, bytes])

var failures := 0
func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	for address in ["192.168.1.2", "10.23.44.1", "172.31.255.1", "fe80::4", "fd23::1", "bbca12f3.local"]:
		expect(Hybrid.local_ice_candidate("candidate:f 1 udp 5 %s 1200 typ host" % address), "private ICE " + address)
	for address in ["8.8.8.8", "172.32.0.1", "2001:4860::8888", "fe40::2", "bad.com"]:
		expect(not Hybrid.local_ice_candidate("candidate:f 1 udp 5 %s 1200 typ host" % address), "reject non-LAN " + address)
	for kind in ["relay", "srflx", "prflx"]:
		expect(not Hybrid.local_ice_candidate("candidate:f 1 udp 5 192.168.1.2 1200 typ " + kind), "reject " + kind)
	expect(not "a=candidate" in Hybrid._lan_sdp("v=0\r\na=candidate:blocked\r\na=end-of-candidates\r\n"),
		"inline ICE stripped from SDP")
	var room := Room.new()
	var lane := Hybrid.new(room)
	lane.lan = true
	var bytes := PackedByteArray([42])
	lane.receive(Hybrid.LAN_APP, 2, Hybrid._lan_frame(room.TO_HOST, bytes, "host").slice(1), false)
	expect(room.events.is_empty(), "a LAN action cannot be injected from Relay")
	lane._lan_received(2, Hybrid._lan_frame(room.TO_HOST, bytes, "host").slice(1))
	expect(room.events.size() == 1 and room.events[0][1] == 2, "legitimate request reaches host")
	lane._lan_received(2, Hybrid._lan_frame(room.EVENT, bytes, "", "third").slice(1))
	lane._lan_received(2, Hybrid._lan_frame(room.WORLD, bytes).slice(1))
	expect(room.events.size() == 1, "host rejects guest world and guest spoofing an origin")
	room.me = 3
	room.relay_me = "third"
	lane._lan_received(2, Hybrid._lan_frame(room.EVENT, bytes).slice(1))
	expect(room.events.size() == 1, "guest does not accept gameplay from another guest socket")
	lane._lan_received(1, Hybrid._lan_frame(room.EVENT, bytes, "", "guest").slice(1))
	expect(room.events.size() == 2 and room.events[1][1] == 2, "trusted host forwarding preserves identity")
	expect(not lane.lan_ready() and lane.latency() == -1, "Relay without a lane does not count as LAN")
	room.free()
	if failures == 0:
		print("PASS LAN offer hygiene, host-route authority and no Relay gameplay")
	quit(0 if failures == 0 else 1)
