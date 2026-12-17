extends SceneTree
func _initialize() -> void:
	test.call_deferred()
func test() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while not menu.ready_to_play() and Engine.get_process_frames() < 3600:
		await process_frame
	if not menu.ready_to_play():
		printerr("Native Game.loaded never completed")
		quit(1)
		return
	menu.show_progress()
	if menu.start_button.disabled or menu.meter.visible:
		printerr("Loaded game must activate Play and hide in-menu meter")
		quit(1)
		return
	menu.game.content_ready = false
	menu.show_progress()
	if menu.ready_to_play() or not menu.start_button.disabled or not menu.meter.visible:
		printerr("Mandatory content must still gate Play")
		quit(1)
		return
	menu.game.content_ready = true
	menu.game.live_menu_draw_pending = true
	menu.show_progress()
	if menu.ready_to_play() or not menu.start_button.disabled:
		printerr("Pending first draw must still gate Play")
		quit(1)
		return
	menu.game.live_menu_draw_pending = false
	menu.show_progress()
	if not menu.ready_to_play() or menu.start_button.disabled or menu.meter.visible:
		printerr("Both gates complete but Play not ready")
		quit(1)
		return
	print("PASS native Game.loaded and Play gate on required archive and real draw")
	quit()
