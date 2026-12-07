extends SceneTree
## Time the first recruitment after the world and its assets have loaded.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	var person = game.squad.waiting[0]
	game.place_hero(person.at + Vector2(0.12, 0))
	game.hero_floor = person.floor_height
	await process_frame
	var start := Time.get_ticks_usec()
	game.recruit_nearby()
	var ms := (Time.get_ticks_usec() - start) / 1000.0
	assert(game.squad.fighters.has(person))
	print("RECRUIT first action %.2f ms" % ms)
	quit()
