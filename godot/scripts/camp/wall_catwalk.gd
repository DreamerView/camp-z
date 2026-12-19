## Walkable, fixed routes over reinforced fence panels. Built only when Camp refreshes
## the active fence. Railings bound player movement but intentionally do not stop shots.
extends RefCounted

const WIDTH := 1.64
const SLAB := 0.16
const RAIL := 0.62
const LADDER_HALF := 0.34
const LADDER_STEP := 0.30
const LADDER_STANDOFF := 0.48
const JOIN_TOLERANCE := 0.08
const ACCESS_REACH := 1.05
const MIN_LEVEL := 2
const CatwalkLinks = preload("res://scripts/camp/wall_connections.gd")

static func routes(camp, level: int, revision: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if level < MIN_LEVEL:
		return result
	var sides: Dictionary = {}
	var prefix := "p%d:" % level
	for key in camp.seg_refs:
		var id := str(key)
		if not id.begins_with(prefix) or camp.seg_destroyed(id):
			continue
		var ref: Array = camp.seg_refs[id]
		var module: Node3D = ref[0]
		if not module.visible:
			continue
		var rect: Rect2 = camp.fence_rect_by_id[id]
		var is_x := rect.size.x >= rect.size.y
		var center := rect.get_center()
		var line := center.y if is_x else center.x
		var seg_start := rect.position.x if is_x else rect.position.y
		var seg_end := rect.end.x if is_x else rect.end.y
		var piece: Array = (module.get_meta(&"pieces") as Array)[int(ref[1])]
		var bounds: AABB = (camp.relative(module) as Transform3D) * (piece[0] as Transform3D) * (piece[1] as AABB)
		var side_key := Vector2i(0 if is_x else 1, roundi(line * 20.0))
		var spans: Array = sides.get_or_add(side_key, [])
		spans.append({"start": seg_start, "end": seg_end, "line": line, "floor": bounds.end.y + 0.035})
	for key: Vector2i in sides:
		var spans: Array = sides[key]
		spans.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.start) < float(b.start))
		var run: Dictionary = spans[0].duplicate()
		for next: Dictionary in spans.slice(1):
			if float(next.start) <= float(run.end) + JOIN_TOLERANCE:
				run.end = maxf(float(run.end), float(next.end))
				run.floor = maxf(float(run.floor), float(next.floor))
			else:
				append_route(camp, result, run, key.x == 0, revision)
				run = next.duplicate()
		append_route(camp, result, run, key.x == 0, revision)
	return result

static func append_route(camp, result: Array[Dictionary], span: Dictionary, is_x: bool, revision: int) -> void:
	var length: float = float(span.end) - float(span.start)
	if length < 1.0 or float(span.floor) < 1.0:
		return
	var along := Vector2.RIGHT if is_x else Vector2.DOWN
	var width_axis := Vector2.DOWN if is_x else Vector2.RIGHT
	var longitudinal := (float(span.start) + float(span.end)) * 0.5
	var center := along * longitudinal + width_axis * float(span.line)
	var inward := width_axis if (camp.origin() as Vector2).dot(width_axis) > float(span.line) else -width_axis
	var deck_size := along * length + width_axis * WIDTH
	var deck := Rect2(center - deck_size * 0.5, deck_size)
	# All tiers use the same climb envelope; only the materials change.
	var route := {"catwalk": true, "generation": revision, "deck": deck, "floor": float(span.floor),
		"foot": Vector2.INF, "arrive": center, "out": inward, "reach": ACCESS_REACH, "along": along, "has_access": false}
	attach_access(camp, route)
	result.append(route)

## Pick a free landing directly in front of the real edge. The avatar walks
## to the rungs only while climbing; ordinary movement sees a solid face.
static func attach_access(camp, route: Dictionary) -> bool:
	var deck: Rect2 = route.deck
	var axis: Vector2 = route.along
	var inward: Vector2 = route.out
	var width := deck.size.dot(axis.abs())
	var center := deck.get_center()
	for fraction in [0.0, -0.24, 0.24, -0.38, 0.38]:
		var offset := width * float(fraction)
		if absf(offset) + LADDER_HALF + 0.10 > width * 0.5:
			continue
		var arrive := center + axis * offset
		var rungs := arrive + inward * (deck.size.dot(inward.abs()) * 0.5 + 0.08)
		var climb := rungs + inward * LADDER_STANDOFF
		var foot := climb + inward * 0.28
		if not (camp.plate() as Rect2).grow(-0.26).has_point(foot):
			continue
		if camp.blocked(foot, 0.46) or camp.blocked(climb, 0.41):
			continue
		var top := arrive + inward * maxf(0.0, deck.size.dot(inward.abs()) * 0.5 - 0.47)
		route.merge({"foot": foot, "arrive": top, "ladder_at": climb, "rungs": rungs, "has_access": true}, true)
		return true
	return false

