## The web build comes in two packs (tools/build_web.py): index.pck holds only the still start menu, so it shows
## as soon as the engine is up; content.pck holds the whole game and comes in while the player looks at the menu,
## then it is mounted over res://.
##
## On the web the page fetches it (tools/web_shell.html, campZStartContent): the browser streams it many times
## faster than HTTPRequest reads it on the web, keeps it in Cache Storage under its hash (a repeat visit reads it
## from there) and copies it into the engine's file system; here the state is polled and the file mounted.
## Desktop test of the split (build/probe-packs.py): the URL comes on the command line and HTTPRequest fetches it
## into user://. Desktop builds and the editor have everything in one pack: `pending` is false from the start.
class_name ContentPack
extends Node

signal mounted

## A file that lives only in content.pck: if it is already there, nothing has to be fetched.
const MARKER := "res://assets/animations/zombie_library.res"
const RETRY_DELAY := 3.0

var pending := false          # content.pck still has to be mounted
var url := ""
var size := 0                 # uncompressed bytes (the server may gzip the transfer)
var path := ""                # user://content-<rev>.pck (desktop test)
var page := false             # the page fetches it (web)
var page_loaded := 0
var request: HTTPRequest
var retry_in := 0.0
var failures := 0

func _ready() -> void:
	if ResourceLoader.exists(MARKER):
		return
	var spec := page_spec() if OS.has_feature("web") else command_line_spec()
	if spec.is_empty():
		return
	url = str(spec.get("url", ""))
	size = int(spec.get("size", 0))
	path = "user://content-%s.pck" % str(spec.get("rev", "0"))
	if url == "":
		return
	pending = true
	drop_old_packs()
	if OS.has_feature("web"):
		page = true
		path = ""
		JavaScriptBridge.eval("window.campZStartContent && window.campZStartContent()", true)
	elif FileAccess.file_exists(path) and FileAccess.open(path, FileAccess.READ).get_length() == size:
		mount.call_deferred()
	else:
		fetch()

func page_spec() -> Dictionary:
	var info = JavaScriptBridge.eval("window.campZContent ? JSON.stringify(window.campZContent) : ''", true)
	var spec = JSON.parse_string(info) if typeof(info) == TYPE_STRING and info != "" else null
	return spec if typeof(spec) == TYPE_DICTIONARY else {}

## Desktop test of the split web packs (build/probe-packs.py): godot --main-pack index.pck -- --content-url=...
func command_line_spec() -> Dictionary:
	var spec := {}
	for arg in OS.get_cmdline_user_args():
		for key in ["url", "size", "rev"]:
			var prefix := "--content-%s=" % key
			if arg.begins_with(prefix):
				spec[key] = arg.substr(prefix.length())
	return spec if spec.has("url") else {}

func fetch() -> void:
	if request != null:
		request.queue_free()
	request = HTTPRequest.new()
	request.accept_gzip = false        # the browser has already unpacked a gzip transfer: do not unpack twice
	request.download_chunk_size = 1 << 20
	# the body comes back in memory and is written here: on the web HTTPRequest's download_file never shows up
	add_child(request)
	request.request_completed.connect(on_completed)
	if request.request(url) != OK:
		on_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())

func on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and (size <= 0 or body.size() == size):
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(body)
			file.close()
			mount()
			return
		push_warning("content.pck could not be written to %s (error %d)" % [path, FileAccess.get_open_error()])
	failures += 1
	push_warning("content.pck download failed (result %d, HTTP %d, %d of %d bytes), retrying" % [result, code, body.size(), size])
	retry_in = RETRY_DELAY * mini(failures, 5)

func mount() -> void:
	if not ProjectSettings.load_resource_pack(path):
		if page:
			push_warning("content.pck from the page could not be mounted: " + path)
			return
		push_warning("content.pck could not be mounted, downloading again")
		DirAccess.remove_absolute(path)
		failures += 1
		retry_in = RETRY_DELAY
		return
	pending = false
	if request != null:
		request.queue_free()
		request = null
	mounted.emit()

func _process(delta: float) -> void:
	if page and pending and path == "":
		var state = JSON.parse_string(str(JavaScriptBridge.eval("JSON.stringify(window.campZContentState || {})", true)))
		if typeof(state) == TYPE_DICTIONARY:
			page_loaded = int(state.get("loaded", 0))
			if str(state.get("path", "")) != "":
				path = str(state.path)
				mount()
		return
	if retry_in > 0.0:
		retry_in -= delta
		if retry_in <= 0.0:
			fetch()

## Share of content.pck that is in, 0..1 (1 when nothing has to be fetched).
func progress() -> float:
	if not pending:
		return 1.0
	if page and size > 0:
		return clampf(float(page_loaded) / size, 0.0, 0.99)
	if request == null or size <= 0:
		return 0.0
	return clampf(float(request.get_downloaded_bytes()) / size, 0.0, 0.99)

func drop_old_packs() -> void:
	for file in DirAccess.get_files_at("user://"):
		if file.begins_with("content-") and file.ends_with(".pck"):
			if "user://" + file != path:
				DirAccess.remove_absolute("user://" + file)
