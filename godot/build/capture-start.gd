extends SceneTree
# The start screen: the menu over the first camp level with the chosen hero (build/qa/start-menu.png),
# then the first moment of a run (build/qa/start-game.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 3:
		await process_frame
	await save("start-loading")      # the start button still counts what is loaded
	for i in 40:
		await process_frame
	await save("start-menu")
	game.ui.hide_menu() if game.ui.has_method("hide_menu") else null
	game.start_game()
	game.sound_on = false
	game.ui.signal_panel.hide()
	for i in 20:
		await physics_frame
	await save("start-game")
	print("PASS: start captures")
	quit()

func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
