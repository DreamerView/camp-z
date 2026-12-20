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
## bounds) for the boxes and rectangles, and the module shows and ruins as one — except the fence, whose pieces
## are individual segments with their own health (CampState.fence_segments): a destroyed segment's piece is
## zero-scaled in its MultiMesh (set_piece_visible), its box gone, a breach exactly where it stood, and every
## other panel keeps standing. show_structures(state) shows what each structure's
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
## the boxes); a destroyed gate segment hides it and then the camp is open at the gate.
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
const WallCatwalk = preload("res://scripts/camp/wall_catwalk.gd")
const CatwalkLinks = preload("res://scripts/camp/wall_connections.gd")
# Camera-only roof slabs measured from the imported HQ and armory models. Step the
# slopes in model space; the broad walking box must not become an opaque roof
# for shots, defenders or AI. Both desktop and mobile camps use these models.
const SHELTER_CAMERA_ROOF: Array[AABB] = [
	AABB(Vector3(-1.70, 1.87, -1.33), Vector3(3.40, 0.28, 0.43)),
	AABB(Vector3(-1.70, 1.97, -0.90), Vector3(3.40, 0.31, 0.52)),
	AABB(Vector3(-1.70, 2.14, -0.38), Vector3(3.40, 0.33, 0.75)),
	AABB(Vector3(-1.70, 1.99, 0.37), Vector3(3.40, 0.34, 0.54)),
	AABB(Vector3(-1.70, 1.87, 0.91), Vector3(3.40, 0.28, 0.43)),
]
const ARMORY_CAMERA_ROOF: Array[AABB] = [
	AABB(Vector3(-1.40, 1.70, -1.08), Vector3(2.80, 0.25, 0.44)),
	AABB(Vector3(-1.40, 1.80, -0.64), Vector3(2.80, 0.30, 0.35)),
	AABB(Vector3(-1.40, 1.99, -0.29), Vector3(2.80, 0.27, 0.58)),
	AABB(Vector3(-1.40, 1.80, 0.29), Vector3(2.80, 0.30, 0.35)),
	AABB(Vector3(-1.40, 1.70, 0.64), Vector3(2.80, 0.25, 0.44)),
]
const CAMERA_ROOFS := {
	&"MainShelter": SHELTER_CAMERA_ROOF,
	&"WeaponStall": ARMORY_CAMERA_ROOF,
	&"MedicalTent": [
		AABB(Vector3(-1.90, 1.79, -1.66), Vector3(0.58, 0.35, 3.32)),
		AABB(Vector3(-1.32, 2.01, -1.66), Vector3(0.64, 0.41, 3.32)),
		AABB(Vector3(-0.68, 2.30, -1.66), Vector3(1.36, 0.41, 3.32)),
		AABB(Vector3(0.68, 2.01, -1.66), Vector3(0.64, 0.41, 3.32)),
		AABB(Vector3(1.32, 1.79, -1.66), Vector3(0.58, 0.35, 3.32)),
	],
	&"MedicalStation2": [
		AABB(Vector3(-1.90, 1.62, -1.48), Vector3(3.80, 0.36, 0.98)),
		AABB(Vector3(-1.90, 1.76, -0.50), Vector3(3.80, 0.36, 1.00)),
		AABB(Vector3(-1.90, 1.91, 0.50), Vector3(3.80, 0.40, 0.98)),
		AABB(Vector3(-1.90, 2.00, 1.19), Vector3(3.80, 0.82, 0.29)),
	],
	&"MedicalStation3": [
		AABB(Vector3(-1.91, 1.97, -1.46), Vector3(3.82, 0.31, 0.97)),
		AABB(Vector3(-1.91, 2.06, -0.49), Vector3(3.82, 0.31, 0.98)),
		AABB(Vector3(-1.91, 2.18, 0.49), Vector3(3.82, 0.31, 0.97)),
	],
	&"MedicalStation4": [AABB(Vector3(-1.90, 1.94, -1.42), Vector3(3.80, 0.37, 2.84))],
	&"GunStation2": [
		AABB(Vector3(-2.0, 1.62, -1.56), Vector3(4.0, 0.25, 0.65)),
		AABB(Vector3(-2.0, 1.75, -0.91), Vector3(4.0, 0.25, 0.63)),
		AABB(Vector3(-2.0, 1.88, -0.28), Vector3(4.0, 0.25, 0.63)),
		AABB(Vector3(-2.0, 2.00, 0.35), Vector3(4.0, 0.25, 0.62)),
		AABB(Vector3(-2.0, 2.10, 0.97), Vector3(4.0, 0.21, 0.59)),
	],
	&"GunStation3": [
		AABB(Vector3(-2.0, 2.03, -1.63), Vector3(4.0, 0.25, 1.08)),
		AABB(Vector3(-2.0, 2.13, -0.55), Vector3(4.0, 0.25, 1.07)),
		AABB(Vector3(-2.0, 2.24, 0.52), Vector3(4.0, 0.25, 1.11)),
	],
	&"GunStation4": [AABB(Vector3(-2.0, 2.54, -2.0), Vector3(4.0, 0.30, 4.0))],
	&"Command2": [
		AABB(Vector3(-2.25, 1.96, -1.98), Vector3(0.74, 0.48, 3.96)),
		AABB(Vector3(-1.51, 2.13, -1.98), Vector3(0.69, 0.68, 3.96)),
		AABB(Vector3(-0.82, 2.55, -1.98), Vector3(0.45, 0.49, 3.96)),
		AABB(Vector3(-0.37, 2.84, -1.98), Vector3(0.74, 0.37, 3.96)),
		AABB(Vector3(0.37, 2.55, -1.98), Vector3(0.45, 0.49, 3.96)),
		AABB(Vector3(0.82, 2.13, -1.98), Vector3(0.69, 0.68, 3.96)),
		AABB(Vector3(1.51, 1.96, -1.98), Vector3(0.74, 0.48, 3.96)),
	],
	&"Command3": [AABB(Vector3(-2.25, 2.27, -1.68), Vector3(4.50, 0.36, 3.36))],
	&"Command4": [AABB(Vector3(-2.25, 2.30, -1.66), Vector3(4.50, 0.46, 2.92))],
}
var camera_roof_models: Array[Node3D] = []
var camera_catwalk_solids: Array[AABB] = []
## Props smaller than this (longest side, m) cast no sun shadow: a lantern's shadow costs a draw, shows nothing.
const SHADOW_MIN_SIZE := 0.5
## A destroyed structure: one shared dark overlay on its meshes (no new shader: a standard unshaded material).
static var ruin_material: StandardMaterial3D

