extends SceneTree
# The forest models side by side on a plain ground, the forest, the cabins and the pickup in the game
# (build/qa/foliage-*.png).
const IDS := ["pine", "maple", "brush", "rocks", "grass", "flowers_cream", "flowers_coral"]
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.ui.status.hide()
	var row := Node3D.new()
	game.world.add_child(row)
	var x := 0.0
	for id in IDS:
		if not ResourceLoader.exists("res://assets/models/%s.glb" % id):
			continue
		var model: Node3D = game.world.instance_model(id)
		row.add_child(model)
		model.position = Vector3(x, 0, 30)
		x += 4.0 if id.begins_with("pine") or id.begins_with("maple") else 1.6
	game.world.camera.look_at_from_position(Vector3(x * 0.5, 4.0, 41), Vector3(x * 0.5, 3.0, 30))
	await save("foliage-row")
	game.world.camera.look_at_from_position(Vector3(0, 1.6, 34.5), Vector3(0, 0.6, 28))
	await save("foliage-close")
	row.queue_free()
	game.world.camera.reset()
	game.update_camera(0, true)
	await save("foliage-game")
	game.world.camera.look_at_from_position(Vector3(-4, 6, 14), Vector3(-10, 2, -4))
	await save("foliage-forest")
	game.world.camera.look_at_from_position(Vector3(0, 30, 34), Vector3(0, 0, -2))
	await save("foliage-village")
	for house: Array in game.world.HOUSES:
		var at: Vector2 = house[1]
		var out := at.normalized() * 10.0 + Vector2(3, 2)
		game.world.camera.look_at_from_position(Vector3(at.x + out.x, 11.0, at.y + out.y), Vector3(at.x, 1.5, at.y))
		await save("foliage-" + house[0])
	var pickup: Vector2 = game.world.PICKUP_AT
	game.world.camera.look_at_from_position(Vector3(pickup.x - 6, 4.0, pickup.y + 6), Vector3(pickup.x, 0.8, pickup.y))
	await save("foliage-pickup")
	print("PASS: foliage captures")
	quit()

func save(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
