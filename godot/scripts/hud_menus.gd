## The pages over a stopped game: pause, settings, the dawn choice, the result and the small start card that only
## main.tscn opened on its own shows. Hud.show_menu clears the overlay and calls build(); nothing here keeps state.
extends RefCounted

const Style = preload("res://scripts/interface_style.gd")
const Rules = preload("res://scripts/rules.gd")
const Profile = preload("res://scripts/player_profile.gd")
const MatchRoster = preload("res://scripts/ui/match_roster.gd")
const PERK_ICONS := {
	"vitality": "heart", "firepower": "fire", "trigger": "ammo", "hands": "reload", "mags": "crate",
	"legs": "boot", "medic": "medkit", "looter": "coin",
}

static func build(hud, mode: String) -> void:
	match mode:
		"pause": pause(hud)
		"settings": settings(hud)
		"player_name": player_name(hud)
		"perk": perk(hud)
		"result": result(hud)
		"tutorial_result": tutorial_result(hud)
		_: start(hud)

## A column at the left edge over the dark side of the screen, as in the main menu.
static func left_column(hud, width: float) -> VBoxContainer:
	Style.shade(hud.overlay, "left", hud.root.size.x * 0.62, 0.9)
	var edge := 26.0 if hud.has_touch else 64.0
	var stack := Style.column(hud.overlay, 0)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	hud.set_offsets(stack, Vector4(edge, 12, edge + width, -12))
	return stack

static func row(hud, parent: Control, node: String, title: String, action: Callable) -> Button:
	var widget: Button = hud.TapButton.new()
	widget.name = node
	Style.menu_row(widget, title, 24 if hud.has_touch else 29)
	widget.pressed.connect(action)
	parent.add_child(widget)
	return widget

static func heading(hud, parent: Control, small: String, big: String) -> void:
	Style.caption(parent, small, Style.ORANGE, 14 if hud.has_touch else 16)
	Style.text(parent, big, 38 if hud.has_touch else 54, Style.LIGHT, true, 700)

static func pause(hud) -> void:
	var game = hud.game
	var day: bool = game.phase == "day"
	var network_menu: bool = game.active and game.coop_peer != null and (game.coop_peer.in_room() or not game.coop_peer.resume_target.is_empty())
	var stack: VBoxContainer = MatchRoster.mount(hud) if network_menu else left_column(hud, 340)
	heading(hud, stack, "Обучение" if game.tutorial != null else ("День %d" if day else "Ночь %d") % game.night, "Меню матча" if network_menu else "Пауза")
	Style.gap(stack, 12 if hud.has_touch else 28)
	var resume := row(hud, stack, "Resume", "Продолжить игру", game.resume_run)
	row(hud, stack, "Settings", "Настройки", func(): hud.show_menu("settings"))
	var can_finish: bool = game.can_finish_solo_run()
	if can_finish:
		var finish_run := row(hud, stack, "FinishRun", "Завершить забег", game.finish_solo_run)
		finish_run.tooltip_text = "Показать итоги и сохранить результат, если это новый рекорд"
	else:
		row(hud, stack, "NewRun", "Заново" if game.tutorial != null else "Новый забег", game.request_start)
	var leave := row(hud, stack, "ExitToMenu", "Выйти из обучения" if game.tutorial != null else ("В меню без итогов" if can_finish else "В главное меню"), game.exit_to_menu)
	leave.tooltip_text = "Забег закончится без итогов и записи рекорда"
	Style.gap(stack, 10 if hud.has_touch else 28)
	Style.text(stack, "v" + hud.game_version(), 14, Style.MUT, true, 500)
	if not hud.has_touch:
		Style.defer_menu_focus(resume)

	if network_menu:
		return

	# how the run stands
	var card := Style.box(hud.overlay, Style.flat(Style.SURFACE, 16 if hud.has_touch else 24))
	card.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	var edge := 26.0 if hud.has_touch else 64.0
	hud.set_offsets(card, Vector4(-edge - (320 if hud.has_touch else 360), 0, -edge, 0))
	var facts := Style.column(card, 6 if hud.has_touch else 10)
	var who := Style.row(facts, 14)
	var frame := Style.portrait_frame(who, Vector2(54, 60) if hud.has_touch else Vector2(72, 84))
	frame.texture = Style.portrait(game.hero_id)
	var name_column := Style.column(who, 0)
	name_column.alignment = BoxContainer.ALIGNMENT_CENTER
	Style.text(name_column, Rules.heroes()[game.hero_id].title, 22 if hud.has_touch else 26, Style.LIGHT, true)
	Style.paragraph(name_column, game.player_display_name(), 16, Style.LIGHT)
	Style.text(name_column, "%d из %d здоровья" % [ceili(game.hero_hp), int(game.hero_max_hp)], 14, Style.SOFT)
	Style.hairline(facts)
	var camp_state := "разрушен" if game.camp.all_destroyed() else "%d%%" % roundi(game.camp_hp / maxf(1.0, game.camp_max_hp) * 100.0)
	for fact in [["coin", "Деньги", "$" + Style.number(game.gold)], ["camp", "Лагерь", camp_state],
			["squad", "Отряд", "%d из %d" % [game.squad.fighters.size(), game.squad.role_limit("follower")]],
			["skull", "Убито", Style.number(game.kills)], ["trophy", "Очки", Style.number(game.score)]]:
		fact_row(facts, fact[0], fact[1], fact[2])
	var taken := PackedStringArray()
	for id in game.perks:
		taken.append(Rules.PERKS[id].title + (" ×%d" % game.perks[id] if int(game.perks[id]) > 1 else ""))
	if not taken.is_empty():
		Style.hairline(facts)
		Style.paragraph(facts, "Улучшения: " + ", ".join(taken), 14)

