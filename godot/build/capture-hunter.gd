extends SceneTree
# The three new zombie dog breeds in a gallop, then the hunter through a real pounce: crawl, scream, leap,
# pin (the hero on his death clip, the hunter gnawing), and the hero back on his feet after breaking free.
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
	game.place_hero(Vector2(-20, -20))
	var base := Vector3(0, 0, 9.5)
	var dogs := []
	for i in 3:
		game.spawn_enemy("zombie_dog_%d" % (i + 1))
		var dog = game.enemies[-1]
		dog.node.position = base + Vector3(-1.3 + i * 1.3, 0, 0)
		dog.node.rotation.y = PI / 2
		dogs.append(dog)
	game.world.camera.look_at_from_position(base + Vector3(0, 0.9, 3.4), base + Vector3(0, 0.35, 0))
	for i in 30:
		for dog in dogs:
			dog.anim.move(0.0, 1.0 / 60.0)
		await process_frame
	await save("dogs3-idle")
	for i in 47:
		for dog in dogs:
			dog.anim.move(2.4, 1.0 / 60.0)
		await process_frame
	await save("dogs3-run")
	for dog in dogs:
		dog.node.queue_free()
	game.enemies.clear()
	# hunter, from the side of its run at the hero
	var hero_spot := Vector2(-2.0, 11.0)
	game.place_hero(hero_spot)
	game.hero_model.rotation.y = game.facing(Vector2.RIGHT)
	game.spawn_enemy("zombie_hunter")
	var hunter = game.enemies[-1]
	hunter.at = hero_spot + Vector2(10.5, 0)
	var eye := Vector3(2.5, 1.9, 19.0)
	game.world.camera.look_at_from_position(eye, Vector3(2.5, 0.7, 11.0))
	var shots := {"crawl": false, "scream": false, "leap": false, "pin": false}
	for frame in 400:
		game.step_enemies(1.0 / 60.0)
		await process_frame
		if not shots.crawl and hunter.anim.current == "crawl" and frame > 25:
			shots.crawl = true
			var near: Vector3 = hunter.node.position
			game.world.camera.look_at_from_position(near + Vector3(-1.2, 1.2, -3.0), near + Vector3(-0.3, 0.4, 0))
			await save("hunter-crawl")
		elif not shots.scream and hunter.windup and hunter.hold < 0.8:
			shots.scream = true
			var near: Vector3 = hunter.node.position
			game.world.camera.look_at_from_position(near + Vector3(-0.6, 1.5 + (2.0 if "scream" == "leap" else 0.0), 3.6), near + Vector3(-0.6, 0.6 + (1.6 if "scream" == "leap" else 0.0), 0))
			await save("hunter-scream")
		elif not shots.leap and hunter.strike_kind == "jump" and hunter.strike_time > 0.75:
			shots.leap = true
			var near: Vector3 = hunter.node.position
			game.world.camera.look_at_from_position(near + Vector3(-0.6, 1.5 + (2.0 if "leap" == "leap" else 0.0), 3.6), near + Vector3(-0.6, 0.6 + (1.6 if "leap" == "leap" else 0.0), 0))
			await save("hunter-leap")
		elif not shots.pin and game.pinned_by != null and game.pin_left < 2.6:
			shots.pin = true
			var spot: Vector3 = game.hero_model.position
			game.world.camera.look_at_from_position(spot + Vector3(1.2, 1.4, 3.0), spot + Vector3(0.4, 0.4, 0))
			await save("hunter-pin")
			break
	assert(shots.values().all(func(v): return v), str(shots))
	while game.pinned_by != null:
		game.jump()
	for frame in 60:
		game.step_enemies(1.0 / 60.0)
		await process_frame
	await save("hunter-free")
	print("PASS hunter captured")
	quit()
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
