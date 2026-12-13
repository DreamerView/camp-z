## The camp: the level 1 shelter scene that shows the five structures of CampState.
## Every object is its own instance of a shared GLB (one mesh and one material per model, however many copies), so
## the scene can be edited by hand and an upgrade only shows nodes - nothing is rebuilt or replaced:
##
##   Camp (this script)        footprint (the plate enemies storm while the fence stands), obstacle boxes
##     Core                    the camp fire: always there
##     Structures              the tent and the medical post
##     Furniture               beds, tables, chairs
##     Supplies                crates, sacks, barrels, canisters
##     Defense                 the fence: barricades, sandbags, metal
##     Equipment               the radio and other kit
##     Lighting                lanterns, lamp posts; FireLight (the world flickers it), LanternLight and the
##                             `electric` lamps (camp props only, at night)
##     NPCs                    places for camp people (Marker3D with `model`, `title`, `structure`, `camp_level`)
##     InteractionPoints       Repair: the fire, where the camp's menu used to be; markers with `menu` metadata
##                             open the tent menu on that tab (the armory's counter: "shop")
##     SpawnPoints             where players start a run (open floor, apart; the first is the hero's)
##
## A module's `structure` metadata names its structure (hq, medpost, armory, supply, fence; none: always shown),
## `level` the structure level it appears at (1 when missing) and `camp_level` the level of the whole camp it
## belongs to (1 when missing; CampConfig.camp_levels). `camp_level_until` (optional) is the last camp level it shows
## at: an object a later level replaces (the wooden palisade, its gate and the lamps' lights give way to the metal
## fence and the floodlights of the military outpost, camp level 3). The node name is the object's stable id, its
## transform its place; a module shows when both its structure and the camp have reached its levels. Lights, NPC places and
## interaction points use `camp_level` the same way. Nothing is created or freed when a level comes in: the
## objects of every level are in the scene from the start and only their visibility changes, so loading the scene
## at any level shows exactly that level, without duplicates.
##
## A module with `batch` metadata whose children are copies of one model (the palisade's panels) is drawn as one
## MultiMesh per mesh (Camp._ready): one draw call for the lot. Its panels stay as data (`pieces`: transform and
## bounds) for the boxes and rectangles, and the module shows, hides and ruins as one. show_structures(state) shows what each structure's
## level has, hides the fence while it lies broken (the breach) and darkens a destroyed structure, then rebuilds
## the boxes once if anything was shown or hidden. A module with `solid = false` metadata (the radio on its
## table, a lantern on its crate) adds no box of its own; one with `boxes` (Array of AABB in module space) uses those
## instead of its meshes' bounds (the open workshop: its walls, not one block over its floor), and `box_height`
## cuts its boxes at that height (a watchtower: its legs block the way, the sentry on its platform sees over them).
## `shot_height` (a module like the primitive fence, ADR-0031) cuts only the stored top shots are tested against:
## defenders inside shoot over it, walking still stops at it. Nothing here runs per frame: the boxes are plain data
## that collision, paths and rays read, and the state lives in CampState whether or not this scene is loaded.
##
## A fence module with `gate` metadata (the palisade's gate, the outpost's metal gate) is a closed gate (ADR-0025):
## as solid as the fence, it fills the whole opening; the hero passes it by E from either side (Game.use_gate) and
## his followers with him or by the same way (Squad.move_toward_goal). `gates` lists the visible ones (rebuilt with
## the boxes); the breach hides them with the fence, and then the camp is open.
##
## A module with `tower` metadata (the outpost's watchtowers) has a deck the hero climbs to by E at its stairs' foot
## and leaves by E on it (Game.use_tower): `deck` (AABB in module space: the floor's rectangle, its height and the
## headroom under the roof), `deck_arrive` and `deck_foot` (module space). `towers` lists the visible ones.
##
## All positions are in the game's 2-D plane (x, z) unless stated otherwise; the entrance faces +z (south). The scene
## stands at Rules.CAMP_AT (CampSite.setup): rects, boxes and markers are in world space, `footprint` alone is local
## (plate() gives it in the world).
class_name Camp
extends Node3D

