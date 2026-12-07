extends Control
## Both views use the same reference coordinates and live ability data.

const Data = preload("res://scripts/ability_config.gd")
const Style = preload("res://scripts/interface_style.gd")
const Icons = preload("res://scripts/ui_icons.gd")
const COMPACT_SIZE := Vector2(445, 65)
const EXPANDED_SIZE := Vector2(450, 282)
const COMPACT_TITLE := Rect2(0, 0, 283, 65)
const COMPACT_ACTION := Rect2(283, 0, 162, 65)
const CLOSE_AREA := Rect2(391, 12, 45, 44)
const TRACK := Rect2(21, 107, 407, 15)
const INK := Color("#efebe5")
const PAPER := Color("#d6cfc4")
const MUTED := Color("#99938a")
const AMBER := Color("#f8bf30")
const FONT = Style.INTERFACE_FONT

var expanded := false
var _id := ""
var _level := 1
var _title := ""
var _progress_text := ""
var _progress := 0.0
var _effects: Array[PackedStringArray] = []
var _status_text := "Готово"
var _ring := 0.0
var _key := Vector2i(-1, -1)
var _status_key := Vector2i(-1, -1)
var _bold := FontVariation.new()
var _box := _plate(Color("#131314f5"), Color("#555558"), 22, 2)
var _capsule := _plate(Color("#141313f7"), Color("#887352"), 22, 2)
var _chip := _plate(Color("#242322"), Color("#383633"), 17, 1)
var _close := _plate(Color("#201e1c"), Color("#665540"), 13, 2)
var _track := _plate(Color("#242526"), Color("#3c3d3f"), 8, 2)
var _bar := _plate(Color("#e8a82e"), Color.TRANSPARENT, 8)
var _badge := _plate(Color("#2a2014"), Color("#f1b322"), 9, 1)
var _next := _plate(Color("#222222"), Color("#3a3938"), 9, 1)
var _detail_glow := _warm_path(Rect2(11, 5, 363, 58), 20.0)
var _compact_glow := _warm_path(Rect2(7, 6, 224, 53), 18.0)

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	Style.apply_bold(_bold)
	_bold.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 650 }
	for frame in [_box, _capsule]:
		frame.shadow_color = Color("#08070a51")
		frame.shadow_size = 11
		frame.shadow_offset = Vector2(0, 4)
	size = COMPACT_SIZE

func set_expanded(value: bool) -> void:
	if expanded != value:
		expanded = value
		size = EXPANDED_SIZE if value else COMPACT_SIZE
		queue_redraw()

func display(id: String, level: int, xp: int, seconds: int, running: bool) -> void:
	var key := Vector2i(level, xp)
	var status_key := Vector2i(seconds, int(running))
	var changed := id != _id or key != _key
	var clock_changed := status_key != _status_key
	if changed:
		var rank_changed := id != _id or level != _level
		_id = id
		_level = level
		_key = key
		_title = "Строительство" if id == "engineer" else Data.TITLES[id]
		var maxed := level == Data.XP.size()
		var goal: int = Data.XP[-1] if maxed else Data.XP[level]
		var earned: int = Data.XP[level - 1]
		_progress = 1.0 if maxed else clampf(float(xp - earned) / (goal - earned), 0.0, 1.0)
		_progress_text = "%d / %d XP" % [xp, goal]
		if rank_changed:
			_effects.assign([_effect_columns(id, level)])
			if not maxed:
				_effects.append(_effect_columns(id, level + 1))
	if changed or clock_changed:
		_status_key = status_key
		if id == "engineer":
			_status_text = "Пассивная"
			_ring = 0.0
		elif seconds > 0:
			_status_text = ("Действует: %d с" if running else "Откат: %d с") % seconds
			var duration: float = Data.LEVELS[id][level - 1].get("duration", 1) if running else Data.COOLDOWN[level - 1]
			_ring = clampf(seconds / duration, 0.0, 1.0) * (1.0 if running else 0.34)
		else:
			_status_text = "Готово"
			_ring = 1.0
	if changed or (clock_changed and not expanded):
		queue_redraw()

