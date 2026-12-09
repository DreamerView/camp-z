extends SceneTree
# Where the nodes a night leaves behind live (WEB_FIRST_AUDIT #17): the scene's nodes counted by parent and
# class at day, after one night wave (the profile-stats scenario) and after a second one. Bounded pools show
# as a step after the first night and no growth after the second.
#   godot --headless --path . --fixed-fps 60 -s build/probe-night-nodes.gd
var game

func census() -> Dictionary:
	var counts := {}
	for node in root.find_children("*", "", true, false):
		var parent := node.get_parent()
		var key := "%s/%s" % [parent.name if parent != null else "-", node.get_class()]
		counts[key] = int(counts.get(key, 0)) + 1
	return counts

func night() -> void:
	game.phase_time = 0.0
	for i in 120:
		await process_frame
	game.night = 6
	game.remaining = 80
	game.spawn_interval = 0.05
	game.auto_aim = true
	for i in 60 * 12:
		await process_frame
	game.remaining = 0
	for i in range(game.enemies.size() - 1, -1, -1):
		game.kill_enemy(i, game.enemies[i])
	game.phase_time = 0.0
	for i in 60 * 14:
		await process_frame

func report(label: String, before: Dictionary, after: Dictionary) -> void:
	var rows := []
	for key in after:
		var grown := int(after[key]) - int(before.get(key, 0))
		if grown != 0:
			rows.append([grown, key])
	for key in before:
		if not after.has(key):
			rows.append([-int(before[key]), key])
	rows.sort_custom(func(a, b): return absi(a[0]) > absi(b[0]))
	var total := 0
	for row in rows:
		total += row[0]
	print("NODES %s %+d" % [label, total])
	for row in rows.slice(0, 14):
		print("  %+4d  %s" % [row[0], row[1]])

func _initialize() -> void:
	run.call_deferred()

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
	var day := census()
	await night()
	var first := census()
	await night()
	var second := census()
	report("day -> after night 1", day, first)
	report("night 1 -> night 2", first, second)
	quit()
