extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const Camera = preload("res://scripts/orbit_camera.gd")
var modified: Array[Vector3] = []

func _initialize() -> void:
	verify.call_deferred()
	create_timer(25.0).timeout.connect(func(): quit(9))

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.request_start()
	game.start_game()
	game.set_process(false)
	game.set_physics_process(false)
	game.sound_on = false
	game.world.terrain_cells.clear() # isolated reticle fixture, not production terrain
	var field_at := Rules.CAMP_AT + Vector2(0.0, -16.0)
	game.place_hero(field_at)
	var cam = game.world.camera
	cam.set_view(Camera.FIRST_PERSON)
	cam.yaw = 0.0
	cam.pitch = 0.0
	game.update_camera(0.0, true)
	var kind: String = Rules.COMMON_ZOMBIES[0]
	var behind = game.spawn_enemy(kind, field_at + Vector2(0.0, 1.80))
	var side = game.spawn_enemy(kind, field_at + Vector2(2.0, 0.0))
	assert(not game.first_person_auto_target(12.0).is_finite(), "side/back must be ignored")
	var front = game.spawn_enemy(kind, field_at + Vector2(0.0, -6.0))
	assert(game.planar(game.first_person_auto_target(12.0)).is_equal_approx(front.at), "prefer near reticle, not nearby behind")
	cam.yaw = PI
	game.update_camera(0.0, true)
	assert(game.planar(game.first_person_auto_target(12.0)).is_equal_approx(behind.at), "changing view changes eligible target")
	cam.yaw = -PI / 2.0
	game.update_camera(0.0, true)
	assert(not game.first_person_auto_target(12.0).is_finite())
	game.auto_aim = true
	var rounds: int = game.ammo
	game.step_player(1.0 / 60)
	assert(game.ammo == rounds, "no target, no ammo consumed")
	game.firing = true
	game.step_player(1.0 / 60)
	assert(game.ammo == rounds - 1 and game.projectiles.size() == 1, "manual shot works with auto enabled, no auto eligible target")
	var shot = game.projectiles[0]
	assert(shot.velocity.normalized().dot(cam.reticle_ray()) > 0.97, "manual shot went towards current camera")
	assert(game.muzzle_flash.global_position.distance_to(shot.at) < 0.10, "visible flash and tracer start at same barrel")
	assert(side.hp == side.max_hp and behind.hp == behind.max_hp)

	game.firing = false
	game.auto_aim = false
	game.clear_field()
	cam.set_view(Camera.TIGHT_SHOULDER)
	cam.yaw = 0.0
	cam.pitch = deg_to_rad(53.0)
	game.shoulder_aim = true
	game.step_player(0.24)
	var rig: Skeleton3D = game.hero_rig
	var layer = game.hero_animator.aim_pitch_layer
	assert(is_instance_valid(layer) and layer.active and layer.angle > 0.55 and layer.chest >= 0)
	var hand := rig.find_bone("RightHand")
	var hips := rig.find_bone("Hips")
	rig.skeleton_updated.connect(func():
		if is_instance_valid(rig):
			modified = [rig.get_bone_global_pose(hand).origin, rig.get_bone_global_pose(hips).origin])
	for i in range(6):
		await process_frame
	assert(not modified.is_empty(), "modifier actually updates the rendered skeleton")
	var down := modified[0]
	var hip_down := modified[1]
	cam.pitch = deg_to_rad(-22.0)
	game.step_player(0.24)
	assert(layer.active and layer.angle < -0.27)
	for i in range(6):
		await process_frame
	assert(modified[0].y > down.y + 0.10, "up and down move the right hand in opposite vertical directions")
	assert(modified[1].distance_to(hip_down) < 0.12, "hips stay in their authored idle range")
	cam.set_view(Camera.FIRST_PERSON)
	game.step_player(0.70)
	assert(not layer.active, "first-person view model not tilted by chest animation")

	var camp = game.camp_model
	assert(not camp.projectile_slats.is_empty())
	var entry: Array = camp.projectile_slats.values()[0]
	var form: Transform3D = (entry[0] as Transform3D).affine_inverse()
	var left := form * Vector3(0.0, 0.17, -0.38)
	var right := form * Vector3(0.0, 0.17, 0.38)
	assert(camp.segment_hit(left, right, 0.045, 2.0, true) > 1.0, "visible lower gap is shoot-through")
	assert(camp.segment_hit(left, right, 0.045, 2.0) <= 1.0, "old actor/sight collider remains")
	for height in [0.36, 0.77, 1.19]:
		assert(camp.segment_hit(form * Vector3(0.0, height, -0.38), form * Vector3(0.0, height, 0.38), 0.02, 2.0, true) <= 1.0, "boards still block")
	assert(camp.segment_hit(form * Vector3(0.92, 0.17, -0.38), form * Vector3(0.92, 0.17, 0.38), 0.02, 2.0, true) <= 1.0, "end-post still blocks")
	for low_kind in ["zombie_crawler", "zombie_dog"]:
		game.clear_field()
		var target_at := form * Vector3(0.0, 0.17, 0.89)
		var target = game.spawn_enemy(low_kind, game.planar(target_at))
		target.floor_height = 0.0
		var health: float = target.hp
		game.fire_bullet(left, left, left.direction_to(target_at), 18.0, 0.6, 5.0, null, game.tracer, 0, true)
		for i in range(7):
			game.step_projectiles(1.0 / 60)
		assert(target.hp < health, "%s is hit through visible gap" % low_kind)
	# Retreating/open terrain stays separate; higher, solid wall kits do not get this slat test.
	camp.show_levels({"fence": [2, false]})
	assert(camp.projectile_slats.is_empty())
	game.clear_field()
	game.queue_free()
	await process_frame
	print("PASS player aim: forward-only auto, manual shot, muzzle/flash, rendered hero pitch, tier-I slats/blocking rails/posts, crawler/dog hit")
	quit()
