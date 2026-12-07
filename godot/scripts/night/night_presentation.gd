## What the player sees of the night system: the banner when night falls (icon, colour, title, short line,
## the wave and the reward), small chips under the clock while the night is on, the boss's health across the
## top, and the developer overlay (F9, debug builds only). Reads a NightContext; decides nothing.
class_name NightPresentation
extends Control

const Icons = preload("res://scripts/ui_icons.gd")
const Rules = preload("res://scripts/rules.gd")
const BANNER_TIME := 4.2

## One night kind's icon, drawn with lines (no textures in the web build).
class NightIcon extends Control:
	var kind := "moon"
	var tint := Color.WHITE

	func _draw() -> void:
		Icons.draw(self, kind, size * 0.5, minf(size.x, size.y) * 0.4, tint)

var hud
var catalog: NightCatalog
var banner: PanelContainer
var banner_icons: HBoxContainer
var banner_title: Label
var banner_subtitle: Label
var banner_wave: Label
var banner_reward: Label
var banner_time := 0.0
var banner_tween: Tween
var chips: HBoxContainer
var boss_panel: PanelContainer
var boss_title: Label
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
	chips = HBoxContainer.new()
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_theme_constant_override("separation", 5)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chips)
	chips.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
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
	banner = PanelContainer.new()
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner)
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(row)
	banner_icons = HBoxContainer.new()
	banner_icons.add_theme_constant_override("separation", 2)
	banner_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(banner_icons)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 2)
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lines)
	banner_title = hud.label("", 25, hud.EMBER, lines, false, true)
	banner_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_subtitle = hud.label("", 14, hud.PAPER, lines)
	banner_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_wave = hud.label("", 12, hud.KHAKI, lines)
	banner_wave.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_reward = hud.label("", 12, hud.CAMP, lines, false, true)
	banner.hide()

func make_boss_bar() -> void:
	boss_panel = PanelContainer.new()
	boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_panel.add_theme_stylebox_override("panel", hud.plate(hud.CHAR, hud.LINE, 8, 6))
	add_child(boss_panel)
	boss_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_panel.add_child(box)
	boss_title = hud.label("", 12, hud.ENEMY, box, true, true)
	boss_bar = ProgressBar.new()
	boss_bar.show_percentage = false
	boss_bar.custom_minimum_size = Vector2(0, 8)
	boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.2, 0.06, 0.05, 0.9)
	back.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = hud.HEALTH
	fill.set_corner_radius_all(3)
	boss_bar.add_theme_stylebox_override("background", back)
	boss_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(boss_bar)
	boss_panel.hide()

## Desktop: the banner where the dawn/night signal sits, chips under the clock. Touch: the same, a little
## narrower, chips where the "start night" pill is by day; the boss bar sits above the controls' row.
func layout(touch: bool) -> void:
	compact = touch
	hud.set_offsets(banner, Vector4(-215, 150, 215, 0) if touch else Vector4(-230, 129, 230, 0))
	hud.set_offsets(chips, Vector4(-200, 96, 200, 122) if touch else Vector4(-220, 92, 220, 118))
	hud.set_offsets(boss_panel, Vector4(-150, -132, 150, -96) if touch else Vector4(-170, -116, 170, -78))

## Night falls: the banner pops in with the kinds' icons and colour, the chips appear.
func show_night(context: NightContext, wave: String) -> void:
	var defs := definitions(context)
	var main: NightDefinition = defs[0] if not defs.is_empty() else null
	var tint: Color = main.color if main != null else hud.EMBER
	banner.add_theme_stylebox_override("panel", hud.plate(hud.MENU_CHAR, tint.darkened(0.25), 12, 8, 4))
	for child in banner_icons.get_children():
		child.queue_free()
	var titles := PackedStringArray()
	var lines := PackedStringArray()
	for d in defs:
		banner_icons.add_child(icon(d, 40.0 if defs.size() == 1 else 30.0))
		titles.append(d.title)
		lines.append(d.subtitle)
	var plain := defs.size() == 1 and defs[0].id == catalog.first_night
	banner_title.text = "НОЧЬ  %02d" % context.night if plain or defs.is_empty() else " + ".join(titles)
	banner_title.add_theme_color_override("font_color", tint.lightened(0.15))
	banner_subtitle.text = "  ".join(lines) if not plain else ""
	banner_subtitle.visible = not plain
	banner_wave.text = ("Ночь %02d · " % context.night if not plain else "") + wave
	banner_reward.text = "Награда ×%.1f" % context.reward if context.reward > 1.01 else ""
	banner_reward.visible = context.reward > 1.01
	banner.pivot_offset = Vector2(banner.size.x * 0.5, 0)
	banner.show()
	banner.modulate = Color(1, 1, 1, 0)
	banner.scale = Vector2(0.86, 0.86)
	if banner_tween != null:
		banner_tween.kill()
	banner_tween = create_tween().set_ignore_time_scale(true).set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	banner_tween.tween_property(banner, "modulate:a", 1.0, 0.3)
	banner_tween.tween_property(banner, "scale", Vector2.ONE, 0.42)
	banner_time = BANNER_TIME
	show_chips(defs if not plain else [])

func show_chips(defs: Array) -> void:
	for child in chips.get_children():
		child.queue_free()
	for d in defs:
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_stylebox_override("panel", hud.plate(Color(0.08, 0.06, 0.045, 0.82), d.color.darkened(0.2), 5, 10))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(row)
		row.add_child(icon(d, 16.0))
		hud.label(d.short, 11, d.color.lightened(0.2), row, false, true)
		chips.add_child(chip)

func icon(d: NightDefinition, side: float) -> NightIcon:
	var glyph := NightIcon.new()
	glyph.kind = d.icon
	glyph.tint = d.color
	glyph.custom_minimum_size = Vector2(side, side)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	for child in chips.get_children():
		child.queue_free()

## Called with the HUD's refresh (10 times a second): the boss bar and the developer overlay.
func refresh(game) -> void:
	var boss = null
	for e in game.enemies:
		if Rules.ENEMIES[e.kind].get("boss", false) and (boss == null or e.max_hp > boss.max_hp):
			boss = e
	boss_panel.visible = boss != null
	if boss != null:
		boss_title.text = "%s   %d" % [Rules.ENEMIES[boss.kind].get("title", "Босс"), ceili(boss.hp + boss.armor)]
		boss_bar.value = (boss.hp + boss.armor) / maxf(1.0, boss.max_hp + boss.max_armor) * 100.0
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
