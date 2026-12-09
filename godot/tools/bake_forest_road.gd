extends SceneTree
## Regenerate the forest's road mask (assets/textures/forest_tracks.png) after editing ForestLayout: the forest road
## from town to the camp and the camp's trodden yard. Red: earth, green: ruts (like settlement_tracks.png for the
## town). Runs only as a development tool.
## godot --headless --path . -s tools/bake_forest_road.gd

const Forest = preload("res://scripts/forest_layout.gd")
const Rules = preload("res://scripts/rules.gd")
const FILE := "res://assets/textures/forest_tracks.png"

var size := Vector2i((Forest.MASK.size * Forest.MASK_DENSITY).round())
var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)

func _initialize() -> void:
	for segment: Array in Forest.road_segments():
		paint_road(segment[0], segment[1], segment[2])
	paint_yard(Rules.CAMP_AT, Forest.YARD)
	var error := image.save_png(FILE)
	if error == OK:
		print("PASS forest tracks %dx%d: %s" % [size.x, size.y, FILE])
	quit(error)

func to_world(x: int, y: int) -> Vector2:
	return Forest.MASK.position + (Vector2(x, y) + Vector2.ONE * 0.5) / Forest.MASK_DENSITY

func pixel_bounds(low: Vector2, high: Vector2) -> Rect2i:
	var first := Vector2i(((low - Forest.MASK.position) * Forest.MASK_DENSITY).floor()).max(Vector2i.ZERO)
	var last := Vector2i(((high - Forest.MASK.position) * Forest.MASK_DENSITY).ceil()).min(size)
	return Rect2i(first, last - first)

func paint_road(a: Vector2, b: Vector2, width: float) -> void:
	var margin := Vector2.ONE * (width + 0.60)
	var bounds := pixel_bounds(a.min(b) - margin, a.max(b) + margin)
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var at := to_world(x, y)
			var distance := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))
			var dirt := 1.0 - smoothstep(width - 0.35, width + 0.35, distance)
			if dirt <= 0.0:
				continue
			var ruts := (1.0 - smoothstep(0.16, 0.42, absf(distance - width * 0.42))) * dirt
			var old := image.get_pixel(x, y)
			image.set_pixel(x, y, Color(maxf(old.r, dirt), maxf(old.g, ruts), 0.0))

func paint_yard(at: Vector2, radii: Vector2) -> void:
	var bounds := pixel_bounds(at - radii * 1.13, at + radii * 1.13)
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var offset := (to_world(x, y) - at) / radii
			var dirt := 1.0 - smoothstep(0.88, 1.12, offset.length())
			if dirt > 0.0:
				var old := image.get_pixel(x, y)
				image.set_pixel(x, y, Color(maxf(old.r, dirt), old.g * (1.0 - dirt * 0.82), 0.0))
