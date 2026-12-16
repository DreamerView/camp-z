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
	for i in 12:
		await process_frame
	var client := RoomStub.new()
	menu.coop = client
	menu.add_child(client)
	client.room_changed.connect(menu.refresh_coop)
	client.started.connect(menu.start_coop)
	var id := "0123456789abcdef0123456789abcdef"
	for route in ["code", "invite", "public", "public_link"]:
		menu.open_coop(false)
		match route:
			"code": menu.join_room("042381")
			"invite": menu.join_room("https://dreamerview.github.io/camp-z/?room=042381")
			"public": menu.join_public_room(id)
			"public_link": menu.join_room("https://dreamerview.github.io/camp-z/?public_room=" + id)
		var public_room: bool = route.begins_with("public")
		assert(client.request.t == ("join_public" if public_room else "join"))
		assert(client.request.room == (id if public_room else "042381"))
		client.room_id = id
		client.on_control({"t":"room","you":2,"host":1,"code":"" if public_room else "042381",
			"started":true,"players":[{"id":1,"name":"Host","hero":"ranger"},{"id":2,"name":"Guest","hero":"engineer"}]})
		assert(menu.hero_page.visible and not menu.waiting and not menu.game.active and not menu.coop_play_confirmed)
		menu.back_from_heroes()
		assert(menu.coop_room.is_visible_in_tree() and menu.coop_go.visible)
		menu.open_heroes()
		menu.close_coop()
	client.room_id = id
	menu.open_coop(false)
	client.on_control({"t":"room","you":2,"host":1,"code":"042381","started":false,
		"players":[{"id":1,"name":"Host","hero":"ranger"},{"id":2,"name":"Guest","hero":"engineer"}]})
	menu.choose_hero("woman_doctor")
	assert(menu.game.hero_id == "woman_doctor" and client.players[2].hero == "woman_doctor")
	menu.play_selected()
	assert(menu.coop_play_confirmed and menu.hero_play.disabled and not menu.waiting and not menu.game.active)
	client.on_control({"t":"started"})
	for i in 125:
		if menu.game.active: break
		await process_frame
	assert(menu.game.active and menu.game.hero_id == "woman_doctor")
	var peers: RemotePlayers = menu.game.coop_players
	var frame := peers.own_state()
	frame[28] = peers.HERO_WIRE.find("ranger")
	peers.on_state(1, frame)
	var host: RemotePlayers.Remote = peers.remotes[1]
	assert(host.model.is_visible_in_tree() and host.hero == "ranger")
	frame[28] = peers.HERO_WIRE.find("woman_ranger")
	peers.on_state(1, frame)
	assert(host.model.is_visible_in_tree() and host.hero == "woman_ranger", "model follows the host's selected hero")
	print("PASS coop entry: code, invite, public catalog and public link, no auto-start, confirmed play and model swap")
	client.leave()
	quit()
