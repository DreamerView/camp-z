extends SceneTree
# The vitals panel with the stamina bar: full, then winded (build/qa/stamina-*.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	game.stamina = 64.0
	await save("stamina-full")
	game.stamina = 12.0
	game.winded = true
	await save("stamina-winded")
	print("PASS: stamina captures")
	quit()

func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	shot.crop(420, 260)
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
