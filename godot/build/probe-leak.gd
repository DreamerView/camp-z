extends SceneTree
var game
func _initialize() -> void:
	run.call_deferred()
func tree_count() -> int:
	var n := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var x: Node = stack.pop_back()
		n += 1
		stack.append_array(x.get_children())
	return n
func run() -> void:
	seed(11)
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while menu.game == null or not menu.game.loaded():
		await process_frame
	game = menu.game
	menu.start()
	for i in 60:
		await process_frame
	game.invincible = 999999.0
	game.camp.fortify(99999.0)
	print("DAY nodes %d tree %d orphans %d objects %d" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT), tree_count(), Node.get_orphan_node_ids().size(), Performance.get_monitor(Performance.OBJECT_COUNT)])
	for night in 7:
		game.phase_time = 0.0
		for i in 120:
			await process_frame
		game.remaining = 60
		game.spawn_interval = 0.05
		game.auto_aim = true
		for i in 600:
			await process_frame
		game.remaining = 0
		for i in range(game.enemies.size() - 1, -1, -1):
			game.kill_enemy(i, game.enemies[i])
		game.phase_time = 0.0
		for i in 60 * 14:
			await process_frame
		print("  drops %d effects %d pool fx %d tracers %d corpses %d guards %d" % [game.drops.size(), game.effects.size(), game.effect_pool.size(), game.tracer_pool.size(), game.corpses.size(), game.camp_guards.alive().size()])
		print("NIGHT %d nodes %d tree %d orphans %d objects %d" % [night + 1, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), tree_count(), Node.get_orphan_node_ids().size(), Performance.get_monitor(Performance.OBJECT_COUNT)])
	quit()
