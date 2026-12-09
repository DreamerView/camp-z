extends SceneTree

const World = preload("res://scripts/world.gd")

## Open ground east of the camp by the forest road (no tree within ~20 m, inside the arena, ADR-0019).
const GROUND := Vector2(58.0, 326.0)
func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var scene := load("res://main.tscn") as PackedScene
	var game = scene.instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.set_physics_process(false)
	assert(game.hero_pose.skeleton != null)
	assert(game.hero_pose.left_leg >= 0 and game.hero_pose.right_leg >= 0)
	assert(game.world.camera.projection == Camera3D.PROJECTION_PERSPECTIVE)
	game.hero_at = GROUND                   # open ground: the walk must not meet the camp's props or trees
	game.update_camera(0, true)
	var world_start: Vector2 = game.hero_at
	var camera_start: Vector3 = game.world.camera.position
	game.world.camera.orbit(Vector2(PI / 2.0 / 0.004, 0))
	game.update_camera(0, true)
	assert(game.world.camera.position.distance_to(camera_start) > 3)
	assert(game.hero_at == world_start)
	assert(game.world.camera.forward_on_ground().dot(Vector2.RIGHT) > 0.98)
	game.ui.touch_move = Vector2.UP
	for frame in 35:
		game.step_player(1.0 / 60)
	assert(game.hero_at.x > world_start.x + 0.65)
	assert(absf(game.hero_at.y - world_start.y) < 0.11)
	game.ui.touch_move = Vector2.ZERO
	game.jump()
	var maximum := 0.0
	for frame in 70:
		game.step_player(1.0 / 60)
		maximum = maxf(maximum, game.hero_height)
	assert(maximum > 0.64 and game.hero_height == 0)
	assert(game.cylinder_hit(Vector3(-2, 1, 0), Vector3(2, 1, 0), Vector2.ZERO, 0.5, 1.7) < 1)
	assert(game.cylinder_hit(Vector3(-2, 3, 0), Vector3(2, 3, 0), Vector2.ZERO, 0.5, 1.7) > 1)
	# the camera stops short of solid things: the parked car with the town, the camp's tent without it (ADR-0019)
	var car := World.to_3d(World.CAR_AT, 1.0) if preload("res://scripts/rules.gd").TOWN_ENABLED 			else World.to_3d(game.camp_level().structure_rect("hq").get_center(), 1.0)
	assert(game.clip_camera(car - Vector3.RIGHT * 5.0, car + Vector3.RIGHT * 5.0) < 0.9)
	game.start_night()
	game.step_phase(0.7)
	assert(game.enemies.size() == 1 and (game.enemies[0].anim != null or game.enemies[0].pose.skeleton != null))
	assert(game.enemies[0].anim != null or game.enemies[0].pose.left_arm >= 0)
	print("PASS: skeletal animation, perspective orbit, camera-relative movement, jump, height-aware collision and infected rig")
	quit()
