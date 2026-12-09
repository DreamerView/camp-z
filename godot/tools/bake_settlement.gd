extends SceneTree
## Regenerate the road mask after editing ResidenceLayout. Runs only as a development tool.
## godot --headless --path . -s tools/bake_settlement.gd

const Layout = preload("res://scripts/residence_layout.gd")
const Rules = preload("res://scripts/rules.gd")
const SIZE := Vector2i(1024, 736)
const FILE := "res://assets/textures/settlement_tracks.png"

var extent := Rules.TOWN.size * 0.5 + Layout.ROAD_MARGIN
var density := Vector2(SIZE) / (extent * 2.0)
var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)

func _initialize() -> void:
	for segment: Array in Layout.roads():
		paint_road(segment[0], segment[1], segment[2])
	for yard: Array in Layout.COURTYARDS:
		paint_yard(yard[0], yard[1])
	for parking: Array in Layout.PARKED_VEHICLES.values():
		paint_yard(parking[0], parking[2])
	var error := image.save_png(FILE)
	if error == OK:
		print("PASS settlement tracks: %s" % FILE)
	quit(error)

func pixel_bounds(low: Vector2, high: Vector2) -> Rect2i:
	var first := Vector2i(((low + extent) * density).floor()).max(Vector2i.ZERO)
	var last := Vector2i(((high + extent) * density).ceil()).min(SIZE)
	return Rect2i(first, last - first)

func paint_road(a: Vector2, b: Vector2, width: float) -> void:
	var margin := Vector2.ONE * (width + 0.60)
	var bounds := pixel_bounds(a.min(b) - margin, a.max(b) + margin)
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var at := (Vector2(x, y) + Vector2.ONE * 0.5) / density - extent
			var distance := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))
			var dirt := 1.0 - smoothstep(width - 0.35, width + 0.35, distance)
			if dirt <= 0.0:
				continue
			var ruts := (1.0 - smoothstep(0.16, 0.42, absf(distance - width * 0.42))) * dirt if width >= 1.45 else 0.0
			var old := image.get_pixel(x, y)
			image.set_pixel(x, y, Color(maxf(old.r, dirt), maxf(old.g, ruts), 0.0))

func paint_yard(at: Vector2, radii: Vector2) -> void:
	var bounds := pixel_bounds(at - radii * 1.13, at + radii * 1.13)
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var offset := ((Vector2(x, y) + Vector2.ONE * 0.5) / density - extent - at) / radii
			var dirt := 1.0 - smoothstep(0.88, 1.12, offset.length())
			if dirt > 0.0:
				var old := image.get_pixel(x, y)
				image.set_pixel(x, y, Color(maxf(old.r, dirt), old.g * (1.0 - dirt * 0.82), 0.0))
