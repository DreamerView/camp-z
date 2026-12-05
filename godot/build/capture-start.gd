extends SceneTree
# The start: the still picture (build/qa/start-still.png), the live camp under the card once the game is built
# (start-menu.png), the dark loading screen after "Начать игру" pressed early (start-loading.png), then the
# first moment of the run (start-game.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	await save("start-still")
	while menu.game == null:
		await process_frame
	menu.game.sound_on = false
	await create_timer(1.6).timeout
	await save("start-menu")
	if menu.ready_to_play():
		print("note: everything already loaded, no loading screen to capture")
	menu.start()
	for i in 4:
		await process_frame
	await save("start-loading")
	while not menu.game.active:
		await process_frame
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
