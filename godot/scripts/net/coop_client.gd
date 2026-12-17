## CAMP-Z room state over Universal Relay. Legacy JSON endpoints remain available.
class_name CoopClient
extends Node

signal room_changed            # entered a room, someone joined or left, a hero changed, the host changed
signal started                 # the host began the run
signal stopped
signal rooms_listed(rooms: Array, next_cursor: String)
signal failed(text: String)    # could not connect, the room is gone, the server refused
signal player_joined(id: int)
signal player_left(id: int)
signal state_received(from: int, data: PackedByteArray)
signal event_received(from: int, event: Dictionary)
signal chat_received(from: int, text: String)
signal world_received(from: int, data: PackedByteArray)   # host->guests binary world snapshot (kind WORLD)
signal host_request(from: int, data: PackedByteArray)     # guest->host request payload (kind TO_HOST), host only
signal host_changed(id: int)                              # the relay moved host rights to this player (migration)
signal leaving                                          # leave() is about to run (the host sends its handover dump first)
signal profile_received(id: int)                        # a player's profile (name, hero, token) was applied

const VERSION := 3
const STATE := 1
const EVENT := 2
const TO_HOST := 3
const TO_PLAYER := 4
const WORLD := 8
const PING_EVERY := 10.0
const CONNECT_TIME := 8.0
const DEFAULT_SERVER := "wss://universal-relay.temirkhan-onyx.workers.dev/ws"
const Wire = preload("res://scripts/net/relay_wire.gd")
const Rules = preload("res://scripts/rules.gd")
const WorldSeason = preload("res://scripts/world_season.gd")
const Hybrid = preload("res://scripts/net/hybrid_transport.gd")
const PROFILE := 5
const STOP := 6
const START_AGAIN := 7
const PACKETS_PER_FRAME := 128
const ROOM_CAPACITY := 8
const CODE_LENGTH := 6
const ROOM_PAGE_SIZE := 12

var socket := WebSocketPeer.new()
var hybrid := Hybrid.new(self)
var lan_only := false           # mode selected by the menu for the next connection
var lan_active := false         # transport of the currently opened socket
var lan_start_pending := false
var lan_join_deadline := 0
var lan_join_sync_peers := {}
var chat_last_ms := {}
var hello := {}                # create or join, sent once the socket opens
var code := ""
var room_id := ""
var me := 0
var host := 0
var room_started := false
var room_season := -1           # host match choice; -1 until the current host chooses
var room_size := ROOM_CAPACITY
var players := {}              # id -> {id, name, hero}
var connecting := 0.0
var ping_in := PING_EVERY
var was_open := false
var legacy := false
var relay_me := ""
var relay_ids := {}
var relay_next_id := 1
var rtt_ms := -1                 # last relay Ping/Pong round trip; -1 means no matched sample
var last_pong_ms := -1
var ping_sent_ms := -1
var player_tokens := {}          # int id -> device resume token from their profile
var resume_token := ""           # this device's token (preset by tests before joining)
var auto_rejoin := true          # rejoin the same room after an unexpected drop (not after leave())
var intentionally_left := false
var rejoin_in := 0.0
var rejoin_left := 0
var resume_target := {}          # {mode: code|public, target, name, hero} of the current room

func _ready() -> void:
	set_process(false)

func _exit_tree() -> void:
	hybrid.reset()

func active_transport() -> String:
	return "LAN" if lan_active or (not in_room() and lan_only) else hybrid.transport()

func lan_ready() -> bool:
	return lan_active and hybrid.lan_ready()

func supports_lan_join_sync(id: int) -> bool:
	return lan_active and lan_join_sync_peers.has(id)

func peer_network(id: int) -> Vector2i:
	if not in_room() or not players.has(id) or id == me or (not is_host() and id != host):
		return Vector2i(Hybrid.Route.UNKNOWN, -1)
	return Vector2i(Hybrid.Route.RELAY, -1) if legacy else hybrid.peer_network(id)

