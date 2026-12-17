extends SceneTree
const Rules = preload("res://scripts/rules.gd")
# The start menu (boot.tscn): a still picture first with nothing of the game loaded, then the game is built behind
# the card and the picture fades into the live camp with the hero, the card shows the loading share; "Начать игру"
# before the end brings up the loading screen and the run starts by itself, pressed once everything is loaded it
# goes straight in.
func _initialize() -> void:
	verify.call_deferred()

func boot() -> Node:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	if menu.profile_page.visible:
		menu.profile_skip.pressed.emit()
	return menu

func menu_hero(game) -> bool:
	for child in game.field.get_children():
		if child.get_meta("menu_hero", false):
			return true
	return false

## The developer's [story] marks before the check; every intro counts as seen while the menu is driven (the story
## path itself is checked once on purpose), and the marks are put back at the end.
var story_before := {}

func set_story_marks(marks: Dictionary, all_seen: bool) -> void:
	var profile := ConfigFile.new()
	profile.load("user://camp_z.cfg")
	if profile.has_section("story"):
		profile.erase_section("story")
	for hero in Rules.heroes():
		if all_seen:
			profile.set_value("story", hero + "_intro", true)
	for key in marks:
		profile.set_value("story", key, marks[key])
	profile.save("user://camp_z.cfg")

