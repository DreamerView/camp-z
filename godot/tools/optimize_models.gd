extends SceneTree
## Lighter copies of the game's GLB models: assets/models -> assets/models-optimized, assets/camp -> assets/camp-optimized,
## assets/staff -> assets/staff-optimized.
## Every model above its triangle budget (ModelSet.budget: per kind of model, 5000 by default) is simplified by edge
## collapse (meshoptimizer inside Godot's SurfaceTool): UVs, normals and skin weights are kept, unused vertices
## dropped; skeletons, node names, animations and materials are written back untouched. Models already within the
## budget are copied byte for byte. The import options (humanoid bone maps and the like) are copied from the originals.
## Texture sizes of both sets are limited on import (tools/texture_budget.py).
##
##   godot --headless --path . --script res://tools/optimize_models.gd                 # budgets of ModelSet.budget
##   godot --headless --path . --script res://tools/optimize_models.gd -- 4000         # one budget for every model
##   godot --headless --path . --script res://tools/optimize_models.gd -- 0 zombie.glb # just these, own budgets
##
## Which set the game loads is ModelSet.OPTIMIZED (scripts/model_set.gd).

const SETS := [["res://assets/models/", "res://assets/models-optimized/"], ["res://assets/camp/", "res://assets/camp-optimized/"],
	["res://assets/staff/", "res://assets/staff-optimized/"]]
var budget := 0                         # 0: each model's own budget (ModelSet.budget)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args[0].is_valid_int():
		budget = int(args[0])
	var only := args.slice(1)           # optional file names (campfire.glb ...): just those
	for pair in SETS:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(pair[1]))
		for file in DirAccess.get_files_at(pair[0]):
			if file.ends_with(".glb") and (only.is_empty() or file in only):
				optimize(pair[0] + file, pair[1] + file)
	make_camp_scenes()
	quit()

func triangles(mesh: Mesh) -> int:
	var total := 0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var index = arrays[Mesh.ARRAY_INDEX]
		total += (index.size() if index != null and index.size() > 0 else arrays[Mesh.ARRAY_VERTEX].size()) / 3
	return total

func optimize(source: String, target: String) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(source, state) != OK:
		push_error("cannot read " + source)
		return
	var scene := doc.generate_scene(state)
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	var before := 0
	for item in meshes:
		before += triangles(item.mesh)
	var limit := budget if budget > 0 else ModelSet.budget(source)
	if before <= limit:
		DirAccess.copy_absolute(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(target))
		copy_import(source, target)
		print("%-30s %6d tris  copied" % [source.get_file(), before])
		scene.free()
		return
	var after := 0
	for item in meshes:
		var share := float(triangles(item.mesh)) / before
		item.mesh = simplified(item.mesh, maxi(4, floori(limit * share)))
		after += triangles(item.mesh)
	var out := GLTFDocument.new()
	out.image_format = "JPEG"
	out.lossy_quality = 0.9
	out.root_node_mode = GLTFDocument.ROOT_NODE_MODE_MULTI_ROOT
	var written := GLTFState.new()
	written.create_animations = true
	if out.append_from_scene(scene, written) != OK or out.write_to_filesystem(written, target) != OK:
		push_error("cannot write " + target)
	restore_names(scene, target)
	copy_import(source, target)
	print("%-30s %6d -> %5d tris" % [source.get_file(), before, after])
	scene.free()

