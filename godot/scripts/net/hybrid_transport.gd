## Only replaceable frames use the unordered DataChannel. Everything that must
## arrive once and in order (start, purchases, damage, repair, chat, migration)
## remains on the existing Worker connection. No parallel game/protocol stack.
extends RefCounted

const Wire = preload("res://scripts/net/relay_wire.gd")
const SIGNAL := 9
const FAST := 10
const PROBE := 11
const LAN_APP := 12
const LAN_LABEL := "camp-z-lan"
const OFFER := 1
const ANSWER := 2
const ICE := 3
const PING := 1
const PONG := 2
const DATA_NAME := "camp-z-live"
const DATA_LIMIT := 12 * 1024
const BUFFER_LIMIT := 32 * 1024
const FRAME_LIMIT := 65536
const CONNECT_MS := 8500
const PROBE_EVERY_MS := 700
const PROBE_STALE_MS := 2500
const RETRY_MS := 6000
const MAX_ICE := 48
const MAX_SDP := 16384
const RX_PER_TICK := 32
const CAPABILITY := 1
# Compact STATE tail uses these stable values. RTT is always game peer-to-peer,
# measured across whichever path is currently selected, never the Worker-only ping.
enum Route { UNKNOWN, LAN, WEBRTC, RELAY }

class Link:
	var pc: WebRTCPeerConnection
	var channel: WebRTCDataChannel
	var gen := 0
	var deadline := 0
	var remote_set := false
	var local_set := false
	var local_ice: Array[Array] = []
	var remote_ice: Array[Array] = []
	var ice_count := 0
	var local_ice_count := 0

var own: WeakRef
var supported := false
var lan := false
var caps := {}      # room peer -> can negotiate RTC (all entries understand new frames)
var links := {}
var retry := {}
var last_offer := {}
var samples := {}   # star links only: distinct clocks and matched nonces per route
var received := {}
var sequence := 0
var generation := 0
var next_probe := 0

func _init(client: Node) -> void:
	own = weakref(client)

func check_browser() -> void:
	supported = false
	if OS.has_feature("web"):
		# Use a string result: the JavaScript bridge may expose booleans as
		# integers in some exports. At this point the page has initialized.
		var mode = JavaScriptBridge.eval(
			"(typeof globalThis.RTCPeerConnection === 'function' && new URLSearchParams(globalThis.location.search).get('p2p') !== '0') ? 'rtc' : 'relay'", true)
		supported = mode is String and mode == "rtc"

func reset() -> void:
	for id: int in links.keys():
		_close(id)
	caps.clear()
	retry.clear()
	last_offer.clear()
	samples.clear()
	received.clear()
	next_probe = 0
	# Keep counters monotonic for the lifetime of this client, even across rooms.

func forget(id: int) -> void:
	_close(id)
	caps.erase(id)
	retry.erase(id)
	last_offer.erase(id)
	last_offer.erase(-id)
	samples.erase(id)
	received.erase(id)

func role_changed() -> void:
	for id: int in links.keys():
		_close(id)
	retry.clear()
	samples.clear()
	next_probe = 0

func enrolled(id: int, profile: Dictionary) -> void:
	if profile.get("hybrid", 0) == CAPABILITY:
		caps[id] = profile.get("rtc", false) == true
	else:
		forget(id)

func _star(id: int) -> bool:
	var c = own.get_ref()
	return c != null and c.in_room() and id != c.me and c.players.has(id) and (c.is_host() or id == c.host)

func _peers() -> Array:
	var c = own.get_ref()
	if c == null or not c.in_room():
		return []
	if not c.is_host():
		return [c.host] if c.players.has(c.host) and c.host != c.me else []
	var ids: Array = c.players.keys()
	ids.erase(c.me)
	return ids

func _sample(id: int) -> Dictionary:
	if not samples.has(id):
		samples[id] = {"p2p": {"at": -1, "rtt": -1, "sent": -1},
			"relay": {"at": -1, "rtt": -1, "sent": -1}}
	return samples[id]

func _active(id: int, now: int) -> bool:
	var link: Link = links.get(id)
	if link == null or link.channel == null or link.channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return false
	var at: int = _sample(id).p2p.at
	return at >= 0 and now - at < PROBE_STALE_MS