const MODULE_GROUPS := ["Core", "Structures", "Furniture", "Supplies", "Defense", "Equipment", "Lighting"]
const MARKER_GROUPS := ["NPCs", "InteractionPoints", "SpawnPoints"]
## Render layer of the camp's props: the lantern lights only these (not the ground or the characters), so it adds
## an extra light pass to a few small meshes instead of to the whole ground plane.
const PROP_LAYER := 1 << 18
## Props smaller than this (longest side, m) cast no sun shadow: a lantern's shadow costs a draw, shows nothing.
const SHADOW_MIN_SIZE := 0.5
## A destroyed structure: one shared dark overlay on its meshes (no new shader: a standard unshaded material).
static var ruin_material: StandardMaterial3D

## Ground plate: x, z of the min corner and its size. While the fence stands enemies cannot step on it; touching it
## is hitting the fence.
@export var footprint := Rect2(-5.0, -5.0, 10.0, 10.0)
@onready var base_footprint_size := footprint.size
@onready var defense := get_node_or_null("Defense") as Node3D
## Obstacles players and fighters walk around: [centre x, centre z, half x, half z, height] per box (rebuild_boxes).
var boxes := PackedFloat32Array()
## Structure id -> the rectangle its visible modules cover (enemies strike it once the fence is down).
var structure_rects := {}
## What show_structures last applied: id -> [level, destroyed], and the camp level.
var shown := {}
var shown_camp := 1
## Structure id -> its modules' rectangles grouped by place: first the union of its first camp level's modules
## (its home: the tent, the medical post's corner, exactly as before camp levels), then groups of later camp
## levels' modules (the medical ward, the guard post), a module within a metre of a group joining it. Distances
## and heal centres use these; `structure_rects` holds the union of all.
var structure_parts := {}
var structure_home := {}
## The visible gates, world space (x, z): {centre, along (unit, across the opening), inward (unit, to the camp's
## middle), half (half the width), depth (half the thickness)}.
var gates: Array[Dictionary] = []
## The visible watchtowers the hero may climb (ADR-0025), world space: {module, deck (Rect2: where he may stand),
## floor (deck height), ceiling (the roof's underside), roof (Rect2: the roof over the deck, for the camera),
## arrive (where E puts him on the deck), foot (where E puts him at the stairs' foot), out (unit, deck to foot)}.
var towers: Array[Dictionary] = []

func _ready() -> void:
	for module in modules():
		if module.has_meta(&"batch") and not module.has_meta(&"pieces"):
			batch(module)
	for module in modules():
		for mesh: GeometryInstance3D in drawn(module):
			# a batch (the palisade round the whole camp) stays off the lamps' layer: every lamp would add a
			# light pass over all its panels for a glow on a few
			if not mesh is MultiMeshInstance3D:
				mesh.layers |= PROP_LAYER
			if mesh is MeshInstance3D and mesh.get_aabb().size.length() * relative(mesh).basis.get_scale().x < SHADOW_MIN_SIZE * 1.2:
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lantern := lantern_light()
	if lantern != null:
		lantern.light_cull_mask = PROP_LAYER
	for light in electric_lights(true):
		light.light_cull_mask = PROP_LAYER
		light.shadow_enabled = false
		light.visible = false
	if shown.is_empty():
		show_levels({})

static func structure_of(node: Node) -> String:
	return String(node.get_meta(&"structure", ""))

static func level_of(node: Node) -> int:
	return int(node.get_meta(&"level", 1))

static func at_structure_level(node: Node, level: int) -> bool:
	return level_of(node) <= level and level <= int(node.get_meta(&"level_until", 4))

static func camp_level_of(node: Node) -> int:
	return int(node.get_meta(&"camp_level", 1))

## The last camp level a node shows at (a later level replaces it), or a large number.
static func camp_level_until(node: Node) -> int:
	return int(node.get_meta(&"camp_level_until", 1 << 20))

## The node belongs to camp level `level`: built by then and not replaced yet.
static func at_camp_level(node: Node, level: int) -> bool:
	return camp_level_of(node) <= level and level <= camp_level_until(node)

## What a module draws: its meshes, or a batch's MultiMeshes.
static func drawn(module: Node3D) -> Array:
	return module.find_children("*", "GeometryInstance3D", true, false).filter(
		func(item): return item is MeshInstance3D or item is MultiMeshInstance3D)

