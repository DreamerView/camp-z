extends SceneTree
# Touch layout: stick, fire / jump / reload / aim, context buttons near a building and the campfire, build bar,
# shop sheet, weapon chip, portrait "turn the phone" screen that pauses the game.
const Hud = preload("res://scripts/hud.gd")
const Rules = preload("res://scripts/rules.gd")
func _initialize() -> void:
	verify.call_deferred()
func verify() -> void:
	Hud.force_touch = true
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.auto_aim = false
	var ui = game.ui
	assert(ui.has_touch and ui.touch_layer.visible and ui.fire_button != null)
	ui.root.size = Vector2(863, 420)
	ui.adapt_layout()
	ui.refresh()
	assert(not ui.rotate_screen.visible and not ui.bag_panel.visible and not ui.quest_panel.visible and not ui.base_button.visible)
	for widget in [ui.fire_button, ui.jump_button, ui.reload_button, ui.scope_button, ui.menu_toggle, ui.shop_toggle, ui.build_toggle]:
		assert(widget.visible and widget.size.x >= 54, "big round buttons")
	assert(ui.fire_button.size.x >= 150 and ui.jump_button.size.x >= 96 and ui.reload_button.size.x >= 80, "thumb-sized fire, jump, reload")
	assert(ui.stick.RADIUS >= 90.0, "big stick")
	assert(not ui.squad_value.visible, "touch hides the secondary lines")
	# no button overlaps another
	var boxes := []
	for widget in [ui.fire_button, ui.jump_button, ui.reload_button, ui.scope_button, ui.menu_toggle, ui.shop_toggle, ui.build_toggle, ui.gold_chip, ui.weapon_chip, ui.night_pill, ui.context_button, ui.vital_panel, ui.clock_panel]:
		var box: Rect2 = widget.get_global_rect()
		for other in boxes:
			assert(not box.grow(-2).intersects(other), "%s overlaps" % widget)
		boxes.append(box)
	# stick drives touch_move; full deflection runs
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = Vector2(120, 300)
	ui.stick._gui_input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(120, 200)
	ui.stick._gui_input(drag)
	assert(ui.touch_move.y < -0.98 and ui.stick.origin.y > 200, "floating stick follows the thumb")
	press.pressed = false
	ui.stick._gui_input(press)
	assert(ui.touch_move == Vector2.ZERO)
	# fire held, aim toggles, jump
	ui.fire_button.press()
	assert(ui.touch_fire)
	ui.fire_button.release()
	assert(not ui.touch_fire)
	ui.scope_button.press()
	assert(game.shoulder_aim)
	ui.scope_button.press()
	assert(not game.shoulder_aim)
	ui.jump_button.press()
	assert(game.jump_speed > 0)
	game.jump_speed = 0.0
	# context: the campfire offers the camp upgrade
	game.hero_at = game.camp_level().interact_point()
	ui.refresh()
	assert(ui.context_button.visible and ui.context_button.text.begins_with("Улучшить лагерь"), ui.context_button.text)
	# build mode: bar, the fire button places
	ui.build_toggle.press()
	ui.refresh()
	assert(game.build_mode and ui.build_bar.visible and not ui.jump_button.visible and not ui.context_button.visible)
	assert(ui.fire_button.caption == "Поставить")
	assert(not ui.build_bar.get_global_rect().intersects(ui.fire_button.get_global_rect()))
	var gold: int = game.gold
	var count: int = game.buildings.size()
	game.hero_at = Vector2(-7.0, 4.2)
	game.aiming_point = Vector2(-8.4, 2.8)
	ui.fire_button.press()
	ui.fire_button.release()
	assert(game.buildings.size() == count + 1 and game.gold < gold, "placed a wall")
	ui.build_toggle.press()
	ui.refresh()
	assert(not game.build_mode and not ui.build_bar.visible)
	# near the wall: the context button repairs / upgrades it
	game.hero_at = game.buildings[-1].at + Vector2(0.9, 0.9)
	ui.refresh()
	assert(ui.context_button.visible and ui.context_button.text.begins_with("Стена 1 → 2"), ui.context_button.text)
	# weapon chip with only the pistol opens the shop; buying there works and does not pause
	ui.cycle_weapon()
	assert(ui.shop_sheet.visible and not game.paused)
	game.gold = 500
	ui.shop_cards.shotgun.pressed.emit()
	assert(game.weapon == "shotgun" and game.weapons.has("shotgun"))
	ui.close_shop()
	ui.cycle_weapon()
	assert(game.weapon == "pistol", "chip cycles owned weapons")
	# hunter pin notice names the touch button
	# portrait: turn-the-phone screen, the game pauses
	ui.root.size = Vector2(420, 863)
	ui.adapt_layout()
	assert(ui.rotate_screen.visible and game.paused)
	ui.root.size = Vector2(863, 420)
	ui.adapt_layout()
	assert(not ui.rotate_screen.visible and game.paused and ui.overlay.visible, "back in landscape the pause menu waits")
	game.set_pause(false)
	ui.hurt_flash(10.0)
	assert(ui.vignette.flash > 0.4)
	var version: String = Hud.game_version()
	assert(RegEx.create_from_string("^[0-9]+[.][0-9]+[.][0-9]+$").search(version) != null, version)
	game.set_pause(true)
	assert(ui.overlay.find_children("*", "Label", true, false).any(func(l): return l.text == "v" + version), "version in the menu")
	# Swipe look: eased in over a few frames, the whole turn arrives, pitch stays clamped.
	var cam = game.world.camera
	cam.look_pending = Vector2.ZERO
	var yaw0: float = cam.yaw
	cam.swipe(Vector2(100, 0))
	cam.apply_swipe(1.0 / 60.0)
	var first: float = cam.yaw - yaw0
	assert(first > 0.0 and first < 0.33 * 0.6, "a swipe is eased, not applied in one jump")
	for i in 30:
		cam.apply_swipe(1.0 / 60.0)
	assert(absf(cam.yaw - yaw0 - 0.33) < 0.002, "the whole swipe arrives: %f" % (cam.yaw - yaw0))
	cam.swipe(Vector2(0, 100000))
	cam.apply_swipe(0.0)
	assert(is_equal_approx(cam.pitch, deg_to_rad(62)), "pitch stays clamped")
	cam.reset()
	print("PASS touch: big round controls without overlaps, floating stick, fire / aim / jump, smooth swipe look, context camp and building, build bar, shop, weapon chip, portrait lock, hurt flash")
	quit()
