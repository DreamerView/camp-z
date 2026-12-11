extends SceneTree
# The level-3 workshop bench close-up (ADR-0023): front and back views, day (build/qa/workbench-*.png).
#   godot --path . --script res://build/capture-workbench.gd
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
	game.gold = 99999
	for step in 2:
		game.upgrade_structure("hq")
		game.camp.step(999.0)
		game.upgrade_camp()
		game.camp.step(999.0)
	await save("workbench-front", game, Vector3(-8.0, 1.5, 1.7), Vector3(-11.4, 0.8, 1.8))
	await save("workbench-close", game, Vector3(-9.7, 1.35, 1.75), Vector3(-11.5, 0.95, 1.8))
	await save("workbench-wide", game, Vector3(-6.0, 2.6, -3.5), Vector3(-11.0, 0.7, 1.8))
	print("PASS workbench frames")
	quit()

func save(file: String, game, eye: Vector3, target: Vector3) -> void:
	var at := Rules.camp_3d(Vector3.ZERO)
	game.camp_status.hide()
	game.world.camera.look_at_from_position(at + eye, at + target)
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % file) == OK)
