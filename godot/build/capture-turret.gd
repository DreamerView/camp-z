extends SceneTree
# The turret: side view (barrel height), front view and a turret shooting at a zombie (build/qa/turret-*.png).
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.ui.status.hide()
	var b = null
	for item in game.buildings:
		if item.kind == "turret":
			b = item
	var at: Vector3 = b.node.global_position
	b.model.rotation.y = game.facing(Vector2.RIGHT)
	game.world.camera.look_at_from_position(at + Vector3(0.2, 0.9, 3.4), at + Vector3(0.2, 0.7, 0))
	await save("turret-side")
	game.world.camera.look_at_from_position(at + Vector3(3.0, 1.6, 2.2), at + Vector3(0, 0.6, 0))
	await save("turret-front")
	game.phase = "night"
	game.spawn_enemy("zombie")
	var z = game.enemies[-1]
	z.at = b.at + Vector2(4.5, 1.5)
	z.node.position = game.World.to_3d(z.at)
	b.cooldown = 0
	game.step_buildings(0.01)
	for i in 2:
		game.step_projectiles(0.012)
	game.world.camera.look_at_from_position(at + Vector3(1.0, 2.0, 4.5), at + Vector3(2.0, 0.8, 0.5))
	await save("turret-shot")
	var aabb := AABB()
	for mesh in b.model.find_children("*", "MeshInstance3D", true, false):
		aabb = aabb.merge(mesh.get_aabb())
	print("TURRET box ", aabb, " forward = ", game.facing(Vector2.RIGHT))
	print("PASS: turret captures")
	quit()

func save(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var shot := root.get_viewport().get_texture().get_image()
	assert(shot.save_png("res://build/qa/%s.png" % name) == OK)
