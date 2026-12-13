extends SceneTree
## Windowed QA capture of the four fence tiers in the live shelter.
const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	game.ui.root.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	DirAccess.make_dir_recursive_absolute("res://build/qa/watch-posts")
	game.gold = 99999
	var views := {
		"top": [Vector3(0, 23, 7), Vector3(0, 0, 0)],
		"gate": [Vector3(0, 4.8, 20), Vector3(0, 1.8, 7)],
		"left": [Vector3(-21, 5.8, 1), Vector3(-7.6, 2, 0)],
		"right": [Vector3(21, 5.8, 1), Vector3(7.6, 2, 0)],
		"rear": [Vector3(0, 5.8, -21), Vector3(0, 2, -7.6)],
		"corner": [Vector3(12.6, 4.8, 11.8), Vector3(8.3, 2.5, 8.3)],
		"side-post": [Vector3(-13, 4.6, 3.4), Vector3(-8.3, 2.5, 0)],
	}
	for level in range(1, 5):
		if level > 1:
			assert(game.upgrade_structure("fence"))
			game.camp.step(100.0)
		game.camp_guards.step_sentries(game, 10.0, true, false)
		game.world.light_for_night(false, 20.0)
		for view in views:
			await save(level, view, game, views[view])
		game.world.light_for_night(true, 20.0)
		await save(level, "night", game, views.top)
	print("PASS 32 watch post captures")
	quit()

func save(level: int, view: String, game, points: Array) -> void:
	var at := Rules.camp_3d(Vector3.ZERO)
	game.camp_status.hide()
	game.world.camera.look_at_from_position(at + points[0], at + points[1])
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png("res://build/qa/watch-posts/%d-%s.png" % [level, view]) == OK)
