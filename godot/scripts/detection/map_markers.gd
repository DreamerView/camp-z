## Pooled 2D instances: one draw for dots, one for memory/attack rings, one for target threats.
## Ordinary canvas textures/materials; no new shaders or nodes per marker.
extends Node2D
const RED := Color("#e64435")
const ORANGE := Color("#ffa01c")
const CAPACITY := 384
static var quad: QuadMesh
static var disc: ImageTexture
static var ring: ImageTexture
static var thin_ring: ImageTexture
var dots: MultiMeshInstance2D
var outlines: MultiMeshInstance2D
var targets: MultiMeshInstance2D

static func shape(stroke: float) -> ImageTexture:
	var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var radius := Vector2(x - 15.5, y - 15.5).length()
			var alpha := clampf(15.5 - radius, 0.0, 1.0)
			if stroke > 0.0:
				alpha *= clampf(radius - (15.5 - stroke), 0.0, 1.0)
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	return ImageTexture.create_from_image(image)

func _init() -> void:
	if quad == null:
		quad = QuadMesh.new()
		quad.size = Vector2.ONE
		disc = shape(0)
		ring = shape(6)
		thin_ring = shape(3)
	dots = batch(disc)
	outlines = batch(ring)
	targets = batch(thin_ring)

func batch(image: Texture2D) -> MultiMeshInstance2D:
	var layer := MultiMeshInstance2D.new()
	layer.texture = image
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	layer.multimesh = MultiMesh.new()
	layer.multimesh.transform_format = MultiMesh.TRANSFORM_2D
	layer.multimesh.use_colors = true
	layer.multimesh.mesh = quad
	layer.multimesh.instance_count = CAPACITY
	layer.multimesh.visible_instance_count = 0
	add_child(layer)
	return layer

func _ready() -> void:
	warm_up()

## Compile the standard 2D instancing variant before the menu releases the run.
func warm_up() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(8, 8)
	view.disable_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var item := MultiMeshInstance2D.new()
	item.texture = disc
	item.multimesh = MultiMesh.new()
	item.multimesh.transform_format = MultiMesh.TRANSFORM_2D
	item.multimesh.use_colors = true
	item.multimesh.mesh = quad
	item.multimesh.instance_count = 1
	item.multimesh.set_instance_transform_2d(0, Transform2D(Vector2(8, 0), Vector2(0, 8), Vector2(4, 4)))
	item.multimesh.set_instance_color(0, Color.WHITE)
	view.add_child(item)
	add_child(view)
	for i in 3:
		await get_tree().process_frame
	view.queue_free()

func put(layer: MultiMeshInstance2D, index: int, at: Vector2, diameter: float, tint: Color) -> void:
	if index >= CAPACITY:
		return
	layer.multimesh.set_instance_transform_2d(index, Transform2D(Vector2(diameter, 0), Vector2(0, diameter), at))
	layer.multimesh.set_instance_color(index, tint)

func update_from(view: Control, detection) -> void:
	var radius := clampf(view.size.x / 100.0, 1.7, 3.0)
	var pulse: float = 0.65 + 0.35 * sin(detection.now * TAU * 1.4)
	var dot_count := 0
	var ring_count := 0
	var target_count := 0
	for id in detection.known:
		var m = detection.known[id]
		var at: Vector2 = view.project(m.at).clamp(Vector2.ONE * 2, view.size - Vector2.ONE * 2)
		var tint: Color = ORANGE if m.wounded else RED
		tint.a = detection.alpha(m)
		if m.state == "noise":
			tint = Color(ORANGE, tint.a * 0.65)
			put(dots, dot_count, at, radius * 4.0, Color(tint, tint.a * 0.12))
			dot_count += 1
			view.draw_string(ThemeDB.fallback_font, at + Vector2(-2.5, 3), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, tint)
		elif m.state == "lost":
			put(outlines, ring_count, at, (radius + 0.5) * 2, tint)
			ring_count += 1
		else:
			if m.attacking:
				tint.a *= pulse
				put(outlines, ring_count, at, (radius + 1.5 + pulse) * 2, Color(tint, tint.a * 0.5))
				ring_count += 1
			put(dots, dot_count, at, radius * 2, tint)
			dot_count += 1
	for id in detection.threats:
		var at: Vector2 = view.project(detection.threats[id].at)
		put(targets, target_count, at, (6.0 + pulse * 2.0) * 2, Color(RED, 0.45 + pulse * 0.45))
		target_count += 1
	dots.multimesh.visible_instance_count = mini(dot_count, CAPACITY)
	outlines.multimesh.visible_instance_count = mini(ring_count, CAPACITY)
	targets.multimesh.visible_instance_count = mini(target_count, CAPACITY)