## A batch module: its children (copies of one model) become one MultiMesh per mesh; each copy's transform and
## bounds stay in `pieces` ([Transform3D in module space, AABB in piece space] each) for boxes and rectangles.
func batch(module: Node3D) -> void:
	var pieces: Array = []
	var by_mesh := {}                 # Mesh -> transforms in module space
	var model := ""
	for piece in module.get_children():
		if not piece is Node3D:
			continue
		if model == "" and piece.scene_file_path != "":
			model = piece.scene_file_path.get_file().get_basename()
		var bounds := AABB()
		var first := true
		for mesh: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
			var inside := Transform3D.IDENTITY
			var at: Node = mesh
			while at != piece:
				inside = (at as Node3D).transform * inside
				at = at.get_parent()
			var part: AABB = inside * mesh.get_aabb()
			bounds = part if first else bounds.merge(part)
			first = false
			if not by_mesh.has(mesh.mesh):
				by_mesh[mesh.mesh] = []
			by_mesh[mesh.mesh].append(piece.transform * inside)
		if not first:
			pieces.append([piece.transform, bounds])
		module.remove_child(piece)
		piece.free()
	for mesh: Mesh in by_mesh:
		var places: Array = by_mesh[mesh]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = mesh
		multi.instance_count = places.size()
		for i in places.size():
			multi.set_instance_transform(i, places[i])
		var drawn_batch := MultiMeshInstance3D.new()
		drawn_batch.name = "Batch"
		drawn_batch.multimesh = multi
		module.add_child(drawn_batch)
	module.set_meta(&"pieces", pieces)
	module.set_meta(&"model", model)

## Solid parts of a module for boxes and rectangles: [placement in world space, bounds in that placement's space].
## A plain module is one part (all its meshes in module space); a batch module one part per piece.
func solid_parts(module: Node3D) -> Array:
	var place := relative(module)
	if module.has_meta(&"boxes"):
		var given: Array = []
		for box: AABB in module.get_meta(&"boxes"):
			given.append([place, cut_height(module, box)])
		return given
	if module.has_meta(&"pieces"):
		var parts: Array = []
		for piece: Array in module.get_meta(&"pieces"):
			parts.append([place * (piece[0] as Transform3D), piece[1]])
		return parts
	var local := AABB()
	var first := true
	var to_module := place.affine_inverse()
	for mesh: MeshInstance3D in module.find_children("*", "MeshInstance3D", true, false):
		var part: AABB = (to_module * relative(mesh)) * mesh.get_aabb()
		local = part if first else local.merge(part)
		first = false
	return [] if first else [[place, cut_height(module, local)]]

## A box no taller than the module's `box_height` (module space), if it has one.
static func cut_height(module: Node3D, box: AABB) -> AABB:
	if module.has_meta(&"box_height"):
		box.size.y = clampf(float(module.get_meta(&"box_height")) - box.position.y, 0.01, box.size.y)
	return box

## Every object, in scene order.
func modules() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for group in MODULE_GROUPS:
		var holder := get_node_or_null(group)
		if holder != null:
			for child in holder.get_children():
				if child is Node3D and not child is Light3D:
					found.append(child)
	return found

## The objects of one structure, up to `level` (all levels when -1).
func modules_of(id: String, level := -1) -> Array[Node3D]:
	return modules().filter(func(module: Node3D): return structure_of(module) == id and (level < 0 or level_of(module) <= level))

## Shows the camp as `state` has it: its territory, the camp level's objects and each structure's level. Cheap when
## nothing changed (no box rebuild). True when the boxes changed.
func show_structures(state: CampState) -> bool:
	var levels := {}
	for id in state.order:
		var item: CampStructure = state.of(id)
		levels[id] = [item.level, item.destroyed()]
	footprint = state.territory()
	return show_levels(levels, state.camp_level)