static var tier_meshes: Dictionary = {}
const ATLAS_PATHS := ["res://assets/models-optimized/wooden_fence_texture_pbr_20250901.jpg",
	"res://assets/models-optimized/metal_fence_texture_pbr_20250901.jpg", "res://assets/models-optimized/level_4_wall_texture_pbr_20250901.jpg"]
const SURFACE = preload("res://shaders/walkway_surface.gdshader")

## The boot pack has the shader, but the atlas remaps arrive with model packs.
static func shared_mesh(level: int) -> BoxMesh:
	if not tier_meshes.has(level):
		var material := ShaderMaterial.new()
		material.shader = SURFACE
		var path: String = ATLAS_PATHS[level - 2]
		var texture: Texture2D = load(path) if ResourceLoader.exists(path) else null
		# Sample material swatches within the original GLB atlases, not the atlas gutters.
		var patches := [Vector4(0.100, 0.073, 0.165, 0.012), Vector4(0.446, 0.340, 0.033, 0.045),
			Vector4(0.461, 0.386, 0.052, 0.058)]
		if texture == null:
			return BoxMesh.new() # an unmounted pack may be retried; never cache the fallback
		material.set_shader_parameter("surface_tex", texture)
		material.set_shader_parameter("swatch", patches[level - 2])
		material.set_shader_parameter("tier", level)
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		mesh.material = material
		tier_meshes[level] = mesh
	return tier_meshes[level]

static func warm_item(level: int) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var items := MultiMesh.new()
	items.mesh = shared_mesh(level)
	items.transform_format = MultiMesh.TRANSFORM_3D
	items.use_colors = true
	items.instance_count = 1
	items.set_instance_transform(0, Transform3D.IDENTITY)
	items.set_instance_color(0, Color.WHITE)
	node.multimesh = items
	return node

