extends SceneTree
# The three followers: idle with the pistol in front, their rest (T-pose) models behind.
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.ui.visible = false
	game.squad.recruit(game)
	game.squad.recruit(game)
	for i in 40:
		await process_frame
	game.set_physics_process(false)
	game.hero_at = Vector2(-20, -20)
	game.place_hero(Vector2(-20, -20))
	var base := Vector3(0, 0, 9.5)
	for i in game.squad.fighters.size():
		var unit = game.squad.fighters[i]
		unit.model.position = base + Vector3(i * 1.3 - 1.3, 0, 0)
		unit.model.rotation.y = 0.0
		var rest = game.world.instance_model(unit.spec.model)
		game.field.add_child(rest)
		rest.position = base + Vector3(i * 2.0 - 2.0, 0, -3.0)
	game.world.camera.look_at_from_position(base + Vector3(0, 1.7, 4.4), base + Vector3(0, 1.1, -1.2))
	for i in 20:
		for unit in game.squad.fighters:
			unit.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("followers-idle")
	for i in 40:
		for unit in game.squad.fighters:
			unit.anim.move(1.5, 1.0 / 60.0)
		await process_frame
	await save("followers-walk")
	print("PASS followers captured: %d" % game.squad.fighters.size())
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
