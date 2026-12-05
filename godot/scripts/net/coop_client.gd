## The co-op room connection (server: C:\rust\camp-z-server, protocol in its src/protocol.rs). One WebSocket:
## text frames are control messages as JSON (create, join, start ...), binary frames are the game itself, relayed
## by the server to the others with the sender's id in front.
##
## The server address: the page's ?server=... (web), else the project setting camp_z/coop/server.
class_name CoopClient
extends Node

signal room_changed            # entered a room, someone joined or left, a hero changed, the host changed
signal started                 # the host began the run
signal stopped
signal failed(text: String)    # could not connect, the room is gone, the server refused
signal player_joined(id: int)
signal player_left(id: int)
signal state_received(from: int, data: PackedByteArray)
signal event_received(from: int, event: Dictionary)

const VERSION := 1
const STATE := 1
const EVENT := 2
const TO_HOST := 3
const TO_PLAYER := 4
const PING_EVERY := 10.0
const CONNECT_TIME := 8.0
const DEFAULT_SERVER := "ws://127.0.0.1:8090/ws"

var socket := WebSocketPeer.new()
var hello := {}                # create or join, sent once the socket opens
var code := ""
var me := 0
var host := 0
var room_started := false
var room_size := 4
var players := {}              # id -> {id, name, hero}
var connecting := 0.0
var ping_in := PING_EVERY
var was_open := false

func _ready() -> void:
	set_process(false)

static func server_url() -> String:
	if OS.has_feature("web"):
		var from_page = JavaScriptBridge.eval("new URLSearchParams(location.search).get('server') || ''", true)
		if typeof(from_page) == TYPE_STRING and str(from_page).begins_with("ws"):
			return str(from_page)
	return str(ProjectSettings.get_setting("camp_z/coop/server", DEFAULT_SERVER))

## The room code in the page's address (?room=ABCDE), or "".
static func code_in_page() -> String:
	if not OS.has_feature("web"):
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--room="):
				return arg.substr(7).to_upper()
		return ""
	var from_page = JavaScriptBridge.eval("new URLSearchParams(location.search).get('room') || ''", true)
	return str(from_page).strip_edges().to_upper() if typeof(from_page) == TYPE_STRING else ""

## The link a friend opens to join this room.
func invite_link() -> String:
	var page := "https://dreamerview.github.io/camp-z/"
	if OS.has_feature("web"):
		var here = JavaScriptBridge.eval("location.origin + location.pathname", true)
		if typeof(here) == TYPE_STRING:
			page = str(here)
	var link := "%s?room=%s" % [page, code]
	var custom := server_url()
	if custom != str(ProjectSettings.get_setting("camp_z/coop/server", DEFAULT_SERVER)):
		link += "&server=" + custom.uri_encode()
	return link

func create(name: String, hero: String) -> void:
	open({"t": "create", "v": VERSION, "name": name, "hero": hero})

func join(room: String, name: String, hero: String) -> void:
	open({"t": "join", "v": VERSION, "room": room, "name": name, "hero": hero})

func open(message: Dictionary) -> void:
	leave()
	hello = message
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 1 << 20
	socket.outbound_buffer_size = 1 << 20
	var error := socket.connect_to_url(server_url())
	if error != OK:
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
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify({"t": "leave"}))
		socket.close(1000, "leave")
	reset()

func reset() -> void:
	code = ""
	me = 0
	host = 0
	room_started = false
	players.clear()
	set_process(socket.get_ready_state() != WebSocketPeer.STATE_CLOSED)

func start_run() -> void:
	control({"t": "start"})

func stop_run() -> void:
	control({"t": "stop"})

func set_hero(hero: String) -> void:
	control({"t": "hero", "hero": hero})

func control(message: Dictionary) -> void:
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and in_room():
		socket.send_text(JSON.stringify(message))

## This player's state to everyone else, several times a second (dropped for someone who is behind).
func send_state(data: PackedByteArray) -> void:
	send_binary(STATE, data)

## Something that happened, to everyone else (never dropped).
func send_event(event: Dictionary) -> void:
	send_binary(EVENT, var_to_bytes(event))

func send_binary(kind: int, data: PackedByteArray) -> void:
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN or not in_room():
		return
	var frame := PackedByteArray([kind])
	frame.append_array(data)
	socket.send(frame)

func _process(delta: float) -> void:
	socket.poll()
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_CONNECTING:
		connecting -= delta
		if connecting <= 0.0:
			socket.close()
			failed.emit("Сервер кооператива не отвечает")
			reset()
		return
	if state == WebSocketPeer.STATE_OPEN:
		if not was_open:
			was_open = true
			socket.send_text(JSON.stringify(hello))
		while socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			if socket.was_string_packet():
				on_text(packet.get_string_from_utf8())
			else:
				on_binary(packet)
		ping_in -= delta
		if ping_in <= 0.0 and in_room():
			ping_in = PING_EVERY
			socket.send_text("{\"t\":\"ping\"}")
		return
	if state == WebSocketPeer.STATE_CLOSED:
		set_process(false)
		if in_room() or not was_open:
			failed.emit("Связь с комнатой потеряна" if in_room() else "Сервер кооператива недоступен")
		reset()

func on_text(text: String) -> void:
	var message = JSON.parse_string(text)
	if typeof(message) != TYPE_DICTIONARY:
		return
	match str(message.get("t", "")):
		"room":
			code = str(message.code)
			me = int(message.you)
			host = int(message.host)
			room_started = bool(message.started)
			room_size = int(message.get("max", 4))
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
			room_changed.emit()
		"host":
			host = int(message.id)
			room_changed.emit()
		"hero":
			if players.has(int(message.id)):
				players[int(message.id)].hero = str(message.hero)
			room_changed.emit()
		"started":
			room_started = true
			started.emit()
		"stopped":
			room_started = false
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
	var data := packet.slice(2)
	if kind == STATE:
		state_received.emit(from, data)
	elif kind == EVENT or kind == TO_HOST or kind == TO_PLAYER:
		var event = bytes_to_var(data)      # bytes_to_var never builds objects: safe for data from other players
		if typeof(event) == TYPE_DICTIONARY:
			event_received.emit(from, event)

func player_name(id: int) -> String:
	return str(players[id].name) if players.has(id) else "Игрок %d" % id
