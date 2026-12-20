extends SceneTree
const Style = preload("res://scripts/interface_style.gd")
const Portrait = preload("res://scripts/live_portrait.gd")

func _initialize() -> void:
	create_timer(40.0).timeout.connect(func(): quit(8))
	verify.call_deferred()

func frame(shot, out: String, label: String) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = shot.target.get_texture().get_image()
	var clear := 0
	var painted := 0
	for y in range(0, 256, 8):
		for x in range(0, 256, 8):
			var alpha := img.get_pixel(x, y).a
			if alpha > 0.9:
				painted += 1
			elif alpha < 0.1:
				clear += 1
	assert(clear > 100 and painted > 100, "transparent background and visible model: %d/%d" % [clear, painted])
	if not out.is_empty():
		assert(img.save_png(out.path_join("portrait-" + label + ".png")) == OK)
		assert(root.get_texture().get_image().save_png(out.path_join("game-" + label + ".png")) == OK)
	return img

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.tutorial = null
	game.sound_on = false
	game.paused = false
	game.ui.hide_menu()
	var shot = game.ui.live_portrait
	assert(shot != null and shot.target.world_3d != root.world_3d and shot.target.transparent_bg)
	var args := OS.get_cmdline_user_args()
	var output := str(args[0]) if not args.is_empty() else ""
	for i in 24:
		await process_frame
	assert(shot.equipped == "pistol" and shot.weapon_copy.visible)
	assert(game.ui.face.texture == shot.target.get_texture())
	var pistol := await frame(shot, output, "pistol")
	game.set_weapon("m4")
	for i in 24:
		await process_frame
	assert(shot.equipped == "m4" and shot.weapon_copy.visible)
	var rifle := await frame(shot, output, "m4")
	assert(rifle.get_data() != pistol.get_data())
	game.set_process(false)
	game.ui.set_process(false)
	game.hero_model.hide()
	shot.sync_actor(game)
	assert(shot.weapon_copy.visible, "FPS-hidden actor still renders in portrait")
	assert(shot.rig.get_bone_pose(shot.head).is_equal_approx(shot.source_rig.get_bone_pose(shot.head)))
	var normal: Quaternion = shot.rig.get_bone_pose_rotation(shot.chest)
	game.invincible = 0.0
	game.armor = 0
	var hp: float = game.hero_hp
	game.hurt_hero(16.0, 0.42, game.hero_at + Vector2.RIGHT)
	assert(game.hero_hp < hp)
	game.hero_hit_react.left = 0.25
	shot.sync_actor(game)
	assert(not shot.rig.get_bone_pose_rotation(shot.chest).is_equal_approx(normal), "real hurt event bends the mirrored chest")
	shot.draw()
	await frame(shot, output, "hit")
	game.weapon_model.hide()
	shot.sync_actor(game)
	assert(not shot.weapon_copy.visible)
	game.ui.set_process(true)
	var cycles: int = shot.samples
	game.ui.toggle_qa_portrait()
	for i in 12:
		await process_frame
	assert(shot.samples == cycles and game.ui.face.texture == Style.portrait("engineer"))
	assert(not Portrait.permitted(true))
	print("PASS real pose, pistol/rifle swap, hit reaction, hidden FPS model, hidden held item, alpha and fallback")
	game.queue_free()
	await process_frame
	quit()
