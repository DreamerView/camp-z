extends SceneTree

const Profile = preload("res://scripts/player_profile.gd")
const Hud = preload("res://scripts/hud.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	assert(OS.get_environment("CAMPZ_TEST_ISOLATED") == "1", "run with a fresh temporary AppData; this test writes a local nickname")
	Hud.force_touch = true
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	for i in 12:
		await process_frame
	assert(Profile.saved_name().is_empty())
	assert(menu.profile_page.visible and not menu.home.visible and not menu.hero_page.visible)
	assert(menu.profile_field.max_length == 10 and Profile.clean("ЕщёОдинНик012345") == "ЕщёОдинНик")
	assert(menu.profile_skip.visible and not menu.profile_back.visible)
	menu.close_profile() # The visible startup options are Save and Continue as «Игрок».
	menu.open_heroes()
	menu.play_selected()
	assert(menu.profile_page.visible and not menu.game.active and not menu.waiting)
	menu._save_player_name("   ")
	assert(menu.profile_page.visible and menu.profile_error.visible and Profile.saved_name().is_empty())
	menu.close_profile()
	assert(menu.hero_page.visible and not menu.game.active)
	menu.open_heroes()
	menu.play_selected()
	await process_frame
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	tap.position = menu.profile_field.get_global_rect().get_center()
	menu._input(tap)
	assert(menu.profile_field.has_focus(), "mobile field comes into focus on a tap")
	menu.close_profile()
	menu.show_settings()
	menu.profile_option.pressed.emit()
	menu.profile_field.text = "  Темир  "
	menu.profile_save.pressed.emit()
	assert(menu.utility.visible and Profile.saved_name() == "Темир")
	assert(menu.game.player_display_name() == "Темир")
	var config := ConfigFile.new()
	assert(config.load(Profile.PATH) == OK and config.get_value("player", "name") == "Темир")
	menu.game.start_game()
	assert(menu.game.ui.radar == null)
	menu.game.ui.show_menu("pause")
	assert(has_label(menu.game.ui.overlay, "Темир"))
	menu.game.ui.show_menu("settings")
	menu.game.ui.overlay.find_child("PlayerNameOption", true, false).pressed.emit()
	assert(menu.game.ui.menu_mode == "player_name")
	var field: LineEdit = menu.game.ui.profile_text_field
	field.text = "Новый игрок"
	field.text_submitted.emit(field.text)
	assert(menu.game.ui.menu_mode == "settings" and Profile.saved_name() == "Новый игро")
	menu.game.ui.show_menu("result")
	assert(has_label(menu.game.ui.overlay, "Новый игро"))
	var reopened = load("res://boot.tscn").instantiate()
	root.add_child(reopened)
	assert(reopened.home.visible and not reopened.profile_page.visible, "a saved nickname skips the first screen")
	print("PASS nickname onboarding, touch focus, persistence, solo HUD, pause settings, no radar")
	quit()

func has_label(node: Control, expected: String) -> bool:
	return node.find_children("*", "Label", true, false).any(func(label): return label.text == expected)
