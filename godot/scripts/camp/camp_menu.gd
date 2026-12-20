class_name CampMenu
extends PanelContainer
## The camp journal: the balance, the five structures (level, health, upgrade timer, next level's cost and benefit,
## "Улучшить" / "Восстановить"), the gear the structures sell (weapons, rounds, vests, medkits) and the people.
##
## The widgets are made once and only their texts change in refresh(), so the menu costs nothing while closed
## and a handful of label updates while open. It does not pause the game: upgrades go on, zombies too.
## All prices and rules come from the game (CampState, Economy, the *_block functions): nothing is decided here.

const Rules = preload("res://scripts/rules.gd")
const Style = preload("res://scripts/interface_style.gd")
const TAB_TITLES := {"camp": "Лагерь", "shop": "Оружейная", "medpost": "Медпункт", "supply": "Снабжение", "staff": "Персонал"}
const TAB_ICONS := {"camp": "camp", "shop": "weapon", "medpost": "cross", "supply": "crate", "staff": "squad"}
const STRUCTURE_ICONS := {"hq": "camp", "medpost": "cross", "armory": "weapon", "supply": "crate", "fence": "fence"}
# Fixed keys for both the weapon and ammo actions on each card.
const GEAR_KEYS := {
	"weapon:shotgun": KEY_T, "weapon:m4": KEY_Y, "weapon:ak47": KEY_U, "weapon:m14": KEY_I,
	"ammo:shotgun": KEY_G, "ammo:m4": KEY_H, "ammo:ak47": KEY_K, "ammo:m14": KEY_L,
	"vest": KEY_V, "medkit": KEY_M,
}
const STAFF_KEYS := [KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_N, KEY_M, KEY_C, KEY_V]
const STAFF_ICONS := {"medic": "cross", "gunsmith": "weapon", "engineer": "wrench", "guard": "shield", "sentry": "eye"}

## The level of a structure: a bar per level, the reached ones lit.
class LevelPips:
	extends Control
	var level := 0
	var most := 4

	func _init() -> void:
		custom_minimum_size = Vector2(112, 5)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_level(reached: int, of: int) -> void:
		if reached != level or of != most:
			level = reached
			most = of
			queue_redraw()

	func _draw() -> void:
		var step := size.x / maxf(1.0, most)
		for index in most:
			draw_rect(Rect2(index * step, 0, step - 4.0, size.y), Style.ORANGE if index < level else Color(Style.LIGHT, 0.2))

var hud
var game
var slim := false                 # a phone
var balance: Label
var title_label: Label
var pages := {}                   # "camp" / "shop" -> VBoxContainer
var scroll: ScrollContainer
var tab := "camp"
var tab_buttons := {}
var rows := {}                    # structure id -> {level, hp, pips, line, upgrade, repair}
var gear := {}                    # item id -> {card, line, act, picture}
var staff_rows := {}              # staff key ("medic" / "guard:0" / "sentry:2") -> {card, line, act}

var built := false
var shortcuts := {}               # tab -> physical key -> the same Button the mouse/touch clicks
var last_purchases := {}          # tab -> only a confirmed gear purchase, never a rejected attempt
var repeat_hint: Label
var alerts: HBoxContainer
var breach_alert: Label
var boss_alert: Label
var journal_boss_bar: ProgressBar

## The widgets are made on the first opening (about 150 controls that a run without a visit never needs).
func setup(owner_hud) -> void:
	hud = owner_hud
	game = hud.game
	slim = hud.has_touch
	name = "CampMenu"
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()