## id -> [level, destroyed]; a structure not listed shows its first level, whole. `camp_level`: the whole camp's.
func show_levels(levels: Dictionary, camp_level := 1) -> bool:
	if not shown.is_empty() and levels == shown and camp_level == shown_camp:
		return false
	shown = levels.duplicate(true)
	shown_camp = camp_level
	var moved := false
	if defense != null:
		var ground_scale := footprint.size / base_footprint_size
		var perimeter_scale := Vector3(ground_scale.x, 1.0, ground_scale.y)
		if defense.scale != perimeter_scale:
			defense.scale = perimeter_scale
			moved = true
	for module in modules():
		var id := structure_of(module)
		var entry: Array = levels.get(id, [1, false])
		var visible_now := at_camp_level(module, camp_level) and (id == "" or (at_structure_level(module, int(entry[0])) \
				and not (id == CampState.FENCE and bool(entry[1]))))
		if module.visible != visible_now:
			module.visible = visible_now
			moved = true
		var ruined := id != "" and bool(entry[1])
		for mesh: GeometryInstance3D in drawn(module):
			var overlay: Material = ruins() if ruined else null
			if mesh.material_overlay != overlay:
				mesh.material_overlay = overlay
	for light in electric_lights(true):
		if not at_camp_level(light, camp_level):
			light.visible = false
	var rebuilt := moved or boxes.is_empty()
	if rebuilt:
		rebuild_boxes()
		rebuild_gates()
		rebuild_towers()
	measure_structures()
	return rebuilt

static func ruins() -> StandardMaterial3D:
	if ruin_material == null:
		ruin_material = StandardMaterial3D.new()
		ruin_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ruin_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ruin_material.albedo_color = Color(0.06, 0.04, 0.03, 0.62)
	return ruin_material

## The rectangle of each structure's modules (visible or not: a ruin is struck where it stands), and the same
## grouped by place (structure_parts).
func measure_structures() -> void:
	structure_rects.clear()
	structure_parts.clear()
	structure_home.clear()
	for module in modules():
		var id := structure_of(module)
		if id == "" or not bool(module.get_meta(&"solid", true)) or (not module.visible and id == CampState.FENCE):
			continue
		var level: int = int(shown.get(id, [1, false])[0])
		if not at_structure_level(module, level) or not at_camp_level(module, shown_camp):
			continue
		var area := ground_rect(module)
		structure_rects[id] = area if not structure_rects.has(id) else (structure_rects[id] as Rect2).merge(area)
		if camp_level_of(module) <= 1:
			structure_home[id] = area if not structure_home.has(id) else (structure_home[id] as Rect2).merge(area)
			continue
		var parts: Array = structure_parts.get(id, [])
		var joined := false
		for i in parts.size():
			if (parts[i] as Rect2).grow(1.0).intersects(area):
				parts[i] = (parts[i] as Rect2).merge(area)
				joined = true
				break
		if not joined:
			parts.append(area)
		structure_parts[id] = parts
	for id in structure_home:
		var parts: Array = structure_parts.get(id, [])
		parts.push_front(structure_home[id])
		structure_parts[id] = parts

## A module's ground rectangle in world space (x, z).
func ground_rect(module: Node3D) -> Rect2:
	var local := AABB()
	var first := true
	for part: Array in solid_parts(module):
		var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
		local = box if first else local.merge(box)
		first = false
	return Rect2(local.position.x, local.position.z, local.size.x, local.size.z)

func structure_rect(id: String) -> Rect2:
	return structure_rects.get(id, Rect2())

## Distance from a point to a structure: to its nearest group (0 inside, INF when it has no modules).
func structure_distance(id: String, at: Vector2) -> float:
	var best := INF
	for rect: Rect2 in structure_parts.get(id, []):
		best = minf(best, at.clamp(rect.position, rect.end).distance_to(at))
	return best

## Distance from a point to a structure's home (its first camp level's modules): the tent menu's reach.
func home_distance(id: String, at: Vector2) -> float:
	if not structure_home.has(id):
		return INF
	var rect: Rect2 = structure_home[id]
	return at.clamp(rect.position, rect.end).distance_to(at)

## The middle of each group of a structure (the medical post heals round each).
func structure_centers(id: String) -> Array[Vector2]:
	var centers: Array[Vector2] = []
	for rect: Rect2 in structure_parts.get(id, []):
		centers.append(rect.get_center())
	return centers

## Box count.
func box_count() -> int:
	return boxes.size() / 5

func box_rect(index: int) -> Rect2:
	var i := index * 5
	return Rect2(boxes[i] - boxes[i + 2], boxes[i + 1] - boxes[i + 3], boxes[i + 2] * 2.0, boxes[i + 3] * 2.0)

func box_height(index: int) -> float:
	return boxes[index * 5 + 4]