static func geometry(camp, paths: Array[Dictionary], level: int, camera_solids: Array[AABB] = [], tower_ladders: Array[Dictionary] = []) -> MultiMeshInstance3D:
	if paths.is_empty() and tower_ladders.is_empty():
		return null
	var boxes: Array[Dictionary] = []
	var laid: Array[Rect2] = []
	var floor_y := float(paths[0].floor) if not paths.is_empty() else 0.0
	for route in paths:
		var deck: Rect2 = route.deck
		var pieces: Array[Rect2] = [deck]
		for earlier in laid:
			if not deck.intersects(earlier):
				continue
			var visible: Array[Rect2] = []
			for piece in pieces:
				minus(visible, piece, earlier)
			pieces = visible
		laid.append(deck)
		for piece in pieces:
			build_floor(boxes, piece, route.along, floor_y, level)
	# Only the perimeter of the combined deck receives railings; no stray rails
	# cross a joint, and deck overlaps are cut before meshing to avoid z-fighting.
	var decks: Array[Rect2] = []
	for route in paths:
		decks.append(route.deck)
	for i in paths.size():
		var route: Dictionary = paths[i]
		var deck := decks[i]
		var center := deck.get_center()
		# Only adjacent rectangles can interrupt an edge. Keep the original face test,
		# tolerance and order for that short list so joins render exactly as before.
		var edge_search := deck.grow(0.008)
		var neighbours := PackedInt32Array()
		for j in decks.size():
			if j != i and edge_search.intersects(decks[j]):
				neighbours.append(j)
		for normal in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var face_normal: Vector2 = normal
			var axis := face_normal.orthogonal().abs()
			var outward := face_normal.abs()
			var end := center + face_normal * deck.size.dot(outward) * 0.5
			var extent := deck.size.dot(axis) * 0.5
			var edges: Array[Vector2] = [Vector2(end.dot(axis) - extent, end.dot(axis) + extent)]
			for j in neighbours:
				var other := decks[j]
				var other_center := other.get_center()
				var half := other.size.dot(outward) * 0.5
				var plane := (other_center - end).dot(face_normal)
				if plane + half > 0.003 and plane - half < 0.005 or (j < i and absf(plane + half) < 0.004):
					var midpoint := other_center.dot(axis)
					var reach := other.size.dot(axis) * 0.5
					edges = cut(edges, midpoint - reach, midpoint + reach)
			if not route.has("bridge") and (route.foot as Vector2).is_finite() and face_normal == route.out:
				var climb: Vector2 = route.arrive
				var opening := LADDER_HALF + 0.15
				edges = cut(edges, climb.dot(axis) - opening, climb.dot(axis) + opening)
			for edge in edges:
				if edge.y - edge.x > 0.075:
					var start := face_normal * (end.dot(face_normal) - 0.036) + axis * edge.x
					var finish := face_normal * (end.dot(face_normal) - 0.036) + axis * edge.y
					build_rail(boxes, start, finish, floor_y, level)
					# A camera should not peer between beams a few centimetres from its eye.
					# Store one proxy per visible rail span; openings cut above stay open.
					var lo := start.min(finish) - Vector2.ONE * 0.07
					var hi := start.max(finish) + Vector2.ONE * 0.07
					camera_solids.append(AABB(Vector3(lo.x, floor_y - 0.02, lo.y),
						Vector3(hi.x - lo.x, 0.94, hi.y - lo.y)))
		if route.get("aux_platform", false):
			var span := floor_y - SLAB
			for offset: Vector2 in [Vector2(-0.24, -0.24), Vector2(0.24, -0.24), Vector2(-0.24, 0.24), Vector2(0.24, 0.24)]:
				var stand := deck.get_center() + offset * deck.size
				blocks(boxes, stand, span * 0.5, Vector2.ONE * 0.13, span, Color(0.77, 0.67, 0.55))
	for ladder in paths + tower_ladders:
		if not ladder.has("ladder_at"):
			continue
		var first := boxes.size()
		if ladder.has("landing"):
			var landing: Rect2 = ladder.landing
			var rise := float(ladder.floor)
			var along: Vector2 = ladder.along
			var normal: Vector2 = ladder.out
			var inset: Rect2 = ladder.guard_deck
			var pieces: Array[Rect2] = []
			minus(pieces, landing, inset)
			for panel in pieces:
				build_floor(boxes, panel, along, rise, level)
			for facing: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				var axis := facing.orthogonal().abs()
				var edge := landing.get_center() + facing * landing.size.dot(facing.abs()) * 0.5
				var half := landing.size.dot(axis) * 0.5
				var sections: Array[Vector2] = [Vector2(-half, half)]
				if facing == normal:
					var mouth := ((ladder.rungs as Vector2) - edge).dot(axis)
					sections = cut(sections, mouth - LADDER_HALF - 0.15, mouth + LADDER_HALF + 0.15)
				for section in sections:
					var line := edge - facing * 0.012
					build_rail(boxes, line + axis * section.x, line + axis * section.y, rise, level)
		build_ladder(boxes, ladder, float(ladder.floor), level)
		for part in range(first, boxes.size()):
			var piece: Transform3D = boxes[part].place
			var size := piece.basis.get_scale()
			camera_solids.append(AABB(piece.origin - size / 2.0, size))
	for arm in paths:
		if arm.get("wall_bracket_start", false):
			build_brackets(boxes, arm, true, floor_y, level)
		if arm.get("wall_bracket_end", false):
			build_brackets(boxes, arm, false, floor_y, level)
	var node := MultiMeshInstance3D.new()
	var instances := MultiMesh.new()
	instances.mesh = shared_mesh(level)
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_colors = true
	instances.instance_count = boxes.size()
	# Upload one buffer instead of two calls across the render API for every plank.
	# Transform rows (3 x 4), then RGBA, as required by RenderingServer.
	var inverse: Transform3D = (camp.transform as Transform3D).affine_inverse()
	var buffer := PackedFloat32Array()
	buffer.resize(boxes.size() * 16)
	var i := 0
	for box in boxes:
		var place := inverse * (box.place as Transform3D)
		var b := place.basis
		var o := place.origin
		var color: Color = box.color
		buffer[i] = b.x.x
		buffer[i + 1] = b.y.x
		buffer[i + 2] = b.z.x
		buffer[i + 3] = o.x
		buffer[i + 4] = b.x.y
		buffer[i + 5] = b.y.y
		buffer[i + 6] = b.z.y
		buffer[i + 7] = o.y
		buffer[i + 8] = b.x.z
		buffer[i + 9] = b.y.z
		buffer[i + 10] = b.z.z
		buffer[i + 11] = o.z
		buffer[i + 12] = color.r
		buffer[i + 13] = color.g
		buffer[i + 14] = color.b
		buffer[i + 15] = color.a
		i += 16
	instances.buffer = buffer
	node.multimesh = instances
	node.name = "WallCatwalkGeometry"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