func peer_network(id: int, now := Time.get_ticks_msec()) -> Vector2i:
	if not _star(id):
		return Vector2i(Route.UNKNOWN, -1)
	var direct := _active(id, now)
	if lan and not direct:
		return Vector2i(Route.UNKNOWN, -1)
	var route := Route.LAN if lan else (Route.WEBRTC if direct else Route.RELAY)
	var routes: Dictionary = samples.get(id, {})
	var sample: Dictionary = routes.get("p2p" if direct else "relay", {})
	var at := int(sample.get("at", -1))
	return Vector2i(route, int(sample.rtt) if at >= 0 and now - at < PROBE_STALE_MS else -1)

func transport() -> String:
	var now := Time.get_ticks_msec()
	if lan:
		return "LAN"
	var active := 0
	var ids := _peers()
	for id: int in ids:
		active += int(_active(id, now))
	if active == 0:
		return "RELAY"
	return "P2P" if active == ids.size() else "MIXED"

func latency() -> int:
	var now := Time.get_ticks_msec()
	var worst := -1
	for id: int in _peers():
		var routes := _sample(id)
		var sample: Dictionary = routes.p2p if lan or _active(id, now) else routes.relay
		if sample.at >= 0 and now - int(sample.at) < PROBE_STALE_MS and (not lan or _active(id, now)):
			worst = maxi(worst, int(sample.rtt))
	return worst

func latency_status() -> String:
	var ids := _peers()
	var worst := latency()
	if worst >= 0:
		return "good" if worst <= 100 else ("fair" if worst <= 200 else "poor")
	var now := Time.get_ticks_msec()
	for id: int in ids:
		var routes := _sample(id)
		var sample: Dictionary = routes.p2p if lan else routes.relay
		if sample.at >= 0 and now - int(sample.at) >= PROBE_STALE_MS:
			return "stale"
	return "waiting" if not ids.is_empty() else "connected"

func send_fast(kind: int, data: PackedByteArray, target: String) -> bool:
	var c = own.get_ref()
	if c == null or data.size() + 20 > FRAME_LIMIT:
		return false
	var ids: Array = c.players.keys()
	ids.erase(c.me)
	if not target.is_empty():
		var id: int = c.relay_ids.get(target, 0)
		if not ids.has(id):
			return true
		ids = [id]
	if ids.is_empty():
		return true
	var now := Time.get_ticks_msec()
	var old := 0
	for id: int in ids:
		old += int(not caps.has(id))
	# Old clients do not understand sequenced frames. A large legacy group is
	# served by one ordinary broadcast, not a burst of per-recipient frames.
	if old > 2:
		return false
	sequence += 1
	var packet := _fast_packet(kind, sequence, data)
	var through_relay: Array[int] = []
	for id: int in ids:
		if not caps.has(id):
			c._send_relay(kind, data, c.wire_id_of(id))
		elif not _active(id, now) or packet.size() > DATA_LIMIT or not _put(id, packet):
			through_relay.append(id)
	if through_relay.size() > 2 and target.is_empty():
		# The relay may deliver a second copy to a direct peer. Same sequence
		# means last-newest wins; it never applies a duplicate or old snapshot.
		c._send_relay(FAST, packet.slice(1))
	else:
		for id: int in through_relay:
			c._send_relay(FAST, packet.slice(1), c.wire_id_of(id))
	return true

