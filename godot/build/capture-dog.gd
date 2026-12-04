extends SceneTree
# The zombie dog: rest pose next to the animated one, then idle, gallop, bite and death, seen from the side.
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
	game.place_hero(Vector2(-20, -20))
	var base := Vector3(0, 0, 9.5)
	game.spawn_enemy("zombie_dog")
	var dog = game.enemies[-1]
	dog.node.position = base
	dog.node.rotation.y = PI / 2
	var rest = game.world.instance_model("zombie_dog")
	game.field.add_child(rest)
	rest.position = base + Vector3(0, 0, -1.4)
	rest.rotation.y = PI / 2
	game.world.camera.look_at_from_position(base + Vector3(0, 0.75, 2.6), base + Vector3(0, 0.35, -0.6))
	for i in 30:
		dog.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("dog-idle")
	for i in 47:
		dog.anim.move(2.6, 1.0 / 60.0)
		await process_frame
	await save("dog-run")
	dog.anim.play("strike", 1.1)
	for i in 28:
		dog.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("dog-bite")
	dog.anim.die()
	for i in 150:
		dog.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("dog-dead")
	print("PASS dog captured")
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