static func fact_row(parent: Control, kind: String, title: String, value: String) -> void:
	var line := Style.row(parent, 12)
	Style.glyph(line, kind, 20, Style.SOFT)
	Style.text(line, title, 17, Style.SOFT, true, 500).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Style.text(line, value, 19, Style.LIGHT, true, 700)

static func settings(hud) -> void:
	var stack := left_column(hud, 460.0 if hud.has_touch else 560.0)
	heading(hud, stack, "Пауза", "Настройки")
	Style.gap(stack, 10 if hud.has_touch else 24)
	options(hud, stack)
	var name_option: Button = hud.TapButton.new()
	name_option.name = "PlayerNameOption"
	Style.option(name_option, "Имя игрока", "person", false, 46 if hud.has_touch else 50)
	Style.set_option(name_option, "Имя игрока", Profile.display_name())
	name_option.pressed.connect(func(): hud.show_menu("player_name"))
	stack.add_child(name_option)
	Style.gap(stack, 8 if hud.has_touch else 18)
	row(hud, stack, "SettingsBack", "Назад", func(): hud.show_menu("pause"))

static func player_name(hud) -> void:
	var stack := left_column(hud, 460.0 if hud.has_touch else 560.0)
	heading(hud, stack, "Настройки", "Имя игрока")
	Style.gap(stack, 10)
	var field := Profile.field(stack, hud.has_touch)
	field.text = Profile.saved_name()
	hud.profile_text_field = field
	var error := Style.paragraph(stack, "", 15, Style.SALMON)
	error.hide()
	var commit := func():
		var value := Profile.clean(field.text)
		if not hud.game.set_player_display_name(value):
			error.text = "Введи имя или никнейм." if value.is_empty() else "Не удалось сохранить имя."
			error.show()
			return
		hud.show_menu("settings")
	field.text_submitted.connect(func(_text): commit.call())
	var save: Button = hud.button("Сохранить", stack, commit, true)
	save.name = "SavePlayerName"
	save.custom_minimum_size.y = 54 if hud.has_touch else 48
	Style.gap(stack, 8)
	row(hud, stack, "NameBack", "Назад", func(): hud.show_menu("settings"))
	if not hud.has_touch:
		Style.defer_menu_focus(field)