func _draw() -> void:
	if _id.is_empty():
		return
	if expanded:
		_draw_details()
	else:
		_draw_capsule()

func _draw_details() -> void:
	draw_style_box(_box, Rect2(Vector2.ZERO, EXPANDED_SIZE))
	_draw_warm(_detail_glow, 363.0, 0.76)
	_draw_skill_icon(Vector2(43, 34))
	_title_at(Vector2(75, 44), 30, 206)
	_draw_level(Rect2(286, 16, 76, 35), 24)
	draw_style_box(_close, CLOSE_AREA)
	var cross := CLOSE_AREA.get_center()
	draw_line(cross - Vector2(7, 7), cross + Vector2(7, 7), INK, 2.8, true)
	draw_line(cross + Vector2(-7, 7), cross + Vector2(7, -7), INK, 2.8, true)
	draw_string(FONT, Vector2(22, 96), "Прогресс", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, PAPER)
	draw_string(FONT, Vector2(22, 96), _progress_text, HORIZONTAL_ALIGNMENT_RIGHT, 403, 21, INK)
	draw_style_box(_track, TRACK)
	if _progress > 0.0:
		draw_style_box(_bar, Rect2(TRACK.position, Vector2(maxf(12.0, TRACK.size.x * _progress), TRACK.size.y)))
	draw_circle(Vector2(clampf(TRACK.position.x + TRACK.size.x * _progress, 27.0, 420.0), 114.5), 7.0, Color("#e8ae3e"), true, -1.0, true)
	draw_string(_bold, Vector2(22, 161), "Эффекты", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, MUTED)
	draw_line(Vector2(20, 169), Vector2(428, 169), Color("#2323259a"), 1.0)
	_draw_effect(_effects[0], _level, 178.0, true)
	draw_line(Vector2(20, 221), Vector2(428, 221), Color("#333335"), 1.5)
	if _effects.size() > 1:
		_draw_effect(_effects[1], _level + 1, 231.0, false)
	else:
		draw_string(FONT, Vector2(22, 253), "Максимальный уровень", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, MUTED)

func _draw_capsule() -> void:
	draw_style_box(_capsule, Rect2(Vector2.ZERO, COMPACT_SIZE))
	_draw_warm(_compact_glow, 224.0, 0.28)
	_draw_skill_icon(Vector2(38, 32))
	_title_at(Vector2(69, 43), 28, 136)
	_draw_level(Rect2(212, 15, 61, 34), 21)
	if _id == "engineer":
		draw_string(FONT, Vector2(326, 40), _status_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, PAPER)
	else:
		var centre := Vector2(305, 32)
		draw_arc(centre, 15.0, 0.0, TAU, 40, Color("#35291a"), 4.0, true)
		draw_arc(centre, 15.0, -PI / 2.0, TAU * _ring - PI / 2.0, 30, AMBER, 3.6, true)
		draw_string(FONT, Vector2(330, 40), _status_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fit(FONT, _status_text, 20, 105), PAPER)

func _title_at(at: Vector2, preferred: int, width: int) -> void:
	var font_size := _fit(_bold, _title, preferred, width)
	draw_string(_bold, at, _title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK)

func _draw_level(box: Rect2, font_size: int) -> void:
	draw_style_box(_chip, box)
	var text_baseline := box.get_center().y + font_size * 0.34
	draw_string(FONT, Vector2(box.position.x, text_baseline), "Ур. %d" % _level, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, PAPER)

func _draw_skill_icon(at: Vector2) -> void:
	var kind: String = Data.ICONS[_id]
	if kind != "aim":
		Icons.draw(self, kind, at, 14.0, INK)
		return
	draw_arc(at, 13.0, 0.0, TAU, 36, INK, 2.5, true)
	for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(at + axis * 10.0, at + axis * 18.0, INK, 2.4, true)
	draw_circle(at, 2.0, INK, true, -1.0, true)

