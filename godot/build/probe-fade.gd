extends SceneTree
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	for i in 10:
		await process_frame
	var o: ColorRect = game.camp_site.overlay
	game.gold = 1000
	game.hero_at = game.camp_level().interact_point() + Vector2(1, 0)
	game.upgrade_base()
	while game.camp_site.state == "fade_out":
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var sum := 0.0
	for y in range(0, img.get_height(), 40):
		for x in range(0, img.get_width(), 40):
			sum += img.get_pixel(x, y).v
	print("FADE state=", game.camp_site.state, " alpha=", o.color.a, " visible=", o.is_visible_in_tree(), " rect=", o.get_global_rect(), " mean=", sum / ((img.get_height() / 40 + 1) * (img.get_width() / 40 + 1)))
	quit()