static func options(hud, parent: Control) -> void:
	var game = hud.game
	var list := Style.column(parent, 8)
	var made := []
	for spec in [["Автоогонь", "aim", true], ["Звук", "sound", true], ["Графика", "screen", false], ["Полный экран", "fullscreen", true]]:
		var widget: Button = hud.TapButton.new()
		Style.option(widget, spec[0], spec[1], spec[2], 46 if hud.has_touch else 50)
		list.add_child(widget)
		made.append(widget)
	made[2].tooltip_text = "Авто подбирает качество под устройство. Правила игры от графики не зависят."
	var show := func():
		Style.set_option(made[0], "Автоогонь", "вкл" if game.auto_aim else "выкл", game.auto_aim)
		Style.set_option(made[1], "Звук", "вкл" if game.sound_on else "выкл", game.sound_on)
		Style.set_option(made[2], "Графика", game.quality.title())
		Style.set_option(made[3], "Полный экран", "", hud.get_window().mode == Window.MODE_FULLSCREEN)
	var full := func():
		var window: Window = hud.get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
	var actions := [game.toggle_aim, game.toggle_sound, game.cycle_quality, full]
	for index in made.size():
		made[index].pressed.connect(func():
			actions[index].call()
			show.call())
	show.call()

## A column in the middle of the screen.
static func centre_column(hud, width: float, gap: int) -> VBoxContainer:
	var stack := Style.column(hud.overlay, gap)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.set_anchors_preset(Control.PRESET_VCENTER_WIDE)
	stack.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.anchor_left = 0.5
	stack.anchor_right = 0.5
	width = minf(width, hud.root.size.x - 32.0)
	hud.set_offsets(stack, Vector4(-width * 0.5, 10, width * 0.5, -10))
	return stack

static func centred(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label

static func perk(hud) -> void:
	var game = hud.game
	var slim: bool = hud.has_touch
	var stack := centre_column(hud, 740.0 if slim else 940.0, 4 if slim else 8)
	centred(Style.caption(stack, "Рассвет", Style.ORANGE, 15 if slim else 18))
	centred(Style.text(stack, "Пережито: %s" % Style.nights(game.night - 1), 34 if slim else 50, Style.LIGHT, true, 700))
	centred(Style.text(stack, "Выбери улучшение. Оно останется до конца забега.", 15 if slim else 17, Style.SOFT))
	Style.gap(stack, 10 if slim else 26)
	var cards := Style.row(stack, 12 if slim else 18)
	var index := 0
	for id: String in game.perk_choices:
		index += 1
		var spec: Dictionary = Rules.PERKS[id]
		var taken := int(game.perks.get(id, 0))
		var card: Button = hud.TapButton.new()
		card.name = "Perk_" + id
		card.pressed.connect(game.pick_perk.bind(id))
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = 196 if slim else 270
		card.add_theme_stylebox_override("normal", Style.flat(Style.SURFACE))
		for state in ["hover", "pressed", "hover_pressed"]:
			card.add_theme_stylebox_override(state, Style.rimmed(Color("#232a2ff5"), Style.ORANGE))
		card.add_theme_stylebox_override("focus", Style.focus_ring())
		cards.add_child(card)
		var body := Style.column(card, 6 if slim else 10)
		body.alignment = BoxContainer.ALIGNMENT_CENTER
		body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14 if slim else 20)
		Style.glyph(body, PERK_ICONS[id], 44 if slim else 64, Style.ORANGE).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		centred(Style.text(body, spec.title, 21 if slim else 25, Style.LIGHT, true, 700))
		var effect := centred(Style.paragraph(body, spec.text, 14 if slim else 16))
		effect.custom_minimum_size.y = 36 if slim else 44
		var pips := Style.row(body, 5)
		pips.alignment = BoxContainer.ALIGNMENT_CENTER
		for step in int(spec.max):
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(20, 4)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pip.color = Style.LIGHT if step < taken else (Style.ORANGE if step == taken else Color(Style.LIGHT, 0.2))
			pips.add_child(pip)
		if not slim:
			Style.key_cap(body, str(index), 26).size_flags_horizontal = Control.SIZE_SHRINK_CENTER

