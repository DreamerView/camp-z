## Graphics quality: the one place for every setting that trades looks for speed (docs/PERFORMANCE_POLICY.md,
## "Centralized Performance Management"). Nothing here touches the game's rules: shots, damage, ranges, AI and
## the clock run the same at every level; only how the world is drawn changes. Models and textures are never
## swapped or simplified.
##
## Levels, best first: high, medium, low, minimal. The player picks one or "auto" (the default):
##   * auto starts from the device: touch screens at low; desktops by their GPU (integrated graphics at medium,
##     software rendering at minimal), fewer than five cores or 4 GB at one level lower; a level auto settled
##     on in an earlier session is the start next time;
##   * it judges the 95th percentile of the frame (P95), not the average, in windows of play: high and medium
##     aim at 60 FPS (P95 up to TARGET_60_MS), low only has to hold 30 (TARGET_30_MS) before minimal is used;
##   * it steps back up after a long run of frames that keep up with a 60 Hz screen (P95 at RAISE_MS: with
##     vsync a frame never measures under 16.7 ms, so "much faster than needed" can't be the test). A raise that
##     drops again within PROBE seconds failed: the level above is locked for the session at once; a level left
##     DROPS_TO_LOCK times is locked too (hysteresis, no flip-flopping);
##   * the frames right after a level change are not judged (shader and shadow-map warm-up);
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
##   fps_cap          frames a second at most on a phone or tablet in the browser (Engine.max_fps; 0 = the screen's
##                    rate): a 90-120 Hz phone otherwise draws every frame it can, heats up and drains its battery.
##                    62, not 60: the web main loop skips a frame that comes before its target, and the browser's
##                    frames on a 60 Hz screen come a little early or late, so 60 would drop frames there; at 120 Hz
##                    62 keeps every second frame
##   night_lamps      camp electric lamps lit at night at most (World.set_night_lights); the fire and the head lamp
##                    always burn: they are what the player sees by. Only the light's presence per kind compiles
##                    shaders (warmed: WARM_LIGHTS), so a lamp more or less never compiles anything
##   lantern          the camp lantern's small warm pool is lit
##   fire_particles   share of the camp fire's flame and ember cards (12 + 18 at 1)
##   decor_density    share of grass, flower and brush cards drawn (World.set_decor_density: the MultiMesh's
##                    visible instance count over a shuffled order, nothing rebuilt or compiled, so it applies at
##                    once, in a fight too). Grass and flowers hide nothing from the game: no collision, no cover
const PRESETS := {
	"high": {"scale": 1.0, "shadows": 2, "shadow_distance": 34.0, "crowd_detail": 18.0, "crowd_far_rate": 12.0, "crowd_hidden_rate": 4.0, "forest_range": 0.0, "fps_cap": 62, "night_lamps": 8, "lantern": true, "fire_particles": 1.0, "decor_density": 1.0},
	"medium": {"scale": 0.9, "shadows": 1, "shadow_distance": 24.0, "crowd_detail": 15.0, "crowd_far_rate": 10.0, "crowd_hidden_rate": 4.0, "forest_range": 95.0, "fps_cap": 62, "night_lamps": 2, "lantern": true, "fire_particles": 1.0, "decor_density": 0.8},
	"low": {"scale": 0.8, "shadows": 0, "shadow_distance": 0.0, "crowd_detail": 12.0, "crowd_far_rate": 8.0, "crowd_hidden_rate": 3.0, "forest_range": 80.0, "fps_cap": 62, "night_lamps": 1, "lantern": false, "fire_particles": 0.6, "decor_density": 0.55},
	"minimal": {"scale": 0.62, "shadows": 0, "shadow_distance": 0.0, "crowd_detail": 9.0, "crowd_far_rate": 6.0, "crowd_hidden_rate": 2.0, "forest_range": 68.0, "fps_cap": 62, "night_lamps": 0, "lantern": false, "fire_particles": 0.4, "decor_density": 0.35},
}
## Device pixels per CSS pixel the 3D scene is allowed before its scale is capped (phones are 2-3).
const DENSITY_TARGET := 1.6
## Auto: frames are judged in windows of this many seconds of play.
const WINDOW := 1.5
## P95 (ms) allowed at high and medium (60 FPS with room for jitter) and at low (30 FPS) ...
const TARGET_60_MS := 20.0
const TARGET_30_MS := 36.0
## ... SLOW_WINDOWS windows over it in a row step the level down; one window with P95 over SEVERE_MS at once.
const SLOW_WINDOWS := 2
const SEVERE_MS := 50.0
## P95 at or under this (ms) for RAISE_AFTER seconds of play: try the level above. From minimal: RAISE_MINIMAL_MS.
const RAISE_MS := 17.5
const RAISE_MINIMAL_MS := 22.0
const RAISE_AFTER := 20.0
## A drop this soon (s of play) after a raise: the level above is locked for the session.
const PROBE := 10.0
## Seconds of play after a level change that are not judged.
const SETTLE := 0.75
## A level auto had to leave this many times is not tried again in the session.
const DROPS_TO_LOCK := 2
## Seconds at one level before auto reports it as settled (saved as the next session's start).
const SETTLED_AFTER := 60.0
## GPU names (lower case) of integrated graphics and of software rendering.
const INTEGRATED := ["intel", "iris", "uhd graphics", "hd graphics", "radeon(tm) graphics", "radeon graphics",
	"vega 3", "vega 6", "vega 8", "mali", "adreno", "powervr", "apple gpu", "videocore"]
