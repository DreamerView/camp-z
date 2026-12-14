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

func setup(width: float) -> void:
	bar = StatusBar.attach(self, 0.0, width)
	bar.visible = true
	bar.visibility_range_end = 34.0
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font = Style.INTERFACE_FONT
	label.font_size = 56
	label.pixel_size = 0.0038
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.modulate = Style.LIGHT
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = Vector3(0.0, 0.48, 0.0)
	label.visibility_range_end = 34.0
	add_child(label)

## `title` empty for a fence segment (numbers only, it sits on the segment itself).
func set_values(hp: float, max_hp: float, title := "") -> void:
	var numbers := "Разрушен" if hp <= 0.0 else "%d / %d" % [ceili(hp), int(max_hp)]
	var text := numbers if title == "" else title + "\n" + numbers
	if text == shown_text and title == caption:
		return
	caption = title
	shown_text = text
	label.text = text
	bar.show_values(clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0), 0.0)

func set_shown(value: bool) -> void:
	if visible != value:
		visible = value