func game_latency_ms() -> int:
	return hybrid.latency() if not legacy else -1

func game_latency_status() -> String:
	if not in_room() or legacy:
		# Keep disconnect/retry UI; never use the Worker-only number for this badge.
		return relay_quality()
	if lan_active and room_started and not is_host() and not lan_ready():
		return "stale"
	return hybrid.latency_status()

static func server_url() -> String:
	if OS.has_feature("web"):
		var from_page = JavaScriptBridge.eval("new URLSearchParams(location.search).get('server') || ''", true)
		if typeof(from_page) == TYPE_STRING and str(from_page).begins_with("ws"):
			return str(from_page)
	return str(ProjectSettings.get_setting("camp_z/coop/server", DEFAULT_SERVER))

static func lan_server_url() -> String:
	var base := server_url().trim_suffix("/")
	if base.ends_with("/lan/ws"):
		return base
	return base.trim_suffix("/ws") + "/lan/ws"

## The room code in the page's address (?room=ABCDE), or "".
static func code_in_page() -> String:
	if not OS.has_feature("web"):
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--room="):
				return arg.substr(7)
		return ""
	var from_page = JavaScriptBridge.eval("new URLSearchParams(location.search).get('room') || ''", true)
	return str(from_page).strip_edges() if typeof(from_page) == TYPE_STRING else ""

static func uses_legacy() -> bool:
	if OS.has_feature("web"):
		var protocol = JavaScriptBridge.eval("new URLSearchParams(location.search).get('protocol') || ''", true)
		if protocol == "legacy" or protocol == "relay":
			return protocol == "legacy"
		if server_url() != str(ProjectSettings.get_setting("camp_z/coop/server", DEFAULT_SERVER)):
			return server_url() != DEFAULT_SERVER
	return ProjectSettings.get_setting("camp_z/coop/protocol", "relay") == "legacy"

static func clean_code(room: String) -> String:
	var value := room.strip_edges()
	if uses_legacy():
		return value.to_upper() if value.length() == 5 else ""
	if is_numeric_code(value):
		return value
	return value.to_lower() if is_room_id(value) else ""

static func is_numeric_code(value: String) -> bool:
	if value.length() != CODE_LENGTH:
		return false
	for index in value.length():
		var digit := value.unicode_at(index)
		if digit < 48 or digit > 57:
			return false
	return true

static func is_room_id(value: String) -> bool:
	return value.length() == 32 and value.is_valid_hex_number(false)

static func public_room_in_page() -> String:
	if not OS.has_feature("web"):
		return ""
	var value = JavaScriptBridge.eval("new URLSearchParams(location.search).get('public_room') || ''", true)
	return str(value) if value is String and is_room_id(value) else ""

## The link a friend opens to join this room.
func invite_link() -> String:
	if lan_active:
		return ""
	var page := "https://dreamerview.github.io/camp-z/"
	if OS.has_feature("web"):
		var here = JavaScriptBridge.eval("location.origin + location.pathname", true)
		if typeof(here) == TYPE_STRING:
			page = str(here)
	var link := "%s?public_room=%s" % [page, room_id] if code.is_empty() else "%s?room=%s" % [page, code]
	var custom := server_url()
	if custom != str(ProjectSettings.get_setting("camp_z/coop/server", DEFAULT_SERVER)):
		link += "&server=" + custom.uri_encode()
		link += "&protocol=legacy" if legacy else "&protocol=relay"
	return link

func create(name: String, hero: String, private_room := true, preferred_code := "") -> void:
	var request := {"t": "create", "v": VERSION, "name": name, "hero": hero}
	if lan_only or not uses_legacy():
		request.merge({"private": private_room and not lan_only, "preferred_code": preferred_code if not lan_only else ""})
	open(request)

func list_public(after := "") -> void:
	open({"t": "list", "after": after})

func join_public(public_id: String, hero: String, display_name := "") -> void:
	open({"t": "join_public", "room": public_id, "name": display_name, "hero": hero})