## Ground plate: x, z of the min corner and its size. While the fence stands enemies cannot step on it; touching it
## is hitting the fence.
@export var footprint := Rect2(-5.0, -5.0, 10.0, 10.0)
@export var watch_models: Array[PackedScene] = []
@onready var base_footprint_size := footprint.size
@onready var defense := get_node_or_null("Defense") as Node3D
const WATCH_SLOTS := [
	Vector2(-1, 1), Vector2(-1, 0), Vector2(-1, -1), Vector2(0, -1),
	Vector2(1, -1), Vector2(1, 0), Vector2(1, 1),
]
# Uniform model scale and the measured surface under the guard, in import coordinates.
const WATCH_SCALE := [3.35, 4.95, 5.20, 5.20]
const WATCH_DECK := [0.0, 0.5356, 0.578, 0.5737]
const WATCH_ROOF := [0.5727, 0.9689, 0.9306, 0.9053]
# Half extents of the walls under the deck, inside the roof and deck overhang.
const WATCH_BASE := [Vector2(0.30, 0.275), Vector2(0.22, 0.22), Vector2(0.195, 0.195), Vector2(0.185, 0.19)]
var watch_batch: Node3D
var watch_markers: Array[Marker3D] = []
## Obstacles players and fighters walk around: [centre x, centre z, half x, half z, height] per box (rebuild_boxes).
var boxes := PackedFloat32Array()
## PrimitiveFence GLB has 3 horizontal rails and 2 end posts. These conservative local volumes
## hug the material visible on the model; the full original box still governs movement and AI.
const PRIMITIVE_FENCE_SHOT_SOLIDS := [
	AABB(Vector3(-1.002, -0.002, -0.103), Vector3(0.159, 1.381, 0.207)),
	AABB(Vector3(0.843, -0.002, -0.103), Vector3(0.159, 1.381, 0.207)),
	AABB(Vector3(-0.85, 0.270, -0.103), Vector3(1.70, 0.207, 0.207)),
	AABB(Vector3(-0.85, 0.670, -0.103), Vector3(1.70, 0.213, 0.207)),
	AABB(Vector3(-0.85, 1.094, -0.103), Vector3(1.70, 0.218, 0.207)),
]
var projectile_slats: Dictionary = {} # original broadphase box index -> inverse placement and local cover
var projectile_slats_top := -INF
## Spatial buckets for repeated point queries while choosing stair approaches.
const BLOCK_CELL := 3.0
var block_cells: Dictionary = {}
var ladder_box_start := 0
## Structure id -> the rectangle its visible modules cover (enemies strike it once the fence is down).
var structure_rects := {}
## What show_structures last applied: id -> [level, destroyed], and the camp level.
var shown := {}
var shown_camp := 1
## Destroyed fence segments the view last applied (id -> 0): a segment at 0 is hidden on its own (its piece
## zero-scaled in its batch, its module off for the gate and props) and leaves a breach where it stood.
var shown_seg := {}
## Segment id -> last visibility the view applied (so a blow that only dents a segment rebuilds nothing).
var seg_applied := {}
## Segment id -> [module, piece index (-1 for a whole module)] at the shown fence level, and the standing
## segments' ground rectangles (world space), rebuilt with the boxes for enemies to push out of and strike.
var seg_refs := {}
var fence_rects: Array[Rect2] = []
var fence_defs_cache: Array = []
var fence_defs_ready := false
var fence_rect_by_id := {}
var fence_rect_ids: Array[String] = []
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
var catwalks: Array[Dictionary] = []
var catwalk_revision := 0
var catwalk_geometry: MultiMeshInstance3D
const CATWALK_CACHE_LIMIT := 4
var catwalk_visuals: Array[Dictionary] = []
var walkway_paths: Array[Dictionary] = []
var walkway_bridges: Array[Dictionary] = []
var walkway_posts: Dictionary = {}
var menu_zones: Array[Dictionary] = []
# The imported children of plain camp modules are immutable; parent placement still
# comes from the live scene. Measure while _ready already walks them for light/shadow.
var local_module_bounds: Dictionary[Node3D, AABB] = {}

func _ready() -> void:
	if not watch_models.is_empty():
		fit_watch_fences()
	for module in modules():
		if module.has_meta(&"batch") and not module.has_meta(&"pieces"):
			batch(module)
	for module in modules():
		var use_bounds := bool(module.get_meta(&"solid", true)) and not module.has_meta(&"pieces") and not module.has_meta(&"boxes")
		var inverse := relative(module).affine_inverse() if use_bounds else Transform3D.IDENTITY
		var bounds := AABB()
		var has_mesh := false
		for mesh: GeometryInstance3D in drawn(module):
			# a batch (the palisade round the whole camp) stays off the lamps' layer: every lamp would add a
			# light pass over all its panels for a glow on a few
			if not mesh is MultiMeshInstance3D:
				mesh.layers |= PROP_LAYER
			if mesh is MeshInstance3D:
				var box := mesh.get_aabb()
				var placement := relative(mesh)
				if box.size.length() * placement.basis.get_scale().x < SHADOW_MIN_SIZE * 1.2:
					mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if use_bounds:
					var part := (inverse * placement) * box
					bounds = bounds.merge(part) if has_mesh else part
					has_mesh = true
		if has_mesh:
			local_module_bounds[module] = bounds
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
## bounds stay in `pieces` ([Transform3D in module space, AABB in piece space] each) for boxes and rectangles,
## and which MultiMesh instance draws each piece in `piece_instances` (parallel to `pieces`:
## [[MultiMeshInstance3D, instance index, transform], ...] per piece), so one piece can be hidden on its own
## (a destroyed fence segment) without touching the others.
func batch(module: Node3D) -> void:
	var pieces: Array = []
	var piece_instances: Array = []
	var by_mesh := {}                 # Mesh -> transforms in module space
	var model := ""
	for piece in module.get_children():
		if not piece is Node3D:
			continue
		if model == "" and piece.scene_file_path != "":
			model = piece.scene_file_path.get_file().get_basename()
		var bounds := AABB()
		var first := true
		var mine: Array = []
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
			var place: Transform3D = piece.transform * inside
			mine.append([mesh.mesh, by_mesh[mesh.mesh].size(), place])
			by_mesh[mesh.mesh].append(place)
		if not first:
			pieces.append([piece.transform, bounds])
			piece_instances.append(mine)
		module.remove_child(piece)
		piece.free()
	finish_batch(module, model, pieces, piece_instances, by_mesh)

