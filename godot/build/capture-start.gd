extends SceneTree
# The start: the still menu (build/qa/start-menu.png), the dark loading screen after "Начать игру" pressed early
# (start-loading.png), then the first moment of the run (start-game.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	await save("start-menu")
	for i in 4:
		await process_frame
	menu.start()
	for i in 4:
		await process_frame
	await save("start-loading")
	while menu.game == null or not menu.game.active:
		await process_frame
	menu.game.sound_on = false
	menu.game.ui.signal_panel.hide()
	await create_timer(1.0).timeout
	await save("start-game")
	print("PASS: start captures")
	quit()

func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