func build() -> void:
	if built:
		return
	built = true
	add_theme_stylebox_override("panel", Style.flat(Style.SURFACE, 16 if slim else 26, 10 if slim else 22, 0))
	var content := Style.column(self, 8 if slim else 16)
	var head := Style.row(content, 12)
	title_label = Style.text(head, "", 25 if slim else 38, Style.LIGHT, true, 700)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Style.glyph(head, "coin", 18 if slim else 22, Style.ORANGE)
	balance = Style.text(head, "", 22 if slim else 27, Style.LIGHT, true, 700)
	Style.gap(head, 1).custom_minimum_size.x = 4
	head.get_child(-1).size_flags_horizontal = Control.SIZE_FILL
	var close: Button = hud.TapButton.new()
	close.name = "CloseJournal"
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "Закрыть (B или Esc)"
	if not slim:
		Style.text(head, "B  закрыть", 15, Style.SOFT, true, 600)
	close.pressed.connect(func(): game.set_camp_menu(false))
	Style.icon_button(close, "close", 40 if slim else 46, 18)
	head.add_child(close)

	alerts = Style.row(content, 12)
	var boss_box := Style.column(alerts, 3)
	boss_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boss_alert = Style.text(boss_box, "", 14 if slim else 17, Style.SALMON, true, 700)
	journal_boss_bar = Style.bar(boss_box, Style.BLOOD, 5)
	boss_box.hide()
	breach_alert = Style.text(alerts, "", 14 if slim else 17, Style.SALMON, true, 700)
	breach_alert.hide()
	alerts.hide()

	var tabs := Style.row(content, 0)
	for id in TAB_TITLES:
		var tab_button: Button = hud.TapButton.new()
		Style.tab(tab_button, TAB_TITLES[id], 15 if slim else 17)
		tab_button.focus_mode = Control.FOCUS_NONE
		tab_button.pressed.connect(show_tab.bind(id))
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_button.custom_minimum_size.y = 38 if slim else 46
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			tab_button.get_theme_stylebox(state).content_margin_left = 27
		Style.lead_icon(tab_button, TAB_ICONS[id], 18)
		tabs.add_child(tab_button)
		tab_buttons[id] = tab_button

	if not slim:
		repeat_hint = Style.text(content, "", 15, Style.SOFT, true, 500)

	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	preload("res://scripts/menu_touch_scroll.gd").attach(scroll)
	var aside := MarginContainer.new()          # room for the scroll bar
	aside.add_theme_constant_override("margin_right", 12)
	aside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(aside)
	var stack := Style.column(aside, 0)
	for id in TAB_TITLES:
		pages[id] = Style.column(stack, 8 if slim else 10)
	for id in game.camp_config.ids():
		make_structure_row(id, {"armory": "shop", "medpost": "medpost", "supply": "supply"}.get(id, "camp"))
	for id in Rules.WEAPONS:
		if id != "pistol":
			make_gear_row("weapon:" + id, Rules.WEAPONS[id].title, "", game.equip.bind(id))
			var row: Dictionary = gear["weapon:" + id]
			var ammo := action_button(row.actions, game.buy_ammo.bind(id), 150.0 if slim else 204.0, true)
			row.actions.move_child(ammo, 0)
			ammo.hide()
			gear["ammo:" + id] = {"page": "shop", "title": "Патроны: %s" % Rules.WEAPONS[id].title, "act": ammo}
			bind_shortcut("shop", GEAR_KEYS.get("ammo:" + id, KEY_NONE), ammo)
	make_gear_row("vest", "Бронежилет", "armor", game.buy_armor)
	make_gear_row("medkit", "Аптечка", "medkit", game.buy_medkit)
	for role in ["medic", "gunsmith", "engineer"]:
		make_staff_row(role, role, -1)
	for slot in 4:
		make_staff_row("guard:%d" % slot, "guard", slot)
	for slot in 7:
		make_staff_row("sentry:%d" % slot, "sentry", slot)
	show_tab(tab)

func card(parent: Control) -> PanelContainer:
	var panel := Style.box(parent, Style.flat(Style.TILE, 12 if slim else 16, 8 if slim else 12))
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	return panel

func action_button(parent: Control, action: Callable, width: float, strong := false) -> Button:
	var widget: Button = hud.button("", parent, press.bind(action), strong)
	widget.custom_minimum_size = Vector2(width, 42)
	widget.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	widget.add_theme_font_size_override("font_size", 16 if slim else 17)
	return widget

