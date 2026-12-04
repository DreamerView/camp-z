extends SceneTree
# The six newer common zombies side by side: rest pose row, then walking, then striking.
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
	var base := Vector3(0, 0, 5.5)
	var list := []
	var kinds := ["zombie_kas", "zombie_afr", "zombie_afr_woman", "zombie_chiness", "zombie_chiness_woman", "zombie_dal"]
	for i in kinds.size():
		var kind: String = kinds[i]
		game.spawn_enemy(kind)
		var e = game.enemies[-1]
		e.node.position = base + Vector3(i * 1.1 - 2.75, 0, 0)
		e.node.rotation.y = 0.0
		list.append(e)
		var rest = game.world.instance_model(kind)
		game.field.add_child(rest)
		rest.position = base + Vector3(i * 1.6 - 4.0, 0, -3.5)
	var cam: Camera3D = game.world.camera
	cam.look_at_from_position(base + Vector3(0, 1.9, 5.6), base + Vector3(0, 1.1, -1.5))
	for i in 60:
		await process_frame
	await save("zombies6-rest-idle")
	for i in 50:
		for e in list:
			e.anim.move(1.4, 1.0 / 60.0)
		await process_frame
	await save("zombies6-walk")
	for e in list:
		e.anim.play("strike", 0.9)
	for i in 22:
		for e in list:
			e.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("zombies6-strike")
	print("PASS enemy frames")
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
