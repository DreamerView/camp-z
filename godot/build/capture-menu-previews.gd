extends SceneTree
# Renders the start menu's carousel cards from the game as it is now (assets/ui/camp_preview.webp,
# day_preview.webp, night_preview.webp): the camp with its guards by day, the forest by day, the camp at night
# under attack. Wide shots cropped to the card's 336:124, saved at twice that size.
# godot --path . -s build/capture-menu-previews.gd --resolution 1920x1080
const CARD := Vector2i(672, 248)

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.run_seed = 7
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.ui.hide()
	game.hero_model.visible = false
	for i in 30:
		await process_frame
	var camera: Camera3D = game.world.camera
	var tent: Vector2 = game.camp_level().structure_rect("hq").get_center()
	var hq: Vector3 = game.World.to_3d(tent)
	# the camp: every structure at level 3, guards on their posts, seen from above the gate
	game.gold = 99999
	for id in game.camp.order:
		game.camp.of(id).level = 3
	game.show_camp()
	for i in 20:
		game.camp_guards.step(game, game.camp, 0.1)
	for i in 10:
		await process_frame
	game.camp_status.visible = false
	camera.look_at_from_position(hq + Vector3(1.5, 5.5, 10.5), hq + Vector3(0, 0.4, 0.5))
	await save("camp_preview")
	# the forest by day, looking out of the camp
	camera.look_at_from_position(hq + Vector3(2.0, 1.8, -5.0), hq + Vector3(12.0, 4.0, -40.0))
	await save("day_preview")
	# the camp at night, the fire lit, zombies coming in
	game.start_night()
	for i in 40:
		game.world.light_for_night(true, 0.25)
	for i in 8:
		game.spawn_enemy("zombie")
	var k := 0
	for e in game.enemies:
		e.at = tent + Vector2(-5.0 + k * 1.4, 9.0 + (k % 3) * 1.2)
		e.node.position = game.World.to_3d(e.at)
		e.node.look_at(hq, Vector3.UP, true)
		k += 1
	await create_timer(0.8).timeout
	game.camp_status.visible = false
	camera.look_at_from_position(hq + Vector3(3.5, 3.2, -6.0), hq + Vector3(-1.0, 0.8, 8.0))
	await save("night_preview")
	print("PASS: menu previews %dx%d" % [CARD.x, CARD.y])
	quit()

func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	var height := int(shot.get_width() * CARD.y / float(CARD.x))
	shot = shot.get_region(Rect2i(0, (shot.get_height() - height) / 2, shot.get_width(), height))
	shot.resize(CARD.x, CARD.y, Image.INTERPOLATE_LANCZOS)
	assert(shot.save_webp("res://assets/ui/%s.webp" % name, true, 0.82) == OK)
	shot.save_png("res://build/qa/menu-%s.png" % name)