const SOFTWARE := ["swiftshader", "llvmpipe", "softpipe", "software", "basic render"]

## Emitted when auto has stayed at a level for SETTLED_AFTER seconds of play or locked a ceiling.
signal settled(level: String)

var choice := "auto"
var level := "high"
var density_cap := 1.0
var viewport: Viewport
var world
var drops := {}                 # level -> times auto stepped down from it
var ceiling := "high"           # auto never raises above this
var samples := PackedFloat32Array()
var sample_count := 0
var window_time := 0.0
var slow_count := 0
var fast_time := 0.0
var settle_left := 0.0
var since_raise := INF          # seconds of play since auto last stepped up
var at_level := 0.0             # seconds of play at the current level
var reported := ""              # last level reported through `settled`
var last_p95 := 0.0             # P95 of the last judged window (ms), for the overlay and checks
## A night fight is on (Game sets it every frame): the sun's shadow is not switched then. Turning it on or off
## compiles every visible material's other shader variant (the Compatibility renderer draws a shadowed sun in an
## extra pass) - in the browser a freeze of 10-16 programs right in the fight. The new level's other settings apply
## at once; its shadow waits for the fight's end (dawn, the end of the run).
var in_fight := false
## In a browser keep the prewarmed sun shader variant for the entire playable run.
## Auto still adjusts every inexpensive knob and persists the next boot's starting level.
var hold_live_shadows := false
var shadows_pending := false
## False where a 3D scale under 1 costs more than it saves: Chrome's WebGL over ANGLE Direct3D 11 (Windows). Measured
## in 2.4.1 on Iris Xe with the scene paused behind the menu: high (100%) 20.8 ms a frame, medium (90%) 34.7, low
## (80%) 48.6, minimal (62%) 41.7, the same GL calls - the scaled pass stalls the GPU process. There the levels
## differ by shadows, crowd animation and forest range only, and the scene renders at the window's pixels.
var scaling_allowed := true
## The GPU's name as the page or the driver reports it ("" headless), read once.
static var gpu_name := ""
static var gpu_read := false