## Repeated watch post: inspect one imported hierarchy, then fan out its parts into the same batch metadata.
## The positions differ but mesh resources and transforms beneath the post root are identical in every slot.
func batch_post_copies(module: Node3D, template: Node3D, placements: Array[Transform3D]) -> void:
	var sources := []
	var bounds := AABB()
	var first := true
	for mesh: MeshInstance3D in template.find_children("*", "MeshInstance3D", true, false):
		var inside := Transform3D.IDENTITY
		var at: Node = mesh
		while at != template:
			inside = (at as Node3D).transform * inside
			at = at.get_parent()
		var part := inside * mesh.get_aabb()
		bounds = part if first else bounds.merge(part)
		first = false
		sources.append([mesh.mesh, inside])
	var model := template.scene_file_path.get_file().get_basename()
	module.remove_child(template)
	template.free()
	var pieces: Array = []
	var piece_instances: Array = []
	var by_mesh := {}
	if not first:
		for root_place in placements:
			var mine: Array = []
			for source: Array in sources:
				var mesh: Mesh = source[0]
				var inside: Transform3D = source[1]
				var place := root_place * inside
				if not by_mesh.has(mesh):
					by_mesh[mesh] = []
				mine.append([mesh, by_mesh[mesh].size(), place])
				by_mesh[mesh].append(place)
			pieces.append([root_place, bounds])
			piece_instances.append(mine)
	finish_batch(module, model, pieces, piece_instances, by_mesh)

func finish_batch(module: Node3D, model: String, pieces: Array, piece_instances: Array, by_mesh: Dictionary) -> void:
	var nodes := {}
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
		nodes[mesh] = drawn_batch
	for mine: Array in piece_instances:
		for entry in mine:
			entry[0] = nodes[entry[0]]
	module.set_meta(&"pieces", pieces)
	module.set_meta(&"piece_instances", piece_instances)
	module.set_meta(&"model", model)

## Show or hide one piece of a batch module (zero-scale transform: drawn nowhere, still one instance).
func set_piece_visible(module: Node3D, piece_index: int, visible: bool) -> void:
	var entries: Array = module.get_meta(&"piece_instances", [])
	if piece_index < 0 or piece_index >= entries.size():
		return
	for entry: Array in entries[piece_index]:
		var node: MultiMeshInstance3D = entry[0]
		var place: Transform3D = entry[2]
		var shown_place := place if visible else Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), place.origin)
		node.multimesh.set_instance_transform(int(entry[1]), shown_place)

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
	if local_module_bounds.has(module):
		return [[place, cut_height(module, local_module_bounds[module])]]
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
	return show_levels(levels, state.camp_level, state.fence_segment_hp())

## id -> [level, destroyed]; a structure not listed shows its first level, whole. `camp_level`: the whole camp's.
## `seg_hp`: fence segment id -> health (0: that segment alone is down, a breach where it stood).
func show_levels(levels: Dictionary, camp_level := 1, seg_hp := {}) -> bool:
	var next_segments := {}
	for id in seg_hp:
		if float(seg_hp[id]) <= 0.0:
			next_segments[id] = 0.0
	# HP is UI/state data. The scene only reacts when a segment opens or closes.
	var same_layout := not shown.is_empty() and levels == shown and camp_level == shown_camp
	var perimeter_scale_unchanged := defense == null or Vector2(defense.scale.x, defense.scale.z).is_equal_approx(footprint.size / base_footprint_size)
	if same_layout and perimeter_scale_unchanged:
		if next_segments == shown_seg:
			return false
		# A single breach or repair changes perimeter geometry, not building menus, NPC markers or lights.
		shown_seg = next_segments
		if not apply_fence_segments() and not boxes.is_empty():
			return false
		rebuild_boxes()
		rebuild_gates()
		rebuild_towers()
		refresh_standing_fence_rects()
		rebuild_catwalks()
		measure_structures()
		return true
	shown = levels.duplicate(true)
	shown_camp = camp_level
	shown_seg = next_segments
	rebuild_menu_zones()
	var moved := false
	if defense != null:
		var ground_scale := footprint.size / base_footprint_size
		var perimeter_scale := Vector3(ground_scale.x, 1.0, ground_scale.y)
		if defense.scale != perimeter_scale:
			defense.scale = perimeter_scale
			moved = true
	if not watch_models.is_empty():
		var fence: Array = levels.get(CampState.FENCE, [1, false])
		moved = sync_watch_posts(int(fence[0])) or moved
		for i in WATCH_SLOTS.size():
			var center := watch_center(WATCH_SLOTS[i])
			var offset := Vector2.ZERO
			watch_markers[i].position.x = center.x * defense.scale.x + offset.x
			watch_markers[i].position.z = center.y * defense.scale.z + offset.y
	camera_roof_models.clear()
	for module in modules():
		var id := structure_of(module)
		var entry: Array = levels.get(id, [1, false])
		var visible_now := at_camp_level(module, camp_level) and (id == "" or at_structure_level(module, int(entry[0])))
		if module.visible != visible_now:
			module.visible = visible_now
			moved = true
		if visible_now and CAMERA_ROOFS.has(module.name):
			camera_roof_models.append(module)
		var ruined := id != "" and bool(entry[1])
		for mesh: GeometryInstance3D in drawn(module):
			var overlay: Material = ruins() if ruined else null
			if mesh.material_overlay != overlay:
				mesh.material_overlay = overlay
	moved = apply_fence_segments() or moved
	for light in electric_lights(true):
		if not at_camp_level(light, camp_level):
			light.visible = false
	var rebuilt := moved or boxes.is_empty()
	if rebuilt:
		rebuild_boxes()
		rebuild_gates()
		rebuild_towers()
		rebuild_fence_segments()
		rebuild_catwalks()
	measure_structures()
	return rebuilt

