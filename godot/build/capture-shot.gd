extends SceneTree
# Shots from the barrel: pistol, M4 and shotgun fired at the crosshair, caught mid-flight with the muzzle flash
# (build/qa/shot-<weapon>.png), plus the barrel tip found for every weapon.
func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.auto_aim = false
	game.ui.visible = false
	game.gold = 2000
	for weapon in ["pistol", "m4", "shotgun", "m14"]:
		game.equip(weapon)
		game.world.camera.yaw = -0.9
		game.world.camera.pitch = deg_to_rad(8)
		for i in 40:
			await process_frame
		var tip: Vector3 = game.muzzle_point()
		var hand: Vector3 = game.weapon_model.global_position
		print("%-8s tip %s  hand %s  from hand %.2f m" % [weapon, tip, hand, tip.distance_to(hand)])
		game.ammo = 30
		game.fire_delay = 0.0
		game.firing = true
		for i in 4:
			await process_frame
		game.set_process(false)
		var at: Vector3 = game.hero_model.global_position
		var ahead: Vector3 = Vector3(game.direction.x, 0, game.direction.y)
		var side: Vector3 = ahead.cross(Vector3.UP)
		game.world.camera.look_at_from_position(at + side * 2.6 + ahead * 1.6 + Vector3(0, 1.5, 0), at + ahead * 2.2 + Vector3(0, 1.2, 0))
		for i in 4:
			await RenderingServer.frame_post_draw
		assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/shot-%s.png" % weapon) == OK)
		game.set_process(true)
		game.firing = false
		for i in 30:
			await process_frame
	print("PASS shots captured")
	quit()
