class_name CampMenu
extends PanelContainer
## The tent menu: the balance, the five structures (level, health, upgrade timer, next level's cost and benefit,
## "Улучшить" / "Восстановить") and the gear the structures sell (weapons, rounds, vests, medkits).
##
## The widgets are made once and only their texts change in refresh(), so the menu costs nothing while closed
## and a handful of label updates while open. It does not pause the game: upgrades go on, zombies too.
## All prices and rules come from the game (CampState, Economy, the *_block functions): nothing is decided here.

const Rules = preload("res://scripts/rules.gd")

var hud
var game
var balance: Label
var title_label: Label
const PAGE_NAMES := {"camp": "ЛАГЕРЬ", "shop": "ОРУЖЕЙНАЯ", "medpost": "МЕДПУНКТ", "supply": "СНАБЖЕНИЕ", "staff": "ПЕРСОНАЛ"}
var pages := {}                   # "camp" / "shop" -> VBoxContainer
var scroll: ScrollContainer
var tab := "camp"
var rows := {}                    # structure id -> {title, level, hp, bar, line, upgrade, repair}
var gear := {}                    # item id -> {line, act}
var staff_rows := {}              # staff key ("medic" / "guard:0" / "sentry:2") -> {card, line, act}

var built := false

## The widgets are made on the first opening (about 150 controls that a run without a visit never needs).
func setup(owner_hud) -> void:
	hud = owner_hud
	game = hud.game
	name = "CampMenu"
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()

func build() -> void:
	if built:
		return
	built = true
	add_theme_stylebox_override("panel", hud.plate(hud.MENU_CHAR, hud.LINE, 12, 10))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	add_child(content)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	content.add_child(head)
	hud.Style.graphic(head, hud.Icons.texture("camp"), hud.EMBER).custom_minimum_size = Vector2(26, 26)
	title_label = hud.label("", 20, hud.EMBER, head, false, true)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud.Style.graphic(head, hud.Icons.texture("coin"), hud.EMBER).custom_minimum_size = Vector2(22, 22)
	balance = hud.label("$0", 19, hud.PAPER, head, false, true)
	balance.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var close: Button = hud.button("✕", head, func(): game.set_camp_menu(false))
	close.custom_minimum_size = Vector2(44, 40)
	close.tooltip_text = "Закрыть (Esc / B)"
	# the pages: the counter points open their own, the strip reaches the rest (the staff page has no counter)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	content.add_child(tabs)
	for id in PAGE_NAMES:
		var tab_button: Button = hud.button(PAGE_NAMES[id], tabs, show_tab.bind(id))
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_button.custom_minimum_size = Vector2(0, 34)
		tab_button.add_theme_font_size_override("font_size", 12)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	for id in PAGE_NAMES:
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 6)
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stack.add_child(page)
		pages[id] = page
	for id in game.camp_config.ids():
		make_structure_row(id, {"armory": "shop", "medpost": "medpost", "supply": "supply"}.get(id, "camp"))
	for id in Rules.WEAPONS:
		if id != "pistol":
			make_gear_row("weapon:" + id, Rules.WEAPONS[id].title, "weapon", game.equip.bind(id))
	for id in Rules.WEAPONS:
		if id != "pistol":
			make_gear_row("ammo:" + id, "Патроны · %s" % Rules.WEAPONS[id].title, "ammo", game.buy_ammo.bind(id))
	make_gear_row("vest", "Бронежилет", "armor", game.buy_armor)
	make_gear_row("medkit", "Аптечка", "heart", game.buy_medkit)
	for role in ["medic", "gunsmith", "engineer"]:
		make_staff_row(role, role, -1)
	for slot in 4:
		make_staff_row("guard:%d" % slot, "guard", slot)
	for slot in 7:
		make_staff_row("sentry:%d" % slot, "sentry", slot)
	show_tab(tab)

func card(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", hud.plate(Color("#1d1b17e6"), Color("#3b362e"), 8, 6))
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)
	return box