## The fence segment id of a batch module's piece at the shown fence level ("p<level>:<i>" for a fence batch,
## "w<level>:<i>" for the watch posts), and of a whole fence module ("gate", "m:<name>").
func seg_id_for(module: Node3D, piece_index := -1) -> String:
	if module.has_meta(&"gate"):
		return "gate"
	if piece_index >= 0:
		var fence_level: int = int((shown.get(CampState.FENCE, [1, false]) as Array)[0])
		return "w%d:%d" % [fence_level, piece_index] if module.name == "WatchPosts" else "p%d:%d" % [fence_level, piece_index]
	return "m:" + module.name

func seg_destroyed(sid: String) -> bool:
	return shown_seg.has(sid) and float(shown_seg[sid]) <= 0.0

## Hides the destroyed fence segments (and brings repaired ones back), each on its own: a batch piece is
## zero-scaled in its MultiMesh, a whole module (the gate, a sandbag wall) is switched off. True when anything
## changed (boxes, gates and towers follow).
func apply_fence_segments() -> bool:
	var moved := false
	var fence_level: int = int((shown.get(CampState.FENCE, [1, false]) as Array)[0])
	for module in modules():
		if structure_of(module) != CampState.FENCE or level_of(module) != fence_level or not at_structure_level(module, fence_level):
			continue
		if module.has_meta(&"pieces"):
			var count: int = (module.get_meta(&"pieces") as Array).size()
			for i in count:
				var sid := seg_id_for(module, i)
				var want_visible := not seg_destroyed(sid)
				if bool(seg_applied.get(sid, true)) != want_visible:
					set_piece_visible(module, i, want_visible)
					seg_applied[sid] = want_visible
					moved = true
		else:
			var sid := seg_id_for(module)
			var want_visible := at_camp_level(module, shown_camp) and not seg_destroyed(sid)
			if module.visible != want_visible:
				module.visible = want_visible
				moved = true
	return moved

## The segments of the shown fence level as CampState registers them: [{"id", "kind", "center"}] (world centre).
## Map is refreshed when the visible perimeter changes, not on each read.
## Also holds seg_refs and the standing segments' rectangles for enemies.
func fence_segment_defs() -> Array:
	if not fence_defs_ready:
		rebuild_fence_segments()
	return fence_defs_cache

## With the same layout, every segment's ID, placement and reference is unchanged.
## Only the standing collision candidates change; preserve their full-rebuild order.
func refresh_standing_fence_rects() -> void:
	if not fence_defs_ready:
		rebuild_fence_segments()
		return
	fence_rects.clear()
	fence_rect_ids.clear()
	for def in fence_defs_cache:
		var sid: String = def.id
		if not seg_destroyed(sid):
			fence_rects.append(fence_rect_by_id[sid])
			fence_rect_ids.append(sid)

func rebuild_fence_segments() -> Array:
	seg_refs.clear()
	fence_rects.clear()
	fence_rect_ids.clear()
	fence_rect_by_id.clear()
	var defs: Array = []
	var fence_level: int = int((shown.get(CampState.FENCE, [1, false]) as Array)[0])
	for module in modules():
		if structure_of(module) != CampState.FENCE or not at_structure_level(module, fence_level) or not at_camp_level(module, shown_camp):
			continue
		if module.has_meta(&"pieces"):
			var parts := solid_parts(module)
			for i in parts.size():
				var sid := seg_id_for(module, i)
				var kind := "post" if module.name == "WatchPosts" else "panel"
				var box: AABB = (parts[i][0] as Transform3D) * (parts[i][1] as AABB)
				var center := Vector3(box.get_center().x, 0.0, box.get_center().z)
				defs.append({"id": sid, "kind": kind, "center": Vector2(center.x, center.z)})
				seg_refs[sid] = [module, i]
				var rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
				fence_rect_by_id[sid] = rect
				if not seg_destroyed(sid):
					fence_rects.append(rect)
					fence_rect_ids.append(sid)
		else:
			var sid := seg_id_for(module)
			var kind := "gate" if module.has_meta(&"gate") else "panel"
			var rect := ground_rect(module)
			defs.append({"id": sid, "kind": kind, "center": rect.get_center()})
			seg_refs[sid] = [module, -1]
			fence_rect_by_id[sid] = rect
			if not seg_destroyed(sid):
				fence_rects.append(rect)
				fence_rect_ids.append(sid)
	fence_defs_cache = defs
	fence_defs_ready = true
	return defs

## Whether the watch post in `slot` still stands (its segment not destroyed): the sentry there steps away.
func post_standing(slot: int) -> bool:
	var fence_level: int = int((shown.get(CampState.FENCE, [1, false]) as Array)[0])
	return not seg_destroyed("w%d:%d" % [fence_level, slot])

## Constant-time distance to an identified segment rather than the entire camp plate.
func fence_segment_distance(sid: String, at: Vector2) -> float:
	if not fence_rect_by_id.has(sid):
		return INF
	var rect: Rect2 = fence_rect_by_id[sid]
	return at.distance_to(at.clamp(rect.position, rect.end))

## Push a circle out of standing fences. Returns the corrected point and a touched segment id.
func push_out_of_fence(at: Vector2, radius: float) -> Dictionary:
	var touched := ""
	var best := INF
	for i in fence_rects.size():
		var rect := fence_rects[i]
		var nearest := at.clamp(rect.position, rect.end)
		if nearest.distance_squared_to(at) < radius * radius:
			at = push_out_of_rect(at, radius, rect)
			var d := nearest.distance_squared_to(rect.get_center())
			if d < best:
				best = d
				touched = fence_rect_ids[i]
	return {"at": at, "id": touched}

func watch_center(slot: Vector2) -> Vector2:
	return slot * (base_footprint_size * 0.5 + Vector2(0.34, 0.34))

func watch_bounds(index: int, piece: Node3D) -> AABB:
	var part: Array = solid_parts(piece)[0]
	var bounds: AABB = part[1]
	return AABB(bounds.position * WATCH_SCALE[index], bounds.size * WATCH_SCALE[index])

