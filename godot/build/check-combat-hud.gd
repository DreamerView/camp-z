extends SceneTree

const Hud = preload("res://scripts/hud.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	Hud.force_touch = true
	var game = load("res://main.tscn").instantiate()
	game.profile_path = "user://check-combat-hud.cfg"
	root.add_child(game)
	game.hero_id = "ranger"
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	var ui = game.ui
	ui.root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.root.size = Vector2(925, 420)
	ui.adapt_layout()
	assert(ui.bag_panel.visible and not ui.combat_streak.visible)

	game.spawn_enemy("zombie")
	game.damage_enemy(game.enemies[-1], 10000.0)
	assert(game.kills == 1 and game.kill_streak == 0)
	game.spawn_enemy("zombie")
	game.damage_enemy(game.enemies[-1], 10000.0, true)
	ui.refresh()
	assert(game.kill_streak == 1 and not ui.combat_streak.visible)
	game.spawn_enemy("zombie")
	var victim = game.enemies[-1]
	game.damage_enemy(victim, 10000.0, true)
	game.damage_enemy(victim, 10000.0, true)
	ui.refresh()
	assert(game.kills == 3 and game.kill_streak == 2 and ui.kills_label.text == "3")
	assert(ui.combat_streak.visible and ui.combat_streak.ratio == 1.0)

	ui.root.size = Vector2(812, 420)
	ui.adapt_layout()
	ui.refresh()
	assert(not ui.bag_panel.visible and ui.touch_kills_label.visible and ui.touch_kills_label.text == "3")
	assert(ui.ability_touch.visible and not ui.combat_streak.get_global_rect().intersects(ui.ability_touch.get_global_rect()))
	game.set_pause(true)
	game.tick(0.05)
	assert(game.kill_streak_left == game.KILL_STREAK_WINDOW)
	game.set_pause(false)
	game.kill_streak_left = 0.08
	game.frame_time_scale = 0.5
	game.tick(0.05)
	game.frame_time_scale = 1.0
	ui.refresh()
	assert(game.kill_streak == 0 and not ui.combat_streak.visible)
	game.start_game()
	assert(game.kills == 0 and ui.kills_label.text == "0" and not ui.combat_streak.visible)
	game.queue_free()
	await process_frame
	await check_desktop_layout()
	print("PASS combat HUD: personal kill streak, touch layout and matching desktop status widths")
	quit()

func check_desktop_layout() -> void:
	Hud.force_touch = false
	var game = load("res://main.tscn").instantiate()
	game.profile_path = "user://check-combat-hud.cfg"
	root.add_child(game)
	game.set_physics_process(false)
	var ui = game.ui
	ui.root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for viewport_size in [Vector2(1152, 648), Vector2(710, 450)]:
		ui.root.size = viewport_size
		ui.adapt_layout()
		await process_frame
		var vital_width: float = ui.vital_panel.size.x
		var combat_width: float = ui.bag_panel.size.x * ui.bag_panel.scale.x
		var streak_width: float = ui.combat_streak.size.x * ui.combat_streak.scale.x
		assert(is_equal_approx(vital_width, combat_width))
		assert(streak_width < vital_width)
	game.queue_free()
	await process_frame
