extends SceneTree
# Optimized model set (tools/optimize_models.gd): every GLB within 5000 triangles, and the same skeleton
# (bone names, humanoid rename), node structure, clips and materials as the original, so animations and
# weapon attachment keep working when ModelSet.OPTIMIZED switches between the two.
const BUDGET := 5000
const SETS := [["res://assets/models/", "res://assets/models-optimized/"], ["res://assets/camp/", "res://assets/camp-optimized/"]]

func _initialize() -> void:
	verify.call_deferred()

func triangles(node: Node) -> int:
	var total := 0
	for item in node.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = item.mesh
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var index = arrays[Mesh.ARRAY_INDEX]
			total += (index.size() if index != null and index.size() > 0 else arrays[Mesh.ARRAY_VERTEX].size()) / 3
	return total

func describe(node: Node) -> Dictionary:
	var info := {"bones": [], "clips": [], "surfaces": 0, "paths": []}
	for skeleton in node.find_children("*", "Skeleton3D", true, false):
		for b in skeleton.get_bone_count():
			info.bones.append(skeleton.get_bone_name(b))
		info.paths.append(str(node.get_path_to(skeleton)))
	for player in node.find_children("*", "AnimationPlayer", true, false):
		info.clips.append_array(player.get_animation_list())
	for item in node.find_children("*", "MeshInstance3D", true, false):
		info.surfaces += item.mesh.get_surface_count()
	return info

func verify() -> void:
	var count := 0
	var before := 0
	var after := 0
	for pair in SETS:
		for file in DirAccess.get_files_at(pair[0]):
			if not file.ends_with(".glb"):
				continue
			assert(ResourceLoader.exists(pair[1] + file), "missing optimized " + file)
			var original: Node = load(pair[0] + file).instantiate()
			var light: Node = load(pair[1] + file).instantiate()
			var tris := triangles(light)
			assert(tris <= BUDGET, "%s has %d triangles" % [file, tris])
			var a := describe(original)
			var b := describe(light)
			assert(a.bones == b.bones, "%s: same bones" % file)
			assert(a.paths == b.paths, "%s: same skeleton path %s vs %s" % [file, a.paths, b.paths])
			assert(a.clips == b.clips, "%s: same clips" % file)
			assert(a.surfaces == b.surfaces, "%s: same material slots" % file)
			before += triangles(original)
			after += tris
			count += 1
			original.free()
			light.free()
	for level in range(1, 5):
		var scene: Node = load("res://assets/camp-optimized/level_%d.tscn" % level).instantiate()
		assert(scene.get("footprint") != null and triangles(scene) <= BUDGET, "camp level %d scene" % level)
		scene.free()
	var config := load("res://assets/camp-optimized/camp_levels.tres")
	assert(config.levels.size() == 4 and config.levels[0].scene.begins_with("res://assets/camp-optimized/"))
	print("PASS models: %d optimized GLBs within %d triangles (%d -> %d in total), same bones, skeleton paths, clips and materials, camp scenes and config" % [count, BUDGET, before, after])
	quit()