func setup(target: Viewport, game_world, saved: String, saved_auto := "") -> void:
	viewport = target
	world = game_world
	density_cap = clampf(DENSITY_TARGET / maxf(1.0, screen_density()), 0.5, 1.0)
	samples.resize(512)
	scaling_allowed = not (OS.has_feature("web") and gpu().to_lower().contains("direct3d"))
	choice = saved if CHOICES.has(saved) else "auto"
	reported = saved_auto if LEVELS.has(saved_auto) else ""
	level = (reported if reported != "" else start_level()) if choice == "auto" else choice
	ceiling = "high"
	reset_window()
	apply()

## Device pixels per CSS pixel: the browser's devicePixelRatio on the web, the screen scale elsewhere.
static func screen_density() -> float:
	if OS.has_feature("web"):
		var ratio = JavaScriptBridge.eval("window.devicePixelRatio || 1", true)
		return float(ratio) if ratio != null else 1.0
	return DisplayServer.screen_get_scale()

## Where auto starts: touch screens and phones without the sun's shadow (as the game always did there), other
## devices by their GPU, cores and memory (device_level).
static func start_level() -> String:
	if handheld():
		return "low"
	if OS.has_feature("web"):
		var cores = JavaScriptBridge.eval("navigator.hardwareConcurrency || 0", true)
		var memory = JavaScriptBridge.eval("navigator.deviceMemory || 0", true)
		return device_level(gpu(), int(cores) if cores != null else 0, float(memory) if memory != null else 0.0)
	if DisplayServer.get_name() == "headless":
		return "high"
	return device_level(gpu(), OS.get_processor_count(), float(OS.get_memory_info().get("physical", 0)) / 1073741824.0)

## Phones, tablets and touch screens: they start at low and their frame rate is capped (fps_cap).
static func handheld() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")

## The GPU's name: on the web the unmasked WebGL renderer (e.g. "ANGLE (Intel, Intel(R) Iris(R) Xe Graphics ...
## Direct3D11 ...)"), elsewhere the driver's adapter name.
static func gpu() -> String:
	if gpu_read:
		return gpu_name
	gpu_read = true
	if OS.has_feature("web"):
		var name = JavaScriptBridge.eval("""(function(){try{var c=document.createElement('canvas');var g=c.getContext('webgl2')||c.getContext('webgl');if(!g)return '';var e=g.getExtension('WEBGL_debug_renderer_info');var r=e?g.getParameter(e.UNMASKED_RENDERER_WEBGL):g.getParameter(g.RENDERER);var l=g.getExtension('WEBGL_lose_context');if(l)l.loseContext();return String(r||'');}catch(x){return '';}})()""", true)
		gpu_name = str(name) if name != null else ""
	elif DisplayServer.get_name() != "headless":
		gpu_name = RenderingServer.get_video_adapter_name()
	return gpu_name

## The start level for a GPU name, logical cores and memory in GB (0 = unknown).
static func device_level(gpu: String, cores: int, memory_gb: float) -> String:
	var name := gpu.to_lower()
	for word in SOFTWARE:
		if name.contains(word):
			return "minimal"
	var index := LEVELS.find("high")
	for word in INTEGRATED:
		if name.contains(word) and not name.contains("arc"):
			index = LEVELS.find("medium")
			break
	if (cores > 0 and cores <= 4) or (memory_gb > 0.0 and memory_gb <= 4.0):
		index -= 1
	return LEVELS[maxi(index, LEVELS.find("low"))]

func choose(value: String) -> void:
	choice = value if CHOICES.has(value) else "auto"
	drops.clear()
	ceiling = "high"
	since_raise = INF
	reported = ""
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
	if not scaling_allowed:
		return 1.0
	return float(setting("scale")) * density_cap

