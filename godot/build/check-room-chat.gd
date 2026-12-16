extends SceneTree
const Client = preload("res://scripts/net/coop_client.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var c := Client.new()
	root.add_child(c)
	c.me = 1
	c.players = {1: {"name": "Хост"}, 2: {"name": "Гость"}}
	var chat := []
	var events := []
	c.chat_received.connect(func(id: int, text: String): chat.append([c.player_name(id), text]))
	c.event_received.connect(func(_id: int, event: Dictionary): events.append(event))
	c.on_game_payload(Client.EVENT, 2, var_to_bytes({"t": "room_chat", "text": "  [b]Привет[/b]\nкоманда  ", "name": "Fake"}))
	assert(chat == [["Гость", "[b]Привет[/b] команда"]], "derive sender from room roster and normalize text")
	c.on_game_payload(Client.EVENT, 2, var_to_bytes({"t": "room_chat", "text": "too fast"}))
	c.on_game_payload(Client.EVENT, 99, var_to_bytes({"t": "room_chat", "text": "unlisted sender"}))
	c.on_game_payload(Client.EVENT, 1, var_to_bytes({"t": "room_chat", "text": "я".repeat(161)}))
	c.on_game_payload(Client.TO_HOST, 1, var_to_bytes({"t": "room_chat", "text": "wrong channel"}))
	assert(chat.size() == 1 and events.is_empty(), "reject invalid chat and keep it out of gameplay")
	c.on_game_payload(Client.EVENT, 2, var_to_bytes({"t": "other_game_event"}))
	assert(events.size() == 1)
	print("PASS room chat: roster attribution, sanitization, bounds, cooldown and event isolation")
	quit()
