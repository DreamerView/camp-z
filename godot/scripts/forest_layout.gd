## The forest south of town and the camp's clearing in it (ADR-0017): the forest road from the town's south street
## to the camp's entrance, the clearing kept open round the camp, and how the wood is cut into chunks.
## World (world.gd make_wild_forest), the road mask (tools/bake_settlement.gd) and the checks read it.
extends RefCounted

const Rules = preload("res://scripts/rules.gd")

## The forest road: a winding track from the end of the town's south street (32, 90) to the camp's south entrance;
## it swings round the camp's east side, since the entrance faces +z.
const ROAD_WIDTH := 1.7
const ROAD := [Vector2(32, 90), Vector2(36, 125), Vector2(25, 165), Vector2(30, 205), Vector2(47, 245),
	Vector2(61, 285), Vector2(64, 325), Vector2(53, 348), Vector2(31, 349), Vector2(30, 327)]
## Where the road mask for the forest covers (x, z) and its pixels per metre (the town has its own mask).
const MASK := Rect2(-120.0, 80.0, 240.0, 336.0)
const MASK_DENSITY := 2.0
## The camp's trodden yard (radii round CAMP_AT) and the open ground round it: no trees inside OPEN, a thinner
## wood inside the siege border so the defenders see a wave coming.
const YARD := Vector2(10.5, 9.5)
const OPEN := 14.0
## Half-size of the square round CAMP_AT kept free of brush and grass: the largest camp level's fenced ground
## (CampConfig.camp_levels territory, 25.7 m at level 3) with a margin; trees and rocks keep to OPEN and out of this
## square too (the check comes after every random draw, so the rest of the forest stays where it was).
const GROUNDS := 13.6
## The wild wood: where it grows (past the world's edge too, so the edge is never bare) and the cells it is
## scattered over. With the town (ADR-0017) each cell is its own MultiMesh per kind, culled by the camera and by
## Quality "forest_range"; without it (ADR-0019) the forest round the compact arena is scattered as one and binned
## into CULL_CELLS large cells (no forest_range there: fog and the cells' size would make far cells pop).
const EDGE := 36.0
const AREA := Rect2(-150.0, 80.0, 300.0, 350.0) if Rules.TOWN_ENABLED \
		else Rect2(Rules.ARENA.position - Vector2(EDGE, EDGE), Rules.ARENA.size + Vector2(EDGE, EDGE) * 2.0)
const CHUNK := 45.0
## Forest chunks are separate batches only on the big map with the town.
const CHUNKED := Rules.TOWN_ENABLED
## Without the town the wood round the arena is scattered as one, then cut into this many cells (columns, rows) of
## about 68 × 59 m, one MultiMesh per kind each: few enough draw calls, and the view and the sun's shadow cascades
## skip the cells behind and beside the camera (2.4.1; one batch per kind drew all 739 trees in every pass).
const CULL_CELLS := Vector2i(3, 3)
## Trees, rocks, brush and grass tried per chunk (a try on the road, in the clearing or too close to the town's
## last yards is dropped).
const TREES := 50
const ROCKS := 7
const BRUSH := 13
const GRASS := 32

static func road_segments() -> Array:
	var segments: Array = []
	for i in range(1, ROAD.size()):
		segments.append([ROAD[i - 1], ROAD[i], ROAD_WIDTH])
	return segments

## On the forest road (with margin) or in the camp's yard.
static func clear_ground(at: Vector2, margin: float, segments: Array) -> bool:
	for segment: Array in segments:
		var clearance: float = segment[2] + margin
		var closest := Geometry2D.get_closest_point_to_segment(at, segment[0], segment[1])
		if at.distance_squared_to(closest) < clearance * clearance:
			return true
	return ((at - Rules.CAMP_AT) / (YARD + Vector2.ONE * margin)).length_squared() < 1.0

## Inside the camp's fenced ground (largest level) or its margin.
static func in_grounds(at: Vector2) -> bool:
	var offset := (at - Rules.CAMP_AT).abs()
	return offset.x < GROUNDS and offset.y < GROUNDS

## Inside the siege border round the camp.
static func in_siege(at: Vector2) -> bool:
	var offset := (at - Rules.CAMP_AT).abs()
	return offset.x < Rules.WAVE_BOUNDS.x and offset.y < Rules.WAVE_BOUNDS.y
