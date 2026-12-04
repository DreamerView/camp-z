extends SceneTree
func _initialize() -> void:
	var lib := load(OS.get_cmdline_user_args()[0]) as AnimationLibrary
	for name in lib.get_animation_list():
		var a := lib.get_animation(name)
		var kinds := {}
		var bones := []
		for t in a.get_track_count():
			kinds[a.track_get_type(t)] = kinds.get(a.track_get_type(t), 0) + 1
			bones.append(String(a.track_get_path(t)).get_slice(":", 1))
		print(name, " len=", a.length, " tracks=", a.get_track_count(), " types=", kinds, " keys0=", a.track_get_key_count(0) if a.get_track_count() else 0, " ", bones.slice(0, 8))
	quit()
