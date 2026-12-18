## What the player sees of the night system: the banner when night falls (icon, colour, title, short line,
## the wave and the reward), small marks under the clock while the night is on, the boss's health across the
## top, and the developer overlay (F9, debug builds only). Reads a NightContext; decides nothing.
class_name NightPresentation
extends Control

const Style = preload("res://scripts/interface_style.gd")
const Rules = preload("res://scripts/rules.gd")
const BANNER_TIME := 4.2

var hud
var catalog: NightCatalog
var banner: PanelContainer
var banner_icons: HBoxContainer
var banner_title: Label
var banner_subtitle: Label
var banner_wave: Label
var banner_reward: Label
var banner_foot: Control
var banner_time := 0.0
var banner_tween: Tween
var chips: HBoxContainer
var siege_hint: Label
var boss_panel: Control
var boss_title: Label
var boss_status: Label
var boss_bar: ProgressBar
var debug_label: Label
var compact := false                 # touch layout: smaller banner, chips where the night pill was

func _init(owner_hud, source: NightCatalog = null) -> void:
	hud = owner_hud
	catalog = source if source != null else NightCatalog.get_shared()
	name = "NightPresentation"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	make_banner()
	chips = Style.row(self, 16)
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.set_anchors_preset(Control.PRESET_CENTER_TOP)
	siege_hint = Style.text(self, "", 16, Style.ORANGE, true, 700)
	siege_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	siege_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	Style.outlined(siege_hint, 6)
	siege_hint.hide()
	make_boss_bar()
	debug_label = Label.new()
	debug_label.add_theme_font_size_override("font_size", 11)
	debug_label.add_theme_color_override("font_color", Color("#c8f0a0"))
	debug_label.add_theme_color_override("font_outline_color", Color.BLACK)
	debug_label.add_theme_constant_override("outline_size", 4)
	debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(debug_label)
	debug_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	debug_label.position = Vector2(14, -260)
	debug_label.hide()
	layout(false)

func make_banner() -> void:
	banner = Style.box(self, Style.band(10))
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	var stack := Style.column(banner, 2)
	banner_icons = Style.row(stack, 10)
	banner_icons.alignment = BoxContainer.ALIGNMENT_CENTER
	banner_title = Style.text(stack, "", 46, Style.LIGHT, true, 700)
	banner_subtitle = Style.text(stack, "", 18, Style.LIGHT)
	var foot := Style.row(stack, 18)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	banner_foot = foot
	banner_wave = Style.text(foot, "", 18, Style.SOFT, true, 500)
	banner_reward = Style.text(foot, "", 18, Style.ORANGE, true, 600)
	for line in [banner_title, banner_subtitle]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner.hide()

## The boss: the name and the rest of his health over one bar, where the compass is.
func make_boss_bar() -> void:
	boss_panel = Style.column(self, 5)
	boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	var line := Style.row(boss_panel, 10)
	Style.glyph(line, "skull", 22, Style.SALMON)
	boss_title = Style.text(line, "", 23, Style.LIGHT, true, 700)
	boss_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boss_status = Style.text(line, "", 17, Style.LIGHT, true, 600)
	for item in [boss_title, boss_status]:
		Style.outlined(item, 6)
	boss_bar = Style.bar(boss_panel, Style.BLOOD, 9, Color(Style.BG, 0.65))
	boss_panel.hide()

## The banner takes the place of the day's signal; the marks of the night and the boss hang under the clock.
func layout(touch: bool) -> void:
	compact = touch
	banner_title.add_theme_font_size_override("font_size", 30 if touch else 46)
	for line in [banner_subtitle, banner_wave, banner_reward]:
		line.add_theme_font_size_override("font_size", 14 if touch else 18)
	var reach := 300.0 if touch else 460.0
	hud.set_offsets(banner, Vector4(-reach, 145 if touch else 156, reach, 145 if touch else 156))
	hud.set_offsets(chips, Vector4(-200, 144, 200, 164) if touch else Vector4(-260, 146, 260, 170))
	siege_hint.add_theme_font_size_override("font_size", 13 if touch else 16)
	hud.set_offsets(siege_hint, Vector4(-190, 166, 190, 186) if touch else Vector4(-250, 172, 250, 194))
	var half := 150.0 if touch else 230.0
	# Keep the navigation strip visible while a boss is alive.
	hud.set_offsets(boss_panel, Vector4(-half, 188, half, 228) if touch else Vector4(-half, 196, half, 238))

## Night falls: the banner pops in with the kinds' icons and colour, the chips appear.
func show_night(context: NightContext, wave: String) -> void:
	var defs := definitions(context)
	var main: NightDefinition = defs[0] if not defs.is_empty() else null
	var tint: Color = main.color if main != null else Style.ORANGE
	for child in banner_icons.get_children():
		child.queue_free()
	var titles := PackedStringArray()
	var lines := PackedStringArray()
	for d in defs:
		banner_icons.add_child(icon(d, 30 if compact else 44))
		titles.append(d.title)
		lines.append(d.subtitle)
	var plain := defs.size() == 1 and defs[0].id == catalog.first_night
	banner_title.text = "НОЧЬ %d" % context.night if plain or defs.is_empty() else " + ".join(titles)
	banner_title.add_theme_color_override("font_color", Style.LIGHT if plain else tint.lightened(0.25))
	banner_subtitle.text = " ".join(lines) if not plain else ""
	banner_subtitle.visible = not plain
	banner_wave.text = ("Ночь %d. " % context.night if not plain else "") + wave
	banner_reward.text = ("Награда ×%.1f" % context.reward).replace(".", ",") if context.reward > 1.01 else ""
	banner_reward.visible = context.reward > 1.01
	if context.night == 10 and not hud.game.tactical_siege.is_empty():
		banner_title.text = "ОСАДА С ДВУХ СТОРОН"
		banner_subtitle.text = siege_directions(hud.game)
		banner_subtitle.show()
		banner_wave.text = "Ночь 10 · Защищай обе стороны"
	banner.show()
	banner.modulate.a = 0.0
	if banner_tween != null:
		banner_tween.kill()
	banner_tween = create_tween().set_ignore_time_scale(true)
	banner_tween.tween_property(banner, "modulate:a", 1.0, 0.35)
	banner_time = BANNER_TIME
	show_chips(defs if not plain else [])

