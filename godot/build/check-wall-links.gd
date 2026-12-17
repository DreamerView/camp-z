extends SceneTree
var render := false
var output := ""
var wide_lens := 66.0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		render = true
		output = args[0]
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	var camp: Camp = game.camp_level()
	game.gold = 99999
	for slot in 7:
		assert(game.hire_staff("sentry", slot))
	game.camp_guards.step_sentries(game, 10.0, true, false)
	for level in range(2, 5):
		assert(game.upgrade_structure("fence"))
		game.camp.step(150.0)
		verify_watch_batch(camp)
		var access := camp.catwalks.filter(func(route: Dictionary) -> bool: return (route.foot as Vector2).is_finite())
		assert(access.size() >= 2, "missing useful stair access")
		var climb: Dictionary = access[0]
		game.place_hero(climb.foot)
		game.interact_nearby()
		if not game.wall_ladder.is_empty():
			game.step_wall_ladder(3.0)
		assert(not game.hero_tower.is_empty() and game.hero_altitude() >= 2.0, "real stair interaction failed")
		var seen := 0
		for slot in 7:
			var parts := camp.walkway_bridges.filter(func(piece: Dictionary) -> bool: return int(piece.get("bypass_slot", -1)) == slot)
			assert(parts.size() >= 2, "missing bypass alongside occupied post %d level %d" % [slot, level])
			var post: Dictionary = camp.walkway_paths[int(camp.walkway_posts[slot])]
			var guard = game.camp_guards.sentries[slot]
			assert(guard != null and guard.hp > 0)
			assert((post.links as Array).is_empty(), "bypass entered original watch post")
			for piece: Dictionary in parts:
				assert(not (piece.deck as Rect2).grow(-0.014).intersects(post.outline), "raised walkway crosses original post model bounds")
			for flip in [false, true]:
				var first: Dictionary = parts[-1] if flip else parts[0]
				var last: Dictionary = parts[0] if flip else parts[-1]
				var start := wall_for(camp, first)
				var finish := wall_for(camp, last)
				assert(not start.is_empty() and not finish.is_empty() and start != finish)
				var entry: Vector2 = first.arrive if flip else first.begin
				game.place_hero(entry)
				game.hero_tower = start
				game.hero_floor = float(start.floor)
				var indices := range(parts.size() - 1, -1, -1) if flip else range(parts.size())
				for i in indices:
					var stop: Vector2 = parts[i].begin if flip else parts[i].arrive
					assert(walk(game, stop, 155), "stalled on occupied bypass level %d slot %d: at %s -> %s" % [level, slot, game.hero_at, stop])
				var beyond := (last.begin if flip else last.arrive) as Vector2
				var furthest_center := (finish.deck as Rect2).get_center()
				beyond = beyond.move_toward(furthest_center, 1.18)
				assert(walk(game, beyond, 180), "did not return to next wall")
				assert(game.hero_tower.route_idx == finish.route_idx and game.hero_altitude() >= 2.0)
				seen += 1
		print("PASS level ", level, ": actual stair access, ", seen, " outside bypass crossings; all towers intact and occupied")
		if render:
			await capture(game, camp, access, level, 1)
	var broken := ""
	var approach: Dictionary = camp.walkway_bridges.filter(func(piece: Dictionary) -> bool: return int(piece.get("bypass_slot", -1)) == 3)[0]
	var probe: Vector2 = approach.begin
	for id in camp.fence_rect_by_id:
		if str(id).begins_with("p4:") and (camp.fence_rect_by_id[id] as Rect2).has_point(probe):
			broken = id
			break
	assert(not broken.is_empty())
	var intact := camp.catwalk_geometry.multimesh
	var revision := camp.catwalk_revision
	game.camp.damage_fence_segment(broken, 1.0)
	assert(not camp.show_structures(game.camp) and camp.catwalk_revision == revision,
		"cosmetic damage should not invalidate walkways")
	game.camp.damage_fence_segment(broken, 99999.0)
	assert(camp.walkway_bridges.filter(func(piece: Dictionary) -> bool: return int(piece.get("bypass_slot", -1)) == 3).is_empty(), "breach left bypass floating")
	assert(camp.catwalk_geometry.multimesh != intact, "breach must replace the rendered geometry too")
	assert(game.camp.repair_fence_segment(broken) > 0.0)
	assert(camp.catwalk_geometry.multimesh == intact, "repair should reuse the identical intact geometry")
	verify_block_lookup(camp)
	game.queue_free()
	await process_frame
	print("PASS all 42 dismount-free bypass traversals; destroy a bank and route is removed")
	quit()