func join(room: String, name: String, hero: String) -> void:
	open({"t": "join", "v": VERSION, "room": room, "name": name, "hero": hero})

func open(message: Dictionary, reset_budget := true) -> void:
	leave()
	intentionally_left = false
	if reset_budget:
		rejoin_left = 5
	hello = message
	lan_active = lan_only
	legacy = not lan_active and uses_legacy()
	hybrid.lan = lan_active
	if not legacy:
		hybrid.check_browser()
	if lan_active and not hybrid.supported:
		reset()
		failed.emit("Локальная сеть требует браузер с WebRTC.")
		return
	ping_in = PING_EVERY
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 1 << 20
	socket.outbound_buffer_size = 1 << 20
	var error := socket.connect_to_url(lan_server_url() if lan_active else server_url())
	if error != OK:
		reset()
		failed.emit("Не удалось подключиться к серверу")
		return
	connecting = CONNECT_TIME
	was_open = false
	set_process(true)

func in_room() -> bool:
	return me != 0

func is_host() -> bool:
	return me != 0 and me == host

func leave() -> void:
	if in_room():
		leaving.emit()   # a leaving host broadcasts its world dump before the leave frame goes out
	intentionally_left = true
	rejoin_in = 0.0
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		if legacy:
			socket.send_text(JSON.stringify({"t": "leave"}))
		elif in_room():
			socket.send(Wire.frame(Wire.LEAVE))
	if socket.get_ready_state() < WebSocketPeer.STATE_CLOSING:
		socket.close(1000, "leave")
	reset()

func reset() -> void:
	hybrid.reset()
	lan_start_pending = false
	lan_join_deadline = 0
	lan_join_sync_peers.clear()
	rtt_ms = -1
	last_pong_ms = -1
	ping_sent_ms = -1
	chat_last_ms.clear()
	hello = {}
	code = ""
	room_id = ""
	me = 0
	host = 0
	room_started = false
	room_season = -1
	players.clear()
	player_tokens.clear()
	relay_me = ""
	relay_ids.clear()
	relay_next_id = 1
	set_process(socket.get_ready_state() != WebSocketPeer.STATE_CLOSED)

func select_room_season(index: int) -> void:
	if not is_host() or room_started or legacy:
		return
	room_season = WorldSeason.valid(index)
	send_profile()

func start_run() -> void:
	# The host owns the simulation and may start before any peer connects.
	# Guests still confirm their direct channel in the menu and on START.
	if is_host() and room_season < 0:
		select_room_season(WorldSeason.SUMMER)
	control({"t": "start"})

func stop_run() -> void:
	control({"t": "stop"})

func set_hero(hero: String) -> void:
	if not Rules.heroes().has(hero):
		return
	hello["hero"] = hero
	if not resume_target.is_empty():
		resume_target["hero"] = hero
	control({"t": "hero", "hero": hero})

func set_display_name(display_name: String) -> void:
	if not resume_target.is_empty():
		resume_target["name"] = display_name
	if not in_room() or legacy or hello.is_empty():
		return
	hello["name"] = display_name
	apply_profile(me, hello)
	send_profile()

func control(message: Dictionary) -> void:
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and in_room():
		if legacy:
			socket.send_text(JSON.stringify(message))
			return
		match str(message.t):
			"start":
				if is_host() and not room_started:
					socket.send(Wire.frame(Wire.START))
				elif is_host():
					send_binary(START_AGAIN, PackedByteArray())
					on_control({"t": "started"})
			"stop":
				if is_host():
					send_binary(STOP, PackedByteArray())
					on_control({"t": "stopped"})
			"hero":
				hello.hero = message.hero
				apply_profile(me, hello)
				send_profile()

## This player's state to everyone else, several times a second (dropped for someone who is behind).
func send_state(data: PackedByteArray) -> void:
	send_binary(STATE, data)

## Something that happened, to everyone else (never dropped).
func send_event(event: Dictionary) -> void:
	send_binary(EVENT, var_to_bytes(event))

