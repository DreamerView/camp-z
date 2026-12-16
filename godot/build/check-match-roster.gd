extends SceneTree

const Net = CoopClient.Hybrid
const Rules = preload("res://scripts/rules.gd")

class Peer:
	extends CoopClient
	var direct_for := {}
	func peer_network(id: int) -> Vector2i:
		return direct_for.get(id, Vector2i(Hybrid.Route.UNKNOWN, -1))

var failures := 0

func _initialize() -> void:
	verify.call_deferred()

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL roster: ", why)

func label(panel: Node, id: int, key: String) -> String:
	return panel.find_child("Player_%d" % id, true, false).find_child(key, true, false).text

func verify() -> void:
	var boot = load("res://boot.tscn").instantiate()
	root.add_child(boot)
	for _i in 120:
		if boot.game != null:
			break
		await process_frame
	var game = boot.game
	if game == null:
		printerr("FAIL: game did not boot")
		quit(1)
		return
	game.start_game()
	game.set_pause(true)
	check(game.ui.overlay.find_child("MatchTeam", true, false) == null, "solo pause unchanged")
	game.set_pause(false)
	var c := Peer.new()
	root.add_child(c)
	c.me = 1
	c.host = 1
	c.room_started = true
	c.players = {1: {"name": "Host", "hero": "engineer"}, 2: {"name": "Второй", "hero": "ranger"},
		3: {"name": "Сосед", "hero": "ranger"}}
	c.direct_for = {2: Vector2i(Net.Route.WEBRTC, 24), 3: Vector2i(Net.Route.RELAY, 148)}
	game.join_coop(c)
	game.start_game()
	game.armor = 50.0
	game.hero_hp = game.hero_max_hp * 0.75
	var players: RemotePlayers = game.coop_players
	var normal := players.own_state()
	check(normal.size() == 29, "host keeps old packet size")
	var status := normal.duplicate()
	status[25] = Rules.WEAPONS.keys().find("m4")
	status.append_array(PackedByteArray([Net.Route.WEBRTC, 21, 0]))
	players.on_state(2, status)
	players.on_state(3, normal)
	game.set_pause(true)
	await process_frame
	await process_frame
	var panel = game.ui.overlay.find_child("MatchTeam", true, false)
	check(panel != null and panel.is_visible_in_tree(), "team appears during actual multiplayer pause")
	if panel == null:
		quit(1)
		return
	check(panel.count.text == "3 / 8", "room count")
	check(label(panel, 1, "PlayerRole") == "Вы · Хост", "host marked on own row")
	check(label(panel, 2, "PlayerName") == "Второй", "profile name from the room")
	check(label(panel, 2, "Connection") == "WebRTC · 24 мс", "host uses its own peer probe")
	check(label(panel, 3, "Connection") == "Relay · 148 мс", "two peers can have different routes")
	check(label(panel, 2, "Health") == "75%" and label(panel, 2, "Armor") == "50" and label(panel, 2, "Weapon") == "Автомат M4", "existing state decodes health, armor and equipped weapon")
	var original: Node = panel.find_child("Player_2", true, false)
	status[24] |= 4
	status[27] = 7
	players.on_state(2, status)
	c.direct_for[2] = Vector2i(Net.Route.RELAY, -1)
	c.players[2].name = "Новый ник"
	for _i in 30:
		await process_frame
		if label(panel, 2, "Weapon") == "Погиб":
			break
	panel.refresh()
	check(label(panel, 2, "Health") == "0%" and label(panel, 2, "Armor") == "7" and label(panel, 2, "Weapon") == "Погиб", "state changes while paused")
	check(label(panel, 2, "Connection") == "Relay · —" and label(panel, 2, "PlayerName") == "Новый ник", "fallback and rename")
	check(panel.find_child("Player_2", true, false) == original, "rows reused instead of rebuilding the menu")

	# Same screen as a guest; only its host is measured locally.
	c.me = 3
	c.direct_for = {1: Vector2i(Net.Route.RELAY, 140)}
	status[24] &= ~4
	players.on_state(2, status)
	panel.refresh()
	check(panel.shown_order == [3, 1, 2], "your row first, then host")
	check(label(panel, 1, "Connection") == "Relay · 140 мс" and label(panel, 2, "Connection") == "WebRTC · 21 мс", "guest sees own host leg and other guest's reported leg")
	var outgoing := players.own_state()
	check(outgoing.size() == 32 and outgoing[29] == Net.Route.RELAY and outgoing.decode_u16(30) == 140, "guest appends optional 3-byte host-link tail")
	players.on_state(2, normal)
	panel.refresh()
	check(label(panel, 2, "Connection") == "—", "old clients do not fabricate a ping")
	c.lan_active = true
	c.direct_for[1] = Vector2i(Net.Route.LAN, 5)
	status[29] = Net.Route.LAN
	players.on_state(2, status)
	panel.refresh()
	check(label(panel, 1, "Connection") == "LAN · 5 мс" and label(panel, 2, "Connection") == "LAN · 21 мс", "LAN displayed separately")
	players.remotes[2].state_at = Time.get_ticks_msec() - 3100
	panel.refresh()
	check(label(panel, 2, "Connection") == "—" and label(panel, 2, "Health") == "—", "stale peer stats clear")
	for i in range(4, 9):
		c.players[i] = {"name": "ДлинноеИмя", "hero": "ranger"}
	panel.refresh()
	check(panel.count.text == "8 / 8" and panel.shown_order.size() == 8, "eight rows fit the room model")
	var scroll: ScrollContainer = game.ui.overlay.find_child("MatchPauseScroll", true, false)
	check(not panel.get_parent().vertical, "side-by-side at desktop width")
	game.ui.overlay.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	game.ui.overlay.size = Vector2(428, 328)
	await process_frame
	await process_frame
	check(panel.get_parent().vertical, "stacked at narrow widths")
	check(scroll.get_v_scroll_bar().max_value > scroll.get_v_scroll_bar().page, "all eight entries remain reachable by scrolling")
	c.players.erase(2)
	c.player_left.emit(2)
	panel.refresh()
	check(panel.find_child("Player_2", true, false) == null and panel.count.text == "7 / 8", "left player removed")
	game.set_pause(false)
	check(not panel.is_visible_in_tree(), "resume closes the roster")
	if failures == 0:
		print("PASS match roster: host, guest, LAN, WebRTC, Relay, old peers, live stats, eight players, narrow scroll, solo")
	quit(1 if failures else 0)