func make_structure_row(id: String, page: String) -> void:
	var spec: StructureSpec = game.camp_config.spec(id)
	var box := card(pages[page])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)
	hud.Style.graphic(top, hud.Icons.texture(spec.icon), hud.PAPER).custom_minimum_size = Vector2(20, 20)
	var title: Label = hud.label(spec.title, 16, hud.PAPER, top, false, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var level: Label = hud.label("", 14, hud.EMBER, top, false, true)
	var hp: Label = hud.label("", 13, hud.KHAKI, top)
	hp.custom_minimum_size.x = 76
	hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var bar: ProgressBar = hud.meter(box, hud.CAMP, 5)
	var line: Label = hud.label("", 13, hud.KHAKI, box)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	box.add_child(actions)
	var upgrade: Button = hud.button("", actions, press.bind(game.upgrade_structure.bind(id)))
	var repair: Button = hud.button("", actions, press.bind(game.repair_structure.bind(id)))
	for widget in [upgrade, repair]:
		widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		widget.custom_minimum_size.y = 40
		widget.add_theme_font_size_override("font_size", 14)
	rows[id] = {"page": page, "level": level, "hp": hp, "bar": bar, "line": line, "upgrade": upgrade, "repair": repair}

func make_gear_row(id: String, title: String, icon: String, action: Callable) -> void:
	var page: String = {"vest": "supply", "medkit": "medpost"}.get(id, "shop")
	var box := card(pages[page])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)
	hud.Style.graphic(top, hud.Icons.texture(icon), hud.PAPER).custom_minimum_size = Vector2(20, 20)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(copy)
	hud.label(title, 15, hud.PAPER, copy, false, true)
	var line: Label = hud.label("", 12, hud.KHAKI, copy)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var act: Button = hud.button("", top, press.bind(action))
	act.custom_minimum_size = Vector2(118, 40)
	act.add_theme_font_size_override("font_size", 14)
	gear[id] = {"page": page, "card": box.get_parent(), "line": line, "act": act}

func make_staff_row(key: String, role: String, slot: int) -> void:
	var def: Dictionary = game.camp_config.staff_roles.get(role, {})
	var box := card(pages["staff"])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)
	hud.Style.graphic(top, hud.Icons.texture("camp" if role == "guard" or role == "sentry" else "heart" if role == "medic" else "build"), hud.PAPER).custom_minimum_size = Vector2(20, 20)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(copy)
	var title := String(def.get("title", role))
	if slot >= 0:
		title += " · пост %d" % (slot + 1)
	hud.label(title, 15, hud.PAPER, copy, false, true)
	var line: Label = hud.label("", 12, hud.KHAKI, copy)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var act: Button = hud.button("", top, press.bind(game.hire_staff.bind(role, slot)))
	act.custom_minimum_size = Vector2(118, 40)
	act.add_theme_font_size_override("font_size", 14)
	staff_rows[key] = {"card": box.get_parent(), "line": line, "act": act, "role": role, "slot": slot}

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
	title_label.text = PAGE_NAMES[id]
	scroll.scroll_vertical = 0
	if visible:
		refresh()

## Right side on a desktop (the hero stays visible on the left), the middle of the screen on a phone.
func layout(screen: Vector2, touch: bool) -> void:
	var width := minf(470.0 if touch else 410.0, screen.x - 24.0)
	if touch or screen.x < 900.0:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		var height := minf(screen.y - 20.0, 560.0)
		hud.set_offsets(self, Vector4(-width / 2, -height / 2, width / 2, height / 2))
	else:
		set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		hud.set_offsets(self, Vector4(-width - 16.0, 70.0, -16.0, -24.0))

static func clock(seconds: float) -> String:
	var whole := ceili(seconds)
	return "%d:%02d" % [whole / 60, whole % 60]

func refresh() -> void:
	build()
	balance.text = "$%d" % game.gold
	refresh_camp()
	if tab == "shop" or tab == "medpost" or tab == "supply":
		refresh_shop()
	if tab == "staff":
		refresh_staff()

