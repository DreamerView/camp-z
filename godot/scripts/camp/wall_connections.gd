## Elevated bypasses remain completely outside the original watch-post geometry.
extends RefCounted

const BRIDGE_WIDTH := 1.52
const BRIDGE_OVERLAP := 0.98
const CLEARANCE := 0.425

static func topology(camp, walls: Array[Dictionary], towers: Array[Dictionary], revision: int) -> Dictionary:
	var paths: Array[Dictionary] = []
	var bridges: Array[Dictionary] = []
	var post_by_slot: Dictionary = {}
	var floor_y := 0.0
	for wall in walls:
		floor_y = maxf(floor_y, float(wall.floor))
	for wall in walls:
		wall.floor = floor_y
		wall.route_idx = paths.size()
		wall.links = []
		wall.open_ends = {}
		paths.append(wall)
	for tower in towers:
		if not tower.has("watch_slot") or float(tower.floor) < 1.0:
			continue
		var post := tower.duplicate()
		post.route_idx = paths.size()
		post.generation = revision
		post.links = []
		paths.append(post)
		post_by_slot[int(tower.watch_slot)] = post.route_idx
		var deck: Rect2 = tower.get("guard_deck", tower.deck) if not tower.get("aux_platform", false) else tower.deck
		var outline: Rect2 = tower.get("outline", deck)
		var center := deck.get_center()
		var approaches: Array[Dictionary] = []
		for wall in walls:
			var base: Rect2 = wall.deck
			var axis: Vector2 = wall.along
			var other := Vector2.DOWN if axis.x != 0.0 else Vector2.RIGHT
			if absf((base.get_center() - center).dot(other)) > 1.02:
				continue
			var side := signf((base.get_center() - center).dot(axis))
			if side == 0.0:
				continue
			var tip := base.get_center() - axis * base.size.dot(axis) * 0.5 * side
			if absf(absf((tip - center).dot(axis)) - deck.size.dot(axis) * 0.5) > 0.32:
				continue # never bridge a destroyed panel
			var inward: Vector2 = wall.out
			var margin := BRIDGE_WIDTH * 0.5 + 0.07
			var far := edge_projection(outline, axis * side) + margin
			var run := maxf(far - tip.dot(axis * side), 0.65)
			var entry := tip + axis * side * run
			if not base.grow(-CLEARANCE + 0.02).has_point(entry):
				continue
			var shifted := entry + inward * (edge_projection(outline, inward) + margin - entry.dot(inward))
			approaches.append({"wall": wall, "entry": entry, "shifted": shifted, "along": axis})
		if approaches.size() != 2:
			continue
		var a: Dictionary = approaches[0]
		var b: Dictionary = approaches[1]
		var a_at: Vector2 = a.shifted
		var b_at: Vector2 = b.shifted
		var corners: Array[Vector2] = [a.entry, a_at]
		if not is_equal_approx(a_at.x, b_at.x) and not is_equal_approx(a_at.y, b_at.y):
			corners.append(Vector2(b_at.x, a_at.y) if a.along == Vector2.RIGHT else Vector2(a_at.x, b_at.y))
		corners.append(b_at)
		corners.append(b.entry)
		var pieces: Array[Dictionary] = []
		var intact := true
		for i in range(corners.size() - 1):
			var start := corners[i]
			var end := corners[i + 1]
			if start.distance_to(end) < 0.02:
				continue
			var along := (end - start).normalized().abs()
			var margin := Vector2.ONE * BRIDGE_WIDTH * 0.5
			var rect := Rect2(start.min(end) - margin, (start - end).abs() + margin * 2.0)
			if rect.grow(-0.015).intersects(outline):
				intact = false
				break
			pieces.append({"catwalk": true, "bridge": true, "bypass_slot": tower.watch_slot, "deck": rect,
				"floor": floor_y, "generation": revision, "foot": a.wall.foot if (a.wall.foot as Vector2).is_finite() else tower.foot,
				"begin": start, "arrive": end, "out": along.orthogonal(), "along": along, "links": []})
		if not intact or pieces.is_empty():
			continue
		pieces[0].wall_bracket_start = true
		pieces[-1].wall_bracket_end = true
		var previous: Dictionary = a.wall
		for piece in pieces:
			piece.route_idx = paths.size()
			link(previous, piece)
			paths.append(piece)
			bridges.append(piece)
			previous = piece
		link(previous, b.wall)
	# The gate has its own upper span, and only connects while both banks stand.
	for gate in camp.gates:
		var center: Vector2 = gate.centre
		var axis := (gate.along as Vector2).abs()
		var inward: Vector2 = gate.inward
		var other := inward.abs()
		var linked: Dictionary = {}
		for wall in walls:
			if not (wall.along as Vector2).is_equal_approx(axis):
				continue
			var rect: Rect2 = wall.deck
			if absf((rect.get_center() - center).dot(other)) > 0.7:
				continue
			var side := signf((rect.get_center() - center).dot(axis))
			var tip := rect.get_center() - axis * rect.size.dot(axis) * 0.5 * side
			if absf(absf((tip - center).dot(axis)) - float(gate.half)) <= 0.45:
				linked[side] = wall
		if not linked.has(-1.0) or not linked.has(1.0):
			continue
		var left: Dictionary = linked[-1.0]
		var right: Dictionary = linked[1.0]
		var span := float(gate.half) + BRIDGE_OVERLAP
		var span_rect := Rect2(center - axis * span - other * BRIDGE_WIDTH * 0.5, axis * (span * 2.0) + other * BRIDGE_WIDTH)
		if not connects(span_rect, left.deck) or not connects(span_rect, right.deck):
			continue
		var bridge := {"catwalk": true, "bridge": true, "deck": span_rect, "floor": floor_y,
			"generation": revision, "foot": left.foot if (left.foot as Vector2).is_finite() else right.foot,
			"arrive": center, "out": inward, "along": axis, "route_idx": paths.size(), "links": []}
		link(left, bridge)
		link(right, bridge)
		paths.append(bridge)
		bridges.append(bridge)
	return {"paths": paths, "bridges": bridges, "posts": post_by_slot}

static func edge_projection(rect: Rect2, axis: Vector2) -> float:
	return rect.get_center().dot(axis) + rect.size.dot(axis.abs()) * 0.5

static func connects(a: Rect2, b: Rect2) -> bool:
	return a.grow(-CLEARANCE).intersects(b.grow(-CLEARANCE))

static func link(a: Dictionary, b: Dictionary) -> void:
	(a.links as Array).append(int(b.route_idx))
	(b.links as Array).append(int(a.route_idx))

static func floor_at(path: Dictionary, _at: Vector2) -> float:
	return float(path.floor)

static func support(paths: Array[Dictionary], current: Dictionary, at: Vector2, radius: float) -> Dictionary:
	if (current.deck as Rect2).grow(-radius + 0.002).has_point(at):
		return current
	for idx: int in current.get("links", []):
		var next := paths[idx]
		if (next.deck as Rect2).grow(-radius + 0.002).has_point(at):
			return next
	return current
