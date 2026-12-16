## The hero's ability in full: level and experience, what it does now, what the next level gives and its state.
## C (or a tap on the hero's status) opens it over the HUD; the short state lives in the status itself.
extends PanelContainer

const Data = preload("res://scripts/ability_config.gd")
const Style = preload("res://scripts/interface_style.gd")
const WIDTH := 340.0

var expanded := false
var head: HBoxContainer            # the HUD adds its close button here
var icon: TextureRect
var title: Label
var level_label: Label
var state: Label
var progress: ProgressBar
var progress_label: Label
var now_label: Label
var next_box: Control
var next_caption: Label
var next_label: Label
var shown := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", Style.flat(Style.SURFACE, 16, 14))
	custom_minimum_size.x = WIDTH
	var stack := Style.column(self, 10)
	head = Style.row(stack, 12)
	icon = Style.glyph(head, "aim", 30, Style.ORANGE)
	var words := Style.column(head, 0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title = Style.text(words, "", 21, Style.LIGHT, true, 700)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	state = Style.text(words, "", 14, Style.SOFT)
	var rank := Style.column(stack, 5)
	var line := Style.row(rank)
	level_label = Style.text(line, "", 16, Style.LIGHT, true)
	level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress_label = Style.text(line, "", 15, Style.SOFT, true, 500)
	progress = Style.bar(rank, Style.ORANGE, 6)
	var current := Style.column(stack, 1)
	Style.text(current, "Сейчас", 13, Style.MUT)
	now_label = Style.paragraph(current, "", 15, Style.LIGHT)
	next_box = Style.column(stack, 1)
	next_caption = Style.text(next_box, "", 13, Style.MUT)
	next_label = Style.paragraph(next_box, "", 15, Style.SOFT)
	hide()

func display(id: String, level: int, xp: int, seconds: int, running: bool) -> void:
	var key := "%s:%d:%d:%d:%s" % [id, level, xp, seconds, running]
	if key == shown:
		return
	shown = key
	icon.texture = Style.Icons.texture(Data.ICONS[id])
	title.text = Data.TITLES[id]
	state.text = state_text(id, seconds, running)
	state.add_theme_color_override("font_color", Style.ORANGE if running or (seconds == 0 and id != "engineer") else Style.SOFT)
	var maxed := level == Data.XP.size()
	level_label.text = "Уровень %d из %d" % [level, Data.XP.size()]
	var earned: int = Data.XP[level - 1]
	progress.value = 100.0 if maxed else clampf(float(xp - earned) / (Data.XP[level] - earned), 0.0, 1.0) * 100.0
	progress_label.text = "Максимум" if maxed else "%d / %d опыта" % [xp, Data.XP[level]]
	now_label.text = effect(id, level)
	next_box.visible = not maxed
	if not maxed:
		next_caption.text = "На уровне %d" % (level + 1)
		next_label.text = effect(id, level + 1)

static func state_text(id: String, seconds: int, running: bool) -> String:
	if id == "engineer":
		return "Действует всегда"
	if running:
		return "Действует, %d с" % seconds
	return "Готово через %d с" % seconds if seconds > 0 else "Готово"

static func effect(id: String, level: int) -> String:
	var spec: Dictionary = Data.LEVELS[id][level - 1]
	var cooldown := "откат %d\u00a0с" % Data.COOLDOWN[level - 1]
	match id:
		"ranger": return "Мир замедлен до %d%% на %d с, %s" % [roundi(spec.world_speed * 100), spec.duration, cooldown]
		"doctor": return "Лечит %d%% здоровья в радиусе %d м, %s" % [roundi(spec.heal * 100), int(spec.radius), cooldown]
		"heavy": return "Урон ниже на %d%% на %d с, %s" % [roundi(spec.reduction * 100), spec.duration, cooldown]
		_: return ("Стройка и ремонт быстрее в %.1f раза, ремонт дешевле на %d%%" % [spec.repair, roundi(spec.discount * 100)]).replace(".", ",")
