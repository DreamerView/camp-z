## Local station. The playlist and Vorbis streams are sidecars, never part of a startup PCK.
extends Node

signal changed

const RADIO_BUS := &"CampRadio"
const MUSIC_BUS := &"Music"
const HISTORY_PATH := "user://campz_radio.cfg"
const MANIFEST_LIMIT := 128 * 1024
const TRACK_LIMIT := 16 * 1024 * 1024

var enabled := false
var allowed := false
var suspended := false
var on_air := false
var loading := false
var status_text := ""
var current_title := ""
var tracks: Dictionary = {}
var heard: Dictionary = {}
var failed: Dictionary = {}
var last_id := ""
var rng := RandomNumberGenerator.new()
var history := ConfigFile.new()
var player: AudioStreamPlayer
var transport: HTTPRequest
var pending := ""
var base := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	rng.randomize()
	history.load(HISTORY_PATH)
	last_id = str(history.get_value("shuffle", "last", ""))
	var saved: Variant = history.get_value("shuffle", "heard", {})
	if saved is Dictionary:
		heard = saved
	player = AudioStreamPlayer.new()
	player.bus = MUSIC_BUS
	player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(player)
	player.finished.connect(_finished)
	if OS.has_feature("web"):
		base = str(JavaScriptBridge.eval("new URL('radio/', document.baseURI).href", true))
		transport = HTTPRequest.new()
		# Fetch already decoded Content-Encoding. Do not inflate the browser's body a second time.
		transport.accept_gzip = false
		transport.timeout = 20.0
		transport.max_redirects = 0
		add_child(transport)
		transport.request_completed.connect(_received)
	else:
		var editor_dir := ProjectSettings.globalize_path("res://build/radio")
		base = editor_dir if OS.has_feature("editor") else OS.get_executable_path().get_base_dir().path_join("radio")

## Presentation ducking affects this source only, not the shared Music bus or stored volume.
func set_health_duck_db(value: float) -> void:
	if is_instance_valid(player):
		player.volume_db = value

func toggle() -> void:
	enabled = not enabled
	failed.clear()
	status_text = ""
	if enabled:
		# Refresh the manifest when manually re-enabled, so a station can get new tracks.
		tracks.clear()
	else:
		_cancel()
		on_air = false
	_update()

func set_allowed(value: bool) -> void:
	if allowed == value:
		return
	allowed = value
	if not allowed:
		_cancel()
		on_air = false
	_update()

func set_suspended(value: bool) -> void:
	if suspended == value:
		return
	suspended = value
	_update()

func _update() -> void:
	var running := enabled and allowed
	if player.stream != null:
		player.stream_paused = not running or suspended
		on_air = running
	elif not loading and running and not suspended:
		if tracks.is_empty():
			_fetch("manifest.json", MANIFEST_LIMIT)
		else:
			_next_track()
	changed.emit()

func _cancel() -> void:
	if pending != "" and transport != null:
		transport.cancel_request()
	pending = ""
	loading = false

func _fetch(file: String, limit: int) -> void:
	pending = file
	loading = true
	if transport != null:
		transport.body_size_limit = limit
		if transport.request(base + file) != OK:
			_received(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
		return
	# Defer even local loading so HUD callbacks can return before reading the file.
	_read_local.call_deferred(file, limit)

func _read_local(file: String, limit: int) -> void:
	if pending != file:
		return
	var input := FileAccess.open(base.path_join(file), FileAccess.READ)
	if input == null or input.get_length() > limit:
		_received(HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED, 0, PackedStringArray(), PackedByteArray())
		return
	_received(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), input.get_buffer(input.get_length()))