## An already-encoded event payload (world snapshots of the camp ride this, encoded once).
func send_event_bytes(data: PackedByteArray) -> void:
	send_binary(EVENT, data)

## The relay wire id of one of our int player ids ("" when unknown).
func wire_id_of(int_id: int) -> String:
	for wire_id in relay_ids:
		if relay_ids[wire_id] == int_id:
			return str(wire_id)
	return ""

## A guest's request to the host, straight to the host's connection only.
func send_to_host(data: PackedByteArray) -> void:
	var target := wire_id_of(host)
	if (legacy and host != 0) or not target.is_empty():
		send_binary(TO_HOST, data, target)

## A host's world snapshot to every other player.
func send_world(data: PackedByteArray) -> void:
	send_binary(WORLD, data)

## A payload to one player (hero hits, purchase replies).
func send_direct(int_id: int, kind: int, data: PackedByteArray) -> void:
	var target := wire_id_of(int_id)
	if legacy or not target.is_empty():
		send_binary(kind, data, target)

func send_binary(kind: int, data: PackedByteArray, target := "") -> void:
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN or not in_room():
		return
	if lan_active and kind in [STATE, EVENT, TO_HOST, TO_PLAYER, WORLD]:
		hybrid.send_lan(kind, data, target)
		return
	if not legacy and kind in [STATE, WORLD] and hybrid.send_fast(kind, data, target):
		return
	_send_relay(kind, data, target)

## Explicit primary room socket path; used for signaling, reliable actions and fallback.
func _send_relay(kind: int, data: PackedByteArray, target := "") -> bool:
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN or not in_room():
		return false
	if lan_active and kind not in [PROFILE, STOP, START_AGAIN, Hybrid.SIGNAL]:
		return false
	var frame := PackedByteArray([kind])
	frame.append_array(data)
	if legacy:
		return socket.send(frame) == OK
	var body := Wire.number(1, Wire.OTHERS if target.is_empty() else Wire.DIRECT)
	if not target.is_empty():
		body.append_array(Wire.string(2, target))
	body.append_array(Wire.blob(4, frame))
	return socket.send(Wire.frame(Wire.RELAY, body)) == OK

func _process(delta: float) -> void:
	if rejoin_in > 0.0:
		rejoin_in -= delta
		if rejoin_in <= 0.0:
			_rejoin()
		return
	socket.poll()
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not was_open:
		was_open = true
		if legacy:
			socket.send_text(JSON.stringify(hello))
		else:
			socket.send(Wire.frame(Wire.HELLO))
	for index in mini(socket.get_available_packet_count(), PACKETS_PER_FRAME):
		var packet := socket.get_packet()
		if legacy:
			if socket.was_string_packet():
				on_text(packet.get_string_from_utf8())
			else:
				on_binary(packet)
		elif not socket.was_string_packet():
			on_relay(packet)
	if state == WebSocketPeer.STATE_CLOSED:
		if socket.get_available_packet_count() > 0:
			return
		var notify := in_room() or not hello.is_empty()
		var error := "Связь с комнатой потеряна" if in_room() else "Сервер кооператива недоступен"
		var should_rejoin := auto_rejoin and not intentionally_left and not resume_target.is_empty() and rejoin_left > 0
		reset()
		if should_rejoin:
			rejoin_left -= 1
			rejoin_in = 1.5
			set_process(true)
			return
		if notify:
			failed.emit(error)
	elif not in_room() and not hello.is_empty():
		connecting -= delta
		if connecting <= 0.0:
			leave()
			failed.emit("Сервер кооператива не отвечает")
	elif state == WebSocketPeer.STATE_OPEN:
		if not legacy:
			hybrid.poll()
		if lan_active:
			if lan_ready():
				lan_join_deadline = 0
				if lan_start_pending:
					on_control({"t": "started"})
			elif lan_join_deadline > 0 and Time.get_ticks_msec() >= lan_join_deadline:
				leave()
				failed.emit("Не удалось установить локальное соединение. Проверьте Wi-Fi, VPN и изоляцию устройств.")
				return
		ping_in -= delta
		if ping_in <= 0.0:
			ping_in = PING_EVERY
			if legacy:
				socket.send_text('{"t":"ping"}')
			else:
				ping_sent_ms = Time.get_ticks_msec()
				var nonce := PackedByteArray()
				nonce.resize(8)
				nonce.encode_u64(0, ping_sent_ms)
				socket.send(Wire.frame(Wire.PING, Wire.blob(1, nonce)))

