extends SceneTree
# Renders the start menu's still background (assets/ui/menu_background.jpg): the first camp from the menu
# camera, without the interface or the menu hero (the player picks the hero on the menu card).
# godot --path . -s build/capture-menu-background.gd --resolution 1920x1080
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.ui.hide()
	for child in game.field.get_children():
		if child.get_meta("menu_hero", false):
			child.queue_free()
	for i in 60:
		await process_frame
	for i in 3:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_jpg("res://assets/ui/menu_background.jpg", 0.86) == OK)
	print("PASS: menu background %dx%d" % [shot.get_width(), shot.get_height()])
	quit()