## The obstacle boxes of the visible solid modules, from their meshes' bounds. A module turned off the grid (a
## sandbag wall at 12 degrees) is cut into a few pieces along its length, so its boxes hug it instead of one
## loose square swallowing the path beside it.
func rebuild_boxes() -> void:
	var result := PackedFloat32Array()
	for module in modules():
		if not module.visible or not bool(module.get_meta(&"solid", true)):
			continue
		var shot_cap := float(module.get_meta(&"shot_height", 0.0))
		for part: Array in solid_parts(module):
			add_boxes(result, part[0], part[1], shot_cap)
	boxes = result

## The visible gates (`gate` metadata) from their bounds: the opening they close and the camp's side of it.
func rebuild_gates() -> void:
	gates.clear()
	for module in modules():
		if not module.visible or not module.has_meta(&"gate"):
			continue
		for part: Array in solid_parts(module):
			var place: Transform3D = part[0]
			var box: AABB = part[1]
			var middle := place * box.get_center()
			var across := place.basis * Vector3(box.size.x * 0.5, 0.0, 0.0)
			var through := place.basis * Vector3(0.0, 0.0, box.size.z * 0.5)
			var centre := Vector2(middle.x, middle.z)
			var along := Vector2(across.x, across.z)
			var inward := along.orthogonal().normalized()
			if inward.dot(origin() - centre) < 0.0:
				inward = -inward
			gates.append({"centre": centre, "along": along.normalized(), "inward": inward, "half": along.length(),
					"depth": Vector2(through.x, through.z).length()})

## The visible watchtowers' decks (`tower` metadata) in world space.
func rebuild_towers() -> void:
	towers.clear()
	for module in modules():
		if not module.visible or not module.has_meta(&"tower"):
			continue
		var place := relative(module)
		var deck: AABB = module.get_meta(&"deck")
		var corners := PackedVector2Array()
		for corner in [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 1)]:
			var at: Vector3 = place * (deck.position + deck.size * (corner as Vector3))
			corners.append(Vector2(at.x, at.z))
		var rect := Rect2(corners[0], Vector2.ZERO)
		for corner in corners:
			rect = rect.expand(corner)
		var arrive := place * (module.get_meta(&"deck_arrive") as Vector3)
		var foot := place * (module.get_meta(&"deck_foot") as Vector3)
		var arrive_2d := Vector2(arrive.x, arrive.z)
		var foot_2d := Vector2(foot.x, foot.z)
		towers.append({"module": module, "deck": rect, "floor": place.origin.y + deck.position.y,
				"ceiling": place.origin.y + deck.end.y, "roof": rect.grow(0.2), "arrive": arrive_2d, "foot": foot_2d,
				"out": arrive_2d.direction_to(foot_2d)})

## The watchtower whose stairs' foot `at` stands by (within `reach`), {} when none.
func tower_near(at: Vector2, reach: float) -> Dictionary:
	for tower in towers:
		if at.distance_squared_to(tower.foot) <= reach * reach:
			return tower
	return {}

## True while `tower` (an entry of `towers`) still stands visible in the scene.
func tower_stands(tower: Dictionary) -> bool:
	return towers.any(func(entry: Dictionary): return entry.module == tower.get("module"))

## The gate `at` stands at: in front of its opening (or a little to the side of it) within `reach` of its face on
## either side; {} when none is.
func gate_near(at: Vector2, reach: float) -> Dictionary:
	for gate in gates:
		var offset: Vector2 = at - gate.centre
		if absf(offset.dot(gate.along)) <= float(gate.half) + 0.3 and absf(offset.dot(gate.inward)) <= float(gate.depth) + reach:
			return gate
	return {}

## The nearest visible gate to `at` ({} when the camp has none).
func nearest_gate(at: Vector2) -> Dictionary:
	var best := {}
	var distance := INF
	for gate in gates:
		var to: float = at.distance_squared_to(gate.centre)
		if to < distance:
			best = gate
			distance = to
	return best

## The spot in front of a gate's middle on `at`'s side (`other`: on the far side), `clearance` metres off its face.
static func gate_spot(gate: Dictionary, at: Vector2, clearance: float, other := false) -> Vector2:
	var side := 1.0 if (at - gate.centre).dot(gate.inward) >= 0.0 else -1.0
	if other:
		side = -side
	return gate.centre + gate.inward * side * (float(gate.depth) + clearance)