func sync_watch_posts(level: int) -> bool:
	if is_instance_valid(watch_batch) and level_of(watch_batch) == level:
		return false
	if is_instance_valid(watch_batch):
		watch_batch.free()
	watch_batch = Node3D.new()
	watch_batch.name = "WatchPosts"
	watch_batch.set_meta(&"batch", true)
	watch_batch.set_meta(&"structure", CampState.FENCE)
	watch_batch.set_meta(&"level", level)
	defense.add_child(watch_batch)
	var index := level - 1
	var template := watch_models[index].instantiate() as Node3D
	watch_batch.add_child(template)
	var bounds := watch_bounds(index, template)
	watch_batch.set_meta(&"visual_half", Vector2(bounds.size.x, bounds.size.z) * 0.5)
	var deck: float = 0.0 if index == 0 else WATCH_DECK[index] * WATCH_SCALE[index] - bounds.position.y
	watch_batch.set_meta(&"shot_height", deck + 0.95)
	watch_batch.set_meta(&"ceiling", WATCH_ROOF[index] * WATCH_SCALE[index] - bounds.position.y)
	var placements: Array[Transform3D] = []
	template.scale = Vector3.ONE * WATCH_SCALE[index]
	for slot in WATCH_SLOTS:
		var center := watch_center(slot)
		template.position = Vector3(center.x - bounds.get_center().x, -bounds.position.y, center.y - bounds.get_center().z)
		placements.append(template.transform)
	batch_post_copies(watch_batch, template, placements)
	for part: Array in watch_batch.get_meta(&"pieces"):
		var box: AABB = part[1]
		var center := box.get_center()
		var half: Vector2 = WATCH_BASE[index]
		box.position.x = center.x - half.x
		box.position.z = center.z - half.y
		box.size.x = half.x * 2.0
		box.size.z = half.y * 2.0
		box.size.y = (deck + 0.95) / WATCH_SCALE[index]
		part[1] = box
	# Keep the anchors in stable slots across rebuilds, apart from the batched geometry.
	if watch_markers.is_empty():
		var holder := Node3D.new()
		holder.name = "GuardAnchors"
		add_child(holder)
		for i in WATCH_SLOTS.size():
			var anchor := Node3D.new()
			anchor.name = "Post%d" % (i + 1)
			holder.add_child(anchor)
			var marker := Marker3D.new()
			marker.name = "GuardSpawnPoint"
			anchor.add_child(marker)
			watch_markers.append(marker)
	for i in WATCH_SLOTS.size():
		var slot: Vector2 = WATCH_SLOTS[i]
		var center := watch_center(slot)
		var marker := watch_markers[i]
		var offset := Vector2.ZERO
		marker.position = Vector3(center.x * defense.scale.x + offset.x,
			deck,
			center.y * defense.scale.z + offset.y)
		marker.rotation.y = atan2(slot.x, slot.y)
	return true

## Recuts each batched run once, using the bounds of its existing panel, gate and measured posts.
func fit_watch_fences() -> void:
	var fences := [&"Fence", &"WoodenFence", &"MetalFence", &"Level4Wall"]
	var doors := [&"MainGate", &"WoodenGate", &"MetalGate", &"Level4Gate"]
	# Metal feet and concrete plinths project beyond the faces that must meet at a seam.
	var face_widths := [0.0, 0.0, 3.04, 2.95]
	for index in fences.size():
		var fence := defense.get_node(NodePath(fences[index])) as Node3D
		var gate := defense.get_node(NodePath(doors[index])) as Node3D
		var template := fence.get_child(0) as Node3D
		var part: Array = solid_parts(template)[0]
		var panel: AABB = part[1]
		if face_widths[index] > 0.0:
			panel.position.x += (panel.size.x - face_widths[index]) * 0.5
			panel.size.x = face_widths[index]
		var gate_part: Array = solid_parts(gate)[0]
		var gate_box: AABB = transform.affine_inverse() * (gate_part[0] as Transform3D) * (gate_part[1] as AABB)
		var corner := watch_center(Vector2.ONE)
		var half: Vector2 = WATCH_BASE[index] * WATCH_SCALE[index]
		var line := gate.position.z
		var end := corner - half
		for child in fence.get_children():
			fence.remove_child(child)
			if child != template:
				child.free()
		for side in [-1.0, 1.0]:
			fit_watch_run(fence, template, panel, Vector2(side * half.x, -line), Vector2(side * end.x, -line))
			fit_watch_run(fence, template, panel, Vector2(side * line, -end.y), Vector2(side * line, -half.y))
			fit_watch_run(fence, template, panel, Vector2(side * line, half.y), Vector2(side * line, end.y))
			var edge := gate_box.position.x if side < 0.0 else gate_box.end.x
			fit_watch_run(fence, template, panel, Vector2(edge, line), Vector2(side * end.x, line))
		template.free()

