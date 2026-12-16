extends PanelContainer
## Pause menu scoreboard. Uses the existing player state and the existing
## transport probes; no polling while the overlay is closed.
const Style = preload("res://scripts/interface_style.gd")
const Rules = preload("res://scripts/rules.gd")
const TouchScroll = preload("res://scripts/menu_touch_scroll.gd")
const Net = CoopClient.Hybrid
const ROUTES := ["", "LAN", "WebRTC", "Relay"]
const UPDATE_SECONDS := 0.25
const STATS_STALE_MS := 3000
const BREAKPOINT := 680.0

class PlayerRow:
	var panel: PanelContainer
	var title: Label
	var badge: Label
	var network: Label
	var health: Label
	var armor: Label
	var weapon: Label

var game: Node
var count: Label
var note: Label
var roster: VBoxContainer
var rows := {}
var shown_order: Array[int] = []
var update_in := 0.0

static func mount(hud) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "MatchPauseScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	hud.overlay.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14)
	TouchScroll.attach(scroll)

	var layout := BoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var actions := Style.column(layout, 0)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card = new()
	card.name = "MatchTeam"
	card.game = hud.game
	card.add_theme_stylebox_override("panel", Style.flat(Style.SURFACE, 14, 11))
	layout.add_child(card)
	# Wider displays keep a classic side panel; portrait stacks controls above
	# the team, with a single wheel/swipe surface and no hidden actions.
	var reflow := func():
		var width: float = hud.overlay.size.x - 28.0
		var narrow := width < BREAKPOINT
		layout.vertical = narrow
		layout.add_theme_constant_override("separation", 14 if narrow else 24)
		actions.custom_minimum_size.x = 0 if narrow else 295
		card.custom_minimum_size.x = 0 if narrow else minf(400.0, width * 0.51)
		card.size_flags_vertical = Control.SIZE_FILL if narrow else Control.SIZE_SHRINK_CENTER
	hud.overlay.resized.connect(reflow, CONNECT_DEFERRED)
	scroll.tree_exiting.connect(func(): hud.overlay.resized.disconnect(reflow))
	reflow.call()
	return actions

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var content := Style.column(self, 6)
	var heading := Style.row(content, 8)
	Style.glyph(heading, "squad", 22, Style.ORANGE)
	Style.text(heading, "Игроки", 25, Style.LIGHT, true, 700).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count = Style.text(heading, "", 16, Style.SOFT, true)
	count.name = "PlayerCount"
	note = Style.paragraph(content, "Пинг до хоста · по игровому соединению", 13, Style.MUT)
	roster = Style.column(content, 4)
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()

func _sync_visibility() -> void:
	set_process(is_visible_in_tree())
	if is_processing():
		refresh()
		update_in = UPDATE_SECONDS

func _process(delta: float) -> void:
	update_in -= delta
	if update_in <= 0.0:
		update_in = UPDATE_SECONDS
		refresh()

func refresh() -> void:
	var peer: CoopClient = game.coop_peer
	var ids: Array[int] = []
	if is_instance_valid(peer) and peer.in_room():
		# Keep your row at the top, then the host, then stable join/id order.
		ids.assign(peer.players.keys())
		ids.sort()
		if ids.has(peer.host):
			ids.erase(peer.host)
			ids.push_front(peer.host)
		ids.erase(peer.me)
		ids.push_front(peer.me)
	if ids != shown_order:
		for id in shown_order:
			if not ids.has(id):
				var old: PlayerRow = rows[id]
				roster.remove_child(old.panel)
				old.panel.queue_free()
				rows.erase(id)
		for i in ids.size():
			var id := ids[i]
			if not rows.has(id):
				rows[id] = make_row(id)
			roster.move_child(rows[id].panel, i)
		shown_order = ids
	count.text = "%d / %d" % [ids.size(), peer.room_size] if not ids.is_empty() else "—"
	note.text = ("Пинг между вами и игроком" if peer.is_host() else "Пинг между игроком и хостом") if not ids.is_empty() else "Восстанавливаем соединение…"
	if ids.is_empty():
		return
	var remotes: Dictionary = game.coop_players.remotes if is_instance_valid(game.coop_players) else {}
	var now := Time.get_ticks_msec()
	for id in ids:
		update_row(rows[id], peer, id, remotes.get(id), now)