## The boxes of one solid part (a module, or a batch's piece): one, or a few along it when it is turned off the grid.
## `shot_cap` > 0 cuts the stored box top at that height: shots pass over, walking (feet near the ground) still
## stops at the module — the low primitive fence of camp level 1 (ADR-0031), whose rails stand above a standing
## shooter's muzzle line to a besieging enemy's chest.
static func add_boxes(result: PackedFloat32Array, place: Transform3D, local: AABB, shot_cap := 0.0) -> void:
	# a scaled piece (a fence panel stretched to its run) still turns by its rotation alone
	var turn := fposmod(place.basis.orthonormalized().get_euler().y, PI * 0.5)
	var off_grid := minf(turn, PI * 0.5 - turn) > deg_to_rad(4.0)
	var long_x := local.size.x >= local.size.z
	var pieces := 1
	if off_grid:
		pieces = clampi(ceili(maxf(local.size.x, local.size.z) / maxf(minf(local.size.x, local.size.z), 0.05)), 1, 4)
	for piece in pieces:
		var slab := local
		if long_x:
			slab.size.x = local.size.x / pieces
			slab.position.x = local.position.x + slab.size.x * piece
		else:
			slab.size.z = local.size.z / pieces
			slab.position.z = local.position.z + slab.size.z * piece
		var box: AABB = place * slab
		if shot_cap > 0.0:
			box.size.y = clampf(shot_cap - box.position.y, 0.01, box.size.y)
		result.append_array([box.get_center().x, box.get_center().z, box.size.x * 0.5, box.size.z * 0.5, box.end.y])

## A node's transform in world space (the camp's own placement included; works before the camp is in the tree).
func relative(node: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var at: Node = node
	while at != null and at != self:
		if at is Node3D:
			result = at.transform * result
		at = at.get_parent()
	return transform * result

## Where the camp stands (x, z).
func origin() -> Vector2:
	return Vector2(position.x, position.z)

## The ground plate in world space.
func plate() -> Rect2:
	return Rect2(footprint.position + origin(), footprint.size)

func markers(group: String) -> Array[Marker3D]:
	var found: Array[Marker3D] = []
	var holder := get_node_or_null(group)
	if holder != null:
		for marker in holder.get_children():
			if marker is Marker3D:
				found.append(marker)
	return found

## Spawn points in marker order (the first is the hero's, the next ones the teammates').
func spawn_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	for marker in markers("SpawnPoints"):
		var at := relative(marker).origin
		points.append(Vector2(at.x, at.z))
	return points

## The camp fire's spot.
func interact_point() -> Vector2:
	var marker := get_node_or_null("InteractionPoints/Repair") as Marker3D
	if marker == null:
		return origin()
	var at := relative(marker).origin
	return Vector2(at.x, at.z)

func fire_light() -> OmniLight3D:
	return get_node_or_null("Lighting/FireLight") as OmniLight3D

func lantern_light() -> OmniLight3D:
	return get_node_or_null("Lighting/LanternLight") as OmniLight3D

## The electric lamps' lights (`electric` metadata): of the camp's level only, or all of them.
func electric_lights(all := false) -> Array[OmniLight3D]:
	var found: Array[OmniLight3D] = []
	var holder := get_node_or_null("Lighting")
	if holder != null:
		for light in holder.get_children():
			if light is OmniLight3D and light.has_meta(&"electric") and (all or at_camp_level(light, shown_camp)):
				found.append(light)
	return found

## A marker belongs to the camp's level and its structure (if any) stands.
func marker_live(marker: Node) -> bool:
	if not at_camp_level(marker, shown_camp):
		return false
	var id := structure_of(marker)
	return id == "" or not bool(shown.get(id, [1, false])[1])

## Closest interaction point inside its own small radius. Points stay usable for repairs after damage.
func menu_point_near(at: Vector2) -> String:
	var closest := INF
	var page := ""
	var holder := get_node_or_null("InteractionPoints")
	if holder == null:
		return page
	for marker in holder.get_children():
		if not marker.has_meta(&"menu"):
			continue
		var level: int = int(shown.get(structure_of(marker), [1, false])[0])
		if not at_structure_level(marker, level):
			continue
		var spot := relative(marker).origin
		var distance := Vector2(spot.x, spot.z).distance_squared_to(at)
		var radius := float(marker.get_meta(&"menu_radius"))
		if distance <= radius * radius and distance < closest:
			closest = distance
			page = String(marker.get_meta(&"menu"))
	return page

## The ground rectangles (world space) of camp level `level`'s own solid objects, shown or not: where its buildings
## will stand (the level's completion waits while someone stands there, Game.camp_site_busy).
func level_rects(level: int) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for module in modules():
		if camp_level_of(module) != level or not bool(module.get_meta(&"solid", true)):
			continue
		for part: Array in solid_parts(module):
			var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
			rects.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))
	return rects

