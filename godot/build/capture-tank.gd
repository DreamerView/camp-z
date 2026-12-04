extends SceneTree
# Tank boss frames: rest (T-pose), roar, walk, run, punch, dying.
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.ui.visible = false
	game.set_physics_process(false)
	game.hero_at = Vector2(-20, -20)
	game.spawn_enemy("tank")
	var tank = game.enemies[0]
	tank.at = Vector2(4, 6)
	tank.node.position = Vector3(4, 0, 6)
	tank.node.rotation.y = 0.0
	var at: Vector3 = tank.node.position
	var cam: Camera3D = game.world.camera
	var rest = game.world.instance_model("tank")
	game.field.add_child(rest)
	rest.position = at + Vector3(-3.2, 0, 0)
	cam.look_at_from_position(at + Vector3(-1.6, 1.6, 6.5), at + Vector3(-1.6, 1.25, 0))
	await frames(3)
	await save("tank-rest-and-roar")
	rest.queue_free()
	var shots := [["walk", 1.3], ["run", 3.0]]
	for shot in shots:
		for i in 45:
			tank.anim.move(shot[1], 1.0 / 60.0)
			await process_frame
		cam.look_at_from_position(at + Vector3(2.6, 1.7, 2.6), at + Vector3(0, 1.2, 0))
		await save("tank-%s" % shot[0])
	tank.anim.play("strike", 1.05)
	for i in 30:
		tank.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("tank-strike")
	for shot in [["swipe", 2.2, 1.25], ["jump_attack", 2.9, 1.0], ["jump_attack", 2.9, 1.72]]:
		tank.anim.play(shot[0], shot[1])
		for i in int(shot[2] * 60):
			tank.anim.move(0.0, 1.0 / 60.0)
			await process_frame
		cam.look_at_from_position(at + Vector3(4.2, 2.2, 4.2), at + Vector3(0, 1.6, 0))
		await save("tank-%s-%.2f" % [shot[0], shot[2]])
		for i in 120:
			tank.anim.move(0.0, 1.0 / 60.0)
			await process_frame
	game.damage_enemy(tank, 99999.0)
	for i in 220:
		game.step_enemies(1.0 / 60.0)
		await process_frame
	await save("tank-dead")
	print("PASS tank frames")
	quit()
func frames(n: int) -> void:
	for i in n * 20:
		await process_frame
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
