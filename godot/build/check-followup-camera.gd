extends SceneTree
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var g = load("res://main.tscn").instantiate()
	root.add_child(g)
	g.hero_id = "heavy"
	g.start_game()
	g.set_physics_process(false)
	g.sound_on = false
	g.auto_aim = false
	g.gold = 850
	assert(g.upgrade_structure("fence"))
	g.camp.step(150.0)
	var camp: Camp = g.camp_level()
	var cam = g.world.camera
	var origin := preload("res://scripts/rules.gd").CAMP_AT
	assert(not camp.camera_catwalk_solids.is_empty(), "tier II installs camera solids")
	print("solids ",camp.camera_catwalk_solids.size(), " routes ", camp.catwalks.size())
	var blocked := 0
	var displacements := 0
	var tried := 0
	var west_record := -1.0
	var med_record := -INF
	var west_state := Vector4.ZERO
	var med_state := Vector4.ZERO
	for at in [Vector2(-4, 4), Vector2(-4, 4.2), Vector2(-3, 3), Vector2(-4.35, 4.35), Vector2(4,0), Vector2(4, -0.5), Vector2(4.3,0), Vector2(4.6,0.75), Vector2(4.7,-1.6), Vector2(5.0,0), Vector2(5.35,-0.45), Vector2(5.9,0.5)]:
		var is_west: bool = at.x < 0
		for view in [1,2,4]:
			for degrees in range(-180, 180, 15):
				for elevated in [0.0, 15.0, 30.0]:
					g.place_hero(origin + at)
					cam.set_view(view)
					cam.reset()
					cam.yaw = deg_to_rad(degrees)
					cam.pitch = deg_to_rad(elevated)
					g.update_camera(0, true)
					var pivot: Vector3 = cam.focus
					var raw: Vector3 = pivot - cam.reticle_ray() * cam.VIEWS[view]
					var camera_hit := camp._camera_catwalk_hit(pivot, raw)
					assert(cam.global_position.is_finite() and cam.reticle_ray().is_finite(), "camera stays finite")
					var hit := float(g.clip_camera(pivot, cam.global_position))
					if cam.arm > .04:
						assert(hit > .98, "camera position cannot cross cover: %s, %s, %s, %s, %s" % [at, view, degrees, elevated, hit])
					if camera_hit < 0.99:
						blocked += 1
						var score: float = cam.arm - 2.0 * camera_hit
						if is_west and view == 2 and score > west_record:
							west_record = score
							west_state = Vector4(at.x, at.y, degrees, elevated)
					var center: Vector3 = Vector3(origin.x + at.x, 1.48 if view == 4 else 1.34, origin.y + at.y)
					var right: Vector2 = cam.right_on_ground()
					var nominal: Vector3 = center + Vector3(right.x, 0.0, right.y) * minf(0.65, cam.get_viewport().get_visible_rect().size.aspect() * (0.34 if view == 4 else 0.48))
					var old_arm: float = g.obstacle_hit(nominal, nominal - cam.reticle_ray() * cam.VIEWS[view], null, 0.14)
					var recovery: float = cam.arm - minf(1.0, old_arm) * cam.VIEWS[view]
					if not is_west and view == 1 and recovery > med_record:
						med_record = recovery
						med_state = Vector4(at.x, at.y, degrees, elevated)
					var offset: Vector2 = Vector2(pivot.x, pivot.z) - origin - at
					if offset.dot(cam.right_on_ground()) < 0.10:
						displacements += 1
					tried += 1
	print("camera rays=", tried, " catwalk reactions=", blocked, " alternate/center=", displacements, " supply=", west_state, " med=", med_state," medical alternate arm gain vs nominal=",med_record)
	assert(blocked > 1, "supply approaches exercise actual rail geometry")
	assert(displacements > 1 and med_record > 0.4, "med/supply approaches find a safe alternate target")
	var med := camp.get_node("Structures/MedicalTent") as Node3D
	var below := med.to_global(Vector3(0, 1.70, 0))
	var above := med.to_global(Vector3(0, 2.90, 0))
	assert(camp.camera_roof_hit(below, above) < 1.0, "the visible tent roof protects the camera")
	g.place_hero(origin + Vector2(0, 0))
	cam.set_view(3)
	g.update_camera(0, true)
	assert(cam.head_eye.is_finite() and not g.hero_model.visible, "first person unchanged")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		for i in 2:
			var row: Vector4 = [Vector4(-4, 4, 0, 15), med_state][i]
			g.place_hero(origin + Vector2(row.x, row.y))
			cam.set_view(2 if i == 0 else 1)
			cam.reset()
			cam.yaw = deg_to_rad(row.z)
			cam.pitch = deg_to_rad(row.w)
			g.update_camera(0, true)
			g.ui.refresh()
			await create_timer(3.5 if i == 0 else 0.1).timeout
			for f in 4:
				await RenderingServer.frame_post_draw
			assert(root.get_texture().get_image().save_png(args[0].path_join("camera-" + ("supply" if i == 0 else "med") + "-after.png")) == OK)
	g.free()
	print("PASS physical camp camera, roof, shoulder, and first-person paths")
	quit()
