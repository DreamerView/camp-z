## The dark loading screen between the start menu and the run, the same one the web page greets the player
## with (tools/web_shell.html): ember glow, CAMP Z, the tagline, a bar and what is being loaded. The menu itself
## stays still; everything a run needs is downloaded (web), loaded and drawn once behind this screen
## (Game.request_start), then it fades into the first day.
class_name LoadingScreen
extends CanvasLayer

const TITLE := Color("#ff9b42")
const TITLE_SHADOW := Color("#3a1d0c")
const TAGLINE := Color("#c9b88f")
const LINE := Color("#7a5d3e")
const WELL := Color("#0d0905")
const FADE := 0.35
const HINTS := [
	"Бег тратит выносливость: выдохшись, герой еле плетётся, пока не отдышится.",
	"Разрушенный лагерь сам не встаёт — только ремонт у костра.",
	"Пока лагерь разрушен, павшие бойцы не возвращаются.",
	"Днём стройте стены и турели: ночью будет не до того.",
	"Встаньте у медпоста, чтобы подлечиться.",
	"Светящиеся золотые зомби крепче, но платят куда больше.",
]

var screen := Control.new()
var bar := ProgressBar.new()
var message := Label.new()
var hint := Label.new()
var fading := 0.0
var shown := 0.0          # the bar moves towards the real share instead of jumping

func _ready() -> void:
	layer = 50                       # over the HUD (10) and the menu
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(screen)
	var glow := TextureRect.new()
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	var texture := GradientTexture2D.new()
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.62)
	texture.fill_to = Vector2(1.15, 1.25)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	gradient.colors = PackedColorArray([Color("#5a3418"), Color("#2a1d12"), Color("#120d08")])
	texture.gradient = gradient
	glow.texture = texture
	screen.add_child(glow)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 355
	column.add_theme_constant_override("separation", 0)
	center.add_child(column)
	var bold := FontVariation.new()
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 1.2
	var title := label("CAMP Z", 88, TITLE, bold)
	title.add_theme_color_override("font_shadow_color", TITLE_SHADOW)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 4)
	column.add_child(title)
	var tagline := label("ЛЕСНОЙ ЛАГЕРЬ  ·  ПОСЛЕДНЯЯ НОЧЬ", 13, TAGLINE, bold)
	tagline.custom_minimum_size.y = 44
	column.add_child(tagline)
	bar.custom_minimum_size = Vector2(355, 12)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	var well := StyleBoxFlat.new()
	well.bg_color = WELL
	well.border_color = LINE
	well.set_border_width_all(2)
	well.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", well)
	var fill := StyleBoxTexture.new()
	var ember := GradientTexture2D.new()
	ember.width = 64
	ember.height = 4
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color("#d9692a"), Color("#ffb066")])
	ember.gradient = ramp
	fill.texture = ember
	bar.add_theme_stylebox_override("fill", fill)
	column.add_child(bar)
	message.custom_minimum_size.y = 48
	column.add_child(label_into(message, "", 16, TAGLINE, null))
	var version := label("Версия " + str(ProjectSettings.get_setting("application/config/version", "")), 12, LINE, bold)
	column.add_child(version)

	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_top = -64
	hint.offset_bottom = -28
	hint.offset_left = -320
	hint.offset_right = 320
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.add_child(label_into(hint, "", 14, Color(TAGLINE, 0.75), null))
	hide()

func label(text: String, size: int, color: Color, font: Font) -> Label:
	return label_into(Label.new(), text, size, color, font)

func label_into(item: Label, text: String, size: int, color: Color, font: Font) -> Label:
	item.text = text
	item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.add_theme_font_size_override("font_size", size)
	item.add_theme_color_override("font_color", color)
	if font != null:
		item.add_theme_font_override("font", font)
	return item

func open() -> void:
	fading = 0.0
	shown = 0.0
	bar.value = 0.0
	screen.modulate.a = 1.0
	hint.text = "Совет: " + str(HINTS.pick_random())
	show()

func showing() -> bool:
	return visible and fading == 0.0

## Share 0..1 and what is being loaded right now.
func report(share: float, text: String) -> void:
	shown = maxf(shown, share)
	message.text = text

## The run is set up: hold the full bar for a moment (the first frame of the day gets drawn), then fade.
func close() -> void:
	shown = 1.0
	message.text = "Запускаем игру…"
	fading = FADE + 0.15

func _process(delta: float) -> void:
	if not visible:
		return
	bar.value = move_toward(bar.value, shown, delta * 1.6) if shown < 1.0 else 1.0
	if fading > 0.0:
		fading -= delta
		screen.modulate.a = clampf(fading / FADE, 0.0, 1.0)
		if fading <= 0.0:
			fading = 0.0
			hide()
