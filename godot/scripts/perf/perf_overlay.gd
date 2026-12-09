## Performance overlay (F3, or ?perf=1 in the page address): frame times of the last few seconds (average FPS,
## 1% low, P95 / P99 / worst), draw calls, rendered primitives, nodes, objects, memory, enemies and the
## graphics level. Built only when first shown; refreshed four times a second, so it costs nothing while hidden
## and next to nothing while shown.
class_name PerfOverlay
extends CanvasLayer

const SAMPLES := 300
const REFRESH := 0.25

var game
var label: Label
var frames := PackedFloat32Array()
var cursor := 0
var filled := 0
var refresh_left := 0.0

func _init(owner_game) -> void:
	game = owner_game
	layer = 120
	visible = false
	frames.resize(SAMPLES)

## On the web, ?perf=1 in the address shows it from the start.
static func wanted_by_page() -> bool:
	if not OS.has_feature("web"):
		return false
	var query = JavaScriptBridge.eval("window.location.search || ''", true)
	return query != null and str(query).contains("perf=1")

func toggle() -> void:
	visible = not visible
	if visible and label == null:
		build()
	set_process(visible)

func build() -> void:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.62)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(8, 8)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	label = Label.new()
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color("#e8f3d0"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)

func _ready() -> void:
	set_process(visible)

func _process(delta: float) -> void:
	delta /= game.frame_time_scale
	frames[cursor] = delta * 1000.0
	cursor = (cursor + 1) % SAMPLES
	filled = mini(filled + 1, SAMPLES)
	refresh_left -= delta
	if refresh_left > 0.0 or label == null:
		return
	refresh_left = REFRESH
	var recent := frames.slice(0, filled)
	recent.sort()
	var total := 0.0
	for ms in recent:
		total += ms
	var tail := recent.slice(int(recent.size() * 0.99))
	var tail_total := 0.0
	for ms in tail:
		tail_total += ms
	var quality = game.quality
	label.text = "FPS %.0f   1%% low %.0f\nкадр p95 %.1f  p99 %.1f  max %.1f мс\ndraw %d   prims %d\nузлы %d   объекты %d\nпамять %.0f МБ   видео %.0f МБ\nзомби %d   снаряды %d   эффекты %d\nграфика: %s   3D %.0f%%" % [
		1000.0 * recent.size() / maxf(total, 0.001), 1000.0 * tail.size() / maxf(tail_total, 0.001),
		pick(recent, 0.95), pick(recent, 0.99), recent[recent.size() - 1] if not recent.is_empty() else 0.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		memory_bytes() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		game.enemies.size(), game.projectiles.size(), game.effects.size(),
		quality.title() if quality != null else "-", (quality.render_scale() if quality != null else 1.0) * 100.0]
	if OS.has_feature("web"):                # the same numbers for browser probes and remote checks
		JavaScriptBridge.eval("window.campZPerf = " + JSON.stringify(label.text), true)

## Static memory; on the web Godot's monitor is always 0 there, so the WASM heap's size from the page
## (tools/web_shell.html campZHeapBytes: the heap only grows, so this is its high-water mark).
static func memory_bytes() -> float:
	if OS.has_feature("web"):
		var bytes = JavaScriptBridge.eval("window.campZHeapBytes ? window.campZHeapBytes() : 0", true)
		return float(bytes) if bytes != null else 0.0
	return Performance.get_monitor(Performance.MEMORY_STATIC)

static func pick(sorted: PackedFloat32Array, share: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(int(share * (sorted.size() - 1)), 0, sorted.size() - 1)]