## Quality describes the player's relay connection, not host FPS or host-to-guest latency.
func relay_quality(now := Time.get_ticks_msec()) -> String:
	if not in_room():
		if intentionally_left or resume_target.is_empty():
			return "hidden"
		return "retrying" if rejoin_in > 0.0 or not hello.is_empty() else "lost"
	if legacy:
		return "connected"
	if (last_pong_ms >= 0 and now - last_pong_ms >= int(PING_EVERY * 1000.0) + 4000) 			or (last_pong_ms < 0 and ping_sent_ms >= 0 and now - ping_sent_ms >= 4000):
		return "stale"
	if rtt_ms < 0:
		return "waiting"
	if rtt_ms <= 100:
		return "good"
	return "fair" if rtt_ms <= 200 else "poor"

func accept_pong(nonce: PackedByteArray, now := Time.get_ticks_msec()) -> void:
	if not in_room() or nonce.size() != 8 or ping_sent_ms < 0 or now < ping_sent_ms:
		return
	if nonce.decode_u64(0) != ping_sent_ms:
		return
	rtt_ms = now - ping_sent_ms
	last_pong_ms = now
	ping_sent_ms = -1

## Back into the same room after an unexpected drop (the host recognizes the device token and restores the kit).
func _rejoin() -> void:
	var target: Dictionary = resume_target
	lan_only = bool(target.get("lan", false))
	if str(target.get("mode", "")) == "public":
		open({"t": "join_public", "room": str(target.target), "name": str(target.get("name", "")), "hero": str(target.get("hero", ""))}, false)
	else:
		open({"t": "join", "v": VERSION, "room": str(target.target), "name": str(target.get("name", "")), "hero": str(target.get("hero", ""))}, false)

## This device's reconnect token, persisted in the profile file (tests preset resume_token instead).
func ensure_token() -> String:
	if resume_token != "":
		return resume_token
	var cfg := ConfigFile.new()
	if cfg.load("user://camp_z.cfg") == OK:
		resume_token = str(cfg.get_value("coop", "resume_token", ""))
	if resume_token == "":
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		resume_token = "%08x%08x" % [rng.randi(), rng.randi()]
		cfg.set_value("coop", "resume_token", resume_token)
		cfg.save("user://camp_z.cfg")
	return resume_token

func token_of(id: int) -> String:
	return str(player_tokens.get(id, ""))

func on_text(text: String) -> void:
	var message = JSON.parse_string(text)
	if typeof(message) != TYPE_DICTIONARY:
		return
	on_control(message)

func on_control(message: Dictionary) -> void:
	match str(message.get("t", "")):
		"room":
			code = str(message.code)
			me = int(message.you)
			host = int(message.host)
			room_started = bool(message.started)
			room_season = WorldSeason.SUMMER if legacy else -1
			room_size = int(message.get("max", 4))
			ping_in = 0.0   # measure the new room on the next socket tick, then use the usual cadence
			players.clear()
			for p in message.players:
				players[int(p.id)] = {"id": int(p.id), "name": str(p.name), "hero": str(p.hero)}
			room_changed.emit()
			if room_started:
				started.emit()
		"joined":
			var p: Dictionary = message.player
			players[int(p.id)] = {"id": int(p.id), "name": str(p.name), "hero": str(p.hero)}
			player_joined.emit(int(p.id))
			room_changed.emit()
		"left":
			player_left.emit(int(message.id))      # before erasing: listeners still read the name
			players.erase(int(message.id))
			chat_last_ms.erase(int(message.id))
			lan_join_sync_peers.erase(int(message.id))
			hybrid.forget(int(message.id))
			room_changed.emit()
		"host":
			host = int(message.id)
			room_changed.emit()
		"hero":
			if players.has(int(message.id)):
				players[int(message.id)].hero = str(message.hero)
			room_changed.emit()
		"started":
			if lan_active and not is_host() and not lan_ready():
				lan_start_pending = true
				return
			lan_start_pending = false
			if not room_started:
				room_started = true
				started.emit()
		"stopped":
			lan_start_pending = false
			room_started = false
			room_season = WorldSeason.SUMMER if legacy else -1
			stopped.emit()
		"error":
			failed.emit(str(message.get("text", "Ошибка сервера")))
			if not in_room():
				socket.close()

