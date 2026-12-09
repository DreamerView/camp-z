extends SceneTree
# Spawn cost of an enemy from scratch and from the body pool (Game.pooled_enemy), per kind, averaged.
#   godot --headless --path . -s build/profile-pool.gd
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
	await process_frame
	for kind in ["zombie", "zombie_dog", "hunter" if game.Rules.ENEMIES.has("hunter") else "zombie_hunter", "tank"]:
		var fresh := 0.0
		var pooled := 0.0
		var n := 8
		for i in n:
			game.enemy_pool.clear()
			var t := Time.get_ticks_usec()
			game.spawn_enemy(kind)
			fresh += Time.get_ticks_usec() - t
			game.kill_enemy(game.enemies.size() - 1, game.enemies[-1])
			for corpse in game.corpses:
				corpse.life = 0.0
			game.step_enemies(0.001)
			t = Time.get_ticks_usec()
			game.spawn_enemy(kind)
			pooled += Time.get_ticks_usec() - t
			game.kill_enemy(game.enemies.size() - 1, game.enemies[-1])
			for corpse in game.corpses:
				corpse.life = 0.0
			game.step_enemies(0.001)
			await process_frame
		print("%-14s new %.2f ms  pooled %.2f ms" % [kind, fresh / 1000.0 / n, pooled / 1000.0 / n])
	quit()
