extends SceneTree
func _initialize() -> void:
	go.call_deferred()
func go() -> void:
	var lib: AnimationLibrary = load("res://assets/animations/%s_library.res" % (OS.get_cmdline_user_args()[2] if OS.get_cmdline_user_args().size() > 2 else "mixamo"))
	var model: Node3D = load("res://assets/models/%s.glb" % (OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else "engineer")).instantiate()
	root.add_child(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.root_node = ap.get_path_to(model)
	ap.add_animation_library("a", lib)
	var clip := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "pistol_idle"
	ap.play("a/" + clip)
	ap.seek(0.0, true)
	ap.advance(0)
	dump(sk, "POSE")
	sk.reset_bone_poses()
	dump(sk, "REST")
	quit()
func dump(sk: Skeleton3D, tag: String) -> void:
	var g := func(n): return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(n)).origin
	var hips: Vector3 = g.call("Hips")
	var h := hips.y - minf(g.call("LeftFoot").y, g.call("RightFoot").y)
	for n in ["LeftUpperLeg","LeftLowerLeg","LeftFoot","LeftToes","RightUpperLeg","RightLowerLeg","RightFoot","RightToes"]:
		var v: Vector3 = (g.call(n) - hips) / h
		# report in Blender's frame: x = -godot.x? model faces +Z; blender faces -Y => bx = gx, by = -gz, bz = gy
		print("%s %-18s %6.2f %6.2f %6.2f" % [tag, n, v.x, -v.z, v.y])
