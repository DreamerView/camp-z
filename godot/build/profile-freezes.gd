extends SceneTree
# Freeze audit: plays the moments of a run one after another in a real window (vsync off) and logs every frame
# that takes more than SPIKE_MS or more than twice the section's median, with what the frame did: script time,
# objects and nodes made or freed, draw calls. Run windowed (headless does not draw):
#   godot --path . --rendering-driver opengl3 -s build/profile-freezes.gd
const SPIKE_MS := 25.0

var game
var label := "boot"
var last := 0
var last_objects := 0
var last_nodes := 0
var frames: Array[float] = []
var spikes: Array[String] = []
var report: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func sample() -> void:
	var now := Time.get_ticks_usec()
	var objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	if last > 0:
		var ms := (now - last) / 1000.0
		frames.append(ms)
		var median := median_of(frames)
		if ms > SPIKE_MS or (frames.size() > 10 and ms > median * 2.2 and ms > 12.0):
			spikes.append("  %-16s %6.1f ms (median %4.1f)  script %5.1f  objects %+d  nodes %+d  draws %d" % [label, ms, median,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, objects - last_objects, nodes - last_nodes,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	last = now
	last_objects = objects
	last_nodes = nodes

static func median_of(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]

func frame() -> void:
	await process_frame
	sample()

func hold(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await frame()

func begin(name: String) -> void:
	label = name
	frames.clear()
	spikes.clear()

func finish() -> void:
	var worst := 0.0
	for ms in frames:
		worst = maxf(worst, ms)
	report.append("SECTION %-16s frames %4d  median %5.1f ms  worst %6.1f ms  spikes %d" % [label, frames.size(), median_of(frames), worst, spikes.size()])
	for line in spikes.slice(0, 12):
		report.append(line)

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)

func scenario(name: String, body: Callable, seconds := 0.0) -> void:
	begin(name)
	await body.call()
	if seconds > 0.0:
		await hold(seconds)
	finish()

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(1280, 720)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await frame()
	game = menu.game
	game.sound_on = true
	await hold(1.0)
	await scenario("start", func(): menu.start(), 3.0)
	game.invincible = 99999.0
	await scenario("idle", func(): pass, 3.0)
	await scenario("run", func(): key(KEY_W, true); key(KEY_SHIFT, true), 3.0)
	key(KEY_SHIFT, false)
	await scenario("jump x10 running", func():
		for i in 10:
			game.jump()
			await hold(0.75), 0.5)
	key(KEY_W, false)
	game.stamina = game.STAMINA_MAX
	await scenario("jump spam to winded", func():
		for i in 40:
			game.jump()
			await hold(0.12), 2.0)
	game.stamina = game.STAMINA_MAX
	game.winded = false
	await scenario("jump x10 standing", func():
		for i in 10:
			game.jump()
			await hold(0.75), 0.5)
	await scenario("aim + fire", func():
		game.shoulder_aim = true
		game.firing = true
		await hold(3.0)
		game.firing = false
		game.shoulder_aim = false)
	await scenario("reload", func(): game.ammo = 1; game.start_reload(), 2.0)
	game.gold = 99999
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))   # buys happen at the armory counter (ADR-0031)
	await scenario("buy shotgun", func(): game.equip("shotgun"), 1.5)
	await scenario("buy m4", func(): game.equip("m4"), 1.5)
	await scenario("fire m4", func(): game.firing = true; await hold(2.0); game.firing = false)
	var before_tent: Vector2 = game.hero_at
	game.place_hero(game.camp_level().structure_rect("hq").get_center() + Vector2(0, 2.2))
	await scenario("tent menu", func(): game.set_camp_menu(true), 1.0)
	await scenario("upgrades finish", func():
		for id in game.camp.order:
			game.upgrade_structure(id)
			game.camp.step(9999.0)
			await hold(0.4), 0.5)
	await scenario("guards report", func(): game.camp_guards.step(game, game.camp, 0.1), 1.0)
	game.set_camp_menu(false)
	game.place_hero(before_tent)
	var before_recruit: Vector2 = game.hero_at
	var candidate = game.squad.waiting[0]
	game.place_hero(candidate.at + Vector2(0.12, 0))
	game.hero_floor = candidate.floor_height
	await scenario("recruit fighter", func(): game.recruit_nearby(), 1.0)
	game.place_hero(before_recruit)
	game.squad.place(game, candidate, before_recruit + Vector2(-1, 1))
	await scenario("nightfall", func(): game.phase_time = 0.0, 3.0)
	game.night = 6
	game.remaining = 60
	game.spawn_interval = 0.08
	game.camp.fortify(99999.0)
	game.auto_aim = true
	await scenario("wave night 6", func(): pass, 10.0)
	await scenario("specials", func():
		for kind in ["tank", "dog", "hunter", "mutant"]:
			if Rules.ENEMIES.has(kind):
				game.spawn_enemy(kind)
				await hold(0.8), 4.0)
	await scenario("kill all", func():
		for i in range(game.enemies.size() - 1, -1, -1):
			game.kill_enemy(i, game.enemies[i])
			if i % 6 == 0:
				await frame(), 3.0)
	game.remaining = 0
	await scenario("dawn", func(): game.phase_time = 0.0, 4.0)
	await scenario("idle after", func(): pass, 3.0)
	for line in report:
		print(line)
	quit()

const Rules = preload("res://scripts/rules.gd")