func show_chips(defs: Array) -> void:
	for child in chips.get_children():
		child.queue_free()
	for d in defs:
		var mark := Style.row(chips, 6)
		mark.add_child(icon(d, 16 if compact else 20))
		Style.outlined(Style.text(mark, d.short, 14 if compact else 16, d.color.lightened(0.35), true, 600), 6)

func icon(d: NightDefinition, side: int) -> TextureRect:
	var glyph := Style.graphic(null, Style.Icons.texture(d.icon), d.color.lightened(0.25))
	glyph.custom_minimum_size = Vector2(side, side)
	glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return glyph

func definitions(context: NightContext) -> Array[NightDefinition]:
	var out: Array[NightDefinition] = []
	for id in context.ids:
		var d := catalog.find(id)
		if d != null:
			out.append(d)
	return out

## Dawn, death, a new run: everything goes at once.
func clear() -> void:
	banner_time = 0.0
	banner.hide()
	boss_panel.hide()
	siege_hint.hide()
	for child in chips.get_children():
		child.queue_free()

## Called with the HUD's refresh (10 times a second): the boss bar and the developer overlay.
func siege_directions(game) -> String:
	var sides := ["восток", "запад", "юг", "север"]
	var side: int = game.tactical_siege[0]
	var charge: String = sides[side] + (" (пролом)" if not game.camp.fence_segment_standing(game.tactical_siege[1]) else "")
	var horde: String = sides[side ^ 1] + (" (пролом)" if not game.camp.fence_segment_standing(game.tactical_siege[2]) else "")
	return "Камикадзе: %s  ·  Орда: %s" % [charge, horde]

func refresh(game) -> void:
	var is_siege: bool = game.active and game.phase == "night" and game.night == 10 and not game.tactical_siege.is_empty()
	siege_hint.visible = is_siege and banner_time <= 0.0 and not hud.portrait and not game.camp_menu_open and not game.paused
	if siege_hint.visible:
		var text := ("План: " if game.siege_countdown() <= 0.0 else "") + siege_directions(game)
		if game.siege_countdown() > 0.0:
			text += "  ·  старт через %d с" % ceili(game.siege_countdown())
		if siege_hint.text != text:
			siege_hint.text = text
	var boss = null
	for e in game.enemies:
		if Rules.ENEMIES[e.kind].get("boss", false) and (boss == null or e.max_hp > boss.max_hp):
			boss = e
	var journal_open: bool = game.active and not game.paused and game.camp_menu_open
	boss_panel.visible = boss != null and not journal_open
	boss_panel.modulate.a = 0.0 if banner_time > 0.0 else 1.0
	if boss != null:
		var title := str(Rules.ENEMIES[boss.kind].get("title", "Босс"))
		var hp_text := "%d / %d" % [ceili(boss.hp + boss.armor), int(boss.max_hp + boss.max_armor)]
		var hp: float = (boss.hp + boss.armor) / maxf(1.0, boss.max_hp + boss.max_armor) * 100.0
		if journal_open:
			hud.camp_menu.show_boss(title, hp_text, hp)
		else:
			boss_title.text = title
			boss_status.text = hp_text
			boss_bar.value = hp
	elif journal_open:
		hud.camp_menu.show_boss("", "", 0.0)
	if debug_label.visible:
		debug_label.text = debug_text(game)

func toggle_debug() -> void:
	debug_label.visible = OS.is_debug_build() and not debug_label.visible

func debug_text(game) -> String:
	var manager: NightManager = game.nights
	var lines := PackedStringArray(["NIGHT DEV  (F6 вид, F7 комбо, F8 ночь+1, F10 сброс)"])
	lines.append("run seed %d · forced %s" % [manager.run_seed, ",".join(manager.forced) if not manager.forced.is_empty() else "-"])
	if manager.context != null:
		var c := manager.context
		lines.append("ночь %d · %s · seed %d" % [c.night, " + ".join(c.ids), c.seed_value])
		lines.append("награда ×%.2f · сложность %.1f" % [c.reward, c.difficulty])
		for key in ["spawn_count", "spawn_interval", "enemy_speed", "enemy_hp", "attack_rate", "hero_focus", "camp_focus", "dog_share", "golden_share", "mutants"]:
			lines.append("  %s %s" % [key, str(snappedf(float(c.values[key]), 0.01))])
	else:
		lines.append("день · история %d ночей" % manager.history.size())
	lines.append("врагов %d / %d · в волне %d" % [game.enemies.size(), Rules.MAX_ENEMIES, game.remaining])
	lines.append("FPS %d" % Engine.get_frames_per_second())
	return "\n".join(lines)

func _process(delta: float) -> void:
	if banner_time <= 0.0:
		return
	banner_time = maxf(0.0, banner_time - delta / hud.game.frame_time_scale)
	if banner_time == 0.0:
		if banner_tween != null:
			banner_tween.kill()
		banner_tween = create_tween().set_ignore_time_scale(true)
		banner_tween.tween_property(banner, "modulate:a", 0.0, 0.35)
		banner_tween.tween_callback(banner.hide)
