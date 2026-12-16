## The screen between the start menu and the run: the logo, what is being loaded with its share, and advice.
## Everything a run needs is downloaded (web), loaded and drawn once behind it (Game.request_start), then it fades
## into the first day. On the web the page's own loader (tools/web_shell.html) looks the same and stands in for it.
class_name LoadingScreen
extends CanvasLayer

const Style = preload("res://scripts/interface_style.gd")
const FADE := 0.35
const HINTS := [
	"Бег тратит выносливость. Выдохшись, герой еле идёт, пока не отдышится.",
	"Ограждение чинят на месте: подойди к пролому и нажми на починку.",
	"Пока лагерь разрушен, павшие бойцы не возвращаются.",
	"Днём улучшай постройки и нанимай людей. Ночью будет не до того.",
	"Рядом с медпунктом здоровье восстанавливается само.",
	"Золотые зомби крепче обычных, зато платят куда больше.",
	"Винтовка M14 пробивает нескольких зомби, если они идут друг за другом.",
]

var screen := Control.new()
var view: TextureRect     # the camp behind it all: the picture of the start menu, held only while this is up
var bar: ProgressBar
var percent: Label
var message: Label
var hint: Label
var fading := 0.0
var shown := 0.0          # the bar moves towards the real share instead of jumping

func _ready() -> void:
	layer = 50                       # over the HUD (10) and the menu
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(screen)
	var bg := ColorRect.new()
	bg.color = Style.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(bg)
	view = Style.graphic(screen, null, Color(1, 1, 1, 0.3))
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := Style.column(screen, 12)
	stack.set_anchors_preset(Control.PRESET_CENTER)
	stack.grow_vertical = Control.GROW_DIRECTION_BOTH
	stack.offset_left = -260
	stack.offset_right = 260
	stack.offset_top = 0
	stack.offset_bottom = 0
	Style.graphic(stack, Style.WORDMARK).custom_minimum_size.y = 92
	Style.gap(stack, 22)
	var line := Style.row(stack, 12)
	message = Style.text(line, "", 18, Style.SOFT, true, 500)
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	percent = Style.text(line, "0%", 18, Style.LIGHT, true, 700)
	bar = Style.bar(stack, Style.ORANGE, 5)
	bar.max_value = 1.0
	hint = Style.paragraph(screen, "", 16, Style.SOFT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_left = -320
	hint.offset_right = 320
	hint.offset_top = -90
	hint.offset_bottom = -38
	hide()

func open() -> void:
	fading = 0.0
	shown = 0.0
	bar.value = 0.0
	percent.text = "0%"
	screen.modulate.a = 1.0
	view.texture = load("res://assets/ui/menu_background.jpg")
	hint.text = str(HINTS.pick_random())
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
	percent.text = "%d%%" % int(round(bar.value * 100.0))
	if fading > 0.0:
		fading -= delta
		screen.modulate.a = clampf(fading / FADE, 0.0, 1.0)
		if fading <= 0.0:
			fading = 0.0
			view.texture = null
			hide()
