extends SceneTree
# First-session hitches: run with the shader cache deleted (a new player, a new browser). Menu warm-up, start,
# a look all round (car, forest), nights with every kind (golden glow, mutant, fog, dogs), a tent upgrade with its guard.
# Prints every frame over 30 ms with what happened in it.
#   rm -r "%APPDATA%/Godot/app_userdata/Camp Z- Last Night 3D/shader_cache"; godot --path . -s build/profile-hitches.gd
var game
var last := 0
var label := "boot"
var spikes: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func frame() -> void:
	await process_frame
	var now := Time.get_ticks_usec()
	if last > 0 and (now - last) / 1000.0 > 30.0:
		var kinds := []
		for e in game.enemies.slice(-3):
			kinds.append(e.kind + ("*" if e.golden else ""))
		spikes.append("SPIKE %-14s %6.1f ms  enemies=%d last=%s" % [label, (now - last) / 1000.0, game.enemies.size(), kinds])
	last = now

func wait(name: String, seconds: float) -> void:
	label = name
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await frame()

func run() -> void:
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.streamed() or game.world.staging():
		await frame()
	await wait("menu", 1.0)
	game.start_game()
	game.sound_on = false
	game.invincible = 99999.0
	await wait("start", 1.5)
	for i in 120:
		label = "look round %d" % i
		game.world.camera.orbit(Vector2(30, 0))
		await frame()
	game.hero_at = Vector2(6, 2)
	await wait("by car", 1.0)
	game.gold = 999
	game.camp.start_upgrade("hq")
	game.camp.step(9999.0)
	await wait("tent upgraded, guard reports", 1.0)
	for kinds in [["normal"], ["wild"], ["golden"], ["fog"], ["mutant"], ["black"], ["blood", "siege"]]:
		if game.phase == "night":
			game.start_day()
			if not game.perk_choices.is_empty(): game.pick_perk(game.perk_choices[0])
		game.clear_field()
		game.phase = "day"
		game.night = 8
		game.nights.force(PackedStringArray(kinds))
		game.start_night()
		game.spawn_interval = 0.12
		if kinds.has("mutant"):
			game.mutant_at = game.remaining
		await wait("+".join(kinds), 4.0)
		label = "look " + "+".join(kinds)
		for i in 60:
			game.world.camera.orbit(Vector2(60, 0))
			await frame()
	for line in spikes:
		print(line)
	print("PASS: hitch profile, %d spikes" % spikes.size())
	quit()
