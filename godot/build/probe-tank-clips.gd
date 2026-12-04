extends SceneTree
# Prints hips height and hand speeds through the tank's attack clips to place the moment the blow lands.
func _initialize() -> void:
	probe.call_deferred()
func probe() -> void:
	var model: Node3D = (load("res://assets/models/tank.glb") as PackedScene).instantiate()
	root.add_child(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var player := AnimationPlayer.new()
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	var lib: AnimationLibrary = load("res://assets/animations/tank_library.res")
	player.add_animation_library("c", lib)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in ["mutant_punch", "mutant_swiping", "mutant_jump_attack"]:
		player.play("c/" + clip)
		var length := lib.get_animation(clip).length
		var prev := {}
		var line := ""
		var t := 0.0
		while t <= length:
			player.seek(t, true)
			var hips := sk.get_bone_global_pose(sk.find_bone("Hips")).origin
			var out := "%.2f h=%.2f" % [t, hips.y]
			for b in ["LeftHand", "RightHand"]:
				var p := sk.get_bone_global_pose(sk.find_bone(b)).origin
				if prev.has(b):
					out += " %s=%.1f" % [b.left(1), p.distance_to(prev[b]) / 0.1]
				prev[b] = p
			line += out + "\n"
			t += 0.1
		print("== ", clip, " ", length, "\n", line)
	quit()
