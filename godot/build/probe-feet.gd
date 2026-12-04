extends SceneTree
func _initialize() -> void:
	go.call_deferred()
func go() -> void:
	var lib: AnimationLibrary = load("res://assets/animations/mixamo_library.res")
	var model: Node3D = load("res://assets/models/engineer.glb").instantiate()
	root.add_child(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.root_node = ap.get_path_to(model)
	ap.add_animation_library("a", lib)
	var y := func(n): return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(n)).origin).y
	print("REST hips %.3f lfoot %.3f rfoot %.3f ltoe %.3f motion_scale %.3f" % [y.call("Hips"), y.call("LeftFoot"), y.call("RightFoot"), y.call("LeftToes"), sk.motion_scale])
	for clip in ["pistol_idle", "pistol_walk", "pistol_run", "pistol_strafe"]:
		ap.play("a/" + clip)
		ap.seek(0.0, true)
		ap.advance(0)
		var anim := lib.get_animation(clip)
		var t := anim.find_track(NodePath("%GeneralSkeleton:Hips"), Animation.TYPE_POSITION_3D)
		print("%s hips %.3f lfoot %.3f rfoot %.3f ltoe %.3f rtoe %.3f  track0=%s" % [clip, y.call("Hips"), y.call("LeftFoot"), y.call("RightFoot"), y.call("LeftToes"), y.call("RightToes"), anim.track_get_key_value(t, 0) if t >= 0 else "none"])
	quit()
