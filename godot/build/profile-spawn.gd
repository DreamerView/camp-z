extends SceneTree
# Cost of spawn_enemy / kill_enemy per kind, first and repeated (finds per-spawn hitches).
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.warm_up()
	for i in 5:
		await process_frame
	game.start_game()
	game.sound_on = false
	game.night = 6
	for i in 3:
		await process_frame
	for kind in game.Rules.ENEMIES:
		var line := "%-16s" % kind
		for n in 4:
			var t := Time.get_ticks_usec()
			game.spawn_enemy(kind)
			var spawn := (Time.get_ticks_usec() - t) / 1000.0
			await process_frame
			var t2 := Time.get_ticks_usec()
			await process_frame
			var frame := (Time.get_ticks_usec() - t2) / 1000.0
			t = Time.get_ticks_usec()
			game.kill_enemy(game.enemies.size() - 1, game.enemies[-1])
			var kill := (Time.get_ticks_usec() - t) / 1000.0
			line += "  spawn %5.1f frame %5.1f kill %4.1f |" % [spawn, frame, kill]
		print(line)
	var t3 := Time.get_ticks_usec()
	for i in 60:
		game.spark(Vector2(randf(), randf()), 1.0, 0.1)
	print("60 sparks %.1f ms" % ((Time.get_ticks_usec() - t3) / 1000.0))
	t3 = Time.get_ticks_usec()
	for i in 30:
		game.ui.refresh()
	print("30 ui.refresh %.1f ms" % ((Time.get_ticks_usec() - t3) / 1000.0))
	quit()
