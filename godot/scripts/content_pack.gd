## The web build comes in three packs (tools/build_web.py): index.pck holds the still start menu, so it shows as
## soon as the engine is up; menu.pck holds what the live 3D menu shows (the first camp, the heroes, the pistol,
## the forest), content.pck the rest of a run. Both come in, in that order, while the player looks at the menu,
## and each is mounted over res:// as soon as it is in (`pack_mounted`).
##
## On the web the page fetches them (tools/web_shell.html, campZStartContent): the browser streams them many times
## faster than HTTPRequest reads them on the web, keeps them in Cache Storage under their hash (a repeat visit
## reads them from there) and copies each into the engine's file system; here the state is polled and the files
## mounted. Desktop test of the split (build/probe-packs.py): the packs come on the command line
## (--pack=name|url|size|rev) and HTTPRequest fetches them into user://. Desktop builds and the editor have
## everything in one pack: every pack counts as mounted from the start.
class_name ContentPack
extends Node

signal pack_mounted(name: String)

## A file that lives only in that pack: if it is already there, the pack does not have to be fetched.
const MARKERS := {
	"menu": "res://assets/animations/mixamo_library.res",
	"content": "res://assets/animations/zombie_library.res",
	"story": "res://assets/music/story.ogg",
}
## Fetched last and not waited for: the hero intros (frames, voice, story music, ADR-0022). The loading bar and
## "Начать игру" do not count them; a story waits for its pack on its own screen.
const OPTIONAL := ["story"]
const RETRY_DELAY := 3.0

## {name, url, size, rev, loaded, path, mounted} in fetch order.
var packs: Array[Dictionary] = []
var page := false             # the page fetches them (web)
var request: HTTPRequest      # desktop test: the pack being fetched
var fetching := -1
var retry_in := 0.0
var failures := 0
var page_poll_left := 0.0

func _ready() -> void:
	page = OS.has_feature("web")
	var specs := page_specs() if page else command_line_specs()
	for spec in specs:
		var name := str(spec.get("name", ""))
		var mounted: bool = MARKERS.has(name) and ResourceLoader.exists(MARKERS[name])
		packs.append({"name": name, "url": str(spec.get("url", "")), "size": int(spec.get("size", 0)),
			"rev": str(spec.get("rev", "0")), "loaded": 0, "path": "", "mounted": mounted,
			"failures": 0, "failed": false, "stage": str(spec.get("stage", name)), "requested": str(spec.get("stage", name)) != "story" or not page})
	drop_old_packs()
	if not pending():
		return
	if page:
		JavaScriptBridge.eval("window.campZStartContent && window.campZStartContent()", true)
	else:
		fetch_next()

## Something still has to be fetched and mounted.
func pending() -> bool:
	for pack in packs:
		if pack.requested and not pack.mounted and not pack.failed:
			return true
	return false

## That pack's files are there (mounted, or the build has everything in one pack).
func has(name: String) -> bool:
	for pack in packs:
		if (pack.name == name or pack.stage == name) and not pack.mounted:
			return false
	return true

func request_story(hero: String) -> void:
	if not page:
		return
	var name := "story-" + hero.replace("_", "-")
	for pack in packs:
		if pack.name in [name, "music-story"]:
			pack.requested = true
	JavaScriptBridge.eval("window.campZRequestStory && window.campZRequestStory(%s)" % JSON.stringify(name), true)

func story_ready(hero: String) -> bool:
	if not page:
		return has("story")
	return has("story-" + hero.replace("_", "-")) and has("music-story")

## Share of all the bytes to fetch that are in, 0..1 (1 when nothing has to be fetched).
func progress() -> float:
	var total := 0
	var loaded := 0
	for pack in packs:
		if pack.stage == "story":
			continue
		total += int(pack.size)
		loaded += int(pack.size) if pack.mounted else mini(int(pack.loaded), int(pack.size))
	if total <= 0:
		return 1.0
	return clampf(float(loaded) / total, 0.0, 0.99 if loaded < total else 1.0)

func _process(delta: float) -> void:
	if not pending():
		return
	if page:
		page_poll_left -= delta
		if page_poll_left <= 0.0:
			page_poll_left = 0.12
			poll_page()
		return
	if request != null and fetching >= 0:
		packs[fetching].loaded = request.get_downloaded_bytes()
	if retry_in > 0.0:
		retry_in -= delta
		if retry_in <= 0.0:
			fetch_next()

