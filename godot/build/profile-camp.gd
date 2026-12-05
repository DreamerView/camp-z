extends SceneTree
# Freeze audit, part 5: the camp upgrade frame by frame (press, fade out, swap, settle, fade in), three upgrades
# in a row, in a real window. Prints every frame over 20 ms with the transition state it fell in.
#   godot --path . --rendering-driver opengl3 -s build/profile-camp.gd
var game

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(1280, 720)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	menu.start()
	for i in 120:
		await process_frame
	game.invincible = 99999.0
	game.gold = 99999
	for n in 3:
		game.place_hero(game.camp_level().interact_point() + Vector2(0.4, 0.4))
		for i in 30:
			await process_frame
		var t := Time.get_ticks_usec()
		game.upgrade_base()
		print("UPGRADE %d: press %.1f ms (state %s)" % [n + 2, (Time.get_ticks_usec() - t) / 1000.0, game.camp_site.state])
		var last := Time.get_ticks_usec()
		var state: String = game.camp_site.state
		var end := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < end:
			await process_frame
			var now := Time.get_ticks_usec()
			var ms := (now - last) / 1000.0
			last = now
			if ms > 20.0:
				print("  frame %6.1f ms  state %-8s (before: %s)  alpha %.2f" % [ms, game.camp_site.state, state, game.camp_site.overlay.color.a])
			state = game.camp_site.state
		print("  done, level %d" % game.base_level)
	quit()
