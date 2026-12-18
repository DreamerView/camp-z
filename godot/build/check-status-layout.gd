extends SceneTree

const Supply = preload("res://scripts/supply_drop.gd")
var failed := false

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func(): quit(2))
	verify.call_deferred()

func expect(value: bool, reason: String) -> void:
	if not value:
		failed = true
		printerr("HUD FAIL: " + reason)

func verify() -> void:
	var hud_script = load("res://scripts/hud.gd")
	for touch: bool in [false, true]:
		hud_script.force_touch = touch
		var game = load("res://main.tscn").instantiate()
		game.profile_path = "user://check-status-layout.cfg"
		root.add_child(game)
		game.start_game()
		game.set_process(false)
		game.set_physics_process(false)
		game.sound_on = false
		game.tutorial = null
		var ui = game.ui
		ui.root.set_anchors_preset(Control.PRESET_TOP_LEFT)
		if touch:
			ui.root.size = Vector2(780, 420)
		else:
			ui.root.size = Vector2(1152, 648)
		ui.adapt_layout()
		await process_frame
		var drop: Supply = game.supply_drop
		drop.running = true
		drop.age = Supply.LAND + 0.1
		drop.serial += 1
		drop.at = game.hero_at + Vector2(8.0, 0.0)
		ui.refresh()
		expect(ui.supply_approach_text().ends_with("6 м"), "6-meter path-to-range hint")
		drop.at = game.hero_at + Vector2(2.0, 0.0)
		expect(ui.supply_approach_text().is_empty() and ui.context_action().get("do") == "supplies", "in reach uses actual action")
		drop.at = game.hero_at + Vector2(40.0, 0.0)
		expect(ui.supply_approach_text().is_empty(), "no remote approach hint")
		var boss: Control = ui.night_view.boss_panel
		boss.show()
		ui.night_view.boss_title.text = "Панцирник"
		ui.night_view.boss_status.text = "325 / 325"
		ui.announce("ПОМОЩЬ С НЕБА ПРИШЛА", "X −11   Y −38   ·   Поспешите!", true)
		await process_frame
		ui.place_signal()
		await process_frame
		var signal_box: Rect2 = ui.signal_panel.get_global_rect()
		var boss_box := boss.get_global_rect()
		expect(not signal_box.intersects(boss_box) and signal_box.position.y >= boss_box.end.y + 7.0, "banner stays below actual boss rectangle")
		expect(Rect2(Vector2.ZERO, ui.root.size).encloses(signal_box), "landing ribbon stays in the viewport")
		if touch:
			ui.signal_panel.hide()
			ui.signal_time = 0.0
			drop.serial += 1
			ui.refresh_supply(true)
			await process_frame
			expect(not ui.signal_panel.visible and ui.supply_status.text == "ГРУЗ ДОСТАВЛЕН", "touch landing moves into the supply panel")
			expect(ui.supply_detail.text.contains(":"), "touch landing still shows expiry")
			for control in [ui.scope_button, ui.reload_button, ui.ability_touch, ui.fire_button, ui.notice_panel]:
				expect(not ui.supply_panel.get_global_rect().intersects(control.get_global_rect()), "supply clear of combat controls and messages")
		else:
			expect(signal_box.end.y < ui.root.size.y * 0.5, "desktop reticle stays clear")
		print("HUD layout: touch=", touch, " boss=", boss_box, " landing=", signal_box)
		var status := StructureStatus.new()
		status.setup(1.3)
		game.add_child(status)
		status.set_values(34.0, 100.0, "Медпункт")
		var camera: Camera3D = game.world.camera
		status.global_position = camera.global_position - camera.global_transform.basis.z * 4.7
		var plate_area := StructureStatus.world_plate_bounds(camera, status.label.global_position, Vector2(2, 1))
		var empty: Array[Rect2] = []
		status.fit_view(camera, empty, true)
		expect(status.label.visible and is_equal_approx(status.label.pixel_size, StructureStatus.LABEL_PIXEL_SIZE), "world text returns outside HUD")
		status.set_values(34.0, 100.0, "Слишком длинная надпись над строением рядом с камерой")
		status.fit_view(camera, empty, true)
		expect(not status.label.visible and is_equal_approx(status.label.pixel_size, StructureStatus.LABEL_PIXEL_SIZE), "oversize world label culled without geometry rebuild")
		status.set_values(34.0, 100.0, "Медпункт")
		var blocked: Array[Rect2] = [plate_area.grow(120.0)]
		status.fit_view(camera, blocked, true)
		expect(not status.label.visible and not status.bar.visible, "world text and bar yield to HUD")
		status.fit_view(camera, empty, true)
		expect(status.label.visible, "world label restored when HUD clears")
		game.queue_free()
		await process_frame
	if not failed:
		print("PASS status HUD: desktop, touch, supply range and screen-space world labels")
	quit(int(failed))