static func _fast_packet(kind: int, seq: int, data: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([FAST])
	out.append_array(Wire.number(1, kind))
	out.append_array(Wire.number(2, seq))
	out.append_array(Wire.blob(3, data))
	return out

func receive(kind: int, id: int, body: PackedByteArray, direct: bool) -> bool:
	if kind not in [SIGNAL, FAST, PROBE, LAN_APP]:
		return false
	var c = own.get_ref()
	if c == null or not c.players.has(id) or body.size() >= FRAME_LIMIT:
		return true
	if kind == SIGNAL:
		if not direct and body.size() <= MAX_SDP + 64:
			_signal_received(id, Wire.parse(body))
	elif kind == LAN_APP and direct and lan and _active(id, Time.get_ticks_msec()):
		_lan_received(id, body)
	elif kind == FAST and not lan and caps.has(id):
		var fields := Wire.parse(body)
		var subtype = fields.get(1, 0)
		var seq = fields.get(2, 0)
		if not subtype is int or not seq is int or seq <= 0:
			return true
		if subtype != c.STATE and (subtype != c.WORLD or id != c.host):
			return true
		var data := Wire.bytes(fields, 3)
		if (subtype == c.STATE and (data.size() < 27 or data.size() > 32)) or (subtype == c.WORLD and data.size() < 24):
			return true
		if not received.has(id):
			received[id] = {}
		var seen: Dictionary = received[id]
		if seq <= int(seen.get(subtype, 0)):
			return true
		seen[subtype] = seq
		c._dispatch_game(subtype, id, data)
	elif kind == PROBE and (direct or not lan) and caps.has(id) and _star(id) and body.size() <= 16:
		var fields := Wire.parse(body)
		var op = fields.get(1, 0)
		var nonce = fields.get(2, 0)
		if not nonce is int or nonce <= 0:
			return true
		var now := Time.get_ticks_msec()
		var routes := _sample(id)
		var sample: Dictionary = routes.p2p if direct else routes.relay
		if op == PING:
			if now - int(sample.get("echo", -250)) >= 250:
				sample.echo = now
				_send_probe(id, PONG, nonce, direct)
		elif op == PONG and int(sample.sent) == nonce and now >= nonce and now - nonce < PROBE_STALE_MS:
			sample.at = now
			sample.rtt = now - nonce
			sample.sent = -1
	return true

func _put(id: int, packet: PackedByteArray) -> bool:
	var link: Link = links.get(id)
	if link == null or link.channel == null or link.channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return false
	if link.channel.get_buffered_amount() > BUFFER_LIMIT:
		return false
	if link.channel.put_packet(packet) == OK:
		return true
	_close(id, Time.get_ticks_msec())
	return false

func _send_probe(id: int, op: int, nonce: int, direct: bool) -> bool:
	var body := Wire.number(1, op)
	body.append_array(Wire.number(2, nonce))
	if direct:
		var packet := PackedByteArray([PROBE])
		packet.append_array(body)
		return _put(id, packet)
	var c = own.get_ref()
	var target: String = c.wire_id_of(id) if c != null else ""
	return not target.is_empty() and c._send_relay(PROBE, body, target)

func poll() -> void:
	var c = own.get_ref()
	if c == null or not c.in_room():
		return
	var now := Time.get_ticks_msec()
	for id: int in links.keys():
		var link: Link = links.get(id)
		if link == null:
			continue
		if not _star(id) or link.pc.poll() != OK:
			_close(id, now)
			continue
		var state := link.pc.get_connection_state()
		var channel_state := link.channel.get_ready_state()
		if state in [WebRTCPeerConnection.STATE_FAILED, WebRTCPeerConnection.STATE_DISCONNECTED, WebRTCPeerConnection.STATE_CLOSED] \
				or channel_state >= WebRTCDataChannel.STATE_CLOSING:
			_close(id, now)
			continue
		for i in mini(link.channel.get_available_packet_count(), RX_PER_TICK):
			var data := link.channel.get_packet()
			if data.size() >= 2 and data.size() <= DATA_LIMIT and data[0] in [FAST, PROBE, LAN_APP]:
				receive(data[0], id, data.slice(1), true)
		var at: int = _sample(id).p2p.at
		if (at >= 0 and now - at >= PROBE_STALE_MS) or (at < 0 and now >= link.deadline):
			_close(id, now)
	for id: int in _peers():
		if c.is_host() and supported and caps.get(id, false) and not links.has(id) and now >= int(retry.get(id, 0)):
			generation += 1
			var link := _make(id, generation, now)
			if link != null and link.pc.create_offer() != OK:
				_close(id, now)
	if now < next_probe:
		return
	next_probe = now + PROBE_EVERY_MS
	for id: int in _peers():
		if not caps.has(id):
			continue
		var samples_for_id := _sample(id)
		if _send_probe(id, PING, now, true):
			samples_for_id.p2p.sent = now
		if not lan and not _active(id, now) and _send_probe(id, PING, now, false):
			samples_for_id.relay.sent = now

func _close(id: int, now := -1) -> void:
	var link: Link = links.get(id)
	links.erase(id)
	if link != null:
		link.channel.close()
		link.pc.close()
	if samples.has(id):
		samples[id].p2p = {"at": -1, "rtt": -1, "sent": -1}
	if now >= 0:
		retry[id] = now + RETRY_MS
		next_probe = 0

func _make(id: int, gen: int, now: int) -> Link:
	var pc := WebRTCPeerConnection.new()
	var ice := [] if lan else [{"urls": ["stun:stun.cloudflare.com:3478"]}]
	if pc.initialize({"iceServers": ice}) != OK:
		retry[id] = now + RETRY_MS
		return null
	var options := {"id": 0, "negotiated": true, "ordered": lan}
	if not lan:
		options["maxRetransmits"] = 0
	var channel := pc.create_data_channel(LAN_LABEL if lan else DATA_NAME, options)
	if channel == null:
		pc.close()
		retry[id] = now + RETRY_MS
		return null
	channel.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
	var link := Link.new()
	link.pc = pc
	link.channel = channel
	link.gen = gen
	link.deadline = now + CONNECT_MS
	links[id] = link
	pc.session_description_created.connect(_description.bind(id, gen))
	pc.ice_candidate_created.connect(_candidate.bind(id, gen))
	return link

func _send_signal(id: int, op: int, gen: int, detail: String, mid := "", index := 0) -> bool:
	var c = own.get_ref()
	if c == null or not _star(id):
		return false
	var body := Wire.number(1, op)
	body.append_array(Wire.number(2, gen))
	body.append_array(Wire.string(3, detail))
	if op == ICE:
		body.append_array(Wire.string(4, mid))
		body.append_array(Wire.number(5, index))
	var target: String = c.wire_id_of(id)
	return not target.is_empty() and c._send_relay(SIGNAL, body, target)

func _description(type: String, sdp: String, id: int, gen: int) -> void:
	var link: Link = links.get(id)
	if link == null or link.gen != gen or type not in ["offer", "answer"]:
		return
	if sdp.length() > MAX_SDP or link.pc.set_local_description(type, sdp) != OK \
			or not _send_signal(id, OFFER if type == "offer" else ANSWER, gen, _lan_sdp(sdp) if lan else sdp):
		_close(id, Time.get_ticks_msec())
		return
	link.local_set = true
	for entry: Array in link.local_ice:
		_send_signal(id, ICE, gen, entry[2], entry[0], entry[1])
	link.local_ice.clear()

func _candidate(mid: String, index: int, value: String, id: int, gen: int) -> void:
	var link: Link = links.get(id)
	if link == null or link.gen != gen or mid.length() > 32 or index < 0 or index > 4 or value.length() > 2048:
		return
	if link.local_ice_count >= MAX_ICE or (lan and not local_ice_candidate(value)):
		return
	link.local_ice_count += 1
	if link.local_set:
		_send_signal(id, ICE, gen, value, mid, index)
	else:
		link.local_ice.append([mid, index, value])

func _signal_received(id: int, fields: Dictionary) -> void:
	if not supported or not caps.get(id, false) or not _star(id):
		return
	var c = own.get_ref()
	var now := Time.get_ticks_msec()
	var op = fields.get(1, 0)
	var gen = fields.get(2, 0)
	var detail := Wire.text(fields, 3)
	if not op is int or not gen is int or gen <= 0:
		return
	var link: Link = links.get(id)
	if op == OFFER:
		if c.is_host() or gen <= int(last_offer.get(id, 0)) or detail.is_empty() or detail.length() > MAX_SDP \
				or now < int(last_offer.get(-id, 0)):
			return
		last_offer[id] = gen
		last_offer[-id] = now + RETRY_MS
		_close(id)
		link = _make(id, gen, now)
		if link == null:
			return
	if link == null or gen != link.gen:
		return
	if op == ICE:
		var index = fields.get(5, 0)
		var mid := Wire.text(fields, 4)
		if not index is int or index < 0 or index > 4 or mid.length() > 32 or detail.length() > 2048 or link.ice_count >= MAX_ICE:
			return
		if lan and not local_ice_candidate(detail):
			return
		link.ice_count += 1
		if link.remote_set:
			link.pc.add_ice_candidate(mid, index, detail)
		else:
			link.remote_ice.append([mid, index, detail])
	elif (op == OFFER or (op == ANSWER and c.is_host())) and not link.remote_set:
		if detail.is_empty() or detail.length() > MAX_SDP or link.pc.set_remote_description("offer" if op == OFFER else "answer", _lan_sdp(detail) if lan else detail) != OK:
			_close(id, now)
			return
		link.remote_set = true
		for entry: Array in link.remote_ice:
			link.pc.add_ice_candidate(entry[0], entry[1], entry[2])
		link.remote_ice.clear()


## The address group on the signaling server is only a discovery hint. Only
## host ICE candidates with a local/private or link-local address (or browser
## mDNS name) may negotiate. No STUN/TURN or inline ICE candidates in LAN mode.
static func local_ice_candidate(candidate: String) -> bool:
	if "\r" in candidate or "\n" in candidate:
		return false
	var chunks := candidate.split(" ", false)
	if chunks.size() < 8 or not chunks[0].begins_with("candidate:") or chunks[6] != "typ" or chunks[7] != "host":
		return false
	var address := chunks[4].to_lower()
	if address.ends_with(".local"):
		return address.length() > 6 and address.length() <= 253
	if not address.is_valid_ip_address():
		return false
	if ":" in address:
		if address == "::1":
			return true
		var segment := address.get_slice(":", 0).hex_to_int()
		return (segment & 0xfe00) == 0xfc00 or (segment & 0xffc0) == 0xfe80
	var octets := address.split(".")
	if octets.size() != 4:
		return false
	var first := int(octets[0])
	var second := int(octets[1])
	return first in [10, 127] or (first == 192 and second == 168) \
		or (first == 172 and second >= 16 and second <= 31) or (first == 169 and second == 254)

static func _lan_sdp(sdp: String) -> String:
	var lines := PackedStringArray()
	for line in sdp.split("\n"):
		var field := line.strip_edges().to_lower()
		if not field.begins_with("a=candidate:") and field != "a=end-of-candidates":
			lines.append(line)
	return "\n".join(lines)

func lan_ready() -> bool:
	if not lan:
		return false
	var ids := _peers()
	if ids.is_empty():
		return false
	var now := Time.get_ticks_msec()
	for id: int in ids:
		if not _active(id, now):
			return false
	return true

# Dedicated reliable/ordered channel in LAN mode. No gameplay fallback to WSS.
# The host is the only forwarding node; it sets the origin for forwarded frames.
func send_lan(kind: int, data: PackedByteArray, target := "") -> void:
	var c = own.get_ref()
	if c == null or not lan or not c.room_started or data.size() > DATA_LIMIT - 96:
		return
	if kind not in [c.STATE, c.EVENT, c.TO_HOST, c.TO_PLAYER, c.WORLD]:
		return
	if not c.is_host():
		if kind != c.WORLD:
			_lan_put(c.host, _lan_frame(kind, data, target))
		return
	var frame := _lan_frame(kind, data)
	for id: int in _peers():
		if target.is_empty() or c.wire_id_of(id) == target:
			_lan_put(id, frame)

static func _lan_frame(kind: int, data: PackedByteArray, target := "", origin := "") -> PackedByteArray:
	var out := PackedByteArray([LAN_APP])
	out.append_array(Wire.number(1, kind))
	out.append_array(Wire.blob(2, data))
	if not target.is_empty():
		out.append_array(Wire.string(3, target))
	if not origin.is_empty():
		out.append_array(Wire.string(4, origin))
	return out

func _lan_put(id: int, content: PackedByteArray) -> void:
	if _active(id, Time.get_ticks_msec()):
		_put(id, content)

func _lan_received(id: int, body: PackedByteArray) -> void:
	var c = own.get_ref()
	if c == null or not c.room_started:
		return
	var fields := Wire.parse(body)
	var kind = fields.get(1, 0)
	var bytes := Wire.bytes(fields, 2)
	if kind not in [c.STATE, c.EVENT, c.TO_HOST, c.TO_PLAYER, c.WORLD]:
		return
	var target := Wire.text(fields, 3)
	var origin := Wire.text(fields, 4)
	if c.is_host():
		if kind == c.WORLD or not origin.is_empty():
			return
		if not target.is_empty() and (not c.is_room_id(target) or not c.relay_ids.has(target)):
			return
		if kind == c.TO_HOST:
			if target == c.relay_me:
				c._dispatch_game(kind, id, bytes)
			return
		if target.is_empty() or target == c.relay_me:
			c._dispatch_game(kind, id, bytes)
		if target != c.relay_me:
			var forward := _lan_frame(kind, bytes, "", c.wire_id_of(id))
			for peer: int in _peers():
				if peer != id and (target.is_empty() or c.wire_id_of(peer) == target):
					_lan_put(peer, forward)
	elif id == c.host and target.is_empty() and kind != c.TO_HOST:
		var sender: int = id if origin.is_empty() else int(c.relay_ids.get(origin, 0))
		if sender == c.me or not c.players.has(sender) or (kind == c.WORLD and sender != c.host):
			return
		c._dispatch_game(kind, sender, bytes)
