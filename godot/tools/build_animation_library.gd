## Collects the retargeted clip GLBs into one shared AnimationLibrary resource.
##
## godot --headless --path . --script res://tools/build_animation_library.gd -- [source_dir|model.glb] [library_path] [profile]
##   source: a folder of one-clip GLBs (Mixamo packs), or one GLB that carries all its clips (the zombie dog:
##   tools/import_quadruped.py exports the model with every clip; track paths then match that model)
##   speeds (optional 4th argument, "walk=1.82,run=2.17"): in-place ground speeds (m/s) of those roles' clips,
##   stored as their "ground_speed"; import_quadruped.py prints them for each model
##   defaults: res://assets/animations/source  res://assets/animations/mixamo_library.res  shooter
##   profile: a built-in AnimationProfile name (shooter, zombie) used for loop modes and the role report
##
## For every clip: name = file name, loop mode from the profile role it plays, horizontal root motion of the
## root bone measured (meta "ground_speed", in hip heights per second because retargeting normalises position
## tracks) and removed, because the game moves the character itself. Vertical hip motion is kept.
extends SceneTree

const Profile = preload("res://scripts/animation/animation_profile.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var source := args[0] if args.size() > 0 else "res://assets/animations/source"
	var target := args[1] if args.size() > 1 else "res://assets/animations/mixamo_library.res"
	var profile: AnimationProfile = Profile.named(args[2] if args.size() > 2 else "shooter")
	if profile == null:
		push_error("unknown profile %s" % args[2])
		quit(1)
		return
	var library := AnimationLibrary.new()
	var files := DirAccess.get_files_at(source) if not source.ends_with(".glb") else PackedStringArray()
	if source.ends_with(".glb"):
		var model := (load(source) as PackedScene).instantiate()
		for player in model.find_children("*", "AnimationPlayer", true, false):
			for name in (player as AnimationPlayer).get_animation_list():
				if name != &"RESET":
					library.add_animation(name, (player as AnimationPlayer).get_animation(name).duplicate(true))
		model.free()
	for file in files:
		if not file.ends_with(".glb"):
			continue
		var scene := load(source.path_join(file)) as PackedScene
		if scene == null:
			push_error("cannot load %s" % file)
			continue
		var root := scene.instantiate()
		var players := root.find_children("*", "AnimationPlayer", true, false)
		var clip: Animation = null
		if not players.is_empty():
			var player := players[0] as AnimationPlayer
			for name in player.get_animation_list():
				if name != &"RESET":
					clip = player.get_animation(name).duplicate(true)
					break
		root.free()
		if clip == null:
			push_error("%s has no animation" % file)
			continue
		library.add_animation(StringName(file.get_basename()), clip)
	for name in library.get_animation_list():
		strip_root_motion(library.get_animation(name), profile.root_bone)
		if profile.drop_finger_tracks:
			drop_fingers(library.get_animation(name))
	var roles := profile.resolve(library)
	if args.size() > 3:
		for pair in args[3].split(",", false):
			var role := pair.get_slice("=", 0)
			if roles.has(role):
				library.get_animation(roles[role]).set_meta("ground_speed", float(pair.get_slice("=", 1)))
	for role in roles:
		var clip := library.get_animation(roles[role])
		clip.loop_mode = Animation.LOOP_LINEAR if profile.loops(role) else Animation.LOOP_NONE
	var err := ResourceSaver.save(library, target)
	print("LIBRARY %s: %d clips, err=%d" % [target, library.get_animation_list().size(), err])
	for role in roles:
		var clip := library.get_animation(roles[role])
		print("  %-9s %-28s %.2fs loop=%s speed=%s" % [role, roles[role], clip.length, clip.loop_mode != 0, clip.get_meta("ground_speed", "-")])
	var missing := []
	for role in profile.clips:
		if not roles.has(role):
			missing.append(role)
	if not missing.is_empty():
		print("  no clip for: ", ", ".join(missing))
	quit(err)

static func strip_root_motion(clip: Animation, bone: String) -> void:
	for t in clip.get_track_count():
		if clip.track_get_type(t) != Animation.TYPE_POSITION_3D or String(clip.track_get_path(t)).get_slice(":", 1) != bone:
			continue
		var count := clip.track_get_key_count(t)
		if count < 2:
			return
		var first: Vector3 = clip.track_get_key_value(t, 0)
		var last: Vector3 = clip.track_get_key_value(t, count - 1)
		var travel := Vector2(last.x - first.x, last.z - first.z).length()
		if clip.length > 0.0:
			clip.set_meta("ground_speed", travel / clip.length)
		for k in count:
			var value: Vector3 = clip.track_get_key_value(t, k)
			clip.track_set_key_value(t, k, Vector3(first.x, value.y, first.z))
		return

static func drop_fingers(clip: Animation) -> void:
	for t in range(clip.get_track_count() - 1, -1, -1):
		var bone := String(clip.track_get_path(t)).get_slice(":", 1)
		for finger in ["Thumb", "Index", "Middle", "Ring", "Little", "Pinky"]:
			if bone.contains(finger):
				clip.remove_track(t)
				break