func _draw_effect(effect: PackedStringArray, level: int, y: float, current: bool) -> void:
	var badge_tint := AMBER if current else MUTED
	draw_style_box(_badge if current else _next, Rect2(20, y, 59, 32))
	draw_string(_bold, Vector2(20, y + 23), "Ур. %d" % level, HORIZONTAL_ALIGNMENT_CENTER, 59, 20, badge_tint)
	var watch := Vector2(116, y + 17)
	draw_arc(watch, 9.0, 0.0, TAU, 26, INK, 2.4, true)
	draw_line(watch - Vector2(0, 5), watch, INK, 2.0, true)
	draw_line(watch, watch + Vector2(3, 2), INK, 2.0, true)
	draw_line(watch - Vector2(2.8, 12), watch - Vector2(-2.8, 12), INK, 2.3, true)
	draw_line(watch - Vector2(0, 12), watch - Vector2(0, 9), INK, 2.0, true)
	draw_string(FONT, Vector2(136, y + 24), effect[0], HORIZONTAL_ALIGNMENT_LEFT, -1, _fit(FONT, effect[0], 20, 154), PAPER)
	var arrow := Vector2(305, y + 17)
	if _id == "engineer":
		Icons.draw(self, "build", arrow, 9.0, MUTED)
	else:
		draw_arc(arrow, 9.5, 0.14, TAU - 0.60, 26, MUTED, 2.7, true)
		draw_polyline(PackedVector2Array([arrow + Vector2(9, -12), arrow + Vector2(9, -5.5), arrow + Vector2(3, -5.5)]), MUTED, 2.5, true)
	draw_string(FONT, Vector2(325, y + 24), effect[1], HORIZONTAL_ALIGNMENT_LEFT, -1, _fit(FONT, effect[1], 20, 105), PAPER)

static func _effect_columns(id: String, level: int) -> PackedStringArray:
	var spec: Dictionary = Data.LEVELS[id][level - 1]
	var cooldown := "Откат %d с" % Data.COOLDOWN[level - 1]
	match id:
		"ranger": return PackedStringArray(["Мир %d%% · %d с" % [roundi(spec.world_speed * 100), spec.duration], cooldown])
		"doctor": return PackedStringArray(["Лечит %d%% · %d м" % [roundi(spec.heal * 100), int(spec.radius)], cooldown])
		"heavy": return PackedStringArray(["−%d%% урона · %d с" % [roundi(spec.reduction * 100), spec.duration], cooldown])
		_: return PackedStringArray(["Лагерь ×%.1f" % spec.construction, "Ремонт ×%.1f · −%d%%" % [spec.repair, roundi(spec.discount * 100)]])

static func _fit(font: Font, value: String, size_px: int, width: int) -> int:
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	return mini(size_px, floori(width * size_px / maxf(1.0, measured)))

static func _plate(color: Color, rim: Color, radius: int, border := 0) -> StyleBoxFlat:
	var plate := StyleBoxFlat.new()
	plate.bg_color = color
	plate.border_color = rim
	plate.set_border_width_all(border)
	plate.set_corner_radius_all(radius)
	plate.corner_detail = 12
	return plate

static func _warm_path(box: Rect2, radius: float) -> PackedVector2Array:
	var path := PackedVector2Array()
	var corners := [
		box.position + Vector2(radius, radius), Vector2(box.end.x - radius, box.position.y + radius),
		box.end - Vector2(radius, radius), Vector2(box.position.x + radius, box.end.y - radius),
	]
	for index in 4:
		for sample in 9:
			var angle := PI + index * PI / 2.0 + sample * PI / 16.0
			path.append(corners[index] + Vector2.from_angle(angle) * radius)
	return path

func _draw_warm(path: PackedVector2Array, width: float, rim_strength: float) -> void:
	var colors := PackedColorArray()
	var rims := PackedColorArray()
	for point in path:
		var fade := clampf(1.0 - point.x / (width * 0.75), 0.0, 1.0)
		colors.append(Color("#20201c60").lerp(Color("#392912"), fade))
		rims.append(Color(0.70, 0.52, 0.32, fade * rim_strength))
	draw_polygon(path, colors)
	var outline := path.duplicate()
	outline.append(path[0])
	rims.append(rims[0])
	draw_polyline_colors(outline, rims, 2.0, true)
