extends SceneTree
func _initialize() -> void:
	capture.call_deferred()
func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game.gold = 1000
	game.hero_at = Vector2(0, 3.3)
	preload("res://build/check-squad.gd").add_fighters(game, game.Rules.SQUAD_MAX)
	game.hero_at = Vector2(0, 5.0)
	for i in 4:
		game.spawn_enemy()
		game.enemies[-1].at = Vector2(-3.0 + i * 2.0, 11.0)
	game.damage_enemy(game.enemies[1], 20)
	game.squad.hurt(game, game.squad.fighters[1], 70)
	for i in 50:
		await physics_frame
	game.set_physics_process(false)
	var at := World.to_3d(game.hero_at)
	game.world.camera.look_at_from_position(at + Vector3(4.5, 3.2, -4.0), at + Vector3(0, 1.0, 2.0))
	await save("bars-scene")
	var unit = game.squad.fighters[0]
	var u: Vector3 = unit.model.global_position
	game.world.camera.look_at_from_position(u + Vector3(1.6, 1.7, 2.2), u + Vector3(0, 1.3, 0))
	await save("bars-fighter")
	quit()
const World = preload("res://scripts/world.gd")
func save(name: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name)
