extends SceneTree
# The survivors' camp (camp level 2, ADR-0018): top view, the entrance, the zones, day and night
# (build/qa/camp2-*.png). Runs with a window (not headless): godot --path . --script res://build/capture-camp-2.gd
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
	await save("camp2-level1-top", game, Vector3(0.0, 24.0, 6.0), Vector3.ZERO)
	game.gold = 5000
	game.upgrade_structure("hq")
	game.camp.step(999.0)
	game.upgrade_camp()
	game.camp.step(999.0)
	game.place_hero(Rules.CAMP_AT + Vector2(-0.4, 12.0))
	var views := {
		"top": [Vector3(0.0, 24.0, 6.0), Vector3(0, 0, 0)],
		"entrance": [Vector3(-1.0, 4.0, 17.0), Vector3(0, 0.6, 5.0)],
		"medical": [Vector3(-1.5, 3.2, -2.5), Vector3(-7.0, 0.6, -6.5)],
		"armory": [Vector3(3.0, 2.6, 2.5), Vector3(7.5, 0.6, -2.2)],
		"guard": [Vector3(1.0, 3.0, 2.0), Vector3(6.5, 0.4, 7.0)],
		"generator": [Vector3(-2.5, 2.6, 3.0), Vector3(-7.6, 0.3, 6.5)],
	}
	for night in [false, true]:
		if night:
			game.start_night()
			game.enemies.clear()
		for frame in 30:
			game.world.light_for_night(night, 0.2)
		for view in views:
			await save("camp2-%s-%s" % [view, "night" if night else "day"], game, views[view][0], views[view][1])
	print("PASS camp level 2 frames")
	quit()

func save(file: String, game, eye: Vector3, target: Vector3) -> void:
	var at := Rules.camp_3d(Vector3.ZERO)
	game.camp_status.hide()
	game.world.camera.look_at_from_position(at + eye, at + target)
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % file) == OK)
