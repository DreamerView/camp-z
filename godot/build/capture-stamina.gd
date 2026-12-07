extends SceneTree
# In-game HUD at full stamina, while recovering, and while winded (build/qa/hud-stamina-*.png).
const Hud = preload("res://scripts/hud.gd")

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var args := OS.get_cmdline_user_args()
	var layout := args[0] if not args.is_empty() else "desktop"
	Hud.force_touch = layout != "desktop"
	var viewport_sizes := {"desktop": Vector2i(1152, 648), "touch": Vector2i(844, 420), "wide-touch": Vector2i(1152, 540)}
	root.size = viewport_sizes.get(layout, viewport_sizes.desktop)
	var game = load("res://main.tscn").instantiate()
	game.profile_path = "user://stamina-preview.cfg"
	root.add_child(game)
	game.hero_id = "ranger"
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	game.quality.choose("low")
	game.ability.ready_at = game.ability.now() + 57.8
	game.ui.signal_panel.hide()
	game.ui.refresh()
	if layout == "desktop":
		await save("desktop-full")
	game.stamina = 64.0
	game.ui.refresh()
	await save(layout + "-compact")
	game.ui.toggle_ability_details()
	game.ui.refresh()
	await save(layout + "-expanded")
	if layout == "desktop":
		game.stamina = 12.0
		game.winded = true
		game.ui.refresh()
		await save("desktop-winded")
	print("PASS: stamina captures")
	quit()

func save(name: String) -> void:
	for i in 8:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/hud-stamina-%s.png" % name) == OK)