static func tutorial_result(hud) -> void:
	var game = hud.game
	var stack := centre_column(hud, 680.0, 14)
	var success: bool = game.tutorial != null and game.tutorial.succeeded
	centred(Style.caption(stack, "Обучение", Style.ORANGE, 17))
	centred(Style.text(stack, "Обучение пройдено" if success else "Попробуй ещё раз", 42 if hud.has_touch else 56, Style.LIGHT, true, 700))
	centred(Style.text(stack, "Ты пережил учебную волну до рассвета." if success else "Двигайся и перезаряжайся, когда зомби на расстоянии.", 17, Style.SOFT))
	var actions := Style.row(stack, 12)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	var menu: Button = hud.button("В главное меню", actions, game.exit_to_menu, success, "home")
	menu.name = "TutorialToMenu"
	menu.custom_minimum_size = Vector2(210, 54)
	if not success:
		var retry: Button = hud.button("Повторить", actions, game.request_start, true, "play")
		retry.name = "RetryTutorial"
		retry.custom_minimum_size = Vector2(180, 54)

static func result(hud) -> void:
	var game = hud.game
	var slim: bool = hud.has_touch
	var survived: int = game.night - 1
	var best := int(game.settings.get_value("records", "nights", 0))
	var best_score := int(game.settings.get_value("records", "score", 0))
	var stack := centre_column(hud, 700.0 if slim else 780.0, 4 if slim else 8)
	var retired: bool = game.result_retired
	centred(Style.caption(stack, "Забег завершён" if retired else "Герой погиб", Style.ORANGE if retired else Style.SALMON, 15 if slim else 18))
	centred(Style.text(stack, game.player_display_name(), 16 if slim else 19, Style.LIGHT))
	centred(Style.text(stack, "Пережито: %s" % Style.nights(survived) if survived > 0 or retired else "Первая ночь взяла своё", 40 if slim else 62, Style.LIGHT, true, 700))
	var record: bool = game.result_record
	var line := "Новый рекорд" if record else "Рекорд: %s, %s %s" % [Style.nights(best), Style.number(best_score), Style.plural(best_score, "очко", "очка", "очков")]
	centred(Style.text(stack, line, 17 if slim else 20, Style.ORANGE if record else Style.SOFT, true, 600 if record else 500))
	if game.result_solo:
		var defended := int(game.counters.get("defended_nights", 0))
		centred(Style.text(stack, "Ночей с успешной обороной: %d" % defended, 14 if slim else 17, Style.SOFT))
	Style.gap(stack, 4 if slim else 12)
	var tiles := GridContainer.new()
	tiles.columns = 3
	tiles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tiles.add_theme_constant_override("h_separation", 10)
	tiles.add_theme_constant_override("v_separation", 10)
	stack.add_child(tiles)
	for fact in [["trophy", "Очки", Style.number(game.score)], ["skull", "Убито", Style.number(game.kills)],
			["coin", "Заработано", "$" + Style.number(hud.earned_total())], ["up", "Улучшено построек", str(game.upgraded)],
			["wrench", "Починено", str(game.repaired)], ["squad", "Отряд в конце", "%d из %d" % [game.squad.fighters.size(), game.squad.role_limit("follower")]]]:
		var tile := Style.box(tiles, Style.flat(Style.SURFACE, 16, 8 if slim else 14))
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var inside := Style.row(tile, 14)
		Style.glyph(inside, fact[0], 24 if slim else 28, Style.SOFT)
		var words := Style.column(inside, 0)
		Style.text(words, fact[2], 22 if slim else 28, Style.LIGHT, true, 700)
		Style.text(words, fact[1], 13 if slim else 14, Style.SOFT)
	Style.gap(stack, 12 if slim else 28)
	var buttons := Style.row(stack, 12)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	var restart: Button = hud.button("Новый забег", buttons, game.request_start, true, "play")
	restart.name = "Restart"
	restart.custom_minimum_size = Vector2(260, 52 if slim else 60)
	restart.add_theme_font_size_override("font_size", 20)
	var menu: Button = hud.button("В меню", buttons, game.exit_to_menu, false, "home")
	menu.name = "ToMenu"
	menu.custom_minimum_size = Vector2(170, 52 if slim else 60)

static func start(hud) -> void:
	var stack := left_column(hud, 400)
	var logo := Style.graphic(stack, Style.WORDMARK)
	logo.custom_minimum_size = Vector2(300, 64)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	Style.gap(stack, 14)
	row(hud, stack, "StartRun", "Начать игру", hud.game.request_start)
	Style.gap(stack, 10)
	options(hud, stack)
	Style.gap(stack, 10)
	Style.text(stack, "v" + hud.game_version(), 14, Style.MUT, true, 500)
