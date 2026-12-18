## A world-space status card. Its UI texture redraws only when the values change.
extends Sprite3D

const Style = preload("res://scripts/interface_style.gd")
const Rules = preload("res://scripts/rules.gd")
const CARD_SIZE := Vector2i(300, 104)

var view := SubViewport.new()
var health_label: Label
var squad_label: Label
var health_bar: ProgressBar

func _ready() -> void:
	view.size = CARD_SIZE
	view.transparent_bg = true
	view.disable_3d = true
	view.gui_disable_input = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	texture = view.get_texture()
	pixel_size = 0.0075
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Keep the 2.25 m-wide world card out of the reticle at the campfire.
	visibility_range_begin = 4.5
	visibility_range_end = 18.0

	var card := Style.box(null, Style.flat(Color(Style.BG, 0.86), 18, 12, 8))
	view.add_child(card)
	card.size = Vector2(CARD_SIZE)
	var stack := Style.column(card, 7)
	var top := Style.row(stack, 10)
	Style.glyph(top, "camp", 28, Style.LIGHT)
	Style.text(top, "Лагерь", 26, Style.LIGHT, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	health_label = Style.text(top, "", 26, Style.LIGHT, true, 700)
	health_bar = Style.bar(stack, Style.LIGHT, 8)
	var squad := Style.row(stack, 10)
	Style.glyph(squad, "squad", 22, Style.SOFT)
	Style.text(squad, "Отряд", 21, Style.SOFT, true, 500).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	squad_label = Style.text(squad, "", 21, Style.SOFT, true)
	set_values(380.0, 380.0, 1)

func warm_up_sprite() -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = pixel_size
	sprite.billboard = billboard
	return sprite

func set_values(hp: float, max_hp: float, squad_count: int, squad_limit := Rules.SQUAD_MAX) -> void:
	var hp_text := "Разрушен" if hp <= 0 else "%d / %d" % [ceili(hp), int(max_hp)]
	var count_text := "%d / %d" % [squad_count, squad_limit]
	var fill := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0) * 100.0
	if health_label.text == hp_text and squad_label.text == count_text and is_equal_approx(health_bar.value, fill):
		return
	health_label.text = hp_text
	health_bar.value = fill
	health_label.add_theme_color_override("font_color", Style.SALMON if fill < 35.0 else Style.LIGHT)
	Style.tint_bar(health_bar, Style.BLOOD if fill < 35.0 else Style.LIGHT)
	squad_label.text = count_text
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