func on_binary(packet: PackedByteArray) -> void:
	if packet.size() < 2:
		return
	var kind := packet[0]
	var from := packet[1]
	on_game_payload(kind, from, packet.slice(2))

func on_game_payload(kind: int, from: int, data: PackedByteArray) -> void:
	if kind == STATE:
		state_received.emit(from, data)
	elif kind == EVENT or kind == TO_HOST or kind == TO_PLAYER:
		var event = bytes_to_var(data)      # bytes_to_var never builds objects: safe for data from other players
		if typeof(event) == TYPE_DICTIONARY:
			if event.get("t") == "room_chat":
				if kind == EVENT and data.size() <= 768:
					_receive_chat(from, event.get("text"))
			else:
				event_received.emit(from, event)

static func clean_chat(value: Variant) -> String:
	if not value is String or value.length() > 160:
		return ""
	var result := ""
	for i in value.length():
		var c: int = value.unicode_at(i)
		if c < 32 or (c >= 127 and c <= 159) or (c >= 8232 and c <= 8238) or (c >= 8294 and c <= 8297):
			result += " "
		else:
			result += value[i]
	return result.strip_edges()

func _receive_chat(from: int, value: Variant) -> bool:
	if not in_room() or not players.has(from):
		return false
	var text := clean_chat(value)
	var now := Time.get_ticks_msec()
	if text.is_empty() or now - int(chat_last_ms.get(from, -800)) < 800:
		return false
	chat_last_ms[from] = now
	chat_received.emit(from, text)
	return true

func send_chat(value: String) -> bool:
	var text := clean_chat(value)
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN or not _receive_chat(me, text):
		return false
	send_event({"t": "room_chat", "text": text})
	return true

func player_name(id: int) -> String:
	return str(players[id].name) if players.has(id) else "Игрок %d" % id

func on_relay(packet: PackedByteArray) -> void:
	var envelope := Wire.parse(packet)
	if envelope.get(1) != Wire.VERSION:
		leave()
		failed.emit("Несовместимая версия ретранслятора")
		return
	for field: int in envelope:
		if field == 1:
			continue
		var body := Wire.parse(Wire.bytes(envelope, field), 2 if field == Wire.JOINED else (1 if field == Wire.ROOM_LIST else 0))
		match field:
			Wire.WELCOME:
				relay_me = Wire.text(body, 1)
				send_room_request()
			Wire.ROOM_LIST:
				var rooms := []
				for item: PackedByteArray in body.get(1, []):
					var info := Wire.parse(item)
					if Wire.text(info, 2) == "CAMP-Z":
						rooms.append({"id": Wire.text(info, 1), "players": int(info.get(3, 0)),
							"limit": int(info.get(4, ROOM_CAPACITY)), "active": int(info.get(6, 0)) != 0})
				var cursor := Wire.text(body, 2)
				leave()
				rooms_listed.emit(rooms, cursor)
			Wire.CREATED, Wire.JOINED:
				enter_relay_room(field, body)
			Wire.PLAYER_JOINED:
				var wire_id := Wire.text(body, 1)
				var id := add_relay_id(wire_id)
				on_control({"t": "joined", "player": empty_profile(id)})
				send_profile(wire_id)
			Wire.PLAYER_LEFT:
				var wire_id := Wire.text(body, 1)
				if relay_ids.has(wire_id):
					on_control({"t": "left", "id": relay_ids[wire_id]})
					relay_ids.erase(wire_id)
			Wire.CLOSED:
				if in_room():
					leave()
					failed.emit("Хозяин закрыл комнату")
			Wire.RELAY:
				receive_relay_payload(body)
			Wire.START:
				on_control({"t": "started"})
			Wire.HOST_CHANGED:
				host = add_relay_id(Wire.text(body, 1))
				hybrid.role_changed()
				if is_host() and room_started:
					send_profile()
				host_changed.emit(host)
				room_changed.emit()
			Wire.PONG:
				accept_pong(Wire.bytes(body, 1))
			Wire.ERROR:
				var reason := Wire.text(body, 1)
				on_control({"t": "error", "text": relay_error(reason)})
				if not in_room():
					reset()