static func minus(result: Array[Rect2], a: Rect2, b: Rect2) -> void:
	var both := a.intersection(b)
	if not both.has_area():
		result.append(a)
		return
	for rect: Rect2 in [
		Rect2(a.position, Vector2(a.size.x, both.position.y - a.position.y)),
		Rect2(Vector2(a.position.x, both.end.y), Vector2(a.size.x, a.end.y - both.end.y)),
		Rect2(Vector2(a.position.x, both.position.y), Vector2(both.position.x - a.position.x, both.size.y)),
		Rect2(Vector2(both.end.x, both.position.y), Vector2(a.end.x - both.end.x, both.size.y))]:
		if rect.size.x > 0.003 and rect.size.y > 0.003:
			result.append(rect)

static func cut(edges: Array[Vector2], lo: float, hi: float) -> Array[Vector2]:
	var kept: Array[Vector2] = []
	for edge in edges:
		if hi <= edge.x or lo >= edge.y:
			kept.append(edge)
		else:
			if lo > edge.x:
				kept.append(Vector2(edge.x, lo))
			if hi < edge.y:
				kept.append(Vector2(hi, edge.y))
	return kept

static func build_floor(boxes: Array[Dictionary], rect: Rect2, axis: Vector2, floor_y: float, level: int) -> void:
	var crosswise := axis.orthogonal().abs()
	var length := rect.size.dot(axis)
	var width := rect.size.dot(crosswise)
	var pitch := [0.235, 0.79, 1.42][level - 2] as float
	var count := maxi(1, ceili(length / pitch))
	var step := length / count
	var gap := [0.012, 0.013, 0.022][level - 2] as float
	for i in count:
		var center := rect.get_center() + axis * ((i + 0.5) * step - length * 0.5)
		var shade := 0.79 + float(absi(hash(Vector3(center.x, float(level), center.y))) % 11) * 0.018
		blocks(boxes, center, floor_y - SLAB * 0.5, axis * maxf(step - gap, step * 0.64) + crosswise * width,
			SLAB, Color(shade, shade, shade))
		if level == 3 and width > 0.16:
			blocks(boxes, center, floor_y + 0.008, axis * 0.026 + crosswise * (width - 0.028), 0.016, Color(0.63, 0.65, 0.59))
	if level > 2:
		blocks(boxes, rect.get_center(), floor_y - SLAB - 0.045, axis * length + crosswise * maxf(width - 0.10, width * 0.65),
			0.09, Color(0.66, 0.66, 0.63))

static func build_rail(boxes: Array[Dictionary], a: Vector2, b: Vector2, floor_y: float, level: int) -> void:
	var length := a.distance_to(b)
	var axis := a.direction_to(b).abs()
	var other := axis.orthogonal().abs()
	var height := [0.80, 0.84, 0.76][level - 2] as float
	var tone := [Color(1.03, 0.92, 0.78), Color(0.76, 0.80, 0.76), Color(0.86, 0.87, 0.83)][level - 2] as Color
	var thick := [0.105, 0.054, 0.108][level - 2] as float
	for bar in [0.0, 1.0]:
		blocks(boxes, a.lerp(b, 0.5), floor_y + height * (0.46 if bar == 0.0 else 1.0),
			axis * length + other * thick, thick * (1.3 if level == 2 else 1.0), tone)
	var columns := maxi(1, ceili(length / (1.38 if level == 4 else 1.04)))
	for i in range(columns + 1):
		var at := a.lerp(b, lerpf(minf(0.04 / length, 0.45), maxf(1.0 - 0.04 / length, 0.55), float(i) / columns))
		var width := [0.125, 0.069, 0.185][level - 2] as float
		blocks(boxes, at, floor_y + height * 0.5, Vector2.ONE * width, height + thick, tone)
		if level > 2:
			blocks(boxes, at, floor_y + 0.028, Vector2.ONE * (width + 0.078), 0.055, tone.darkened(0.15))
			if level == 4:
				blocks(boxes, at, floor_y + height + 0.08, Vector2.ONE * 0.22, 0.06, tone.lightened(0.22))

