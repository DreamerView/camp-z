extends SceneTree

class LanStub extends CoopClient:
	var request := {}
	var lan_at_request := false
	var verified := false
	var starts := 0
	func start_run() -> void:
		starts += 1
	var actions: Array[String] = []
	func open(message: Dictionary, _reset_budget := true) -> void:
		request = message.duplicate()
		lan_at_request = lan_only
		actions.append("%s:%s" % [message.t, lan_only])
	func leave() -> void:
		actions.append("leave:%s" % lan_only)
		super.leave()
	func lan_ready() -> bool:
		return verified

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	if menu.profile_page.visible:
		menu.close_profile()
	var client := LanStub.new()
	menu.coop = client
	menu.add_child(client)
	client.room_changed.connect(menu.refresh_coop)
	client.started.connect(menu.start_coop)
	menu.open_coop()
	menu.coop_page.find_child("OpenLanRooms", true, false).pressed.emit()
	assert(menu.coop_view == menu.CoopPage.LAN and client.lan_at_request and client.request.t == "list")
	assert(menu.coop_lan_create.is_visible_in_tree() and not menu.coop_join_form.is_visible_in_tree())
	var id := "0123456789abcdef0123456789abcdef"
	menu.show_public_rooms([{"id":id,"players":1,"limit":8,"active":false}], "")
	menu.coop_lan_create.pressed.emit()
	if menu.profile_page.visible:
		menu._save_player_name("Лесник")
	assert(client.lan_at_request and client.request.t == "create" and not client.request.private and client.request.preferred_code.is_empty())
	client.room_id = id
	client.on_control({"t":"room","you":1,"host":1,"code":"","started":false,
		"players":[{"id":1,"name":"Host","hero":"ranger"}]})
	assert(menu.hero_page.is_visible_in_tree() and not menu.hero_play.disabled, "LAN host does not need any guests")
	menu.play_selected()
	assert(client.starts == 0 and menu.utility.visible, "choosing a hero opens the season step")
	menu.utility_body.find_child("Season_winter", true, false).pressed.emit()
	assert(client.starts == 1 and menu.coop_play_confirmed and client.room_season == 2)
	menu.close_coop()
	assert(not client.lan_only and client.actions[-1] == "leave:true")
	menu.open_coop()
	menu.show_coop_view(menu.CoopPage.BROWSE)
	assert(not client.lan_at_request and client.request.t == "list" and not menu.coop_lan_create.is_visible_in_tree())
	menu.back_coop()
	menu.show_coop_view(menu.CoopPage.LAN)
	menu.show_public_rooms([{"id":id,"players":1,"limit":8,"active":true},
		{"id":"1234567890abcdef1234567890abcdef","players":1,"limit":8,"active":false}], "")
	assert(menu.coop_list.get_item_text(0).contains("Идёт игра") and not menu.coop_list.is_item_disabled(0))
	assert(menu.coop_list.get_item_text(1).contains("В ожидании"))
	menu.coop_list.select(0)
	menu.coop_list.item_selected.emit(0)
	menu.coop_list_join.pressed.emit()
	assert(client.lan_at_request and client.request.t == "join_public" and client.request.room == id)
	client.room_id = id
	client.on_control({"t":"room","you":2,"host":1,"code":"","started":true,
		"players":[{"id":1,"name":"Host","hero":"ranger"},{"id":2,"name":"Guest","hero":"engineer"}]})
	assert(menu.hero_page.is_visible_in_tree() and menu.hero_play.disabled)
	menu.play_selected()
	assert(not menu.coop_play_confirmed, "LAN game must not start on discovery alone")
	menu.back_from_heroes()
	assert(menu.coop_room.is_visible_in_tree() and menu.coop_lan_invite.is_visible_in_tree() and not menu.coop_share.is_visible_in_tree())
	assert(menu.coop_link.text.is_empty())
	for label in menu.coop_players.find_children("*", "Label", true, false):
		assert(label.text != "Host", "unverified peer identity stays hidden")
	client.verified = true
	menu.open_heroes()
	assert(not menu.hero_play.disabled, "confirmed LAN path unlocks hero confirmation")
	menu.close_coop()
	assert(not client.lan_only and client.actions[-1] == "leave:true")
	menu.coop = null
	menu.open_coop()
	menu.show_coop_view(menu.CoopPage.LAN)
	assert(menu.coop_status.text.contains("браузер с WebRTC") and menu.coop_pending.is_empty(), "native build shows a clear limitation instead of fetching")
	print("PASS LAN menu: solo host launch, active room selection, guest readiness, privacy, no code, native limitation")
	quit()