## A structure: what it is and how whole, its level, what it gives now and next, the two buttons.
func make_structure_row(id: String, page: String) -> void:
	var spec: StructureSpec = game.camp_config.spec(id)
	var box := Style.column(card(pages[page]), 6 if slim else 9)
	var top := Style.row(box, 12)
	Style.glyph(top, STRUCTURE_ICONS.get(id, "camp"), 24 if slim else 28, Style.LIGHT)
	var title := Style.text(top, spec.title, 20 if slim else 23, Style.LIGHT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hp := Style.text(top, "", 15 if slim else 16, Style.SOFT, true, 500)
	var levels := Style.row(box, 12)
	var pips := LevelPips.new()
	levels.add_child(pips)
	var level := Style.text(levels, "", 15 if slim else 16, Style.ORANGE, true)
	var line := Style.paragraph(box, "", 14 if slim else 15)
	var actions := Style.row(box, 8)
	var upgrade := action_button(actions, game.upgrade_structure.bind(id), 200.0, true)
	var repair := action_button(actions, game.repair_structure.bind(id), 200.0)
	bind_shortcut(page, KEY_C if id == CampState.FENCE else KEY_Z, upgrade)
	bind_shortcut(page, KEY_V if id == CampState.FENCE else KEY_X, repair)
	rows[id] = {"page": page, "level": level, "hp": hp, "pips": pips, "line": line, "upgrade": upgrade, "repair": repair}

## Something sold: its picture, its name with the numbers or the reason it is not sold, the price.
func make_row(page: String, title: String, icon: String, action: Callable) -> Dictionary:
	var panel := card(pages[page])
	var top := Style.row(panel, 14)
	var frame := Control.new()
	var wide: float = (88.0 if slim else 112.0) if page == "shop" else 44.0      # a weapon is long, a mark is not
	frame.custom_minimum_size = Vector2(wide, 42 if slim else 48)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(frame)
	var picture := Style.graphic(frame, Style.Icons.texture(icon) if icon != "" else null, Style.LIGHT)
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if icon != "":
		picture.offset_top = 6
		picture.offset_bottom = -6
	var copy := Style.column(top, 2)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.alignment = BoxContainer.ALIGNMENT_CENTER
	Style.text(copy, title, 18 if slim else 20, Style.LIGHT, true)
	var line := Style.paragraph(copy, "", 13 if slim else 14)
	var actions := Style.column(top, 4)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var act := action_button(actions, action, 112.0 if slim else 128.0)
	return {"page": page, "card": panel, "line": line, "act": act, "actions": actions, "picture": picture, "title": title}

func make_gear_row(id: String, title: String, icon: String, action: Callable) -> void:
	gear[id] = make_row({"vest": "supply", "medkit": "medpost"}.get(id, "shop"), title, icon, action)
	bind_shortcut(gear[id].page, GEAR_KEYS.get(id, KEY_NONE), gear[id].act)
	if id.begins_with("weapon:"):
		gear[id].picture.texture = Style.weapon(id.get_slice(":", 1))

func make_staff_row(key: String, role: String, slot: int) -> void:
	var def: Dictionary = game.camp_config.staff_roles.get(role, {})
	var title := String(def.get("title", role))
	if slot >= 0:
		title += ", пост %d" % (slot + 1)
	var index := staff_rows.size()
	staff_rows[key] = make_row("staff", title, STAFF_ICONS.get(role, "person"), game.hire_staff.bind(role, slot))
	if index < STAFF_KEYS.size():
		bind_shortcut("staff", STAFF_KEYS[index], staff_rows[key].act)
	staff_rows[key].merge({"role": role, "slot": slot})

func bind_shortcut(page: String, key: int, button: Button) -> void:
	if key == KEY_NONE:
		return
	if not shortcuts.has(page):
		shortcuts[page] = {}
	shortcuts[page][key] = button
	button.set_meta("shop_key", OS.get_keycode_string(key))

func caption_action(button: Button) -> void:
	if not slim and button.has_meta("shop_key"):
		button.text = "[%s]  %s" % [button.get_meta("shop_key"), button.text]

## Same visibility, disabled state and signal as a tap. Keys on another tab cannot buy anything.
func press_shortcut(key: int) -> bool:
	if not is_visible_in_tree() or not built:
		return false
	var button: Button
	if key == KEY_R:
		if gear.has(last_purchases.get(tab, "")):
			button = repeat_button()
	else:
		button = shortcuts.get(tab, {}).get(key)
	if key != KEY_R and button == null:
		return false
	if button != null and button.is_visible_in_tree() and not button.disabled:
		button.pressed.emit()
	return true

func remember_purchase(id: String) -> void:
	if gear.has(id):
		last_purchases[gear[id].page] = id
		update_repeat_hint()

func repeat_button() -> Button:
	var id := str(last_purchases.get(tab, ""))
	if not gear.has(id) or (id.begins_with("weapon:") and game.weapons.has(id.get_slice(":", 1))):
		return null
	return gear[id].act

func update_repeat_hint() -> void:
	if repeat_hint == null:
		return
	repeat_hint.visible = tab in ["shop", "medpost", "supply"]
	var id := str(last_purchases.get(tab, ""))
	if not gear.has(id):
		repeat_hint.text = "R  повтор последней покупки"
	elif repeat_button() == null:
		repeat_hint.text = "R  %s уже куплено" % gear[id].title
	else:
		repeat_hint.text = "R  повторить: %s" % gear[id].title

func press(action: Callable) -> void:
	action.call()
	refresh()

## Both pages at once (the warm-up stage draws them once, World.stage_canvas), or back to the chosen tab.
func show_all_pages(all: bool) -> void:
	for key in pages:
		pages[key].visible = all or key == tab

func show_tab(id: String) -> void:
	tab = id
	if not built:
		build()
		return
	for key in pages:
		pages[key].visible = key == id
	for key in tab_buttons:
		tab_buttons[key].set_pressed_no_signal(key == id)
	title_label.text = TAB_TITLES[id]
	update_repeat_hint()
	scroll.scroll_vertical = 0
	if visible:
		refresh()

## The right side of the screen on a desktop (the camp stays in view on the left), nearly all of it on a phone.
func layout(screen: Vector2, touch: bool) -> void:
	set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	if touch:
		hud.set_offsets(self, Vector4(-minf(680.0, screen.x - 24.0) - 8.0, 8, -8, -8))
	else:
		hud.set_offsets(self, Vector4(-minf(640.0, screen.x), 0, 0, 0))

static func clock(seconds: float) -> String:
	var whole := ceili(seconds)
	return "%d:%02d" % [whole / 60, whole % 60]

func refresh() -> void:
	build()
	balance.text = Style.number(game.gold)
	refresh_camp()
	if tab == "shop" or tab == "medpost" or tab == "supply":
		refresh_shop()
	if tab == "staff":
		refresh_staff()

func show_breaches(warning: String) -> void:
	if not built:
		return
	breach_alert.visible = not warning.is_empty()
	if breach_alert.visible:
		var nearby := nearest_breach_hint()
		var copy := warning if nearby.is_empty() else warning + "\n" + nearby
		if breach_alert.text != copy:
			breach_alert.text = copy
	alerts.visible = breach_alert.visible or boss_alert.get_parent().visible

## The map points to one destroyed section. The repair itself still happens in place.
func nearest_breach_hint() -> String:
	var hero: Vector2 = game.hero_at
	var nearest := ""
	var offset := Vector2.ZERO
	var best := INF
	for sid: String in game.camp.fence_breaches():
		var center: Vector2 = game.camp.fence_segments[sid].center
		if not center.is_finite():
			continue
		var delta := center - hero
		var distance := delta.length_squared()
		if distance < best:
			nearest = sid
			offset = delta
			best = distance
	if nearest.is_empty():
		return ""
	var compass := ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
	var octant := posmod(roundi(atan2(offset.x, -offset.y) / (TAU / 8.0)), 8)
	var direction := "рядом" if best < 1.0 else "%s, %d м" % [compass[octant], roundi(sqrt(best))]
	var price: int = game.fence_segment_price(nearest)
	var blocked: String = game.camp.fence_segment_block(nearest)
	var hint := "К ближайшему: %s · ремонт $%d" % [direction, price]
	return hint if blocked.is_empty() else hint + "\n" + blocked

func show_boss(title: String, health_text: String, health: float) -> void:
	if not built:
		return
	boss_alert.get_parent().visible = not title.is_empty()
	if not title.is_empty():
		boss_alert.text = "%s · %s" % [title, health_text]
		journal_boss_bar.value = health
	alerts.visible = breach_alert.visible or boss_alert.get_parent().visible

func refresh_camp() -> void:
	for id in rows:
		var row: Dictionary = rows[id]
		if row.page != tab:
			continue
		var item: CampStructure = game.camp.of(id)
		var spec: StructureSpec = item.spec
		row.level.text = "Уровень %d из %d" % [item.level, spec.max_level()]
		row.pips.show_level(item.level, spec.max_level())
		row.hp.text = "Разрушено" if item.destroyed() else "Прочность %d / %d" % [ceili(item.hp), ceili(item.max_hp)]
		row.hp.add_theme_color_override("font_color", Style.SALMON if item.hp < item.max_hp * 0.5 else Style.SOFT)
		var lines := PackedStringArray()
		var now := item.current().benefit
		if id == CampState.FENCE and not game.camp.fence_segments.is_empty():
			var breaches: int = game.camp.fence_destroyed_count()
			var total: int = game.camp.fence_segments.size()
			lines.append("Целых секций %d из %d. Чинить на месте: подойди и нажми E." % [total - breaches, total] if not slim \
					else "Целых секций %d из %d. Чинить на месте." % [total - breaches, total])
		if item.upgrading():
			lines = PackedStringArray(["Улучшение до ур. %d, осталось %s%s" % [item.level + 1, clock(item.upgrade_left),
					"" if game.camp.developing() else ". Стоит, пока палатка разрушена"]])
		elif item.destroyed():
			lines.append("Пока разрушено, не действует: %s" % now)
		else:
			lines.append("Сейчас: %s" % now)
			if not item.maxed():
				var next := item.next()
				lines.append("Уровень %d: %s. Строится %s" % [item.level + 1, next.benefit, clock(next.build_seconds)])
		if id == "medpost":
			lines.append("Лечение остановлено до ремонта." if item.destroyed() else \
				"Лечит союзников в лагере. Игроку нужно подойти к медпункту.")
		row.line.text = "\n".join(lines)
		var upgrade: Button = row.upgrade
		var blocked: String = game.camp.upgrade_block(id)
		var price: int = game.camp.upgrade_cost(id)
		if blocked == "" and not game.economy.can_afford(price):
			blocked = "Нужно $%d" % price
		upgrade.text = "Высший уровень" if item.maxed() else ("Строится" if item.upgrading() else "Улучшить, $%d" % price)
		caption_action(upgrade)
		upgrade.disabled = blocked != ""
		upgrade.tooltip_text = blocked
		var repair: Button = row.repair
		var fix_block: String = game.camp.repair_block(id)
		var fix_price: int = game.structure_repair_price(id)
		var fence: bool = id == CampState.FENCE
		var host_pays: bool = fence and game.coop_is_guest()
		if fix_block == "" and not host_pays and not game.economy.can_afford(fix_price):
			fix_block = "Нужно $%d" % fix_price
		repair.visible = fence or item.hp < item.max_hp
		if fence:
			repair.text = "Починить всё" if host_pays or fix_price == 0 else "Починить всё, $%d" % fix_price
		else:
			repair.text = "Восстановить, $%d" % fix_price
		caption_action(repair)
		repair.disabled = fix_block != ""
		repair.tooltip_text = "Оплачивает хозяин комнаты" if host_pays and fix_block == "" else fix_block

func refresh_shop() -> void:
	for key in gear:
		var entry: Dictionary = gear[key]
		if entry.page != tab or key.begins_with("ammo:"):
			continue
		var act: Button = entry.act
		var kind: String = key.get_slice(":", 0)
		var id: String = key.get_slice(":", 1)
		var blocked := ""
		match kind:
			"weapon":
				var owned: bool = game.weapons.has(id)
				blocked = game.weapon_block(id)
				var rounds: Button = gear["ammo:" + id].act
				rounds.visible = owned
				entry.line.text = blocked if blocked != "" else hud.weapon_hint(id)
				act.text = "В руках" if id == game.weapon else ("Взять" if owned else "$%d" % game.weapon_price(id))
				act.disabled = id == game.weapon or blocked != ""
				entry.picture.modulate = Style.ORANGE if id == game.weapon else Color(Style.LIGHT, 1.0 if owned or blocked == "" else 0.4)
				if owned:
					var ammo_block: String = game.ammo_block(id)
					entry.line.text = note("Оружие уже куплено · запас %d из %d" % [game.reserve(id), game.reserve_cap(id)], ammo_block)
					rounds.text = ("Купить патроны\n$%d" if slim else "Купить патроны · $%d") % game.ammo_price(id)
					rounds.disabled = ammo_block != ""
					rounds.tooltip_text = ammo_block
					caption_action(rounds)
			"vest":
				blocked = game.armor_block()
				entry.line.text = note("Броня %d из %d, жилет даёт %d" % [ceili(game.armor), int(game.economy.config.armor_cap), int(game.economy.config.vest_armor)], blocked)
				act.text = "$%d" % game.economy.vest_price(float(game.camp_effect("supply", "discount", 0.0)))
				act.disabled = blocked != ""
			"medkit":
				blocked = game.medkit_block()
				entry.line.text = note("С собой %d из %d. Вернёт %d здоровья сама, когда останется меньше %d%%" % [game.medkits, game.economy.config.medkit_max, int(game.economy.config.medkit_heal), roundi(game.economy.config.medkit_trigger * 100.0)], blocked)
				act.text = "$%d" % game.economy.config.medkit_price
				act.disabled = blocked != ""
		caption_action(act)
		act.tooltip_text = blocked

static func note(line: String, blocked: String) -> String:
	return line if blocked == "" else line + "\n" + blocked

## The staff page: who is hired (and doing what), who fell (rehire for the same price), which posts the camp's
## buildings do not hold yet. Prices and blocks come from the game (CampConfig.staff_roles, Game.staff_block).
func refresh_staff() -> void:
	for key in staff_rows:
		var entry: Dictionary = staff_rows[key]
		var role: String = entry.role
		var slot: int = entry.slot
		var def: Dictionary = game.staff_def(role)
		var act: Button = entry.act
		var state := "none"
		var capacity := true
		match role:
			"guard":
				capacity = slot < game.camp.patrol_slots()
				state = game.camp.staff_patrol_at(slot)
			"sentry":
				capacity = slot < game.sentry_post_count()
				state = game.camp.staff_sentry_at(slot)
			_:
				state = game.camp.staff_single(role)
		entry.card.visible = capacity
		if not capacity:
			continue
		var blocked: String = game.staff_block(role, slot)
		var price: int = game.staff_price(role)
		var effect := String(def.get("effect", ""))
		if role == "sentry":
			var flank: String = game.sentry_flank(slot)
			if flank != "":
				effect = "Фланг: %s. Прикрывает свою сторону лагеря." % flank
		entry.line.text = effect if state == "alive" else note(effect, "Погиб, можно нанять заново" if state == "dead" and blocked == "" else blocked)
		entry.picture.modulate = Style.ORANGE if state == "alive" else Style.LIGHT
		act.text = "На посту" if state == "alive" else "Нанять, $%d" % price
		caption_action(act)
		act.disabled = state == "alive" or blocked != "" or not game.economy.can_afford(price)
		act.tooltip_text = blocked if blocked != "" else ("Нужно $%d" % price if not game.economy.can_afford(price) else "")
