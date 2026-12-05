extends SceneTree
# The start: the still menu over the first camp level (build/qa/start-menu.png), the dark loading screen after
# "Начать игру" (start-loading.png), then the first moment of the run (start-game.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 40:
		await process_frame
	await save("start-menu")
	game.sound_on = false
	game.request_start()
	for i in 6:
		await process_frame
	await save("start-loading")
	while not game.active:
		await process_frame
	game.ui.signal_panel.hide()
	await create_timer(1.0).timeout
	await save("start-game")
	print("PASS: start captures")
	quit()

func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
