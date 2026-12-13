extends SceneTree
# Optimized model set (tools/optimize_models.gd): exterior meshes within ModelSet.budget (per kind of model), and the same skeleton
# (bone names, humanoid rename), node structure, clips and materials as the original, so animations and
# weapon attachment keep working when ModelSet.OPTIMIZED switches between the two.
const INTERIOR_BUDGET := 1000
const LANDMARK_INTERIOR_BUDGET := 2500
const INTERIOR_ATLAS := preload("res://assets/buildings/interior_atlas.jpg")
const EXTERIOR_ATLAS := preload("res://assets/buildings/exterior_atlas.jpg")
const World := preload("res://scripts/world.gd")
const SETS := [["res://assets/models/", "res://assets/models-optimized/"], ["res://assets/camp/", "res://assets/camp-optimized/"],
	["res://assets/staff/", "res://assets/staff-optimized/"]]

func _initialize() -> void:
	verify.call_deferred()

func triangles(node: Node, material_prefix := "") -> int:
	var total := 0
	for item in node.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = item.mesh
		for s in mesh.get_surface_count():
			if not material_prefix.is_empty():
				var surface_material := mesh.surface_get_material(s) as BaseMaterial3D
				if surface_material == null or not surface_material.resource_name.begins_with(material_prefix):
					continue
				var atlas := INTERIOR_ATLAS if material_prefix == "INTERIOR" else EXTERIOR_ATLAS
				assert(surface_material.albedo_texture == atlas, "%s uses a shared building atlas" % item.name)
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
	var residences := World.SCENERY_BUILDINGS.map(func(site): return site[0] + ".glb")
	for pair in SETS:
		for file in DirAccess.get_files_at(pair[0]):
			if not file.ends_with(".glb"):
				continue
			assert(ResourceLoader.exists(pair[1] + file), "missing optimized " + file)
			var original: Node = load(pair[0] + file).instantiate()
			var light: Node = load(pair[1] + file).instantiate()
			var tris := triangles(light)
			var interior := 0
			if residences.has(file):
				interior = triangles(light, "INTERIOR")
				var limit := LANDMARK_INTERIOR_BUDGET if file in ["electro_station.glb", "police_station.glb"] else INTERIOR_BUDGET
				assert(interior > 0 and interior <= limit, "%s has %d interior triangles" % [file, interior])
				assert(triangles(original, "INTERIOR") == interior, "%s interiors match across model sets" % file)
				assert(triangles(light, "Exterior") + interior == tris, "%s uses the common exterior atlas" % file)
			assert(tris - interior <= ModelSet.budget(file), "%s has %d exterior triangles (budget %d)" % [file, tris - interior, ModelSet.budget(file)])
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
	# the light camp scene instances only light props
	var camp_text := FileAccess.get_file_as_string("res://assets/camp-optimized/CampLevel1.tscn")
	assert(camp_text.contains("res://assets/models-optimized/") and not camp_text.contains("res://assets/models/"), "light camp scene")
	var camp: Node = load("res://assets/camp-optimized/CampLevel1.tscn").instantiate()
	assert(camp.get("footprint") != null, "light camp scene")
	camp.free()
	var config := load("res://assets/camp-optimized/camp.tres")
	assert(config.structures.size() == 5 and config.max_camp_level() == 1 and config.scene == "res://assets/camp-optimized/CampLevel1.tscn")
	print("PASS models: %d optimized GLBs within exterior and interior budgets (%d -> %d triangles), same bones, skeleton paths, clips and materials, camp scenes and config" % [count, before, after])
	quit()
