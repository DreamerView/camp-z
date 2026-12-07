extends SceneTree
func _initialize() -> void:
	go.call_deferred()
func go() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	game.start_game()
	game.sound_on = false
	game.gold = 5000
	game.hero_at = Vector2(0, 3.3)
	preload("res://build/check-squad.gd").add_fighters(game, game.Rules.SQUAD_MAX)
	game.start_night()
	for i in 40:
		game.spawn_enemy()
	var times := []
	var last := Time.get_ticks_usec()
	for i in 400:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	var spikes := []
	for i in times.size():
		if times[i] > 40: spikes.append("%d:%.0f" % [i, times[i]])
	print("SPIKES ", spikes)
	times.sort()
	print("SQUAD fighters=%d enemies=%d median=%.1f p95=%.1f worst=%.1f" % [game.squad.fighters.size(), game.enemies.size(), times[200], times[380], times[399]])
	quit()
