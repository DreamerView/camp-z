extends SceneTree

class RoomStub extends CoopClient:
	var request := {}
	var start_count := 0
	func open(message: Dictionary, _reset_budget := true) -> void:
		request = message.duplicate()
	func set_hero(hero: String) -> void:
		super.set_hero(hero)
		apply_profile(me, {"hero": hero})
	func start_run() -> void:
		start_count += 1
		on_control({"t": "started"})

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	if menu.profile_page.visible:
		menu.close_profile() # Enter the specific network route this probe exercises.
	for i in 12:
		await process_frame
	var client := RoomStub.new()
	menu.coop = client
	menu.add_child(client)
	client.room_changed.connect(menu.refresh_coop)
	client.started.connect(menu.start_coop)
	var id := "0123456789abcdef0123456789abcdef"
	menu.open_coop()
	menu.show_coop_view(menu.CoopPage.JOIN)
	menu.join_room("042381")
	assert(menu.profile_page.visible and client.request.is_empty(), "no network join until the first name prompt is answered")
	menu.close_profile()
	assert(menu.coop_join_form.is_visible_in_tree() and client.request.is_empty(), "Back does not start a connection")
	menu.join_room("042381")
	menu._save_player_name("  Лесник  ")
	assert(client.request.name == "Лесник" and not menu.profile_page.visible)
	menu.close_coop()
	menu.open_coop()
	client.request.clear()
	assert(client.request.is_empty() and menu.coop_hub.visible, "no discovery request until Browse is chosen")
	menu.coop_page.find_child("BrowseRooms", true, false).pressed.emit()
	assert(client.request.t == "list" and menu.coop_catalog.visible and not menu.coop_create_form.visible)
	menu.show_public_rooms([{"id":id,"players":1,"limit":8,"active":true},
		{"id":"1234567890abcdef1234567890abcdef","players":8,"limit":8,"active":false}], "next-room")
	assert(menu.coop_list.item_count == 2 and menu.coop_list.is_item_disabled(1) and menu.coop_next.visible)
	assert(menu.coop_list_join.disabled and client.request.t == "list")
	menu.coop_list.select(0)
	menu.coop_list.item_selected.emit(0)
	assert(not menu.coop_list_join.disabled and client.request.t == "list", "selecting a room does not connect")
	menu.coop_list_join.pressed.emit()
	assert(client.request.t == "join_public" and client.request.room == id and menu.coop_list_join.disabled)
	menu.back_coop()
	assert(menu.coop_hub.visible and menu.coop_pending.is_empty())
	menu.coop_page.find_child("OpenCreateRoom", true, false).pressed.emit()
	assert(menu.coop_create_form.visible and not menu.coop_join_form.visible and menu.coop_private)
	menu.coop_create_button.pressed.emit()
	assert(client.request.t == "create" and client.request.private and client.request.preferred_code.is_empty() and client.request.name == "Лесник")
	menu.back_coop()
	menu.coop_page.find_child("OpenCreateRoom", true, false).pressed.emit()
	menu.coop_create_code.text = "042381"
	menu.coop_create_button.pressed.emit()
	assert(client.request.private and client.request.preferred_code == "042381")
	menu.back_coop()
	menu.coop_page.find_child("OpenCreateRoom", true, false).pressed.emit()
	menu.coop_create_code.text = "123"
	menu.coop_create_button.pressed.emit()
	assert(menu.coop_pending.is_empty() and menu.coop_status.text.begins_with("Свой код"))
	menu.set_coop_mode(0)
	menu.coop_create_button.pressed.emit()
	assert(not client.request.private and client.request.preferred_code.is_empty())
	menu.back_coop()
	menu.back_coop()
	assert(menu.home.visible)
	for route in ["code", "invite", "public", "public_link"]:
		menu.open_coop()
		if route == "public":
			menu.show_coop_view(menu.CoopPage.BROWSE)
			menu.show_public_rooms([{"id":id,"players":1,"limit":8,"active":true}], "")
		else:
			menu.show_coop_view(menu.CoopPage.JOIN)
		match route:
			"code": menu.join_room("042381")
			"invite": menu.join_room("https://dreamerview.github.io/camp-z/?room=042381")
			"public": menu.join_public_room(id)
			"public_link": menu.join_room("https://dreamerview.github.io/camp-z/?public_room=" + id)
		var public_room: bool = route.begins_with("public")
		assert(client.request.t == ("join_public" if public_room else "join"))
		assert(client.request.room == (id if public_room else "042381") and client.request.name == "Лесник")
		client.room_id = id
		client.on_control({"t":"room","you":2,"host":1,"code":"" if public_room else "042381",
			"started":true,"players":[{"id":1,"name":"Host","hero":"ranger"},{"id":2,"name":"Guest","hero":"engineer"}]})
		assert(menu.hero_page.visible and not menu.waiting and not menu.game.active and not menu.coop_play_confirmed)
		menu.back_from_heroes()
		assert(menu.coop_room.is_visible_in_tree() and menu.coop_go.visible)
		assert(menu.coop_code_big.is_visible_in_tree() == not public_room, "only invite-only rooms have a code")
		menu.open_heroes()
		menu.close_coop()
	client.room_id = id
	menu.open_coop()
	client.on_control({"t":"room","you":2,"host":1,"code":"042381","started":false,
		"players":[{"id":1,"name":"Host","hero":"ranger"},{"id":2,"name":"Guest","hero":"engineer"}]})
	menu.choose_hero("woman_doctor")
	assert(menu.game.hero_id == "woman_doctor" and client.players[2].hero == "woman_doctor")
	menu.play_selected()
	assert(not menu.coop_play_confirmed and menu.utility.visible and not menu.game.active)
	assert(menu.season_wait_label.text == "Хост ещё не выбрал сезон.")
	assert(menu.utility_body.find_child("Season_winter", true, false) == null, "guests cannot change the room season")
	menu.utility_body.find_child("SeasonJoin", true, false).pressed.emit()
	assert(menu.coop_play_confirmed and menu.season_join_button.disabled and not menu.waiting)
	client.on_control({"t":"started"})
	assert(not menu.waiting and not menu.game.active, "a late START announcement must not flash a local season")
	var host_wire := "11111111111111111111111111111111"
	var other_wire := "22222222222222222222222222222222"
	client.relay_ids[host_wire] = 1
	client.relay_ids[other_wire] = 3
	client.players[3] = {"id":3,"name":"Other","hero":"ranger"}
	var profile := {"v": CoopClient.VERSION, "name": "Other", "hero": "ranger", "room_season": 1}
	var packet := PackedByteArray([CoopClient.PROFILE])
	packet.append_array(var_to_bytes(profile))
	client.receive_relay_payload({3: other_wire.to_utf8_buffer(), 4: packet})
	assert(client.room_season == -1, "a guest cannot set the season")
	profile["name"] = "Host"
	profile["room_season"] = 2
	packet = PackedByteArray([CoopClient.PROFILE])
	packet.append_array(var_to_bytes(profile))
	client.receive_relay_payload({3: host_wire.to_utf8_buffer(), 4: packet})
	for i in 125:
		if menu.game.active: break
		await process_frame
	assert(menu.game.active and menu.game.hero_id == "woman_doctor")
	assert(menu.game.world.season == 2, "guest sees the host season before gameplay")
	menu.game.save_options()
	assert(menu.game.World.WorldSeason.load_choice(menu.game.settings) == 0, "guest options keep their local season")
	var peers: RemotePlayers = menu.game.coop_players
	var frame := peers.own_state()
	frame[28] = peers.HERO_WIRE.find("ranger")
	peers.on_state(1, frame)
	var host: RemotePlayers.Remote = peers.remotes[1]
	assert(host.model.is_visible_in_tree() and host.hero == "ranger")
	frame[28] = peers.HERO_WIRE.find("woman_ranger")
	peers.on_state(1, frame)
	assert(host.model.is_visible_in_tree() and host.hero == "woman_ranger", "model follows the host's selected hero")
	print("PASS coop routes, room creation, explicit list join; entry: code, invite, public catalog and public link, no auto-start, confirmed play and model swap")
	client.leave()
	quit()