func poll_page() -> void:
	var state = JSON.parse_string(str(JavaScriptBridge.eval("JSON.stringify(window.campZPackState || [])", true)))
	if typeof(state) != TYPE_ARRAY:
		return
	var mounted_one := false
	for i in mini(state.size(), packs.size()):
		var pack: Dictionary = packs[i]
		if pack.mounted or pack.failed or typeof(state[i]) != TYPE_DICTIONARY:
			continue
		pack.loaded = int(state[i].get("loaded", 0))
		var at := str(state[i].get("path", ""))
		if at != "" and pack.path == "":
			if mounted_one:
				page_poll_left = 0.0 # keep draining next frame, not this frame
				continue
			mounted_one = true
			pack.path = at
			mount(i)

func mount(i: int) -> void:
	var pack: Dictionary = packs[i]
	if not ProjectSettings.load_resource_pack(pack.path):
		push_warning("%s.pck could not be mounted from %s" % [pack.name, pack.path])
		if not page:
			DirAccess.remove_absolute(pack.path)
			pack.path = ""
			failures += 1
			retry_in = RETRY_DELAY
		else:
			# the page copied a pack the engine cannot mount (corrupt bytes of the right size): fetch it again
			# from the network instead of waiting forever behind the loading bar; give up loudly after a few tries
			pack.failures += 1
			pack.path = ""
			pack.loaded = 0
			if pack.failures >= 3:
				pack.failed = true
				if pack.stage != "story":
					JavaScriptBridge.eval("window.campZFail && window.campZFail(%s)" % JSON.stringify("%s.pck не удалось подключить" % pack.name), true)
			else:
				JavaScriptBridge.eval("window.campZRefetch && window.campZRefetch(%s)" % JSON.stringify(str(pack.name)), true)
		return
	failures = 0
	pack.mounted = true
	if has(pack.stage):
		pack_mounted.emit(str(pack.stage))

func page_specs() -> Array:
	var info = JavaScriptBridge.eval("JSON.stringify(window.campZPacks || [])", true)
	var specs = JSON.parse_string(info) if typeof(info) == TYPE_STRING else null
	return specs if typeof(specs) == TYPE_ARRAY else []

## Desktop test of the split web packs (build/probe-packs.py): godot --main-pack index.pck -- --pack=name|url|size|rev ...
func command_line_specs() -> Array:
	var specs := []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pack="):
			var parts := arg.substr(7).split("|")
			if parts.size() in [4, 5]:
				specs.append({"name": parts[0], "url": parts[1], "size": parts[2], "rev": parts[3],
					"stage": parts[4] if parts.size() == 5 else parts[0]})
	return specs

# ---------------------------------------------------------------- desktop test: HTTPRequest into user://

func fetch_next() -> void:
	fetching = -1
	for i in packs.size():
		if not packs[i].mounted:
			fetching = i
			break
	if fetching < 0:
		return
	var pack: Dictionary = packs[fetching]
	pack.path = "user://pack-%s-%s.pck" % [pack.name, pack.rev]
	if FileAccess.file_exists(pack.path) and FileAccess.open(pack.path, FileAccess.READ).get_length() == int(pack.size):
		mount(fetching)
		fetch_next.call_deferred()
		return
	if request != null:
		request.queue_free()
	request = HTTPRequest.new()
	request.accept_gzip = false
	request.download_chunk_size = 1 << 20
	add_child(request)
	request.request_completed.connect(on_completed)
	if request.request(str(pack.url)) != OK:
		on_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())

func on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var pack: Dictionary = packs[fetching]
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() == int(pack.size):
		var file := FileAccess.open(pack.path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(body)
			file.close()
			mount(fetching)
			if pack.mounted:
				fetch_next.call_deferred()
			return
	failures += 1
	push_warning("%s.pck download failed (result %d, HTTP %d, %d of %d bytes), retrying" % [pack.name, result, code, body.size(), pack.size])
	retry_in = RETRY_DELAY * mini(failures, 5)

## Leftovers of older builds in user:// (1.12-1.13 kept content.pck there; the desktop test keeps its packs).
func drop_old_packs() -> void:
	var keep := []
	for pack in packs:
		keep.append("pack-%s-%s.pck" % [pack.name, pack.rev])
	for file in DirAccess.get_files_at("user://"):
		if file.ends_with(".pck") and (file.begins_with("content-") or file.begins_with("pack-")) and not keep.has(file):
			DirAccess.remove_absolute("user://" + file)