func send_room_request() -> void:
	match str(hello.get("t", "")):
		"create":
			var body := Wire.string(1, "CAMP-Z")
			body.append_array(Wire.number(2, int(bool(hello.get("private", true)))))
			body.append_array(Wire.number(3, ROOM_CAPACITY))
			if not str(hello.preferred_code).is_empty():
				body.append_array(Wire.string(4, hello.preferred_code))
			socket.send(Wire.frame(Wire.CREATE, body))
		"join":
			socket.send(Wire.frame(Wire.JOIN, Wire.string(2, hello.room)))
		"join_public":
			socket.send(Wire.frame(Wire.JOIN, Wire.string(1, hello.room)))
		"list":
			var body := Wire.string(1, hello.after)
			body.append_array(Wire.number(2, ROOM_PAGE_SIZE))
			socket.send(Wire.frame(Wire.LIST, body))

func enter_relay_room(field: int, body: Dictionary) -> void:
	var info := Wire.parse(Wire.bytes(body, 1))
	var roster: Array = body.get(2, []) if field == Wire.JOINED else [relay_me.to_utf8_buffer()]
	var profiles := []
	var enrolled := {}
	for item: PackedByteArray in roster:
		var wire_id := item.get_string_from_utf8()
		if is_room_id(wire_id) and not enrolled.has(wire_id):
			enrolled[wire_id] = true
			profiles.append(empty_profile(add_relay_id(wire_id)))
	var host_wire := Wire.text(info, 5)
	if is_room_id(host_wire) and not enrolled.has(host_wire):
		enrolled[host_wire] = true
		profiles.append(empty_profile(add_relay_id(host_wire)))
	var self_id := add_relay_id(relay_me)
	if not enrolled.has(relay_me):
		profiles.append(empty_profile(self_id))
	for profile: Dictionary in profiles:
		if profile.id == self_id:
			profile.merge(profile_data(hello, self_id), true)
	room_id = Wire.text(info, 1)
	var invite := Wire.text(body, 2) if field == Wire.CREATED else (str(hello.room) if hello.t == "join" else "")
	var preferred := str(hello.get("preferred_code", ""))
	if field == Wire.CREATED and not preferred.is_empty() and invite != preferred:
		leave()
		failed.emit("Ретранслятор не поддерживает выбор цифрового кода.")
		return
	on_control({"t": "room", "code": invite, "you": self_id,
		"host": add_relay_id(Wire.text(info, 5)), "started": false,
		"max": int(info.get(4, ROOM_CAPACITY)), "players": profiles})
	if lan_active and not is_host():
		lan_join_deadline = Time.get_ticks_msec() + 21000
	resume_target = {"mode": "code" if invite != "" else "public", "lan": lan_active,
		"target": invite if invite != "" else room_id,
		"name": str(hello.get("name", "")), "hero": str(hello.get("hero", ""))}
	rejoin_left = 5
	send_profile()
	if int(info.get(6, 0)) != 0:
		on_control({"t": "started"})

