extends SceneTree
func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var n: Node = (load(path) as PackedScene).instantiate()
		var sk: Skeleton3D = n.find_children("*", "Skeleton3D", true, false)[0]
		var names := []
		for i in sk.get_bone_count():
			names.append(sk.get_bone_name(i))
		print("BONES ", path.get_file(), " ", sk.name, " ", names.size(), " ", names.filter(func(b): return b.begins_with("Left")))
	quit()
