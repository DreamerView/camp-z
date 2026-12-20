extends SceneTree

func _initialize() -> void:
	create_timer(25.0).timeout.connect(func(): quit(8))
	verify.call_deferred()

func verify() -> void:
	var args := OS.get_cmdline_user_args()
	var scene = load("res://main.tscn")
	load("res://scripts/hud.gd").force_touch = args.has("--touch")
	var game = scene.instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_process(false)
	game.sound_on = false
	game.tutorial = null
	game.paused = false
	game.ui.hide_menu()
	var camp: CampState = game.camp
	var journal: Control = game.ui.camp_menu
	var panels: Array[String] = []
	for sid in camp.fence_def_order:
		if camp.fence_segments[sid].kind == "panel":
			panels.append(sid)
	assert(panels.size() >= 4)
	var first := panels[0]
	var second := panels[3]
	var first_at: Vector2 = camp.fence_segments[first].center
	var second_at: Vector2 = camp.fence_segments[second].center
	assert(first_at.distance_to(second_at) > 2.1)
	camp.damage_fence_segment(first, 100000.0)
	camp.damage_fence_segment(second, 100000.0)
	game.hero_at = first_at + Vector2.UP * 2.0
	game.set_camp_menu(true)
	assert(journal.breach_alert.visible)
	assert(journal.breach_alert.text.contains("Проломы ограждения: 2"))
	assert(journal.breach_alert.text.contains("К ближайшему: Ю, 2 м · ремонт $%d" % game.fence_segment_price(first)))
	if DisplayServer.get_name() != "headless" and not args.is_empty():
		await process_frame
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(str(args[0])) == OK)
	game.hero_at = second_at + Vector2.LEFT
	game.ui.refresh()
	assert(journal.breach_alert.text.contains("К ближайшему: В, 1 м · ремонт $%d" % game.fence_segment_price(second)))
	camp.repair_fence_segment(second)
	game.ui.refresh()
	assert(journal.breach_alert.text.contains("Проломы ограждения: 1"))
	assert(not journal.breach_alert.text.contains("К ближайшему: В, 1 м"))
	camp.repair_fence_segment(first)
	game.ui.refresh()
	assert(not journal.breach_alert.visible)
	print("PASS journal updates nearest breach, compass bearing, distance and repair price after movement and repairs")
	game.queue_free()
	await process_frame
	quit()
