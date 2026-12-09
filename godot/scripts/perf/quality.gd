## Graphics quality: the one place for every setting that trades looks for speed (docs/PERFORMANCE_POLICY.md,
## "Centralized Performance Management"). Nothing here touches the game's rules: shots, damage, ranges, AI and
## the clock run the same at every level; only how the world is drawn changes. Models and textures are never
## swapped or simplified.
##
## Levels, best first: high, medium, low, minimal. The player picks one or "auto" (the default):
##   * auto starts from the device (no sun shadows on touch screens, as before) and steps down one level when
##     frames stay long during play, back up when there has been room for a while; a level it had to leave
##     twice is not tried again this session (hysteresis, no flip-flopping);
##   * the 3D scene renders at `scale` of the window's pixels; the HUD stays sharp (it is 2D, drawn on top). On
##     dense screens (phones: 2-3 device pixels per CSS pixel) the 3D scale is capped first, so a phone is not
##     asked to fill three times the pixels a desktop is.
class_name Quality
extends Node

signal changed(level: String)

const LEVELS: Array[String] = ["minimal", "low", "medium", "high"]
const TITLES := {"auto": "Авто", "high": "высокая", "medium": "средняя", "low": "низкая", "minimal": "минимальная"}
const CHOICES: Array[String] = ["auto", "high", "medium", "low", "minimal"]
## Per level:
##   scale            share of the window's pixels the 3D scene renders (times the screen density cap)
##   shadows          sun shadow: 2 = two cascades, 1 = one map over the near field, 0 = off (blob shadows stay)
##   shadow_distance  metres the sun's shadow reaches
##   crowd_detail     metres from the camera within which zombies animate every frame
##   crowd_far_rate   poses a second further than that
##   crowd_hidden_rate poses a second off screen
##   forest_range     metres from the camera to a forest chunk's middle past which the chunk is not drawn (0: up to
##                    the camera's far plane); fog hides the cut (ADR-0017)
const PRESETS := {
	"high": {"scale": 1.0, "shadows": 2, "shadow_distance": 34.0, "crowd_detail": 18.0, "crowd_far_rate": 12.0, "crowd_hidden_rate": 4.0, "forest_range": 0.0},
	"medium": {"scale": 0.9, "shadows": 1, "shadow_distance": 24.0, "crowd_detail": 15.0, "crowd_far_rate": 10.0, "crowd_hidden_rate": 4.0, "forest_range": 95.0},
	"low": {"scale": 0.8, "shadows": 0, "shadow_distance": 0.0, "crowd_detail": 12.0, "crowd_far_rate": 8.0, "crowd_hidden_rate": 3.0, "forest_range": 80.0},
	"minimal": {"scale": 0.62, "shadows": 0, "shadow_distance": 0.0, "crowd_detail": 9.0, "crowd_far_rate": 6.0, "crowd_hidden_rate": 2.0, "forest_range": 68.0},
}
## Device pixels per CSS pixel the 3D scene is allowed before its scale is capped (phones are 2-3).
const DENSITY_TARGET := 1.6
## Auto: frames are judged in windows of this many seconds of play.
const WINDOW := 2.0
## A window whose average frame is longer than this (ms) counts against the level (~45 FPS)...
const SLOW_MS := 22.0
## ... and two such windows in a row step the level down.
const SLOW_WINDOWS := 2
## Shorter than this (ms) for RAISE_AFTER seconds in a row: try the level above (~75% of a 60 Hz frame).
const FAST_MS := 12.5
const RAISE_AFTER := 30.0
## A level auto had to leave this many times is not tried again in the session.
const DROPS_TO_LOCK := 2

var choice := "auto"
var level := "high"
var density_cap := 1.0
var viewport: Viewport
var world
var drops := {}                 # level -> times auto stepped down from it
var ceiling := "high"           # auto never raises above this
var window_time := 0.0
var window_frames := 0
var slow_count := 0
var fast_time := 0.0

func setup(target: Viewport, game_world, saved: String) -> void:
	viewport = target
	world = game_world
	density_cap = clampf(DENSITY_TARGET / maxf(1.0, screen_density()), 0.5, 1.0)
	choice = saved if CHOICES.has(saved) else "auto"
	level = start_level() if choice == "auto" else choice
	ceiling = "high"
	apply()

## Device pixels per CSS pixel: the browser's devicePixelRatio on the web, the screen scale elsewhere.
static func screen_density() -> float:
	if OS.has_feature("web"):
		var ratio = JavaScriptBridge.eval("window.devicePixelRatio || 1", true)
		return float(ratio) if ratio != null else 1.0
	return DisplayServer.screen_get_scale()

## Where auto starts: touch screens and phones without the sun's shadow (as the game always did there).
static func start_level() -> String:
	if DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return "low"
	return "high"

func choose(value: String) -> void:
	choice = value if CHOICES.has(value) else "auto"
	drops.clear()
	ceiling = "high"
	level = start_level() if choice == "auto" else choice
	reset_window()
	apply()

## The next choice in the menu's cycle: auto, high, medium, low, minimal, auto ...
func next_choice() -> String:
	return CHOICES[(CHOICES.find(choice) + 1) % CHOICES.size()]

func title() -> String:
	return "%s · %s" % [TITLES.auto, TITLES[level]] if choice == "auto" else TITLES[choice].capitalize()

func setting(key: String):
	return PRESETS[level][key]

## 3D scale in effect (level times the density cap).
func render_scale() -> float:
	return float(setting("scale")) * density_cap

func apply() -> void:
	if viewport != null:
		var scale := render_scale()
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		viewport.scaling_3d_scale = scale
	if world != null:
		var shadows := int(setting("shadows"))
		world.sun.shadow_enabled = shadows > 0
		world.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if shadows >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL
		if shadows > 0:
			world.sun.directional_shadow_max_distance = float(setting("shadow_distance"))
		world.set_forest_range(float(setting("forest_range")))
	CrowdAnimator.detail_distance = float(setting("crowd_detail"))
	CrowdAnimator.far_rate = float(setting("crowd_far_rate"))
	CrowdAnimator.hidden_rate = float(setting("crowd_hidden_rate"))
	changed.emit(level)

func reset_window() -> void:
	window_time = 0.0
	window_frames = 0
	slow_count = 0
	fast_time = 0.0

## Called every frame with the frame's length; `playing` is false in menus, pauses and loading, which are not
## judged (a loading frame says nothing about the device).
func observe(delta: float, playing: bool) -> void:
	if choice != "auto" or not playing or delta <= 0.0 or delta > 0.5:
		return
	window_time += delta
	window_frames += 1
	if window_time < WINDOW:
		return
	var average_ms := window_time * 1000.0 / window_frames
	var span := window_time
	window_time = 0.0
	window_frames = 0
	if average_ms > SLOW_MS:
		fast_time = 0.0
		slow_count += 1
		if slow_count >= SLOW_WINDOWS:
			slow_count = 0
			step(-1)
	else:
		slow_count = 0
		fast_time = fast_time + span if average_ms < FAST_MS else 0.0
		if fast_time >= RAISE_AFTER:
			fast_time = 0.0
			step(1)

func step(direction: int) -> void:
	var index := LEVELS.find(level)
	var target := clampi(index + direction, 0, LEVELS.find(ceiling))
	if target == index:
		return
	if direction < 0:
		drops[level] = int(drops.get(level, 0)) + 1
		if int(drops[level]) >= DROPS_TO_LOCK:
			ceiling = LEVELS[target]          # it had to leave this level twice: stay below it
	level = LEVELS[target]
	apply()