func apply() -> void:
	if viewport != null:
		var scale := render_scale()
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		viewport.scaling_3d_scale = scale
	if world != null:
		if (in_fight or hold_live_shadows) and shadow_switch():
			shadows_pending = true
		else:
			apply_shadows()
		world.set_forest_range(float(setting("forest_range")))
		world.set_night_lights(int(setting("night_lamps")), bool(setting("lantern")))
		world.set_fire_particles(float(setting("fire_particles")))
		world.set_decor_density(float(setting("decor_density")))
	if OS.has_feature("web") and handheld():
		Engine.max_fps = int(setting("fps_cap"))
	CrowdAnimator.detail_distance = float(setting("crowd_detail"))
	CrowdAnimator.far_rate = float(setting("crowd_far_rate"))
	CrowdAnimator.hidden_rate = float(setting("crowd_hidden_rate"))
	changed.emit(level)

## The level's sun shadow differs from the one shown in a way that compiles shaders (on/off, cascades).
func shadow_switch() -> bool:
	var shadows := int(setting("shadows"))
	if world.sun.shadow_enabled != (shadows > 0):
		return true
	return shadows > 0 and world.sun.directional_shadow_mode != shadow_mode(shadows)

static func shadow_mode(shadows: int) -> DirectionalLight3D.ShadowMode:
	return DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if shadows >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL

func apply_shadows() -> void:
	shadows_pending = false
	var shadows := int(setting("shadows"))
	world.sun.shadow_enabled = shadows > 0
	world.sun.directional_shadow_mode = shadow_mode(shadows)
	if shadows > 0:
		world.sun.directional_shadow_max_distance = float(setting("shadow_distance"))
		world.shadow_distance_base = float(setting("shadow_distance"))

## Game: a night fight began or ended. At its end a shadow change held back during it is made.
func set_fight(value: bool) -> void:
	if in_fight == value:
		return
	in_fight = value
	if not value and not hold_live_shadows and shadows_pending and world != null:
		apply_shadows()

func reset_window() -> void:
	window_time = 0.0
	sample_count = 0
	slow_count = 0
	fast_time = 0.0
	settle_left = SETTLE
	at_level = 0.0

## Called every frame with the frame's length; `playing` is false in menus, pauses and loading, which are not
## judged (a loading frame says nothing about the device).
func observe(delta: float, playing: bool) -> void:
	if choice != "auto" or not playing or delta <= 0.0 or delta > 0.5:
		return
	if settle_left > 0.0:
		settle_left -= delta
		return
	since_raise += delta
	at_level += delta
	window_time += delta
	if sample_count < samples.size():
		samples[sample_count] = delta * 1000.0
		sample_count += 1
	if window_time < WINDOW and sample_count < samples.size():
		return
	var span := window_time
	var window := samples.slice(0, sample_count)
	window.sort()
	last_p95 = window[mini(window.size() - 1, int(window.size() * 0.95))]
	window_time = 0.0
	sample_count = 0
	var allowed := TARGET_30_MS if LEVELS.find(level) <= LEVELS.find("low") else TARGET_60_MS
	if last_p95 > allowed:
		fast_time = 0.0
		slow_count += 1
		if slow_count >= SLOW_WINDOWS or last_p95 > SEVERE_MS:
			step(-1)
		return
	slow_count = 0
	var raise_ms := RAISE_MINIMAL_MS if level == "minimal" else RAISE_MS
	fast_time = fast_time + span if last_p95 <= raise_ms else 0.0
	if fast_time >= RAISE_AFTER:
		step(1)
	elif at_level >= SETTLED_AFTER and reported != level:
		reported = level
		settled.emit(level)

func step(direction: int) -> void:
	var index := LEVELS.find(level)
	var target := clampi(index + direction, 0, LEVELS.find(ceiling))
	if target == index:
		fast_time = 0.0
		return
	if direction < 0:
		drops[level] = int(drops.get(level, 0)) + 1
		if int(drops[level]) >= DROPS_TO_LOCK or since_raise < PROBE:
			ceiling = LEVELS[target]          # a failed probe, or left twice: stay below it this session
			reported = LEVELS[target]
			settled.emit(reported)
		since_raise = INF
	else:
		since_raise = 0.0
	level = LEVELS[target]
	reset_window()
	apply()
