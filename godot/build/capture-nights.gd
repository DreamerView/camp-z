extends SceneTree
# Night banner, chips, boss bar and atmosphere for a few night kinds (build/qa/nights-*.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.run_seed = 99
	game.start_game()
	game.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.sound_on = false
	game.ui.signal_panel.hide()
	for kinds in [["blood"], ["fog"], ["black"], ["golden"], ["mutant", "siege", "blood"]]:
		if game.phase == "night":
			game.start_day()
			if not game.perk_choices.is_empty(): game.pick_perk(game.perk_choices[0])
		game.clear_field()
		game.phase = "day"
		game.night = 12
		game.nights.force(PackedStringArray(kinds))
		game.start_night()
		for i in 40:
			game.world.light_for_night(true, 0.25)
		game.world.aim_headlamp(Vector3(0, 0, 2.85))
		for i in 6:
			game.spawn_enemy("mutant" if kinds.has("mutant") and i == 0 else "")
		for e in game.enemies:
			e.at = e.at * 0.25
			e.node.position = game.World.to_3d(e.at)
		game.ui.refresh()
		await create_timer(0.6).timeout
		await save("nights-" + "-".join(kinds))
	print("PASS: night captures")
	quit()

func save(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
