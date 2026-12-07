## Client side of the camp: keeps the current CampLevel in the world, loads the next level ahead of time and
## plays the upgrade transition the authority announces. Only the current level is in the scene; the next
## one is held as a loaded, not yet added instance; the previous one is freed once the room confirms.
##
## Transition (every client the same way, in step with the authority's events):
##   fade_out 0.5 s -> swap (screen black: next camp in, old one out, players placed, collision/paths rebuilt)
##   -> settle (a few frames so the new camp is drawn and its shaders compiled; the level after it is loaded
##   while it is still dark) -> report ready and wait for upgrade_finished / upgrade_failed
##   -> fade_in 0.7 s -> done. A failed load never leaves the screen black: the old camp stays or comes back.
class_name CampSite
extends Node

## The screen is black and the camp of `event.to` is in place: put the players in (game.gd).
signal swapped(event: Dictionary)
## The room confirmed the upgrade, still under the black screen: apply the new level's stats.
signal confirmed(level: int)
## Fade-in finished. ok = false: the upgrade was rolled back and the old camp is shown again.
signal transition_done(level: int, ok: bool)

const FADE_OUT := 0.5
const FADE_IN := 0.7
const SETTLE_FRAMES := 3
## Never stay dark longer than this, whatever happens to the room or the loader.
const BLACK_LIMIT := 15.0

var config: CampConfig
var authority: CampAuthority
var client_id := 1
var holder: Node3D                    # where level nodes live (the game's field)
var overlay: ColorRect
var current: CampLevel
var level := 0
var previous: CampLevel               # old camp, kept detached until the room confirms the swap
var next_instance: CampLevel          # loaded ahead, not in the tree
var next_level := 0
var loading_path := ""
var loading_level := 0
var state := "idle"                   # idle, fade_out, swap, settle, wait, fade_in
var clock := 0.0
var black := 0.0
var settle_left := 0
var event: Dictionary = {}
var outcome_ok := true
## The local engineer shortens the controlled part of the transition.
var upgrade_speed := 1.0
var failure := ""
## Test hook: a level number whose scene "fails" to load.
var fail_level := 0

func setup(camp_config: CampConfig, room: CampAuthority, parent: Node3D, overlay_parent: Node) -> void:
	config = camp_config
	authority = room
	holder = parent
	var layer := CanvasLayer.new()
	layer.layer = 100
	overlay_parent.add_child(layer)
	overlay = ColorRect.new()
	overlay.color = Color(0, 0, 0, 0)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	layer.add_child(overlay)
	authority.upgrade_started.connect(begin)
	authority.upgrade_finished.connect(on_finished)
	authority.upgrade_failed.connect(on_failed)

func transitioning() -> bool:
	return state != "idle"

## Show a level at once (new game, a player joining the room): no fade. Returns false if it cannot load.
func show_level(number: int) -> bool:
	var instance := take_instance(number)
	if instance == null:
		return false
	cancel_transition()
	if previous != null:
		previous.free()
		previous = null
	put_in(instance, number)
	request_next()
	return true

func cancel_transition() -> void:
	state = "idle"
	upgrade_speed = 1.0
	event = {}
	if overlay != null:
		overlay.color.a = 0.0
		overlay.visible = false

## Spawn points of the level after the current one (loads it now if the background load has not finished).
func next_spawn_points() -> Array[Vector2]:
	var number := level + 1
	if config.is_max(level):
		return []
	if next_instance == null or next_level != number:
		finish_loading()
		if next_instance == null or next_level != number:
			next_instance = load_instance(number)
			next_level = number if next_instance != null else 0
	return next_instance.spawn_points() if next_instance != null else []

func begin(started: Dictionary) -> void:
	event = started
	outcome_ok = true
	failure = ""
	state = "fade_out"
	clock = 0.0
	black = 0.0
	overlay.visible = true

