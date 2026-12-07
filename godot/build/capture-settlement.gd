extends SceneTree
## Regenerate the radar from the actual playable rectangle and take settlement screenshots.
## godot --path . -s build/capture-settlement.gd

const Rules = preload("res://scripts/rules.gd")
const PHOTOS := [
	["camp", Vector3(3.3, 4.15, 15.0), Vector3(-3.4, 1.20, -4.4), Vector2(-0.1, 9.6)],
	["street", Vector3(-42.2, 4.5, 16.8), Vector3(-16.0, 1.58, 0.9), Vector2(-35.5, 12.2)],
	["south", Vector3(-8.2, 5.6, 12.0), Vector3(-29.0, 1.9, 22.0), Vector2(-15.8, 10.1)],
	["stations", Vector3(48.8, 5.7, 15.1), Vector3(48.3, 1.28, -7.0), Vector2(46.7, 6.0)],
]

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	var output := "res://build/qa/" + str(ProjectSettings.get_setting("application/config/version")).replace(".", "")
	assert(DirAccess.make_dir_recursive_absolute(output) == OK)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.start_game()
	game.ui.hide()
	game.set_physics_process(false)
	game.quality.choose("high")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	root.size = Vector2i(1152, 648)
	var camera: Camera3D = game.world.camera
	for view: Array in PHOTOS:
		game.place_hero(view[3])
		camera.look_at_from_position(view[1], view[2])
		camera.fov = 63.0
		var photo := await frame(game)
		assert(photo.save_jpg("%s/village-%s.jpg" % [output, view[0]], 0.95) == OK)

	game.world.environment.fog_enabled = false
	game.world.sun.shadow_enabled = false
	game.field.hide()
	game.camp_status.hide()
	camera.far = 300.0
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 167.5
	camera.look_at_from_position(Vector3(9, 100, 135), Vector3(9, 0, 2))
	var overview := await frame(game)
	assert(overview.save_jpg(output.path_join("village-overview.jpg"), 0.95) == OK)

	root.size = Vector2i(960, 640)
	camera.size = Rules.BOUNDS.x * 2.0
	camera.look_at_from_position(Vector3(0, 170, 0), Vector3.ZERO, Vector3.FORWARD)
	var map := await frame(game)
	map.resize(600, 400, Image.INTERPOLATE_LANCZOS)
	map.adjust_bcs(0.71, 0.90, 0.65)
	assert(map.save_webp("res://assets/ui/radar_map.webp", true, 0.82) == OK)
	print("PASS settlement captured and radar updated")
	quit()

func frame(game) -> Image:
	for i in 8:
		if game.paused:
			game.set_pause(false)
		game.ui.hide()
		await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
