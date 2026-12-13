extends SceneTree
# Camp level 1 "Убежище" (ADR-0030): top view, the gate from outside, the shelter, the weapon stall and the
# rest area, day and night (build/qa/camp1-*.png). Windowed: godot --path . --script res://build/capture-camp1.gd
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
	if "--medical-upgrades" in OS.get_cmdline_user_args():
		game.ui.root.hide()
		game.gold = 9999
		for level in range(2, 5):
			assert(game.upgrade_structure("medpost"))
			game.camp.step(100.0)
			await save("camp1-medpost-%d" % level, game, Vector3(1.1, 2.0, 0.0), Vector3(6, 1.25, -0.5))
		quit()
		return
	if "--building-menus" in OS.get_cmdline_user_args():
		for view in [["command", Vector2(0, -4.92)], ["armory", Vector2(-4.05, -0.5)],
				["medical", Vector2(4.45, 0.5)], ["supply", Vector2(-3.35, -5.25)]]:
			game.place_hero(Rules.CAMP_AT + view[1])
			game.interact_nearby()
			assert(game.camp_menu_open)
			await save("camp1-menu-" + view[0], game, Vector3(2.0, 3.5, 1.5), Vector3(0, 1.0, -5.0))
			game.set_camp_menu(false)
		quit()
		return
	if "--fence-upgrades" in OS.get_cmdline_user_args():
		game.ui.root.hide()
		game.gold = 9999
		for level in range(2, 5):
			assert(game.upgrade_structure("fence"))
			game.camp.step(100.0)
			await save("camp1-fence-%d" % level, game, Vector3(0, 4.0, 16.0), Vector3(0, 1.0, 6.5))
			if level >= 3:
				await save("camp1-fence-%d-inside" % level, game, Vector3(2.0, 2.2, 1.5), Vector3(-7.65, 1.5, 0))
		quit()
		return
	var views := {
		"top": [Vector3(0.0, 19.0, 4.0), Vector3(0, 0, 0.5)],
		"gate": [Vector3(0.0, 1.9, 13.0), Vector3(0, 1.1, 5.0)],
		"command": [Vector3(0.3, 1.7, -1.2), Vector3(0, 1.0, -5.3)],
		"weapon": [Vector3(-2.2, 1.7, -0.5), Vector3(-5.7, 1.0, -0.5)],
		"medical": [Vector3(2.4, 1.7, -0.5), Vector3(5.8, 1.0, -0.5)],
		"cooking": [Vector3(-2.4, 1.7, 3.2), Vector3(-5.2, 0.7, 4.4)],
		"guard": [Vector3(2.6, 1.8, 4.2), Vector3(5.6, 1.0, 5.6)],
		"supply": [Vector3(-2.4, 1.7, -4.2), Vector3(-5.2, 0.8, -6.0)],
	}
	for night in [false, true]:
		if night:
			for frame in 30:
				game.world.light_for_night(true, 0.2)
		for view in views:
			await save("camp1-%s-%s" % [view, "night" if night else "day"], game, views[view][0], views[view][1])
	print("PASS camp level 1 frames")
	quit()

func save(file: String, game, eye: Vector3, target: Vector3) -> void:
	var at := Rules.camp_3d(Vector3.ZERO)
	game.camp_status.hide()
	game.world.camera.look_at_from_position(at + eye, at + target)
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % file) == OK)
