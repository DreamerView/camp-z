extends SceneTree
func _initialize():
	run.call_deferred()
func run():
	seed(7182)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.invincible = 99999.0
	game.camp.fortify(99999.0)
	game.phase_time = 99999.0
	game.squad.fighters.clear()
	for i in 170:
		game.spawn_enemy("zombie")
		var e = game.enemies[-1]
		e.at = Vector2(8.0 + (i % 17) * 0.7, -12.0 + (i / 17) * 0.7)
		e.node.position = game.World.to_3d(e.at)
		e.speed = 0.0
	var samples: Array[float] = []
	var detection_samples: Array[float] = []
	for frame in 600:
		var began = Time.get_ticks_usec()
		game.tick(1.0 / 60.0)
		samples.append((Time.get_ticks_usec() - began) / 1000.0)
		began = Time.get_ticks_usec()
		if game.get("detection") != null:
			game.detection.step(game, 1.0 / 60.0)
		detection_samples.append((Time.get_ticks_usec() - began) / 1000.0)
	samples.sort()
	detection_samples.sort()
	print("PROFILE 170 enemies 600 steps tick p95=%.3f p99=%.3f max=%.3f detection p95=%.3f p99=%.3f max=%.3f" % [samples[570],samples[594],samples[-1],detection_samples[570],detection_samples[594],detection_samples[-1]])
	quit()