## The camp people's places (NPCs markers with a `model`), every level.
func staff_places() -> Array[Marker3D]:
	return markers("NPCs").filter(func(marker: Marker3D): return marker.has_meta(&"model"))

## Ambient residents' walks, in world space: one entry per child of the scene's `Residents` node — a plain
## Marker3D is a person standing at that place, a marked group holds the ordered points of a walk (each
## point's `pause` meta, in seconds, overrides the configured pauses; 0 walks through). A place faces its
## +Z, like the staff places; CampGuards turns these into people (visual only, no combat).
func ambient_routes() -> Array:
	var found: Array = []
	var holder := get_node_or_null("Residents")
	if holder == null:
		return found
	for child in holder.get_children():
		if child is Marker3D and child.has_meta(&"model"):
			found.append(resident_route(child, [child as Marker3D]))
		elif child is Node3D and child.has_meta(&"model"):
			var points: Array[Marker3D] = []
			for point in child.get_children():
				if point is Marker3D:
					points.append(point)
			if not points.is_empty():
				found.append(resident_route(child, points))
	return found

func resident_route(owner: Node3D, points: Array) -> Dictionary:
	var at: Array[Vector2] = []
	var face: Array[Vector2] = []
	var pause: Array[float] = []
	for point in points:
		var place := relative(point)
		at.append(Vector2(place.origin.x, place.origin.z))
		var ahead := place.basis.z
		face.append(Vector2(ahead.x, ahead.z).normalized())
		pause.append(float(point.get_meta(&"pause", -1.0)))
	return {"name": owner.name, "model": String(owner.get_meta(&"model", "")),
			"title": String(owner.get_meta(&"title", "Житель лагеря")),
			"weapon": String(owner.get_meta(&"weapon", "pistol")),
			"at": at, "face": face, "pause": pause}

## Things to draw once behind the loading screen so a camp level coming in mid-run compiles no shader: one
## instance of each batch (an instanced mesh is its own shader variant) and a copy of each model not shown yet.
func warm_items() -> Array[Node3D]:
	var items: Array[Node3D] = []
	var seen := {}
	for module in modules():
		for mesh: GeometryInstance3D in drawn(module):
			if mesh is MultiMeshInstance3D:
				var one := MultiMesh.new()
				one.transform_format = MultiMesh.TRANSFORM_3D
				one.mesh = mesh.multimesh.mesh
				one.instance_count = 1
				one.set_instance_transform(0, Transform3D.IDENTITY)
				var copy := MultiMeshInstance3D.new()
				copy.multimesh = one
				items.append(copy)
			elif not module.visible and not seen.has(mesh.mesh):
				seen[mesh.mesh] = true
				var copy := MeshInstance3D.new()
				copy.mesh = mesh.mesh
				items.append(copy)
	return items

## True when a circle of `radius` at `at` overlaps an obstacle taller than `feet`.
func blocked(at: Vector2, radius: float, feet := 0.0) -> bool:
	for index in box_count():
		if feet >= box_height(index):
			continue
		var rect := box_rect(index)
		var nearest := at.clamp(rect.position, rect.end)
		if nearest.distance_squared_to(at) < radius * radius:
			return true
	return false

## Push a circle out of every obstacle taller than `feet` (players, fighters).
func push_out(at: Vector2, radius: float, feet := 0.0) -> Vector2:
	# a box the circle does not reach leaves it where it is: skipped on the cached bounds (with a hair of slack)
	cache_bounds()
	var reach := radius + 0.002
	for pass_index in 2:
		if at.x < bounds_all[0] - reach or at.x > bounds_all[2] + reach or at.y < bounds_all[1] - reach or at.y > bounds_all[3] + reach:
			return at
		for index in box_count():
			var i := index * 5
			if feet >= bounds[i + 4] or at.x < bounds[i] - reach or at.x > bounds[i + 2] + reach \
					or at.y < bounds[i + 1] - reach or at.y > bounds[i + 3] + reach:
				continue
			at = push_out_of_rect(at, radius, box_rect(index))
	return at

