## Writes Godot's humanoid retargeting into the import settings of Mixamo GLBs (characters and animation libraries).
##
## godot --headless --path . --script res://tools/apply_mixamo_retarget.gd -- res://assets/models/engineer.glb [...]
##
## Every listed GLB gets the same BoneMap (Mixamo names -> SkeletonProfileHumanoid), bone renaming and the rest
## fixer, so all characters share one skeleton layout ("GeneralSkeleton", bones Hips, LeftUpperLeg, ...) and one
## animation library plays on all of them whatever their proportions. Run `godot --headless --import` afterwards.
extends SceneTree

const MIXAMO := {
	"Hips": "Hips", "Spine": "Spine", "Chest": "Spine1", "UpperChest": "Spine2", "Neck": "Neck", "Head": "Head",
	"LeftShoulder": "LeftShoulder", "LeftUpperArm": "LeftArm", "LeftLowerArm": "LeftForeArm", "LeftHand": "LeftHand",
	"LeftIndexProximal": "LeftHandIndex1", "LeftIndexIntermediate": "LeftHandIndex2", "LeftIndexDistal": "LeftHandIndex3",
	"RightShoulder": "RightShoulder", "RightUpperArm": "RightArm", "RightLowerArm": "RightForeArm", "RightHand": "RightHand",
	"RightIndexProximal": "RightHandIndex1", "RightIndexIntermediate": "RightHandIndex2", "RightIndexDistal": "RightHandIndex3",
	"LeftUpperLeg": "LeftUpLeg", "LeftLowerLeg": "LeftLeg", "LeftFoot": "LeftFoot", "LeftToes": "LeftToeBase",
	"RightUpperLeg": "RightUpLeg", "RightLowerLeg": "RightLeg", "RightFoot": "RightFoot", "RightToes": "RightToeBase",
}

# Mapped when the rig has them (Mixamo's full hand); rigs with only an index finger skip them.
const FINGERS := {
	"ThumbMetacarpal": "HandThumb1", "ThumbProximal": "HandThumb2", "ThumbDistal": "HandThumb3",
	"MiddleProximal": "HandMiddle1", "MiddleIntermediate": "HandMiddle2", "MiddleDistal": "HandMiddle3",
	"RingProximal": "HandRing1", "RingIntermediate": "HandRing2", "RingDistal": "HandRing3",
	"LittleProximal": "HandPinky1", "LittleIntermediate": "HandPinky2", "LittleDistal": "HandPinky3",
}

func _initialize() -> void:
	var files := OS.get_cmdline_user_args()
	if files.is_empty():
		push_error("list GLB paths after --")
		quit(1)
		return
	for path in files:
		quit_code = maxi(quit_code, configure(path))
	quit(quit_code)

var quit_code := 0

func configure(path: String) -> int:
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("cannot load %s" % path)
		return 1
	var root := scene.instantiate()
	var rigs := root.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		root.free()
		# Animation-only files have no skin, so Godot imports the bones as plain nodes until told otherwise.
		var flags := ConfigFile.new()
		if flags.load(path + ".import") == OK and not flags.get_value("params", "nodes/import_as_skeleton_bones", false):
			flags.set_value("params", "nodes/import_as_skeleton_bones", true)
			flags.save(path + ".import")
			print("REIMPORT %s: bones will import as Skeleton3D; import again and rerun" % path)
			return 0
		push_error("%s has no Skeleton3D" % path)
		return 1
	var skeleton := rigs[0] as Skeleton3D
	var prefix := ""
	for i in skeleton.get_bone_count():
		var bone := skeleton.get_bone_name(i)
		if bone.ends_with("Hips"):
			prefix = bone.trim_suffix("Hips")
	if prefix == "" and skeleton.find_bone("LeftUpperLeg") >= 0:
		# Already retargeted: the Mixamo names are gone. Drop our settings so the next import restores them.
		root.free()
		var old := ConfigFile.new()
		old.load(path + ".import")
		var subs: Dictionary = old.get_value("params", "_subresources", {})
		var nodes_old: Dictionary = subs.get("nodes", {})
		for key in nodes_old.keys():     # the node was renamed (GeneralSkeleton), so match by content
			if (nodes_old[key] as Dictionary).has("retarget/bone_map"):
				nodes_old.erase(key)
		old.set_value("params", "_subresources", subs)
		old.save(path + ".import")
		print("REIMPORT %s: retargeting reset to the original Mixamo names; import again and rerun" % path)
		return 0
	var map := BoneMap.new()
	map.profile = SkeletonProfileHumanoid.new()
	for profile_bone in MIXAMO:
		var source: String = prefix + MIXAMO[profile_bone]
		if skeleton.find_bone(source) < 0:
			push_error("%s: missing bone %s" % [path, source])
			return 1
		map.set_skeleton_bone_name(profile_bone, source)
	for side in ["Left", "Right"]:
		for finger in FINGERS:
			var source: String = prefix + side + FINGERS[finger]
			if skeleton.find_bone(source) >= 0:
				map.set_skeleton_bone_name(side + finger, source)
	var node_path := "PATH:%s" % root.get_path_to(skeleton)
	var skin_less := root.find_children("*", "MeshInstance3D", true, false).is_empty()
	root.free()
	var settings := ConfigFile.new()
	if settings.load(path + ".import") != OK:
		push_error("%s.import not found: import the project first" % path)
		return 1
	var subresources: Dictionary = settings.get_value("params", "_subresources", {})
	var nodes: Dictionary = subresources.get("nodes", {})
	nodes[node_path] = {
		"retarget/bone_map": map,
		"retarget/bone_renamer/rename_bones": true,
		"retarget/bone_renamer/unique_node/make_unique": true,
		"retarget/bone_renamer/unique_node/skeleton_name": "GeneralSkeleton",
		"retarget/rest_fixer/apply_node_transforms": true,
		"retarget/rest_fixer/normalize_position_tracks": true,
		"retarget/rest_fixer/overwrite_axis": true,
		"retarget/rest_fixer/fix_silhouette/enable": false,
		# Godot 4.7.2 drops every rotation track when this and unimportant_positions are both on
		# (remove_track index errors on import), so it stays off: our files have no other track types.
		"retarget/remove_tracks/except_bone_transform": false,
		"retarget/remove_tracks/unimportant_positions": true,
		"retarget/remove_tracks/unmapped_bones": false,
	}
	subresources["nodes"] = nodes
	settings.set_value("params", "_subresources", subresources)
	settings.set_value("params", "nodes/import_as_skeleton_bones", skin_less)
	settings.save(path + ".import")
	print("RETARGET %s %s prefix=%s" % [path, node_path, prefix])
	return 0
