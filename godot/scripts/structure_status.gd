## Health of a camp structure (or one fence segment) in the world: the shared StatusBar quad plus a
## billboarded number label ("Ограждение\n280 / 300"). Values are set only when CampState changes, so a
## shown status costs one quad and one label draw and nothing per frame. The bar shader is the characters'
## own (StatusBar), warmed up with the rest of the camp.
class_name StructureStatus
extends Node3D

const Style = preload("res://scripts/interface_style.gd")

var bar: StatusBar
var label: Label3D
var caption := ""
var shown_text := ""
const LABEL_PIXEL_SIZE := 0.0031
const LABEL_MAX_VISIBLE_WIDTH := 174.0
const LABEL_VISIBILITY_MARGIN := 9.0
var label_size_allowed := true
var label_extent := Vector2.ZERO
var extent_hp := -1

func setup(width: float) -> void:
	bar = StatusBar.attach(self, 0.0, width)
	bar.visible = true
	bar.visibility_range_begin = 2.4
	bar.visibility_range_end = 34.0
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font = Style.display(600)
	label.font_size = 56
	label.pixel_size = LABEL_PIXEL_SIZE
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.modulate = Style.LIGHT
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = Vector3(0.0, 0.48, 0.0)
	label.visibility_range_begin = 2.4
	label.visibility_range_end = 34.0
	add_child(label)

## `title` empty for a fence segment (numbers only, it sits on the segment itself).
func set_values(hp: float, max_hp: float, title := "") -> void:
	var numbers := "Разрушен" if hp <= 0.0 else "%d / %d" % [ceili(hp), int(max_hp)]
	var text := numbers if title == "" else title + "\n" + numbers
	var full := ceili(max_hp)
	if extent_hp != full or title != caption:
		# Keep bounds conservative and stable as HP ticks. Shape these measurements
		# only when the structure is upgraded or retitled, not on incoming hits.
		extent_hp = full
		var digit_width := 0.0
		for digit in "0123456789":
			digit_width = maxf(digit_width, label.font.get_string_size(digit, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x)
		var separator_width := label.font.get_string_size(" / ", HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
		var widest := float(str(full).length() * 2) * digit_width + separator_width
		for line in ["Разрушен", title]:
			widest = maxf(widest, label.font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x)
		var border := 2.0 * label.outline_size
		var lines := 1 if title.is_empty() else 2
		label_extent = Vector2(widest + border, label.font.get_height(label.font_size) * lines + border)
	if text == shown_text and title == caption:
		return
	caption = title
	shown_text = text
	label.text = text
	bar.show_values(clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0), 0.0)

# Project a billboard using the camera's own axes so labels never span the HUD.
static func world_plate_bounds(camera: Camera3D, at: Vector3, dimension: Vector2) -> Rect2:
	var axes := camera.get_camera_transform().basis
	var center := camera.unproject_position(at)
	var ux := camera.unproject_position(at + axes.x.normalized() * dimension.x * 0.5)
	var uy := camera.unproject_position(at + axes.y.normalized() * dimension.y * 0.5)
	var half := Vector2(absf(ux.x - center.x), absf(uy.y - center.y))
	return Rect2(center - half, half * 2.0)

static func world_plate_fits(camera: Camera3D, at: Vector3, dimension: Vector2, keepout: Array[Rect2], max_width := INF) -> bool:
	if camera.is_position_behind(at):
		return false
	return fits_screen(world_plate_bounds(camera, at, dimension), keepout, max_width)

static func fits_screen(bounds: Rect2, keepout: Array[Rect2], max_width: float) -> bool:
	if bounds.size.x > max_width:
		return false
	for rect in keepout:
		if rect.intersects(bounds):
			return false
	return true

func fit_view(camera: Camera3D, keepout: Array[Rect2], clear: bool) -> void:
	var at := label.global_position
	var distance_sq := camera.global_position.distance_squared_to(at)
	if not clear or distance_sq < 2.4 * 2.4 or distance_sq > 34.0 * 34.0 or camera.is_position_behind(at):
		label.hide()
		bar.hide()
		return
	var max_width := minf(LABEL_MAX_VISIBLE_WIDTH, camera.get_viewport().get_visible_rect().size.x * 0.23)
	var bounds := world_plate_bounds(camera, at, label_extent * LABEL_PIXEL_SIZE)
	# Hiding a very close label avoids rebuilding the glyph mesh whenever the camera moves.
	# The smaller independent health bar still shows if it doesn't cover the HUD.
	var threshold := max_width if label_size_allowed else max_width - LABEL_VISIBILITY_MARGIN
	label_size_allowed = bounds.size.x <= threshold
	label.visible = label_size_allowed and fits_screen(bounds, keepout, max_width)
	var width := bar.scale.x
	bar.visible = world_plate_fits(camera, bar.global_position, Vector2(width, width * 0.17), keepout, max_width)

func set_shown(value: bool) -> void:
	if visible != value:
		visible = value