func make_row(id: int) -> PlayerRow:
	var item := PlayerRow.new()
	item.panel = Style.box(roster, Style.flat(Style.TILE, 9, 4))
	item.panel.name = "Player_%d" % id
	var body := Style.column(item.panel, 1)
	var main := Style.row(body, 7)
	item.title = Style.text(main, "", 17, Style.LIGHT, true, 700)
	item.title.name = "PlayerName"
	item.title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.badge = Style.text(main, "", 13, Style.ORANGE, true)
	item.badge.name = "PlayerRole"
	item.network = Style.text(main, "", 14, Style.SOFT, true)
	item.network.name = "Connection"
	var kit := Style.row(body, 6)
	Style.glyph(kit, "heart", 13, Style.MOSS)
	item.health = Style.text(kit, "", 14, Style.MOSS, true)
	item.health.name = "Health"
	item.health.custom_minimum_size.x = 45
	Style.glyph(kit, "shield", 13, Style.ARMOR)
	item.armor = Style.text(kit, "", 14, Style.ARMOR, true)
	item.armor.name = "Armor"
	item.armor.custom_minimum_size.x = 25
	Style.gap(kit, 3)
	Style.glyph(kit, "weapon", 13, Style.SOFT)
	item.weapon = Style.text(kit, "", 14, Style.SOFT, true)
	item.weapon.name = "Weapon"
	item.weapon.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.weapon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return item

func update_row(item: PlayerRow, peer: CoopClient, id: int, remote: RemotePlayers.Remote, now: int) -> void:
	var self_row := id == peer.me
	var host_row := id == peer.host
	var fresh := remote != null and remote.state_at >= 0 and now - remote.state_at < STATS_STALE_MS
	var hp := -1
	var armor := -1
	var weapon := ""
	if self_row:
		hp = maxi(1, roundi(clampf(game.hero_hp / maxf(1.0, game.hero_max_hp), 0.0, 1.0) * 100.0)) if game.hero_hp > 0 else 0
		armor = ceili(game.armor)
		weapon = game.weapon
	elif fresh:
		hp = remote.hp_percent
		armor = int(remote.armor) if remote.armor_known else -1
		weapon = remote.weapon
	item.title.text = game.player_display_name() if self_row else peer.player_name(id)
	item.badge.text = ("Вы · Хост" if host_row else "Вы") if self_row else ("Хост" if host_row else "")
	item.badge.visible = not item.badge.text.is_empty()
	item.health.text = "%d%%" % hp if hp >= 0 else "—"
	item.armor.text = str(armor) if armor >= 0 else "—"
	item.weapon.text = "Погиб" if hp == 0 else str(Rules.WEAPONS.get(weapon, {}).get("title", "—"))
	var health_color := Style.SALMON if hp >= 0 and hp < 30 else Style.MOSS
	if item.health.get_theme_color("font_color") != health_color:
		item.health.add_theme_color_override("font_color", health_color)

	var path := Vector2i(Net.Route.UNKNOWN, -1)
	if self_row and not host_row:
		path = peer.peer_network(peer.host)
	elif not self_row and (peer.is_host() or host_row):
		path = peer.peer_network(id)
	elif not self_row and fresh:
		path = remote.host_network
	item.network.text = "%s · %s" % [ROUTES[path.x], "%d мс" % path.y if path.y >= 0 else "—"] if path.x != Net.Route.UNKNOWN else "—"
	var ping_color := Style.SOFT if path.y < 0 else (Style.MOSS if path.y <= 100 else (Style.ORANGE if path.y <= 200 else Style.SALMON))
	if item.network.get_theme_color("font_color") != ping_color:
		item.network.add_theme_color_override("font_color", ping_color)