func fit_watch_run(fence: Node3D, template: Node3D, panel: AABB, start: Vector2, end: Vector2) -> void:
	var direction := start.direction_to(end)
	var length := start.distance_to(end)
	var count := maxi(1, roundi(length / panel.size.x))
	var width := length / count
	for i in count:
		var piece := template.duplicate() as Node3D
		var basis := Basis(Vector3.UP, -atan2(direction.y, direction.x)).scaled_local(Vector3(width / panel.size.x, template.scale.y, 1))
		var center := start + direction * (width * (i + 0.5))
		piece.transform = Transform3D(basis, Vector3(center.x, -panel.position.y, center.y) -
			basis * Vector3(panel.get_center().x, 0, panel.get_center().z))
		fence.add_child(piece)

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
		if id == CampState.FENCE and module.has_meta(&"pieces"):
			# the fence's rectangle follows its standing segments only (a breach is not struck any more)
			var standing := Rect2()
			var any := false
			var parts := solid_parts(module)
			for i in parts.size():
				if seg_destroyed(seg_id_for(module, i)):
					continue
				var box: AABB = (parts[i][0] as Transform3D) * (parts[i][1] as AABB)
				var part_rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
				standing = part_rect if not any else standing.merge(part_rect)
				any = true
			if not any:
				continue
			area = standing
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
## loose square swallowing the path beside it. A destroyed fence segment contributes no box: the breach is open.
func rebuild_boxes() -> void:
	var result := PackedFloat32Array()
	projectile_slats.clear()
	projectile_slats_top = -INF
	for module in modules():
		if not module.visible or not bool(module.get_meta(&"solid", true)):
			continue
		var shot_cap := float(module.get_meta(&"shot_height", 0.0))
		var parts := solid_parts(module)
		for i in parts.size():
			if structure_of(module) == CampState.FENCE and module.has_meta(&"pieces") \
					and seg_destroyed(seg_id_for(module, i)):
				continue
			var first_box := result.size() / 5
			var placement: Transform3D = parts[i][0]
			var local: AABB = parts[i][1]
			add_boxes(result, placement, local, shot_cap)
			if module.has_meta(&"projectile_slats"):
				var inverse := placement.affine_inverse()
				var top := (placement * local).end.y + 0.01
				var scale := placement.basis.get_scale().abs()
				var entry := [inverse, top, Vector3(1.0 / scale.x, 1.0 / scale.y, 1.0 / scale.z)]
				for index in range(first_box, result.size() / 5):
					projectile_slats[index] = entry
				projectile_slats_top = maxf(projectile_slats_top, top)
	boxes = result
	ladder_box_start = box_count()
	block_cells.clear()
	for index in box_count():
		index_block_box(index)

func index_block_box(index: int) -> void:
	var rect := box_rect(index)
	var low := Vector2i((rect.position / BLOCK_CELL).floor())
	var high := Vector2i((rect.end / BLOCK_CELL).floor())
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var list: Array = block_cells.get_or_add(Vector2i(x, z), [])
			list.append(index)

## Actor/navigation collisions only. Rungs do not become an opaque strip
## for bullets; the camera uses the actual ladder geometry proxies.
func append_ladder_collision(route: Dictionary) -> void:
	var at: Vector2 = route.rungs
	var axis: Vector2 = (route.along as Vector2).abs()
	var size := axis * (WallCatwalk.LADDER_HALF * 2.0 + 0.078) + (route.out as Vector2).abs() * 0.078
	var index := box_count()
	boxes.append_array(PackedFloat32Array([at.x, at.y, size.x * 0.5, size.y * 0.5, route.floor]))
	index_block_box(index)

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
	if is_instance_valid(watch_batch) and watch_batch.visible:
		rebuild_watch_access()

func rebuild_watch_access() -> void:
	var parts := solid_parts(watch_batch)
	for i in watch_markers.size():
		if not post_standing(i):
			continue        # a fallen post: no deck to climb (its segment is the breach there)
		var part: Array = parts[i]
		var bounds: AABB = (part[0] as Transform3D) * (part[1] as AABB)
		var rect := Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))
		var center := rect.get_center()
		var visual: Vector2 = watch_batch.get_meta(&"visual_half") * Vector2(defense.scale.x, defense.scale.z)
		var inward := center.direction_to(origin())
		inward = Vector2(signf(inward.x), 0.0) if absf(inward.x) > absf(inward.y) else Vector2(0.0, signf(inward.y))
		var floor_y := relative(watch_markers[i]).origin.y
		var outline := Rect2(center - visual, visual * 2.0)
		var tower := {"module": watch_batch, "watch_slot": i, "deck": rect, "arrive": center,
			"floor": floor_y, "ceiling": watch_batch.get_meta(&"ceiling"), "roof": rect.grow(0.2),
			"outline": outline, "foot": Vector2.INF, "out": inward, "along": inward.orthogonal().abs(),
			"reach": 0.95, "generation": catwalk_revision + 1}
		if floor_y < 0.40:
			# The original first-tier post is ground-level. Preserve its model
			# and sentry, and give the player a separate small timber platform.
			var landing := center + inward * (outline.size.dot(inward.abs()) * 0.5 + 0.81)
			tower.merge({"guard_deck": rect, "deck": Rect2(landing - Vector2.ONE * 0.78, Vector2.ONE * 1.56),
				"arrive": landing, "floor": 1.28, "aux_platform": true}, true)
		if not WallCatwalk.attach_access(self, tower):
			# Try a second ladder orientation within the camp if a prop blocks the usual face.
			var across := inward.orthogonal()
			for alternate: Vector2 in [across, -across]:
				tower.out = alternate
				tower.along = alternate.orthogonal().abs()
				if WallCatwalk.attach_access(self, tower):
					break
		if not tower.has("ladder_at") and floor_y >= 0.40:
			# A corner has two fences under its deck. Make a small side landing
			# into the camp so the ladder stands clear of both panels.
			var to_center := center.direction_to(origin())
			for face: Vector2 in [inward, inward.orthogonal() * signf(to_center.dot(inward.orthogonal()))]:
				if face.is_zero_approx():
					continue
				var side := face.orthogonal() * signf(to_center.dot(face.orthogonal()))
				if side.is_zero_approx():
					continue
				for extension: float in [0.85, 1.2, 1.55, 1.9, 2.25, 2.6, 3.0]:
					var corner := rect.get_center() + side * (rect.size.dot(side.abs()) * 0.5 + extension)
					corner += face * (rect.size.dot(face.abs()) * 0.5 + extension)
					var enlarged := rect.expand(corner)
					tower.merge({"deck": enlarged, "out": face, "along": face.orthogonal().abs()}, true)
					if not WallCatwalk.attach_access(self, tower):
						continue
					tower.guard_deck = rect
					tower.landing = enlarged
					break
				if tower.has("ladder_at"):
					break
		if tower.has("ladder_at"):
			towers.append(tower)

## Resolve the inside approach while rebuilding the perimeter, including when a pavilion is upgraded.
func watch_access_point(center: Vector2, inward: Vector2, start: float) -> Vector2:
	var inside := plate().grow(-0.5)
	var sideways := inward.orthogonal()
	for step in 12:
		for offset in [0.0, -0.95, 0.95, -1.9, 1.9, -2.85, 2.85]:
			var at := center + inward * (start + step * 0.5) + sideways * float(offset)
			if inside.has_point(at) and not blocked(at, 0.5):
				return at
	return Vector2.INF