func add_relay_id(wire_id: String) -> int:
	if not relay_ids.has(wire_id):
		relay_ids[wire_id] = relay_next_id
		relay_next_id += 1
	return int(relay_ids[wire_id])

func spawn_slot() -> int:
	return me - 1 if legacy else maxi(0, players.keys().find(me))

func empty_profile(id: int) -> Dictionary:
	return {"id": id, "name": "Игрок %d" % id, "hero": ""}

func profile_data(profile: Dictionary, id: int) -> Dictionary:
	var display_name := str(profile.get("name", "")).strip_edges().left(32)
	var hero := str(profile.get("hero", ""))
	return {"name": display_name if not display_name.is_empty() else "Игрок %d" % id,
		"hero": hero if Rules.heroes().has(hero) else ""}

func apply_profile(id: int, profile: Dictionary) -> void:
	if players.has(id):
		if not is_host() and id == host:
			# An older compatible host has no season field; its room uses the default.
			var value: Variant = profile.get("room_season", WorldSeason.SUMMER)
			if room_season < 0 or not room_started:
				room_season = -1 if value is int and value == -1 else WorldSeason.valid(value if value is int else WorldSeason.SUMMER)
		players[id].merge(profile_data(profile, id), true)
		room_changed.emit()

func send_profile(target := "") -> void:
	if hello.is_empty() or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var profile := {"v": VERSION, "tok": ensure_token(), "name": str(hello.name).left(32),
		"hero": hello.hero, "hybrid": Hybrid.CAPABILITY, "rtc": hybrid.supported, "lan_join_sync": lan_active}
	if is_host():
		profile["room_season"] = room_season
	send_binary(PROFILE, var_to_bytes(profile), target)

func receive_relay_payload(body: Dictionary) -> void:
	var sender := Wire.text(body, 3)
	var payload := Wire.bytes(body, 4)
	if not in_room() or not is_room_id(sender) or sender == relay_me or payload.is_empty():
		return
	var kind := payload[0]
	if lan_active and kind not in [PROFILE, STOP, START_AGAIN, Hybrid.SIGNAL]:
		return
	var from: int = relay_ids.get(sender, 0)
	if not players.has(from):
		# The relay authenticates this sender. Recover a missing roster entry only from a hello/state.
		if kind not in [PROFILE, STATE] or players.size() >= room_size:
			return
		from = add_relay_id(sender)
		on_control({"t": "joined", "player": empty_profile(from)})
	var data := payload.slice(1)
	if hybrid.receive(kind, from, data, false):
		return
	if kind == PROFILE and payload.size() <= 512:
		var profile = bytes_to_var(data)
		if profile is Dictionary:
			if int(profile.get("v", 0)) != VERSION:
				leave()
				failed.emit("Несовместимая версия игры у игрока %s" % player_name(from))
				return
			player_tokens[from] = str(profile.get("tok", ""))
			if lan_active and profile.get("lan_join_sync", false) == true:
				lan_join_sync_peers[from] = true
			hybrid.enrolled(from, profile)
			apply_profile(from, profile)
			profile_received.emit(from)
	elif kind == STOP or kind == START_AGAIN:
		if from == host:
			on_control({"t": "stopped" if kind == STOP else "started"})
	else:
		_dispatch_game(kind, from, data)

func _dispatch_game(kind: int, from: int, data: PackedByteArray) -> void:
	if kind == TO_HOST:
		host_request.emit(from, data)
	elif kind == WORLD:
		if from == host:
			world_received.emit(from, data)
	else:
		on_game_payload(kind, from, data)

static func relay_error(reason: String) -> String:
	match reason:
		"room_unavailable": return "Комната не найдена или код неверный"
		"room_full": return "Комната заполнена"
		"invite_code_taken": return "Код занят. Подбери другой."
		"invalid_invite_code": return "Код должен состоять из шести цифр."
		"room_active": return "Хозяин уже начал забег"
		_: return "Ошибка ретранслятора (%s)" % reason