static func build_ladder(boxes: Array[Dictionary], route: Dictionary, floor_y: float, level: int) -> void:
	var at: Vector2 = route.rungs
	var axis: Vector2 = route.along
	var inward: Vector2 = route.out
	var tone := [Color(1.0, 0.87, 0.73), Color(0.78, 0.85, 0.82), Color(0.67, 0.70, 0.67)][level - 2] as Color
	for side in [-1.0, 1.0]:
		var rail := at + axis * float(side) * LADDER_HALF
		blocks(boxes, rail, (floor_y + 0.73) * 0.5, Vector2.ONE * 0.078, floor_y + 0.73, tone.darkened(0.14))
		for h in [0.34, floor_y - 0.18]:
			blocks(boxes, rail - inward * 0.11, float(h), axis * 0.09 + inward.abs() * 0.23, 0.085, tone.darkened(0.23))
	var height := 0.28
	while height < floor_y + 0.03:
		blocks(boxes, at, height, axis * (LADDER_HALF * 2.0) + inward.abs() * 0.058, 0.052, tone)
		height += LADDER_STEP

## Stepped bridge arms are carried by brackets seated in the adjacent fence
## panels, not by anything bolted onto the original watchtower model.
static func build_brackets(boxes: Array[Dictionary], route: Dictionary, at_start: bool, floor_y: float, level: int) -> void:
	var entry: Vector2 = route.begin if at_start else route.arrive
	var tip: Vector2 = route.arrive if at_start else route.begin
	var along := entry.direction_to(tip)
	var across := along.orthogonal()
	var stretch := entry.distance_to(tip)
	var tone := [Color(0.87, 0.74, 0.56), Color(0.74, 0.78, 0.73), Color(0.89, 0.88, 0.84)][level - 2] as Color
	for direction in [-1.0, 1.0]:
		var anchor := entry + across * float(direction) * 0.44
		var top := anchor + along * minf(1.42, stretch + 0.28)
		var base := anchor + along * 0.10
		var width := [0.16, 0.12, 0.28][level - 2] as float
		var slab_at := floor_y - SLAB - 0.04
		beam(boxes, Vector3(base.x, slab_at, base.y), Vector3(top.x, slab_at, top.y), width, width, tone)
		beam(boxes, Vector3(base.x, slab_at - 0.86, base.y), Vector3(top.x, slab_at - 0.06, top.y), width, width, tone)
		blocks(boxes, base, slab_at - 0.51, Vector2.ONE * width * 1.22, 0.93, tone.darkened(0.13))

static func beam(boxes: Array[Dictionary], a: Vector3, b: Vector3, width: float, thick: float, tint: Color) -> void:
	var x := a.direction_to(b)
	var z := x.cross(Vector3.UP).normalized()
	var y := z.cross(x).normalized()
	boxes.append({"place": Transform3D(Basis(x * a.distance_to(b), y * thick, z * width), a.lerp(b, 0.5)), "color": tint})

static func blocks(output: Array[Dictionary], at: Vector2, y: float, width: Vector2, h: float, color: Color) -> void:
	var size := Vector3(width.x, h, width.y)
	output.append({"place": Transform3D(Basis.from_scale(size), Vector3(at.x, y, at.y)), "color": color})


## The slab is physical cover, unlike the rail and stairs, which never enter weapon rays.
static func slab_hit(paths: Array[Dictionary], a: Vector3, b: Vector3, none: float) -> float:
	var length := a.distance_to(b)
	if length < 0.0001:
		return none
	var low_y := minf(a.y, b.y)
	var high_y := maxf(a.y, b.y)
	var best := none
	for route in paths:
		if route.has("ramp_dir"):
			continue  # grated connector; never creates invisible flat cover in the opening
		var floor_y: float = route.floor
		if low_y > floor_y or high_y < floor_y - SLAB:
			continue
		var deck: Rect2 = route.deck
		var slab := AABB(Vector3(deck.position.x, floor_y - SLAB, deck.position.y), Vector3(deck.size.x, SLAB, deck.size.y))
		var hit: Variant = slab.intersects_segment(a, b)
		if hit is Vector3:
			best = minf(best, a.distance_to(hit) / length)
	return best
