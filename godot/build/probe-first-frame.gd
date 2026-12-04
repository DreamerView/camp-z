extends SceneTree
func _initialize() -> void:
	go.call_deferred()
func go() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 40:
		await process_frame
	var hide_ui := OS.get_cmdline_user_args().has("noui")
	if hide_ui:
		game.ui.visible = false
	game.start_game()
	var last := Time.get_ticks_usec()
	var out := []
	for i in 6:
		await process_frame
		var now := Time.get_ticks_usec()
		out.append("%.0f" % ((now - last) / 1000.0))
		last = now
	print("FIRST_FRAMES ui_hidden=%s %s" % [hide_ui, out])
	quit()
