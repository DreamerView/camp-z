extends SceneTree
const Profile = preload("res://scripts/player_profile.gd")


func _initialize() -> void:
	create_timer(45.0).timeout.connect(func(): quit(9))
	verify.call_deferred()

func verify() -> void:
	var args := OS.get_cmdline_user_args()
	assert(not args.is_empty() and ProjectSettings.globalize_path("user://").replace("\\", "/").contains("/test-userdata/quick-solo-"), "Use an isolated APPDATA")
	var hud = load("res://scripts/hud.gd")
	hud.force_touch = args.has("touch")
	assert(Profile.save("QA"))
	Profile.remember_solo("ranger", "hardcore", "summer")
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	assert(menu.tutorial_offer_needed() and menu.quick_solo_button == null, "first-run tutorial offer is not bypassed")
	Profile.mark_tutorial_answered()
	assert(menu.quick_solo_settings().is_empty(), "pending ranger story is not bypassed")
	menu.settings.set_value("story", "ranger_intro", true)
	menu.settings.set_value("story", "doctor_intro", true)
	assert(menu.settings.save(menu.SAVE_PATH) == OK)
	Profile.remember_solo("invalid", "hard", "winter")
	assert(menu.quick_solo_settings().is_empty(), "invalid previous preference is ignored")
	assert(menu.quick_solo_button == null)
	await wait_ready(menu)
	menu.open_heroes()
	menu.choose_hero("doctor")
	menu.choose_difficulty("hard")
	menu.play_selected()
	menu.confirm_run_season(2)
	assert(menu.game.active)
	var last := Profile.last_solo()
	assert(last.hero == "doctor" and last.difficulty == "hard" and last.season == "winter")
	await process_frame
	menu.game.exit_to_menu()
	await wait_ready(menu)
	var shot := args[0]
	assert(menu.quick_solo_button != null and menu.quick_solo_button.is_visible_in_tree() and not menu.quick_solo_button.disabled)
	assert(menu.quick_solo_button.get_node("Title").text == "БЫСТРАЯ ИГРА")
	await process_frame
	var row: Control = menu.quick_solo_button.get_parent()
	var footer: Control = menu.record_line.get_parent()
	assert(row.get_child(row.get_child_count()-1).get_global_rect().end.y < footer.get_global_rect().position.y, "menu rows stay above footer")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(shot) == OK)
	# Browse other settings and return without starting a run. Quick still uses the last played configuration.
	menu.open_heroes()
	menu.choose_hero("ranger")
	menu.choose_difficulty("easy")
	menu.show_home()
	menu.quick_solo_button.pressed.emit()
	for i in 60:
		if menu.game.active:
			break
		await process_frame
	assert(menu.game.active and menu.game.tutorial == null)
	assert(menu.game.hero_id == "doctor" and menu.game.run_difficulty == "hard" and menu.game.world.season == 2)
	assert(Profile.last_solo() == last)
	print("PASS: isolated %s menu, no first-run bypass, validates snapshot and starts with last played solo settings" % ("touch" if hud.force_touch else "desktop"))
	menu.queue_free()
	await process_frame
	quit()

func wait_ready(menu) -> void:
	for i in 4000:
		if menu.ready_to_play():
			await process_frame
			return
		await process_frame
	assert(false, "menu readiness timed out")
