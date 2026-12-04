## Builds one AnimationLibrary out of clips that already live in other libraries, for a character whose moves
## come from several packs (the hunter: Scary Zombie Pack and Creature Pack). The libraries must share the
## skeleton layout (both are retargeted to the humanoid GeneralSkeleton), so their clips play on one model.
##
## godot --headless --path . --script res://tools/merge_animation_libraries.gd -- <target.res> <profile> <library.res> [...]
##
## Only the clips the profile's roles pick are copied (first library that has a match wins, in the order
## given), with the loop mode of their role. Root motion was already stripped and measured by the source
## libraries (meta "ground_speed" is kept).
extends SceneTree

const Profile = preload("res://scripts/animation/animation_profile.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var target := args[0]
	var profile: AnimationProfile = Profile.named(args[1])
	var merged := AnimationLibrary.new()
	var sources: Array[AnimationLibrary] = []
	for path in args.slice(2):
		sources.append(load(path) as AnimationLibrary)
	for role in profile.clips:
		for source in sources:
			var found := profile.resolve(source)
			if not found.has(role):
				continue
			var name: StringName = found[role]
			if not merged.has_animation(name):
				merged.add_animation(name, source.get_animation(name).duplicate(true))
			break
	var roles := profile.resolve(merged)
	for role in roles:
		var clip := merged.get_animation(roles[role])
		clip.loop_mode = Animation.LOOP_LINEAR if profile.loops(role) else Animation.LOOP_NONE
	var err := ResourceSaver.save(merged, target)
	print("MERGED %s: %d clips, err=%d" % [target, merged.get_animation_list().size(), err])
	for role in roles:
		var clip := merged.get_animation(roles[role])
		print("  %-12s %-26s %.2fs loop=%s speed=%s" % [role, roles[role], clip.length, clip.loop_mode != 0, clip.get_meta("ground_speed", "-")])
	var missing := []
	for role in profile.clips:
		if not roles.has(role):
			missing.append(role)
	if not missing.is_empty():
		print("  no clip for: ", ", ".join(missing))
	quit(err)
