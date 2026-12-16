extends SceneTree
# Touch layout: stick, fire / jump / reload / aim, context buttons near a fighter and the tent, the tent menu
# (structures and gear), weapon chip, portrait "turn the phone" screen that pauses the game.
const Hud = preload("res://scripts/hud.gd")
const Rules = preload("res://scripts/rules.gd")
## Open ground east of the camp by the forest road (no tree within ~20 m, inside the arena, ADR-0019).
const GROUND := Vector2(58.0, 326.0)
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
	assert(not ui.rotate_screen.visible and not ui.bag_panel.visible and not ui.camp_menu.visible)
	for widget in [ui.fire_button, ui.jump_button, ui.reload_button, ui.scope_button, ui.menu_toggle]:
		assert(widget.visible and widget.size.x >= 54, "big round buttons")
	assert(ui.fire_button.size.x >= 128 and ui.jump_button.size.x >= 76 and ui.reload_button.size.x >= 76, "thumb-sized fire, jump, reload")
	assert(ui.stick.RADIUS >= 68.0, "big stick")
	assert(not game.camp_status.visible, "at full health the camp card shows nothing")
	game.hurt_structure("hq", 1.0)
	ui.refresh()
	assert(game.camp_status.visible and game.camp_status.squad_label.text == "0 / 3", "the squad count is in the world once the camp is hurt")
	game.camp.repair("hq")
	# no button overlaps another
	var boxes := []
	assert(ui.map_position_panel.visible and not ui.radar.visible, "position stays visible on a compact touch screen")
	for widget in [ui.fire_button, ui.jump_button, ui.reload_button, ui.scope_button, ui.menu_toggle, ui.view_toggle, ui.gold_chip, ui.weapon_chip, ui.night_pill, ui.context_button, ui.vital_panel, ui.clock_panel, ui.map_position_panel]:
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
	# a thumb sliding off any right-hand button turns the camera; a slide over a pill is not a tap
	var look_cam = game.world.camera
	for widget in [ui.fire_button, ui.jump_button, ui.reload_button, ui.scope_button, ui.weapon_chip]:
		var yaw_before: float = look_cam.yaw + look_cam.look_pending.x
		var slide := InputEventScreenDrag.new()
		slide.index = 3
		slide.relative = Vector2(60, 0)
		var touch := InputEventScreenTouch.new()
		touch.index = 3
		touch.pressed = true
		touch.position = widget.size / 2
		widget._gui_input(touch)
		widget._gui_input(slide)
		touch.pressed = false
		widget._gui_input(touch)
		if widget == ui.scope_button and game.shoulder_aim:
			ui.scope_button.press()
		assert(look_cam.yaw + look_cam.look_pending.x > yaw_before + 0.2, "%s drag turns the camera" % widget)
	game.jump_speed = 0.0
	assert(ui.weapon_chip.text == str(game.ammo), "a slide over the weapon chip does not switch weapons")
	look_cam.look_pending = Vector2.ZERO
	# The touch context offers recruitment inside the house and disappears after a successful tap.
	var candidate = game.squad.waiting[0]
	game.place_hero(candidate.at + Vector2(0.14, 0))
	game.hero_floor = candidate.floor_height
	ui.root.size = Vector2(780, 420)
	ui.adapt_layout()
	game.hurt_structure("hq", 99999.0)
	ui.refresh()
	assert(ui.context_button.visible and ui.context_button.disabled and ui.context_button.text == "Последователь\nНанять · $30")
	for button in [ui.jump_button, ui.fire_button, ui.reload_button]:
		assert(not ui.context_button.get_global_rect().intersects(button.get_global_rect()), "recruitment leaves the right thumb controls clear")
	var before_recruit: int = game.gold
	var recruit_tap := InputEventScreenTouch.new()
	recruit_tap.index = 4
	recruit_tap.position = ui.context_button.size * 0.5
	recruit_tap.pressed = true
	ui.context_button._gui_input(recruit_tap)
	recruit_tap.pressed = false
	ui.context_button._gui_input(recruit_tap)
	assert(game.gold == before_recruit and game.squad.fighters.is_empty() and candidate.discovered)
	game.repair_structure("hq")
	game.place_hero(candidate.at + Vector2(0.14, 0))
	game.hero_floor = candidate.floor_height
	ui.refresh()
	assert(ui.context_button.visible and not ui.context_button.disabled and ui.context_button.text == "Последователь\nНанять · $30")
	before_recruit = game.gold
	recruit_tap.pressed = true
	ui.context_button._gui_input(recruit_tap)
	recruit_tap.pressed = false
	ui.context_button._gui_input(recruit_tap)
	assert(game.squad.fighters.has(candidate) and game.gold == before_recruit - game.Rules.RECRUIT_COST)
	assert(not ui.context_button.visible)
	# at the tent: the context button opens its menu; big rows and buttons, inside the screen, the thumbs' fire
	# controls hidden meanwhile; the game is not paused
	game.place_hero(game.Rules.CAMP_AT + Vector2(0, -4.92))
	ui.root.size = Vector2(863, 420)
	ui.adapt_layout()
	ui.refresh()
	assert(game.near_tent() and ui.context_button.visible and ui.context_button.text == "Меню лагеря", ui.context_button.text)
	ui.use_context()
	assert(game.camp_menu_open and ui.camp_menu.visible and not game.paused)
	assert(not ui.fire_button.visible and not ui.jump_button.visible and not ui.context_button.visible)
	await process_frame
	var menu_rect: Rect2 = ui.camp_menu.get_global_rect()
	assert(Rect2(Vector2.ZERO, ui.root.size).encloses(menu_rect), "the menu fits the phone screen: %s" % menu_rect)
	for id in ui.camp_menu.rows:
		var row: Dictionary = ui.camp_menu.rows[id]
		assert(row.upgrade.is_visible_in_tree() == (id in ["hq", "fence"]))
		if row.upgrade.is_visible_in_tree():
			assert(row.upgrade.size.y >= 40, "thumb-sized upgrade buttons")
	for page in ui.camp_menu.tab_buttons:
		ui.camp_menu.tab_buttons[page].pressed.emit()
		game.watch_tent()
		assert(game.camp_menu_open and ui.camp_menu.pages[page].visible, "the pages turn without closing the journal: " + page)
	game.place_hero(game.Rules.CAMP_AT + Vector2(-3.35, -5.25))
	game.watch_tent()
	assert(not game.camp_menu_open)
	ui.use_context()
	assert(ui.camp_menu.tab == "supply")
	game.gold = 500
	ui.camp_menu.rows.supply.upgrade.pressed.emit()
	assert(game.camp.of("supply").upgrading() and game.gold < 500)
	assert(ui.camp_menu.rows.supply.upgrade.disabled and ui.camp_menu.rows.supply.line.text.begins_with("Улучшение до ур. 2"))
	game.place_hero(game.Rules.CAMP_AT + Vector2(-4.05, -0.5))
	game.watch_tent()
	ui.use_context()
	assert(ui.camp_menu.tab == "shop" and ui.camp_menu.pages.shop.visible and not ui.camp_menu.pages.camp.visible)
	ui.camp_menu.gear["weapon:shotgun"].act.pressed.emit()
	assert(game.weapon == "shotgun" and game.weapons.has("shotgun"))
	assert(ui.camp_menu.gear["ammo:shotgun"].card.visible and not ui.camp_menu.gear["ammo:m4"].card.visible)
	game.set_camp_menu(false)
	ui.refresh()
	assert(not ui.camp_menu.visible and ui.fire_button.visible)
	# the weapon chip with more than one weapon cycles them
	ui.cycle_weapon()
	assert(game.weapon == "pistol", "chip cycles owned weapons")
	ui.root.size = Vector2(905, 420)
	ui.adapt_layout()
	ui.refresh()
	assert(ui.wide_touch and ui.map_toggle.visible and not ui.bag_panel.visible and not ui.action_panel.visible)
	assert(ui.radar.visible and ui.weapon_chip.visible, "a longer phone adds the radar to the same controls")
	for widget in [ui.vital_panel, ui.map_toggle, ui.weapon_chip, ui.night_pill, ui.gold_chip]:
		assert(not ui.radar.get_global_rect().grow(-2).intersects(widget.get_global_rect()), "%s lies on the radar" % widget)
	assert(not ui.fire_button.get_global_rect().intersects(ui.radar.get_global_rect()))
	ui.map_toggle.press()
	assert(not ui.radar.visible, "the map button hides the radar")
	ui.map_toggle.press()
	assert(ui.radar.visible, "the map can be shown again in the wide layout")
	ui.root.size = Vector2(863, 420)
	ui.adapt_layout()
	ui.refresh()
	assert(not ui.wide_touch and not ui.map_toggle.visible and ui.weapon_chip.visible)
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
	# Swipe look: 1:1 on the next frame (moves in one frame add up), pitch stays clamped.
	var cam = game.world.camera
	cam.look_pending = Vector2.ZERO
	var yaw0: float = cam.yaw
	cam.swipe(Vector2(60, 0))
	cam.swipe(Vector2(40, 0))
	cam.apply_swipe()
	assert(is_equal_approx(cam.yaw - yaw0, 100 * cam.TOUCH_LOOK.x), "the whole swipe arrives at once: %f" % (cam.yaw - yaw0))
	cam.apply_swipe()
	assert(is_equal_approx(cam.yaw - yaw0, 100 * cam.TOUCH_LOOK.x), "and only once")
	cam.swipe(Vector2(0, 100000))
	cam.apply_swipe()
	assert(is_equal_approx(cam.pitch, deg_to_rad(62)), "pitch stays clamped")
	cam.reset()
	# Free Fire style: the stick back backs the hero up facing away from the camera, sideways steps aside;
	# turning the camera turns him with it
	game.shoulder_aim = false
	game.auto_aim = false
	game.hero_at = GROUND
	game.update_camera(0, true)
	var forward: Vector2 = cam.forward_on_ground()
	var start: Vector2 = game.hero_at
	ui.touch_move = Vector2(0, 1)
	for frame in 30:
		game.step_player(1.0 / 60)
	assert(game.direction.dot(forward) > 0.99, "backing up still faces ahead")
	assert((game.hero_at - start).dot(forward) < -0.3, "and moves back")
	ui.touch_move = Vector2(1, 0)
	for frame in 10:
		game.step_player(1.0 / 60)
	assert(game.direction.dot(forward) > 0.99, "stepping aside still faces ahead")
	cam.swipe(Vector2(300, 0))
	game.step_player(1.0 / 60)
	assert(game.direction.dot(cam.forward_on_ground()) > 0.99, "the hero turns with the camera")
	# running while the right thumb swipes: the run turns with the view at once and keeps its clip (in the
	# open: a quick spin runs a small circle, and a wall would push the hero sideways)
	var terrain: Dictionary = game.world.terrain_cells
	game.world.terrain_cells = {}
	cam.reset()
	game.hero_at = GROUND + Vector2(-10.0, 0.0)
	game.move_local = Vector2.ZERO
	ui.touch_move = Vector2(0, -1)
	for frame in 40:
		game.step_player(1.0 / 60)
	var gait: String = game.hero_animator.gait
	for frame in 60:
		cam.swipe(Vector2(15, 0))      # a fast thumb: 900 px a second
		game.step_player(1.0 / 60)
		assert(game.move_velocity.normalized().dot(cam.forward_on_ground()) > 0.99, "the run follows the swipe")
		assert(game.hero_animator.gait == gait, "no clip flipping while turning: %s" % game.hero_animator.gait)
	# flicking the stick from ahead to back turns the hero about within a fraction of a second
	ui.touch_move = Vector2(0, 1)
	for frame in 12:
		game.step_player(1.0 / 60)
	assert(game.move_velocity.dot(cam.forward_on_ground()) < -1.0, "backing up after 0.2 s: %s" % game.move_velocity)
	ui.touch_move = Vector2.ZERO
	game.world.terrain_cells = terrain
	# Godot's web build measures a drag from the last point of another finger when two are down (the stick thumb
	# twitches, the camera thumb swipes): the game re-measures every drag from its own finger's last point
	var stick_down := InputEventScreenTouch.new()
	stick_down.index = 0
	stick_down.pressed = true
	stick_down.position = Vector2(110, 300)
	game._input(stick_down)
	var look_down := InputEventScreenTouch.new()
	look_down.index = 1
	look_down.pressed = true
	look_down.position = Vector2(500, 200)
	game._input(look_down)
	var twitch := InputEventScreenDrag.new()
	twitch.index = 0
	twitch.position = Vector2(111, 300)
	twitch.relative = Vector2(1, 0)
	game._input(twitch)
	var swipe := InputEventScreenDrag.new()
	swipe.index = 1
	swipe.position = Vector2(504, 200)
	swipe.relative = swipe.position - twitch.position      # what the web build reports: from the stick finger
	game._input(swipe)
	assert(swipe.relative == Vector2(4, 0), "the camera finger moved 4 px, not %s" % swipe.relative)
	var lift := InputEventScreenTouch.new()
	lift.index = 1
	game._input(lift)
	lift.index = 0
	game._input(lift)
	assert(game.touch_points.is_empty())
	print("PASS touch: big round controls without overlaps, floating stick, fire / aim / jump, smooth swipe look, touch recruitment and building context, build bar, shop, weapon chip, portrait lock, hurt flash, Free Fire facing, two-thumb drags, quick reversal")
	quit()
