extends SceneTree
# The HUD's health, armour and stamina icons at 1x and 3x pixel density (a 3x window: the UI stretches with it, as on
# a DPR 3 phone): build/qa/hud-icons-<tag>-<scale>x.png, cropped to the hero panel and the stamina bar.
#   godot --path . -s build/capture-hud-icons.gd -- <tag>
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var args := OS.get_cmdline_user_args()
	var tag := args[0] if not args.is_empty() else "now"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/qa"))
	for scale in [1, 3]:
		root.content_scale_size = Vector2i(1152, 648)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.size = Vector2i(1152, 648) * scale
		var game = load("res://main.tscn").instantiate()
		game.profile_path = "user://icons-preview.cfg"
		root.add_child(game)
		game.hero_id = "ranger"
		game.sound_on = false
		game.start_game()
		game.set_physics_process(false)
		game.stamina = 64.0
		game.armor = 30.0
		game.ui.refresh()
		for i in 12:
			await process_frame
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		var hero: Control = game.ui.health
		var bolt: Control = game.ui.stamina_panel
		for item in [["hero", hero.get_parent()], ["stamina", bolt]]:
			var rect := Rect2i(item[1].get_global_rect().grow(6.0)) 
			rect = Rect2i(rect.position * scale, rect.size * scale).intersection(Rect2i(Vector2i.ZERO, shot.get_size()))
			shot.get_region(rect).save_png("res://build/qa/hud-icons-%s-%s-%dx.png" % [tag, item[0], scale])
		print("saved %dx %s" % [scale, shot.get_size()])
		game.queue_free()
		await process_frame
	quit()