func _received(result: int, code: int, _headers: PackedStringArray, data: PackedByteArray) -> void:
	var file := pending
	pending = ""
	loading = false
	if file.is_empty() or not enabled or not allowed:
		return
	var ok := result == HTTPRequest.RESULT_SUCCESS and code == 200 and not data.is_empty()
	if file == "manifest.json":
		if ok:
			_read_manifest(data)
		if tracks.is_empty():
			_unavailable("Нет доступных треков")
		elif not suspended:
			_next_track()
		changed.emit()
		return
	var id := _id_for_file(file)
	if id.is_empty():
		_unavailable("Трек недоступен")
		return
	var stream: AudioStreamOggVorbis
	if ok and data.size() >= 4 and data.slice(0, 4).get_string_from_ascii() == "OggS":
		stream = AudioStreamOggVorbis.load_from_buffer(data)
	if stream == null or stream.get_length() <= 0.0:
		failed[id] = true
		_next_track.call_deferred()
		return
	stream.loop = false
	player.bus = _radio_bus()
	player.stream = stream
	player.play()
	player.stream_paused = suspended
	on_air = true
	current_title = str(tracks[id].title)
	heard[id] = true
	last_id = id
	history.set_value("shuffle", "heard", heard)
	history.set_value("shuffle", "last", last_id)
	history.save(HISTORY_PATH)
	changed.emit()

## The original signal stays stereo. Quiet short reflections suggest a speaker in a
## shelter, not a repeating echo. Only this station goes through the effects;
## sending it to Music preserves the existing music volume and mute settings.
## Create it only once the first Ogg is actually ready to play.
func _radio_bus() -> StringName:
	if AudioServer.get_bus_index(RADIO_BUS) != -1:
		return RADIO_BUS
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, RADIO_BUS)
	AudioServer.set_bus_send(bus, MUSIC_BUS if AudioServer.get_bus_index(MUSIC_BUS) >= 0 else &"Master")
	var tone := AudioEffectEQ10.new()
	# Reduce the deepest bass and top-end sheen; leave voice and melody intact.
	tone.set_band_gain_db(0, -6.0)  # 31 Hz
	tone.set_band_gain_db(1, -4.0)  # 62 Hz
	tone.set_band_gain_db(2, -2.0)  # 125 Hz
	tone.set_band_gain_db(8, -2.0)  # 8 kHz
	tone.set_band_gain_db(9, -4.0)  # 16 kHz
	AudioServer.add_bus_effect(bus, tone)
	var room := AudioEffectDelay.new()
	room.dry = 0.88
	room.tap1_delay_ms = 17.0
	room.tap1_level_db = -24.0
	room.tap1_pan = -0.55
	room.tap2_delay_ms = 26.0
	room.tap2_level_db = -26.0
	room.tap2_pan = 0.55
	room.feedback_active = false
	AudioServer.add_bus_effect(bus, room)
	return RADIO_BUS


func _read_manifest(data: PackedByteArray) -> void:
	var info: Variant = JSON.parse_string(data.get_string_from_utf8())
	if not info is Dictionary or not info.get("tracks") is Array:
		return
	var hex := RegEx.create_from_string("^[a-f0-9]{64}$")
	var files := {}
	for entry in info.tracks:
		if not entry is Dictionary:
			continue
		var id := str(entry.get("id", ""))
		var file := str(entry.get("file", ""))
		if not hex.search(id) or not file.ends_with(".ogg") or not hex.search(file.get_basename()):
			continue
		if files.has(file):
			continue
		files[file] = true
		tracks[id] = {"file": file, "title": str(entry.get("title", "Радио")).left(120)}
	for id in heard.keys():
		if not tracks.has(id):
			heard.erase(id)

## Uniform selection from the remaining tracks, without repeats within or at the boundary of a round.
func _pick() -> String:
	var rest: Array = []
	for id in tracks:
		if not heard.has(id):
			rest.append(id)
	if rest.is_empty():
		heard.clear()
		rest = tracks.keys()
	for id in failed:
		rest.erase(id)
	if rest.size() > 1:
		rest.erase(last_id)
	return "" if rest.is_empty() else str(rest[rng.randi_range(0, rest.size() - 1)])

func _id_for_file(file: String) -> String:
	for id in tracks:
		if tracks[id].file == file:
			return id
	return ""

func _next_track() -> void:
	if not enabled or not allowed or suspended or loading:
		return
	if tracks.is_empty():
		_fetch("manifest.json", MANIFEST_LIMIT)
		return
	var id := _pick()
	if id.is_empty():
		_unavailable("Треки недоступны")
		return
	_fetch(tracks[id].file, TRACK_LIMIT)
	changed.emit()

func _finished() -> void:
	player.stream = null
	current_title = ""
	_next_track()

func _unavailable(reason: String) -> void:
	enabled = false
	on_air = false
	status_text = reason
	changed.emit()
