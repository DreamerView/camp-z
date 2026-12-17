extends SceneTree

const Tutorial = preload("res://scripts/tutorial_run.gd")
const Profile = preload("res://scripts/player_profile.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	assert(OS.get_environment("CAMPZ_TEST_ISOLATED") == "1", "run with temporary AppData")
	var hud: GDScript = load("res://scripts/hud.gd")
	hud.force_touch = true
	assert(Profile.save("Курсант"))
	assert(not Profile.tutorial_answered())
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while not menu.ready_to_play():
		await process_frame
	var game = menu.game
	game.set_physics_process(false)
	var previous_nights: int = int(game.settings.get_value("records", "nights", 0))
	var previous_score: int = int(game.settings.get_value("records", "score", 0))
	menu.open_heroes()
	menu.play_selected()
	assert(menu.utility_body.find_child("Season_summer", true, false).is_visible_in_tree())
	menu.utility_body.find_child("Season_summer", true, false).pressed.emit()
	assert(menu.utility.visible and not game.active and menu.story_player == null)
	assert(menu.utility_body.find_child("SkipTutorial", true, false) != null)
	menu.show_controls()
	var train := menu.utility_body.find_child("StartTutorial", true, false) as Button
	assert(train.get_index() == menu.utility_body.get_child_count() - 1)
	train.pressed.emit()
	var run: Tutorial = game.tutorial
	assert(game.active and run != null and menu.story_player == null)
	assert(run.lesson == Tutorial.Lesson.LOOK and game.ui.quest_shown.contains("камеру"))
	assert(not game.ui.night_pill.visible and not game.ui.supply_panel.visible)
	game.start_night()
	assert(game.phase == "day", "the ordinary night cannot interrupt training")
	game.world.camera.orbit(Vector2(150, 0))
	game.tick(0.05)
	assert(run.lesson == Tutorial.Lesson.WALK)
	game.ui.touch_move = Vector2(0, -0.67)
	for i in 120:
		if run.lesson != Tutorial.Lesson.WALK:
			break
		game.tick(0.05)
	assert(run.lesson == Tutorial.Lesson.JUMP and run.distance >= Tutorial.WALK_METRES, "real movement advances the lesson")
	game.ui.touch_move = Vector2.ZERO
	game.jump()
	for i in 20:
		if run.lesson != Tutorial.Lesson.JUMP:
			break
		game.tick(0.05)
	assert(run.lesson == Tutorial.Lesson.SHOOT and game.enemies.size() == 1)
	var enemy = game.enemies[0]
	assert(is_instance_valid(run.target_marker) and enemy.hp == 18.0)
	assert(game.obstacle_hit(game.World.to_3d(game.hero_at, game.muzzle_height()),
		game.World.to_3d(enemy.at, game.aim_height(enemy)), null, 0.15) > 1.0, "the training target can be hit")
	game.direction = game.hero_at.direction_to(enemy.at)
	for shot in 5:
		if run.lesson != Tutorial.Lesson.SHOOT:
			break
		game.shoot(0.0, game.World.to_3d(enemy.at, game.aim_height(enemy)))
		for i in 12:
			game.tick(0.05)
	assert(run.lesson == Tutorial.Lesson.RELOAD and run.shots > 0 and game.kills == 1, "a real shot defeats the target")
	game.start_reload()
	for i in 65:
		game.tick(0.05)
		if run.lesson == Tutorial.Lesson.WAVE:
			break
	assert(run.lesson == Tutorial.Lesson.WAVE and game.phase == "night")
	assert(not Profile.tutorial_answered() and game.night == 1)
	game.tick(0.05)
	assert(run.spawned == 1 and not game.enemies.is_empty())
	game.set_pause(true)
	var before := run.elapsed
	game.tick(0.1)
	assert(run.elapsed == before)
	game.set_pause(false)
	for i in 680:
		game.hero_hp = game.hero_max_hp  # keep the bot alive without bypassing the actual wave director
		game.tick(0.05)
		if run.finished:
			break
	assert(run.finished and run.succeeded and run.spawned == Tutorial.SPAWN_AT.size())
	assert(game.ui.menu_mode == "tutorial_result" and game.night == 1 and game.phase == "day")
	assert(Profile.tutorial_answered())
	assert(int(game.settings.get_value("records", "nights", 0)) == previous_nights and int(game.settings.get_value("records", "score", 0)) == previous_score)
	game.exit_to_menu()
	assert(game.tutorial == null and not game.tutorial_requested and menu.home.visible)
	menu.show_controls()
	assert(menu.utility_body.find_child("StartTutorial", true, false) != null, "training is replayable")
	menu.utility_body.find_child("StartTutorial", true, false).pressed.emit()
	assert(game.active and game.tutorial != null)
	game.hero_hp = 0
	game.tick(0.05)
	assert(game.ui.menu_mode == "tutorial_result" and not game.tutorial.succeeded)
	game.ui.overlay.find_child("RetryTutorial", true, false).pressed.emit()
	assert(game.active and not game.paused and game.tutorial.lesson == Tutorial.Lesson.LOOK)
	game.exit_to_menu()
	print("PASS tutorial: first solo offer, help replay, actual look/walk/jump/shot/reload, one wave, pause, no record")
	quit()