## The watchtower whose stairs' foot `at` stands by (within `reach`), {} when none.
func tower_near(at: Vector2, reach: float) -> Dictionary:
	var closest := {}
	var best := INF
	for tower in towers:
		var limit := float(tower.get("reach", reach))
		var distance := at.distance_squared_to(tower.foot)
		if distance < best and distance <= limit * limit:
			best = distance
			closest = tower
	return closest

## Rebuilt from the same supporting segments that drive the visible perimeter.
func rebuild_catwalks() -> void:
	catwalk_revision += 1
	var level := int((shown.get(CampState.FENCE, [1, false]) as Array)[0])
	catwalks = WallCatwalk.routes(self, level, catwalk_revision)
	var connected := CatwalkLinks.topology(self, catwalks, towers, catwalk_revision)
	walkway_paths = connected.paths
	walkway_bridges = connected.bridges
	walkway_posts = connected.posts
	var draws: Array[Dictionary] = catwalks.duplicate()
	draws.append_array(walkway_bridges)
	var tower_ladders: Array[Dictionary] = []
	for tower in towers:
		if not tower.has("ladder_at"):
			continue
		if tower.get("aux_platform", false):
			draws.append(tower)
		else:
			tower_ladders.append(tower)
	for access in draws + tower_ladders:
		if access.has("ladder_at"):
			append_ladder_collision(access)
	update_catwalk_visual(draws, level, tower_ladders)

## Reuse geometrically identical stairs/decks after unrelated upgrades and after repairing a breach.
## Collision and tower connectivity are still rebuilt synchronously from the live supports above.
func update_catwalk_visual(draws: Array[Dictionary], level: int, tower_ladders: Array[Dictionary]) -> void:
	if draws.is_empty() and tower_ladders.is_empty():
		camera_catwalk_solids = []
		if is_instance_valid(catwalk_geometry):
			catwalk_geometry.hide()
		return
	var key: Array = [level, transform]
	for route in draws:
		key.append([route.deck, route.floor, route.along, route.out, route.foot, route.arrive,
			route.get("bridge", false), route.get("begin", Vector2.ZERO), route.get("ladder_at", Vector2.INF),
			route.get("wall_bracket_start", false), route.get("wall_bracket_end", false)])
	for tower in tower_ladders:
		key.append([tower.watch_slot, tower.floor, tower.rungs, tower.along, tower.out, tower.get("landing", Rect2())])
	for index in catwalk_visuals.size():
		var entry: Dictionary = catwalk_visuals[index]
		if entry.key == key:
			catwalk_visuals.remove_at(index)
			catwalk_visuals.append(entry)
			camera_catwalk_solids = entry.camera_solids
			if is_instance_valid(catwalk_geometry):
				catwalk_geometry.multimesh = entry.mesh
				catwalk_geometry.show()
			return
	var camera_solids: Array[AABB] = []
	var next := WallCatwalk.geometry(self, draws, maxi(2, level), camera_solids, tower_ladders)
	if next == null:
		return
	# Expand once when the visual changes, not on every camera ray.
	for i in camera_solids.size():
		camera_solids[i] = camera_solids[i].grow(0.14)
	camera_catwalk_solids = camera_solids
	catwalk_visuals.append({"key": key, "mesh": next.multimesh, "camera_solids": camera_solids})
	if catwalk_visuals.size() > CATWALK_CACHE_LIMIT:
		catwalk_visuals.pop_front()
	if is_instance_valid(catwalk_geometry):
		catwalk_geometry.multimesh = next.multimesh
		catwalk_geometry.show()
		next.free()
	else:
		catwalk_geometry = next
		add_child(catwalk_geometry)