func verify_block_lookup(camp: Camp) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1829
	for i in 180:
		var at := camp.origin() + Vector2(rng.randf_range(-15.0, 15.0), rng.randf_range(-15.0, 15.0))
		var radius := rng.randf_range(0.05, 1.6)
		var feet := rng.randf_range(0.0, 4.0)
		var reference := false
		for index in camp.box_count():
			var box := camp.box_rect(index)
			if feet < camp.box_height(index) and at.clamp(box.position, box.end).distance_squared_to(at) < radius * radius:
				reference = true
				break
		assert(camp.blocked(at, radius, feet) == reference, "spatial lookup changed the collision result")

func verify_watch_batch(camp: Camp) -> void:
	var batch := camp.watch_batch
	var pieces: Array = batch.get_meta(&"pieces")
	var refs: Array = batch.get_meta(&"piece_instances")
	assert(pieces.size() == 7 and refs.size() == pieces.size() and camp.watch_markers.size() == pieces.size())
	var local_transform := (pieces[0][0] as Transform3D).affine_inverse()
	var expected: Array = refs[0]
	assert(not expected.is_empty())
	for slot in refs.size():
		var placed: Transform3D = pieces[slot][0]
		var per_mesh: Array = refs[slot]
		assert(per_mesh.size() == expected.size() and pieces[slot][1] == pieces[0][1])
		for m in per_mesh.size():
			var source: Array = expected[m]
			var part: Array = per_mesh[m]
			assert(source[0] == part[0], "all seven posts reuse the same draw batches")
			assert((placed * (local_transform * (source[2] as Transform3D))).is_equal_approx(part[2]))
	if DisplayServer.get_name() == "headless":
		return  # the dummy renderer does not expose MultiMesh instance transforms
	camp.set_piece_visible(batch, 3, false)
	for element: Array in refs[3]:
		var multi: MultiMesh = element[0].multimesh
		assert(multi.get_instance_transform(int(element[1])).basis.is_equal_approx(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)))
	for element: Array in refs[4]:
		var multi: MultiMesh = element[0].multimesh
		assert(multi.get_instance_transform(int(element[1])).is_equal_approx(element[2]))
	camp.set_piece_visible(batch, 3, true)
	for element: Array in refs[3]:
		var multi: MultiMesh = element[0].multimesh
		assert(multi.get_instance_transform(int(element[1])).is_equal_approx(element[2]))

func wall_for(camp: Camp, piece: Dictionary) -> Dictionary:
	for id: int in piece.links:
		var partner: Dictionary = camp.walkway_paths[id]
		if not partner.has("bridge"):
			return partner
	return {}

func walk(game, target: Vector2, max_frames: int) -> bool:
	for frame in max_frames:
		var delta: Vector2 = target - game.hero_at
		if delta.length() < 0.055:
			game.ui.touch_move = Vector2.ZERO
			game.move_local = Vector2.ZERO
			return true
		var direction := delta.normalized()
		var cam = game.world.camera
		game.ui.touch_move = Vector2(direction.dot(cam.right_on_ground()), -direction.dot(cam.forward_on_ground())) * minf(1.0, delta.length() * 8.0)
		game.step_player(1.0 / 60.0)
		if game.hero_tower.is_empty() or game.hero_altitude() < 2.0:
			return false
	return false

func capture(game, camp: Camp, access: Array, level: int, slot: int) -> void:
	var p: Dictionary = camp.walkway_paths[int(camp.walkway_posts[slot])]
	var center: Vector2 = (p.deck as Rect2).get_center()
	var inward: Vector2 = p.out
	var side := inward.orthogonal()
	var stair: Dictionary = access[0]
	var closest := INF
	for candidate: Dictionary in access:
		var d := center.distance_to(candidate.arrive)
		if d < closest:
			closest = d
			stair = candidate
	var rail_walk := camp.walkway_bridges.filter(func(piece: Dictionary) -> bool: return int(piece.get("bypass_slot", -1)) == slot)
	var actor: Vector2 = (rail_walk[1].deck as Rect2).get_center()
	game.place_hero(actor)
	game.hero_tower = rail_walk[1]
	game.hero_floor = float(rail_walk[1].floor)
	game.step_player(1.0 / 60.0)
	game.ui.hide()
	game.camp_status.hide()
	var stairs: Vector2 = stair.arrive
	var target := center.lerp(stairs, 0.43)
	var side_sign := signf((stairs - center).dot(side))
	if side_sign == 0.0:
		side_sign = 1.0
	var camera = game.world.camera
	var look := Vector3(target.x, 2.05, target.y)
	camera.fov = wide_lens
	for variant_index in 1:
		var variation := variant_index + 1
		var at: Vector2 = target + inward * (7.0 + variation) + side * side_sign * (-2.35)
		camera.look_at_from_position(Vector3(at.x, 5.6 + variation * 0.45, at.y), look)
		for f in 3:
			await process_frame
			await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join("campz-3162-L%d-%d.png" % [level, variation]))