## The mesh with each surface cut to its share of `limit` triangles.
func simplified(mesh: Mesh, limit: int) -> ArrayMesh:
	var total := triangles(mesh)
	var result := ArrayMesh.new()
	result.blend_shape_mode = mesh.blend_shape_mode if mesh is ArrayMesh else Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var vertex_count: int = arrays[Mesh.ARRAY_VERTEX].size()
		var index = arrays[Mesh.ARRAY_INDEX]
		if index == null or index.size() == 0:
			index = PackedInt32Array(range(vertex_count))
			arrays[Mesh.ARRAY_INDEX] = index
		var share := float(index.size() / 3) / maxf(total, 1)
		var target_indices := maxi(3, floori(limit * share) * 3)
		if target_indices < index.size():
			var tool := SurfaceTool.new()
			tool.create_from_arrays(arrays, Mesh.PRIMITIVE_TRIANGLES)
			var lod := tool.generate_lod(1e6, target_indices)
			if lod.size() >= 3:
				index = lod
		if index.size() > target_indices * 1.02:
			# Split normals break the mesh into pieces whose borders the plain collapse will not touch:
			# weld corners that share both position and texture coordinate, and simplify again.
			var source_arrays := arrays
			var source_index: PackedInt32Array = index
			var source_count := vertex_count
			var welded := weld(arrays, index)
			var tool := SurfaceTool.new()
			tool.create_from_arrays(welded, Mesh.PRIMITIVE_TRIANGLES)
			var lod := tool.generate_lod(1e6, target_indices)
			if lod.size() >= 3:
				index = lod
				arrays = welded
				vertex_count = welded[Mesh.ARRAY_VERTEX].size()
			if index.size() > target_indices * 1.02:
				# loose shells (fur cards, separate parts): merge vertices on a grid, finer to coarser, until
				# the triangle count fits. Works on the unwelded mesh and never merges corners from different
				# places of the texture, so UV seams stay clean.
				arrays = source_arrays
				vertex_count = source_count
				index = cluster(source_arrays, source_index, target_indices)
		arrays = compact(arrays, index, vertex_count)
		var format: int = mesh.surface_get_format(s) & (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
		result.surface_set_material(s, mesh.surface_get_material(s))
		if mesh is ArrayMesh:
			result.surface_set_name(s, mesh.surface_get_name(s))
	return result

## Keeps only the vertices `index` uses (every per-vertex array, whatever its width) and renumbers the index.
func compact(arrays: Array, index: PackedInt32Array, vertex_count: int) -> Array:
	var remap := PackedInt32Array()
	remap.resize(vertex_count)
	remap.fill(-1)
	var kept := PackedInt32Array()
	var renumbered := PackedInt32Array()
	renumbered.resize(index.size())
	for i in index.size():
		var old := index[i]
		if remap[old] < 0:
			remap[old] = kept.size()
			kept.append(old)
		renumbered[i] = remap[old]
	var result := []
	result.resize(Mesh.ARRAY_MAX)
	for slot in Mesh.ARRAY_MAX:
		var data = arrays[slot]
		if slot == Mesh.ARRAY_INDEX:
			result[slot] = renumbered
		elif data == null or data.size() == 0:
			result[slot] = data
		else:
			var width: int = data.size() / vertex_count
			var out = data.duplicate()
			out.resize(kept.size() * width)
			for v in kept.size():
				for k in width:
					out[v * width + k] = data[kept[v] * width + k]
			result[slot] = out
	return result

## Vertex clustering: every vertex snaps to the first vertex of its grid cell, collapsed triangles drop out.
## The cell size is searched so the result just fits `target_indices`.
func cluster(arrays: Array, index: PackedInt32Array, target_indices: int) -> PackedInt32Array:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bounds := AABB(positions[0], Vector3.ZERO)
	for p in positions:
		bounds = bounds.expand(p)
	var low := 0.0
	var high := bounds.get_longest_axis_size() / 4.0
	var best := index
	for step in 18:
		var cell := (low + high) * 0.5
		var result := clustered(positions, arrays[Mesh.ARRAY_TEX_UV], index, cell)
		if result.size() <= target_indices:
			best = result
			high = cell
		else:
			low = cell
	return best

func clustered(positions: PackedVector3Array, uvs, index: PackedInt32Array, cell: float) -> PackedInt32Array:
	var owner := {}
	var snap := PackedInt32Array()
	snap.resize(positions.size())
	for v in positions.size():
		var key = Vector3i((positions[v] / cell).floor())
		if uvs != null and uvs.size() == positions.size():
			key = [key, Vector2i((uvs[v] * 24.0).floor())]
		if not owner.has(key):
			owner[key] = v
		snap[v] = owner[key]
	var seen := {}
	var result := PackedInt32Array()
	for t in range(0, index.size(), 3):
		var a := snap[index[t]]
		var b := snap[index[t + 1]]
		var c := snap[index[t + 2]]
		if a == b or b == c or a == c:
			continue
		var key := Vector3i(a, b, c)
		if seen.has(key):
			continue
		seen[key] = true
		result.append_array([a, b, c])
	return result

## The surface with corners at the same position and texture coordinate merged into one vertex.
func weld(arrays: Array, index: PackedInt32Array) -> Array:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs = arrays[Mesh.ARRAY_TEX_UV]
	var with_uv: bool = uvs != null and uvs.size() == positions.size()
	var first := {}
	var merged := PackedInt32Array()
	merged.resize(index.size())
	for i in index.size():
		var at = positions[index[i]].snappedf(0.00001)
		if with_uv:
			at = [at, uvs[index[i]].snappedf(0.0001)]
		if not first.has(at):
			first[at] = index[i]
		merged[i] = first[at]
	var welded := compact(arrays, merged, positions.size())
	return welded

## The glTF writer replaces characters such as "." in node names ("thigh.L" -> "thigh_L"), but the clips
## address bones by their original names: put those back into the written file's JSON.
func restore_names(scene: Node, target: String) -> void:
	var original := {}
	for skeleton in scene.find_children("*", "Skeleton3D", true, false):
		for b in skeleton.get_bone_count():
			original[sanitized(skeleton.get_bone_name(b))] = skeleton.get_bone_name(b)
	for node in scene.find_children("*", "", true, false):
		original[sanitized(node.name)] = String(node.name)
	var path := ProjectSettings.globalize_path(target)
	var bytes := FileAccess.get_file_as_bytes(path)
	var json_length := bytes.decode_u32(12)
	var data: Dictionary = JSON.parse_string(bytes.slice(20, 20 + json_length).get_string_from_utf8())
	var changed := 0
	for node in data.get("nodes", []):
		var name: String = node.get("name", "")
		if original.has(name) and original[name] != name:
			node["name"] = original[name]
			changed += 1
	if changed == 0:
		return
	var text := JSON.stringify(data, "", false, true).to_utf8_buffer()
	while text.size() % 4 != 0:
		text.append(0x20)
	var rest := bytes.slice(20 + json_length)
	var out := PackedByteArray()
	out.resize(20)
	out.encode_u32(0, 0x46546C67)          # "glTF"
	out.encode_u32(4, 2)
	out.encode_u32(8, 20 + text.size() + rest.size())
	out.encode_u32(12, text.size())
	out.encode_u32(16, 0x4E4F534A)         # "JSON"
	out.append_array(text)
	out.append_array(rest)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(out)

static func sanitized(name: String) -> String:
	var result := ""
	for ch in name:
		result += ch if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-" else "_"
	return result

## Import options of the original (bone maps, LODs) for the copy; Godot fills in a fresh uid and paths.
func copy_import(source: String, target: String) -> void:
	var original := ProjectSettings.globalize_path(source + ".import")
	if not FileAccess.file_exists(original):
		return
	var text := FileAccess.get_file_as_string(original)
	var params := text.substr(text.find("[params]"))
	var head := "[remap]\n\nimporter=\"scene\"\nimporter_version=1\ntype=\"PackedScene\"\n\n[deps]\n\nsource_file=\"%s\"\n\n" % target
	var file := FileAccess.open(ProjectSettings.globalize_path(target + ".import"), FileAccess.WRITE)
	file.store_string(head + params)

## Camp level scenes and the camp config pointing at the optimized GLBs (colliders and spots stay the same).
func make_camp_scenes() -> void:
	var from: String = SETS[1][0]
	var to: String = SETS[1][1]
	for file in DirAccess.get_files_at(from):
		if file.ends_with(".tscn") or file.ends_with(".tres") or file.ends_with(".json"):
			# the modular camp scene instances props from assets/models: the light copy points at the light props
			var text := FileAccess.get_file_as_string(from + file).replace(from, to).replace(SETS[0][0], SETS[0][1])
			text = strip_uids(text)
			var out := FileAccess.open(ProjectSettings.globalize_path(to + file), FileAccess.WRITE)
			out.store_string(text)

static func strip_uids(text: String) -> String:
	var pattern := RegEx.create_from_string(" uid=\"uid://[a-z0-9]+\"")
	return pattern.sub(text, "", true)
