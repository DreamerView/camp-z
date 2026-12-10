extends SceneTree
# The military outpost (camp level 3, ADR-0023): top view, the gate, the barracks, the workshop, a watchtower, the
# fence, day and night (build/qa/camp3-*.png). Runs with a window: godot --path . --script res://build/capture-camp-3.gd
const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	for i in 40:
		await process_frame
	game.start_game()
	game.sound_on = false
	game.ui.signal_panel.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.set_physics_process(false)
	game.gold = 5000
	game.upgrade_structure("hq")
	game.camp.step(999.0)
	game.upgrade_camp()
	game.camp.step(999.0)
	game.upgrade_structure("hq")
	game.camp.step(999.0)
	game.upgrade_camp()
	game.camp.step(999.0)
	assert(game.camp.camp_level == 3)
	game.show_camp()
	for i in 60:
		game.camp_guards.step(game, game.camp, 0.1)
	game.place_hero(Rules.CAMP_AT + Vector2(-1.2, 15.5))
	var views := {
		"top": [Vector3(0.0, 34.0, 9.0), Vector3(0, 0, 0)],
		"gate": [Vector3(-2.0, 4.5, 21.0), Vector3(-2.0, 1.0, 10.0)],
		"barracks": [Vector3(1.0, 3.2, -2.0), Vector3(4.5, 1.2, -9.5)],
		"workshop": [Vector3(-4.0, 3.0, 2.5), Vector3(-10.5, 1.0, 1.8)],
		"tower": [Vector3(5.0, 4.0, 4.0), Vector3(10.6, 2.5, 10.6)],
		"post": [Vector3(8.2, 4.4, 8.4), Vector3(10.65, 3.9, 10.8)],
		"fence": [Vector3(19.0, 3.0, 4.0), Vector3(12.0, 1.0, -4.0)],
	}
	for night in [false, true]:
		if night:
			game.start_night()
			game.enemies.clear()
		for frame in 30:
			game.world.light_for_night(night, 0.2)
		for view in views:
			await save("camp3-%s-%s" % [view, "night" if night else "day"], game, views[view][0], views[view][1])
	print("PASS camp level 3 frames")
	quit()

func save(file: String, game, eye: Vector3, target: Vector3) -> void:
	var at := Rules.camp_3d(Vector3.ZERO)
	game.camp_status.hide()
	game.world.camera.look_at_from_position(at + eye, at + target)
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % file) == OK)
