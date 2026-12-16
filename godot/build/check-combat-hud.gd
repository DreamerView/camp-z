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
	assert(ui.weapon_chip.visible and not ui.combat_streak.visible)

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
	assert(game.kills == 3 and game.kill_streak == 2 and ui.touch_kills_label.text.ends_with("3"))
	assert(ui.combat_streak.visible and ui.combat_streak.ratio == 1.0)

	ui.root.size = Vector2(812, 420)
	ui.adapt_layout()
	ui.refresh()
	assert(not ui.bag_panel.visible and ui.touch_kills_label.visible and ui.touch_kills_label.text.ends_with("3"))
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
	assert(game.kills == 0 and ui.touch_kills_label.text.ends_with("0") and not ui.combat_streak.visible)
	game.queue_free()
	await process_frame
	await check_desktop_layout()
	print("PASS combat HUD: personal kill streak, touch layout and desktop clusters apart on every width")
	quit()

func check_desktop_layout() -> void:
	Hud.force_touch = false
	var game = load("res://main.tscn").instantiate()
	game.profile_path = "user://check-combat-hud.cfg"
	root.add_child(game)
	game.set_physics_process(false)
	var ui = game.ui
	ui.root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for viewport_size in [Vector2(1152, 648), Vector2(1280, 720), Vector2(1514, 648)]:
		ui.root.size = viewport_size
		ui.adapt_layout()
		await process_frame
		# every cluster is inside the screen and none lies on another
		var clusters := [ui.vital_panel, ui.quest_panel, ui.clock_panel, ui.wallet_panel, ui.bag_panel, ui.action_panel, ui.combat_streak]
		for i in clusters.size():
			var box: Rect2 = clusters[i].get_global_rect()
			assert(Rect2(Vector2.ZERO, viewport_size).grow(1).encloses(box), "%s off the screen: %s" % [clusters[i], box])
			for j in i:
				assert(not box.grow(-2).intersects(clusters[j].get_global_rect()), "%s lies on %s" % [clusters[i], clusters[j]])
	game.queue_free()
	await process_frame