func verify() -> void:
	var profile := ConfigFile.new()
	profile.load("user://camp_z.cfg")
	if profile.has_section("story"):
		for key in profile.get_section_keys("story"):
			story_before[key] = profile.get_value("story", key)
	set_story_marks({}, true)
	var menu := boot()
	assert(not menu.content.pending(), "desktop: one pack, nothing to download")
	assert(menu.game == null and is_instance_valid(menu.picture), "the still picture shows before the game is built")
	assert(not ResourceLoader.has_cached("res://assets/camp/CampLevel1.tscn"), "the still menu loads nothing of the game")
	assert(menu.hero_page.find_children("Hero_*", "Button", true, false).size() == 4 and menu.look_buttons.size() == 2, "four class cards and the look switch")
	assert(menu.home.visible and not menu.hero_page.visible)
	assert(menu.start_button.disabled and menu.meter.visible and menu.meter_label.visible, "start shows loading and cannot be pressed until the main scene is built")
	menu.open_heroes()
	assert(menu.hero_page.visible and not menu.home.visible and not menu.waiting, "start opens hero selection")
	assert(menu.game == null, "selection can open before the live camp arrives")
	menu.show_home()
	assert(menu.meter_label.text.begins_with("ЗАГРУЗКА ИГРЫ"), menu.meter_label.text)
	# the graphics choice is there before the game: saved, then taken by the game once it is up
	menu.show_settings()
	var graphics: Button = menu.graphics_option
	assert(graphics.is_visible_in_tree(), "graphics button in the start menu settings")
	var saved := str(menu.settings.get_value("options", "quality", "auto"))
	menu.settings.set_value("options", "quality", "auto")
	graphics.pressed.emit()
	assert(menu.settings.get_value("options", "quality") == "high" and graphics.text == "Графика: Высокая", graphics.text)
	for i in Quality.CHOICES.size() - 1:
		graphics.pressed.emit()
	assert(menu.settings.get_value("options", "quality") == "auto", "the cycle comes back to auto")
	menu.settings.set_value("options", "quality", saved)
	menu.settings.save(menu.SAVE_PATH)
	menu.show_home()
	for i in 5:
		await process_frame
	assert(menu.game != null and menu.game.behind_menu and not menu.game.ui.visible, "the game is built behind the card, its HUD hidden")
	assert(menu_hero(menu.game), "the live menu shows the hero")
	assert(menu.game.world.camera.fov < menu.game.world.camera.GAME_FOV, "menu has its own camp framing")
	var before := String(menu.game.quality.choice)
	graphics.pressed.emit()
	assert(menu.game.quality.choice == Quality.CHOICES[(Quality.CHOICES.find(before) + 1) % Quality.CHOICES.size()], "once built, the menu drives the game's Quality")
	for i in Quality.CHOICES.size() - 1:
		graphics.pressed.emit()
	assert(menu.game.quality.choice == before)
	assert(not menu.game.loaded() and menu.loading_progress() < 1.0)
	menu.show_home()
	menu.show_progress()
	assert(menu.start_button.disabled and menu.meter.visible and menu.meter_label.visible, "start shows loading progress and stays disabled while the main scene is loading")
	# pressed early: loading screen, then the run by itself
	menu.start()
	assert(menu.waiting and menu.loading.showing() and not menu.game.active)
	var share := 0.0
	for i in 900:
		if menu.game.active:
			break
		assert(menu.loading_progress() >= share, "the bar never goes back")
		share = menu.loading_progress()
		await process_frame
	assert(menu.game.active and menu.game.loaded() and menu.game.ui.visible, "the run starts once loading is done")
	assert(not menu_hero(menu.game), "the menu hero leaves with the menu")
	await create_timer(1.0).timeout
	assert(not menu.loading.visible and not is_instance_valid(menu.layer), "loading screen gone, the menu freed")
	menu.queue_free()
	await process_frame
	# pressed after everything is loaded: straight in, no loading screen
	var second := boot()
	for i in 1500:
		if second.ready_to_play():
			break
		await process_frame
	await create_timer(1.5).timeout
	assert(not is_instance_valid(second.picture), "the picture faded into the live camp")
	second.show_progress()
	assert(not second.start_button.disabled and not second.meter.visible and not second.meter_label.visible, "start activates and changes back after loading")
	assert(second.meter_label.text == "Игра загружена" and not second.meter.visible, second.meter_label.text)
	var camera: Camera3D = second.game.world.camera
	var home_transform := camera.global_transform
	var old_hero: Node3D = second.game.menu_hero
	var home_distance := camera.global_position.distance_to(old_hero.global_position)
	second.start_button.pressed.emit()
	assert(old_hero == second.game.menu_hero and old_hero.visible, "uses the same model already in camp")
	assert(camera == root.get_camera_3d() and camera.global_transform.is_equal_approx(home_transform))
	await create_timer(0.4).timeout
	assert(camera.menu_blend > 0.0 and camera.menu_blend < 1.0, "the camera moves through intermediate positions")
	var midway := camera.global_transform
	second.show_home()
	assert(camera.global_transform.is_equal_approx(midway), "back reverses without jumping")
	await create_timer(0.9).timeout
	assert(camera.global_transform.is_equal_approx(home_transform) and camera.h_offset == 0.0 and camera.v_offset == 0.0)
	second.start_button.pressed.emit()
	await create_timer(0.9).timeout
	assert(is_equal_approx(camera.menu_blend, 1.0))
	assert(camera.global_position.distance_to(old_hero.global_position) < home_distance, "the camera gets closer")
	var front := (camera.get_camera_transform().origin - old_hero.global_position).normalized()
	assert(front.dot(old_hero.global_basis.z.normalized()) > 0.50, "the close-up faces the hero through the camp opening (MENU_CLOSE_ANGLE stands 0.90 rad off his facing axis; measured dot ~= 0.56)")
	var left: Vector2 = second.previous_hero_button.get_global_rect().get_center()
	var right: Vector2 = second.next_hero_button.get_global_rect().get_center()
	var screen_focus := camera.unproject_position(old_hero.global_position + Vector3.UP * camera.MENU_HERO_FOCUS_HEIGHT)
	assert(absf(screen_focus.x - (left.x + right.x) * 0.5) < 1.0, "centre the hero between the arrow buttons")
	var card: Rect2 = second.hero_buttons.ranger.get_global_rect()
	assert(card.size.x >= 200 and card.size.y >= 64, "a class card is an easy target: %s" % card)
	var selection_transform := camera.global_transform
	second.hero_page.find_child("LookMan", true, false).pressed.emit()     # deterministic look whatever the profile saved
	await create_timer(0.4).timeout
	for id in ["doctor", "engineer", "ranger"]:
		second.hero_buttons[id].pressed.emit()
		var model: Node3D = second.game.menu_hero
		assert(model.scene_file_path.ends_with("/%s.glb" % id), "use the selected GLB")
		assert(model.get_parent() == second.game.field and model.visible)
		assert(second.hero_buttons[id].find_child("Emblem", true, false).texture != null)
		assert(camera.global_transform.is_equal_approx(selection_transform), "selecting a hero keeps the shot")
	# the fourth class and the women's versions: the look switch picks the model, the class keeps its numbers
	assert(second.hero_buttons.size() == 4 and second.hero_buttons.has("heavy"), "four class cards")
	second.hero_buttons.heavy.pressed.emit()
	assert(second.game.hero_id == "heavy" and second.hero_title.text == "Тяжеловес")
	second.hero_page.find_child("LookWoman", true, false).pressed.emit()
	assert(second.game.hero_id == "woman_heavy" and second.game.menu_hero.scene_file_path.ends_with("/woman_heavy.glb"))
	assert(second.hero_buttons.heavy.button_pressed and second.look_buttons[1].button_pressed)
	assert(second.hero_stat_values[0].text.contains("140"), "she has the class's health")
	second.hero_buttons.doctor.pressed.emit()
	assert(second.game.hero_id == "woman_doctor", "a class card keeps the look")
	for woman in ["woman_ranger", "woman_doctor", "woman_engineer", "woman_heavy"]:
		var base: String = Rules.hero_class(woman)
		assert(Rules.heroes()[woman].hp == Rules.HEROES[base].hp and Rules.heroes()[woman].speed == Rules.HEROES[base].speed and Rules.heroes()[woman].gold == Rules.HEROES[base].gold)
	assert(not second.game.world.model_cache.has("woman_heavy"), "only the picked hero stays loaded")
	second.hero_page.find_child("LookMan", true, false).pressed.emit()
	assert(second.game.hero_id == "doctor")
	second.hero_buttons.ranger.pressed.emit()
	assert(second.hero_title.text == "Лесник" and second.hero_buttons.ranger.button_pressed)
	# the first run of a hero with an intro story starts with it (ADR-0022); skipped, it is marked and the run starts
	var story_marks := {}
	for copy: ConfigFile in [second.settings, second.game.settings]:
		if copy.has_section("story"):
			for key in copy.get_section_keys("story"):
				story_marks[key] = copy.get_value("story", key)
			copy.erase_section("story")
	second.hero_page.find_child("Play", true, false).pressed.emit()
	if second.profile_page.visible:
		second.profile_skip.pressed.emit() # First-time players pick a name before the intro.
	assert(second.utility.visible and not second.game.active, "hero confirmation opens the season selector")
	for id in ["summer", "autumn", "winter"]:
		assert(second.utility_body.find_child("Season_" + id, true, false).is_visible_in_tree())
	second.utility_body.find_child("Season_autumn", true, false).pressed.emit()
	assert(second.game.world.season == 1, "autumn applies before the introduction")
	var skip_tutorial: Button = second.utility_body.find_child("SkipTutorial", true, false)
	if skip_tutorial != null:
		assert(second.utility.visible and not second.game.active and second.story_player == null)
		skip_tutorial.pressed.emit()
	assert(second.story_player != null and not second.game.active, "an unseen story comes before the run")
	assert(second.hero_page.find_child("Story", true, false).modulate.a > 0.5, "the hero page offers the story again")
	var story_node: Node = second.story_player
	story_node.skip()
	for i in 10:
		if second.story_player == null:
			break
		story_node._process(0.1)                     # the skip fade runs on real time; step it
	await process_frame
	assert(second.story_player == null and bool(second.game.settings.get_value("story", "ranger_intro", false)), "skipped once, remembered")
	assert(not get_root().get_viewport().disable_3d, "the camp draws again")
	for copy: ConfigFile in [second.settings, second.game.settings]:     # every story seen again for the rest
		for key in story_marks:
			copy.set_value("story", key, story_marks[key])
	second.game.save_profile()
	assert(second.game.active and not second.loading.visible and second.game.hero_id == "ranger", "straight into the run")
	assert(is_equal_approx(second.game.world.camera.fov, second.game.world.camera.GAME_FOV), "entering the run restores the gameplay camera")
	var world: Node = second.game.world
	assert(is_equal_approx(world.sun.light_energy, world.DAY_SUN_ENERGY))
	assert(is_equal_approx(world.environment.ambient_light_energy, world.DAY_AMBIENT_ENERGY))
	assert(is_equal_approx(world.horizon.get_shader_parameter("night"), world.DAY_SKY))
	world.light_for_night(true, 3.0)
	assert(is_equal_approx(world.horizon.get_shader_parameter("night"), 1.0) and world.headlamp.visible)
	world.light_for_night(false, 3.0)
	assert(is_equal_approx(world.horizon.get_shader_parameter("night"), world.DAY_SKY) and not world.headlamp.visible)
	assert(second.game.camp_level() != null and second.game.camp_level().is_visible_in_tree(), "the camp is visible during gameplay")
	assert(second.game.camp_level().modules_of("hq", 1).all(func(module): return module.visible or Camp.camp_level_of(module) > 1), "the tent stands from the start")
	await process_frame
	assert(camera.menu_travel == null and camera.h_offset == 0.0 and camera.v_offset == 0.0, "no menu movement or offsets during play")
	second.game.set_pause(true)
	second.game.ui.overlay.find_child("Settings", true, false).pressed.emit()
	assert(second.game.paused and second.game.ui.menu_mode == "settings")
	second.game.ui.show_menu("pause")
	second.game.ui.overlay.find_child("ExitToMenu", true, false).pressed.emit()
	assert(second.home.visible and not second.game.active and second.game.menu_hero.visible, "pause returns to the same main menu")
	second.start_button.pressed.emit()
	assert(camera.menu_travel != null, "the second selection starts moving the camera again")
	second.hero_page.find_child("Play", true, false).pressed.emit()
	second.utility_body.find_child("Season_summer", true, false).pressed.emit()
	assert(second.game.active and camera.menu_travel == null, "starting during camera travel cancels it")
	assert(second.game.world.season == 0)
	second.game.choose_hero("engineer")         # keep the saved hero as the other checks expect
	set_story_marks(story_before, false)        # the developer's own marks, as before the check
	print("PASS menu: still picture first, graphics choice before and after the game is built, live camp with the hero once built, loading share, loading screen when early, straight in when loaded")
	quit()
