extends RefCounted
## Camera-only arm surfaces from the selected hero's existing skin and aimed pose.
## The GLBs, world skeleton, textures and animation clips are never changed. We bake
## only the existing arm/hand triangles when a view model is equipped, not per frame.

static func extract(hero: Node3D, rig: Skeleton3D) -> Array:
	var out := []
	var arms := PackedByteArray()
	for bone in rig.get_bone_count():
		var name := rig.get_bone_name(bone)
		var parent := rig.get_bone_parent(bone)
		arms.append(int(name in [&"LeftUpperArm", &"RightUpperArm"] or (parent >= 0 and arms[parent] != 0)))
	for node in hero.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.skin == null or mesh.mesh == null or mesh.get_node_or_null(mesh.skeleton) != rig:
			continue
		var bones := PackedInt32Array()
		for i in mesh.skin.get_bind_count():
			var name := mesh.skin.get_bind_name(i)
			bones.append(rig.find_bone(name) if not name.is_empty() else mesh.skin.get_bind_bone(i))
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var ids: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			if verts.is_empty() or ids.is_empty():
				continue
			@warning_ignore("integer_division")
			var stride: int = ids.size() / verts.size()
			var marked := PackedByteArray()
			marked.resize(verts.size())
			for v in verts.size():
				var total := 0.0
				for k in stride:
					var idx := v * stride + k
					var bone := bones[ids[idx]]
					if bone >= 0 and arms[bone] != 0:
						total += weights[idx]
				if total >= 0.60:
					marked[v] = 1
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if indices.is_empty():
				indices.resize(verts.size())
				for j in verts.size():
					indices[j] = j
			var remap := PackedInt32Array()
			remap.resize(verts.size())
			remap.fill(-1)
			var used := PackedInt32Array()
			var triangles := PackedInt32Array()
			for j in range(0, indices.size() - 2, 3):
				var a := indices[j]
				var b := indices[j + 1]
				var c := indices[j + 2]
				if marked[a] == 0 or marked[b] == 0 or marked[c] == 0:
					continue
				for k in range(j, j + 3):
					var v := indices[k]
					if remap[v] < 0:
						remap[v] = used.size()
						used.append(v)
					triangles.append(remap[v])
			if not triangles.is_empty():
				var full_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				var full_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
				var full_tangent: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
				var positions := PackedVector3Array()
				var normals := PackedVector3Array()
				var uv := PackedVector2Array()
				var tangents := PackedFloat32Array()
				var slots := PackedInt32Array()
				var influence := PackedFloat32Array()
				for v in used:
					positions.append(verts[v])
					normals.append(full_normals[v])
					if not full_uv.is_empty():
						uv.append(full_uv[v])
					if not full_tangent.is_empty():
						for k in 4:
							tangents.append(full_tangent[4 * v + k])
					for k in stride:
						slots.append(ids[v * stride + k])
						influence.append(weights[v * stride + k])
				out.append({"positions": positions, "normals": normals, "uv": uv, "tangents": tangents,
					"slots": slots, "influence": influence, "triangles": triangles, "stride": stride,
					"skin": mesh.skin, "bones": bones, "material": mesh.get_active_material(surface)})
	return out

static func mount(source: Array, rig: Skeleton3D, pose: Callable, grip: Transform3D, weapon: Node3D) -> MeshInstance3D:
	var hand := rig.find_bone("RightHand")
	if hand < 0 or source.is_empty():
		return null
	var gun_space := ((pose.call(hand) as Transform3D) * grip).affine_inverse()
	var result := ArrayMesh.new()
	for part in source:
		var skin: Skin = part.skin
		var transforms: Array[Transform3D] = []
		for i in skin.get_bind_count():
			var bone: int = part.bones[i]
			var sample: Transform3D = pose.call(bone) if bone >= 0 else Transform3D.IDENTITY
			transforms.append(gun_space * sample * skin.get_bind_pose(i))
		var positions: PackedVector3Array = part.positions
		var source_normals: PackedVector3Array = part.normals
		var source_tangent: PackedFloat32Array = part.tangents
		var slots: PackedInt32Array = part.slots
		var weights: PackedFloat32Array = part.influence
		var uv: PackedVector2Array = part.uv
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var tangents := PackedFloat32Array()
		var stride: int = part.stride
		var have_tangents := not source_tangent.is_empty()
		for v in positions.size():
			var tangent := Vector3.ZERO
			if have_tangents:
				tangent = Vector3(source_tangent[4 * v], source_tangent[4 * v + 1], source_tangent[4 * v + 2])
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			var t := Vector3.ZERO
			for k in stride:
				var idx := v * stride + k
				var weight := weights[idx]
				if weight <= 0.0:
					continue
				var xform := transforms[slots[idx]]
				p += (xform * positions[v]) * weight
				n += (xform.basis * source_normals[v]) * weight
				if have_tangents:
					t += (xform.basis * tangent) * weight
			vertices.append(p)
			normals.append(n.normalized())
			if have_tangents:
				t = t.normalized()
				tangents.append(t.x)
				tangents.append(t.y)
				tangents.append(t.z)
				tangents.append(source_tangent[4 * v + 3])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		if not tangents.is_empty():
			arrays[Mesh.ARRAY_TANGENT] = tangents
		if not uv.is_empty():
			arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = part.triangles
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(result.get_surface_count() - 1, part.material)
	var arm := MeshInstance3D.new()
	arm.name = "ViewArms"
	arm.mesh = result
	arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	weapon.add_child(arm)
	return arm
