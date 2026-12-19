extends RefCounted
const LIBRARY_PATH := "res://scripts/perf/hero_death_library.res"

static func play(model: Node3D, animator, long_weapon: bool) -> float:
	if not ResourceLoader.exists(LIBRARY_PATH):
		return 0.0
	var clips := load(LIBRARY_PATH) as AnimationLibrary
	if clips == null:
		return 0.0
	var name := &"long_fall" if long_weapon else &"sidearm_fall"
	if not clips.has_animation(name):
		return 0.0
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		return 0.0
	var rig := rigs[0] as Skeleton3D
	var clip := clips.get_animation(name).duplicate() as Animation
	for i in range(clip.get_track_count() - 1, -1, -1):
		var bone := String(clip.track_get_path(i)).get_slice(":", 1)
		var bone_idx := rig.find_bone(bone)
		if bone_idx < 0:
			clip.remove_track(i)
			continue
		clip.track_set_path(i, NodePath(String(model.get_path_to(rig)) + ":" + bone))
		if clip.track_get_type(i) == Animation.TYPE_ROTATION_3D:
			# Ease from the live stance rather than briefly snapping to the FBX bind or aiming pose.
			for k in range(clip.track_get_key_count(i) - 1, -1, -1):
				if clip.track_get_key_time(i, k) < 0.12:
					clip.track_remove_key(i, k)
			clip.rotation_track_insert_key(i, 0.0, rig.get_bone_pose_rotation(bone_idx))
	if clip.get_track_count() < 15:
		return 0.0
	if is_instance_valid(animator):
		if is_instance_valid(animator.tree):
			animator.tree.active = false
		if is_instance_valid(animator.aim_pitch_layer):
			animator.aim_pitch_layer.active = false
	var library := AnimationLibrary.new()
	library.add_animation(name, clip)
	var player := AnimationPlayer.new()
	player.name = "HeroDeathPlayer"
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	player.add_animation_library(&"", library)
	player.play(name)
	player.advance(0.0)
	return clip.length