## Push a circle out of the whole plate (enemies, while the fence stands).
func push_off_plate(at: Vector2, radius: float) -> Vector2:
	return push_out_of_rect(at, radius, plate())

## Distance from a point to the plate (0 inside).
func plate_distance(at: Vector2) -> float:
	var rect := plate()
	return at.clamp(rect.position, rect.end).distance_to(at)

static func push_out_of_rect(at: Vector2, radius: float, rect: Rect2) -> Vector2:
	var nearest := at.clamp(rect.position, rect.end)
	var offset := at - nearest
	if offset != Vector2.ZERO:
		var distance := offset.length()
		return at if distance >= radius else nearest + offset / distance * (radius + 0.001)
	# centre inside the rectangle: leave by the nearest side
	var to_left := at.x - rect.position.x
	var to_right := rect.end.x - at.x
	var to_top := at.y - rect.position.y
	var to_bottom := rect.end.y - at.y
	var least := minf(minf(to_left, to_right), minf(to_top, to_bottom))
	if least == to_left:
		return Vector2(rect.position.x - radius - 0.001, at.y)
	if least == to_right:
		return Vector2(rect.end.x + radius + 0.001, at.y)
	if least == to_top:
		return Vector2(at.x, rect.position.y - radius - 0.001)
	return Vector2(at.x, rect.end.y + radius + 0.001)

## Fraction (0..1) along the 3-D segment a -> b where it first enters an obstacle box, or `none`.
func segment_hit(a: Vector3, b: Vector3, pad: float, none: float) -> float:
	var best := none
	var length := a.distance_to(b)
	if length <= 0.0:
		return best
	# Shots, sight lines and the camera cast rays here many times a tick, and a camp has up to 70 boxes: a box
	# the segment's bounds do not reach is skipped with a few comparisons (a hair of slack keeps the skip
	# safe), the rest get the exact test as before.
	cache_bounds()
	var slack := pad + 0.002
	var low_x := minf(a.x, b.x) - slack
	var high_x := maxf(a.x, b.x) + slack
	var low_z := minf(a.z, b.z) - slack
	var high_z := maxf(a.z, b.z) + slack
	var low_y := minf(a.y, b.y)
	if maxf(a.y, b.y) < -0.002 or low_y > bounds_all[4] or low_x > bounds_all[2] or high_x < bounds_all[0] \
			or low_z > bounds_all[3] or high_z < bounds_all[1]:
		return best
	for index in box_count():
		var i := index * 5
		if low_x > bounds[i + 2] or high_x < bounds[i] or low_z > bounds[i + 3] or high_z < bounds[i + 1] or low_y > bounds[i + 4]:
			continue
		var rect := box_rect(index).grow(pad)
		var box := AABB(Vector3(rect.position.x, 0.0, rect.position.y), Vector3(rect.size.x, box_height(index), rect.size.y))
		if box.has_point(a):
			return 0.0
		var hit: Variant = box.intersects_segment(a, b)
		if hit is Vector3:
			best = minf(best, a.distance_to(hit) / length)
	return best

## Per box: min x, min z, max x, max z, height; and the same for all of them together (segment_hit's skip).
var bounds := PackedFloat32Array()
var bounds_all := PackedFloat32Array([INF, INF, -INF, -INF, -INF])
var bounds_of := PackedFloat32Array()

func cache_bounds() -> void:
	if bounds_of == boxes:
		return
	bounds_of = boxes.duplicate()
	bounds.resize(box_count() * 5)
	bounds_all = PackedFloat32Array([INF, INF, -INF, -INF, -INF])
	for index in box_count():
		var rect := box_rect(index)
		var i := index * 5
		bounds[i] = rect.position.x
		bounds[i + 1] = rect.position.y
		bounds[i + 2] = rect.end.x
		bounds[i + 3] = rect.end.y
		bounds[i + 4] = box_height(index)
		bounds_all[0] = minf(bounds_all[0], bounds[i])
		bounds_all[1] = minf(bounds_all[1], bounds[i + 1])
		bounds_all[2] = maxf(bounds_all[2], bounds[i + 2])
		bounds_all[3] = maxf(bounds_all[3], bounds[i + 3])
		bounds_all[4] = maxf(bounds_all[4], bounds[i + 4])