func refresh_camp() -> void:
	for id in rows:
		var row: Dictionary = rows[id]
		if row.page != tab:
			continue
		var item: CampStructure = game.camp.of(id)
		var spec: StructureSpec = item.spec
		row.level.text = "ур. %d/%d" % [item.level, spec.max_level()]
		row.hp.text = "разрушено" if item.destroyed() else "%d/%d" % [ceili(item.hp), int(item.max_hp)]
		row.hp.add_theme_color_override("font_color", hud.HEALTH if item.destroyed() or item.hp < item.max_hp * 0.35 else hud.KHAKI)
		row.bar.value = 0.0 if item.max_hp <= 0.0 else item.hp / item.max_hp * 100.0
		var now := item.current().benefit
		var text := ""
		if id == CampState.FENCE and not game.camp.fence_segments.is_empty():
			var breaches: int = game.camp.fence_destroyed_count()
			text = "Сегменты целы: %d/%d%s" % [game.camp.fence_segments.size() - breaches, game.camp.fence_segments.size(),
					" · ПРОЛОМЫ: %d" % breaches if breaches > 0 else ""]
			text += "\nПочинка — у самого ограждения: подойти и нажать E"
			if not item.destroyed():
				text += "\n" + now
		if text == "":
			if item.destroyed():
				text = "Разрушено — польза потеряна (%s)" % now
			elif item.upgrading():
				var paused: bool = not game.camp.developing()
				text = "Улучшение до ур. %d · %s%s" % [item.level + 1, clock(item.upgrade_left), " · пауза: палатка разрушена" if paused else ""]
			elif item.maxed():
				text = "%s · максимум" % now
			else:
				var next := item.next()
				text = "Сейчас: %s\nУр. %d: %s · %s" % [now, item.level + 1, next.benefit, clock(next.build_seconds)]
		row.line.text = text
		var upgrade: Button = row.upgrade
		var blocked: String = game.camp.upgrade_block(id)
		var price: int = game.camp.upgrade_cost(id)
		if blocked == "" and not game.economy.can_afford(price):
			blocked = "Нужно $%d" % price
		upgrade.text = "Улучшить · $%d" % price if not item.maxed() and not item.upgrading() else ("Идёт улучшение" if item.upgrading() else "Максимум")
		upgrade.disabled = blocked != ""
		upgrade.tooltip_text = blocked
		var repair: Button = row.repair
		var fix_block: String = game.camp.repair_block(id)
		var fix_price: int = game.structure_repair_price(id)
		if fix_block == "" and not game.economy.can_afford(fix_price):
			fix_block = "Нужно $%d" % fix_price
		repair.visible = id != CampState.FENCE and item.hp < item.max_hp   # the fence is repaired in place, with E
		repair.text = "Восстановить · $%d" % fix_price
		repair.disabled = fix_block != ""
		repair.tooltip_text = fix_block

func refresh_shop() -> void:
	for key in gear:
		var entry: Dictionary = gear[key]
		if entry.page != tab:
			continue
		var act: Button = entry.act
		var kind: String = key.get_slice(":", 0)
		var id: String = key.get_slice(":", 1)
		var blocked := ""
		match kind:
			"weapon":
				var spec: Dictionary = Rules.WEAPONS[id]
				var owned: bool = game.weapons.has(id)
				blocked = game.weapon_block(id)
				entry.line.text = blocked if blocked != "" and not owned else hud.weapon_hint(id)
				act.text = "В руках" if id == game.weapon else ("Взять" if owned else "$%d" % game.weapon_price(id))
				act.disabled = id == game.weapon or blocked != ""
			"ammo":
				entry.card.visible = game.weapons.has(id)
				if not entry.card.visible:
					continue
				blocked = game.ammo_block(id)
				entry.line.text = "Запас %d / %d%s" % [game.reserve(id), game.reserve_cap(id), "" if blocked == "" else " · " + blocked]
				act.text = "$%d" % game.ammo_price(id)
				act.disabled = blocked != ""
			"vest":
				blocked = game.armor_block()
				entry.line.text = "Броня %d / %d · +%d%s" % [ceili(game.armor), int(game.economy.config.armor_cap), int(game.economy.config.vest_armor), "" if blocked == "" else " · " + blocked]
				act.text = "$%d" % game.economy.vest_price(float(game.camp_effect("supply", "discount", 0.0)))
				act.disabled = blocked != ""
			"medkit":
				blocked = game.medkit_block()
				entry.line.text = "С собой %d / %d · +%d HP сама, когда здоровья < %d%%%s" % [game.medkits, game.economy.config.medkit_max, int(game.economy.config.medkit_heal), roundi(game.economy.config.medkit_trigger * 100.0), "" if blocked == "" else " · " + blocked]
				act.text = "$%d" % game.economy.config.medkit_price
				act.disabled = blocked != ""
		act.tooltip_text = blocked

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
		var status := "На посту" if state == "alive" else "Погиб — можно нанять заново" if state == "dead" else "Свободен"
		entry.line.text = "%s\n%s%s" % [String(def.get("effect", "")), status, " · " + blocked if blocked != "" and state != "alive" else ""]
		act.text = "На месте" if state == "alive" else "Нанять · $%d" % price
		act.disabled = state == "alive" or blocked != "" or not game.economy.can_afford(price)
		act.tooltip_text = blocked if blocked != "" else ("Нужно $%d" % price if not game.economy.can_afford(price) else "")