func _process(delta: float) -> void:
	poll_loading()
	if state == "idle":
		return
	clock += delta
	if overlay.color.a >= 0.999:
		black += delta
	match state:
		"fade_out":
			overlay.color.a = clampf(clock * upgrade_speed / FADE_OUT, 0.0, 1.0)
			if clock * upgrade_speed >= FADE_OUT:
				overlay.color.a = 1.0
				swap()
		"settle":
			settle_left -= 1
			if settle_left <= 0 and loading_path == "":
				state = "wait"
				authority.client_ready(client_id, event.seq)
		"fade_in":
			overlay.color.a = 1.0 - clampf(clock * upgrade_speed / FADE_IN, 0.0, 1.0)
			if clock * upgrade_speed >= FADE_IN:
				overlay.color.a = 0.0
				overlay.visible = false
				state = "idle"
				upgrade_speed = 1.0
				transition_done.emit(level, outcome_ok)
	if state in ["swap", "settle", "wait"] and black > BLACK_LIMIT:
		push_warning("camp transition stuck in the dark: forcing the fade-in")
		if previous != null:
			restore_previous()
		outcome_ok = false
		failure = "timeout"
		fade_in()

## Under the black screen: the next camp replaces the current one. The old camp is kept (detached) until
## the room confirms, so a failure anywhere can bring it back.
func swap() -> void:
	state = "swap"
	var number: int = event.to
	var instance := take_instance(number)
	if instance == null:
		failure = "load"
		authority.client_failed(client_id, event.seq, "load")     # -> on_failed: refund, fade back in
		return
	previous = current
	if previous != null:
		holder.remove_child(previous)
	put_in(instance, number)
	swapped.emit(event)
	request_next()
	settle_left = SETTLE_FRAMES
	state = "settle"

func on_finished(done: Dictionary) -> void:
	if previous != null:
		previous.queue_free()
		previous = null
	if state == "idle":                    # a client that was not transitioning (joined late): just catch up
		if level != done.level:
			show_level(done.level)
		return
	confirmed.emit(done.level)
	fade_in()

func on_failed(failed: Dictionary) -> void:
	outcome_ok = false
	failure = failed.reason
	if previous != null:
		restore_previous()
	if state != "idle":
		fade_in()

func restore_previous() -> void:
	var back := previous
	previous = null
	var number := level - 1
	if current != null:
		holder.remove_child(current)
		next_instance = current           # keep the loaded camp for the next try
		next_level = level
	put_in(back, number)

func fade_in() -> void:
	state = "fade_in"
	clock = 0.0

func put_in(instance: CampLevel, number: int) -> void:
	if current != null and current.get_parent() == holder:
		holder.remove_child(current)
		current.queue_free()
	current = instance
	level = number
	holder.add_child(instance)

## The instance of a level: the preloaded one if it is that level, otherwise loaded now.
func take_instance(number: int) -> CampLevel:
	if number == fail_level:
		return null
	finish_loading()
	if next_instance != null and next_level == number:
		var loaded := next_instance
		next_instance = null
		next_level = 0
		return loaded
	return load_instance(number)

func load_instance(number: int) -> CampLevel:
	if number < 1 or number > config.count() or number == fail_level:
		return null
	var path := config.spec(number).scene
	if path == "" or not ResourceLoader.exists(path):
		return null
	var pack := load(path) as PackedScene
	if pack == null:
		return null
	return pack.instantiate() as CampLevel

## Start loading the level after the current one in the background (on the web build, without threads, the
## loader still spreads the work; the request is made while the screen is dark or behind the menu).
func request_next() -> void:
	if next_instance != null and next_instance.get_parent() == null and next_level != level + 1:
		next_instance.free()
		next_instance = null
		next_level = 0
	if config.is_max(level) or next_level == level + 1:
		return
	var path := config.spec(level + 1).scene
	if path == "" or not ResourceLoader.exists(path):
		return
	if ResourceLoader.load_threaded_request(path) == OK:
		loading_path = path
		loading_level = level + 1

func poll_loading() -> void:
	if loading_path == "":
		return
	var status := ResourceLoader.load_threaded_get_status(loading_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		var pack := ResourceLoader.load_threaded_get(loading_path) as PackedScene
		if pack != null and loading_level != fail_level:
			next_instance = pack.instantiate() as CampLevel
			next_level = loading_level if next_instance != null else 0
	loading_path = ""

func finish_loading() -> void:
	if loading_path != "":
		ResourceLoader.load_threaded_get(loading_path)     # blocks until done
		var path := loading_path
		loading_path = ""
		var pack := ResourceLoader.load(path) as PackedScene
		if pack != null and loading_level != fail_level:
			next_instance = pack.instantiate() as CampLevel
			next_level = loading_level if next_instance != null else 0

func _exit_tree() -> void:
	for node in [previous, next_instance]:
		if node != null and is_instance_valid(node) and node.get_parent() == null:
			node.free()