func catwalk_near(at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var distance := INF
	for route in catwalks:
		var foot: Vector2 = route.foot
		var d := at.distance_squared_to(foot)
		if d < distance and d <= float(route.reach) * float(route.reach):
			best = route
			distance = d
	return best

func catwalk_at(at: Vector2, floor_y: float, radius: float) -> Dictionary:
	for route in walkway_paths:
		if absf(CatwalkLinks.floor_at(route, at) - floor_y) <= 0.34 and (route.deck as Rect2).grow(-radius + 0.003).has_point(at):
			return route
	return {}

func connected_post(tower: Dictionary) -> Dictionary:
	var slot := int(tower.get("watch_slot", -1))
	return walkway_paths[int(walkway_posts[slot])] if walkway_posts.has(slot) else tower

func next_walkway(current: Dictionary, at: Vector2, radius: float) -> Dictionary:
	return CatwalkLinks.support(walkway_paths, current, at, radius)

func walkway_floor(path: Dictionary, at: Vector2) -> float:
	return CatwalkLinks.floor_at(path, at)

## True while `tower` (an entry of `towers`) still stands visible in the scene.
func tower_stands(tower: Dictionary) -> bool:
	if not is_instance_valid(tower.get("module")):
		return false
	if tower.has("watch_slot"):
		return towers.has(tower)
	return towers.any(func(entry: Dictionary): return entry.module == tower.get("module"))

## The gate `at` stands at: in front of its opening (or a little to the side of it) within `reach` of its face on
## either side; {} when none is.
func gate_near(at: Vector2, reach: float) -> Dictionary:
	for gate in gates:
		var offset: Vector2 = at - gate.centre
		if absf(offset.dot(gate.along)) <= float(gate.half) + 0.9 and absf(offset.dot(gate.inward)) <= float(gate.depth) + reach:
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

## Precomputed level-aware squares; ruined structures still expose their repair tab.
func rebuild_menu_zones() -> void:
	menu_zones.clear()
	var holder := get_node_or_null("InteractionPoints")
	if holder == null:
		return
	for marker in holder.get_children():
		if not marker.has_meta(&"menu"):
			continue
		var level: int = int(shown.get(structure_of(marker), [1, false])[0])
		if not at_camp_level(marker, shown_camp) or not at_structure_level(marker, level):
			continue
		var spot := relative(marker).origin
		var center := Vector2(spot.x, spot.z)
		var half := float(marker.get_meta(&"menu_half", 1.35))
		menu_zones.append({"center": center, "rect": Rect2(center - Vector2.ONE * half, Vector2.ONE * (half * 2.0)),
			"page": String(marker.get_meta(&"menu"))})

## A passive wayfinding hint outside a functional square. Never changes interaction reach.
func menu_approach_near(at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var nearest := INF
	for zone in menu_zones:
		var rect: Rect2 = zone.rect
		if rect.has_point(at):
			return {}
		if not rect.grow(1.15).has_point(at):
			continue
		var distance := at.distance_squared_to(zone.center)
		if distance < nearest:
			best = zone
			nearest = distance
	return best

## Closest functional entrance wins in an overlap. The open menu keeps its own zone while within it.
func menu_point_near(at: Vector2, prefer := "") -> String:
	var closest := INF
	var page := ""
	for zone in menu_zones:
		if not (zone.rect as Rect2).has_point(at):
			continue
		if zone.page == prefer:
			return prefer
		var distance := at.distance_squared_to(zone.center)
		if distance < closest:
			closest = distance
			page = zone.page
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
	for index in range(1, watch_models.size()):
		var sample := Node3D.new()
		var post: Node3D = watch_models[index].instantiate()
		sample.add_child(post)
		batch(sample)
		items.append(sample)
	for level in range(2, 5):
		if ResourceLoader.exists(WallCatwalk.ATLAS_PATHS[level - 2]):
			items.append(WallCatwalk.warm_item(level))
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
	var extent := Vector2.ONE * radius
	var low := Vector2i(((at - extent) / BLOCK_CELL).floor())
	var high := Vector2i(((at + extent) / BLOCK_CELL).floor())
	var radius_squared := radius * radius
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var key := Vector2i(x, z)
			if not block_cells.has(key):
				continue
			for index: int in block_cells[key]:
				if feet < box_height(index):
					var rect := box_rect(index)
					if at.clamp(rect.position, rect.end).distance_squared_to(at) < radius_squared:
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

## Only the gameplay camera sees these extra slabs; no changes to the camp's
## movement, shot or sight collision. Transforms are read from the live modules.
func camera_roof_hit(a: Vector3, b: Vector3) -> float:
	var hit := _camera_catwalk_hit(a, b)
	if hit == 0.0:
		return hit
	for module in camera_roof_models:
		if module.is_visible_in_tree():
			hit = minf(hit, _camera_roof_hit(module, CAMERA_ROOFS[module.name], a, b))
	return hit

func _camera_catwalk_hit(a: Vector3, b: Vector3) -> float:
	if camera_catwalk_solids.is_empty():
		return 1.0
	var span := a.distance_to(b)
	if span < 0.0001:
		return 1.0
	var lo := a.min(b)
	var hi := a.max(b)
	var best := 1.0
	for box in camera_catwalk_solids:
		var end := box.end
		if hi.x < box.position.x or lo.x > end.x or hi.y < box.position.y \
				or lo.y > end.y or hi.z < box.position.z or lo.z > end.z:
			continue
		if box.has_point(a):
			return 0.0
		var hit: Variant = box.intersects_segment(a, b)
		if hit is Vector3:
			best = minf(best, a.distance_to(hit) / span)
	return best

func _camera_roof_hit(module: Node3D, slabs: Array, a: Vector3, b: Vector3) -> float:
	var pivot := module.global_position
	if minf(a.x, b.x) > pivot.x + 3.2 or maxf(a.x, b.x) < pivot.x - 3.2 \
			or minf(a.z, b.z) > pivot.z + 3.2 or maxf(a.z, b.z) < pivot.z - 3.2:
		return 1.0
	var inverse := module.global_transform.affine_inverse()
	var p := inverse * a
	var q := inverse * b
	var span := p.distance_to(q)
	if span < 0.0001:
		return 1.0
	var best := 1.0
	for slab: AABB in slabs:
		var box := slab.grow(0.035)
		if box.has_point(p):
			return 0.0
		var hit: Variant = box.intersects_segment(p, q)
		if hit is Vector3:
			best = minf(best, p.distance_to(hit) / span)
	return best

## Fraction (0..1) along the 3-D segment a -> b where it first enters an obstacle box, or `none`.
func segment_hit(a: Vector3, b: Vector3, pad: float, none: float, shots := false) -> float:
	var best := WallCatwalk.slab_hit(catwalks, a, b, none) if not catwalks.is_empty() else none
	if not walkway_bridges.is_empty():
		best = minf(best, WallCatwalk.slab_hit(walkway_bridges, a, b, none))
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
	var cover_top := maxf(bounds_all[4], projectile_slats_top + pad) if shots else bounds_all[4]
	if maxf(a.y, b.y) < -0.002 or low_y > cover_top or low_x > bounds_all[2] or high_x < bounds_all[0] \
			or low_z > bounds_all[3] or high_z < bounds_all[1]:
		return best
	for index in ladder_box_start:
		var i := index * 5
		if low_x > bounds[i + 2] or high_x < bounds[i] or low_z > bounds[i + 3] or high_z < bounds[i + 1]:
			continue
		if shots and projectile_slats.has(index):
			var entry: Array = projectile_slats[index]
			if low_y <= float(entry[1]) + pad:
				best = minf(best, slat_hit(entry, a, b, pad, none))
				if best == 0.0:
					return best
			continue
		if low_y > bounds[i + 4]:
			continue
		var rect := box_rect(index).grow(pad)
		var box := AABB(Vector3(rect.position.x, 0.0, rect.position.y), Vector3(rect.size.x, box_height(index), rect.size.y))
		if box.has_point(a):
			return 0.0
		var hit: Variant = box.intersects_segment(a, b)
		if hit is Vector3:
			best = minf(best, a.distance_to(hit) / length)
	return best

static func slat_hit(entry: Array, a: Vector3, b: Vector3, pad: float, none: float) -> float:
	var inverse: Transform3D = entry[0]
	var p := inverse * a
	var q := inverse * b
	var distance := p.distance_to(q)
	var padding: Vector3 = entry[2] * pad
	var best := none
	for box: AABB in PRIMITIVE_FENCE_SHOT_SOLIDS:
		var volume := AABB(box.position - padding, box.size + padding * 2.0)
		if volume.has_point(p):
			return 0.0
		var hit: Variant = volume.intersects_segment(p, q)
		if hit is Vector3:
			best = minf(best, p.distance_to(hit) / distance)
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
