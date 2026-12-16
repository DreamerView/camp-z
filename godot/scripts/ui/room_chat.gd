extends Control
## Plain-text room chat. A private feed bound to the current match; no persistence.

var game
var peer
var toggle_button := Button.new()
var panel := PanelContainer.new()
var entry := LineEdit.new()
var feed := RichTextLabel.new()
var lines: Array[String] = []
var unread := 0
var room_key := ""

func setup(source) -> void:
	game = source
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	refresh_button()
	toggle_button.focus_mode = Control.FOCUS_NONE
	toggle_button.custom_minimum_size.y = 42
	toggle_button.pressed.connect(toggle)
	add_child(toggle_button)
	add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	feed.bbcode_enabled = false
	feed.scroll_following = true
	feed.custom_minimum_size.y = 112
	stack.add_child(feed)
	var row := HBoxContainer.new()
	stack.add_child(row)
	entry.placeholder_text = "Сообщение комнате…"
	entry.max_length = 160
	entry.custom_minimum_size.y = 44
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.text_submitted.connect(func(_value): submit())
	entry.gui_input.connect(on_entry_input)
	row.add_child(entry)
	var send := Button.new()
	send.text = "➤"
	send.tooltip_text = "Отправить"
	send.focus_mode = Control.FOCUS_NONE
	send.pressed.connect(submit)
	row.add_child(send)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Закрыть чат"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): close_chat(true))
	row.add_child(close)
	panel.hide()
	hide()
	resized.connect(layout)
	layout()

func refresh_button() -> void:
	var caption := "Чат" if game.ui.has_touch else "Чат [Enter]"
	toggle_button.text = caption + (" · %d" % unread if unread > 0 else "")

func layout() -> void:
	var width := minf(412.0, maxf(190.0, size.x - 24.0))
	toggle_button.position = Vector2(size.x - 126, 106)
	toggle_button.size.x = 114
	panel.position = Vector2(maxf(8.0, size.x - width - 12), 150)
	panel.size.x = width

func bind_peer(client) -> void:
	if client == peer:
		return
	if is_instance_valid(peer):
		peer.chat_received.disconnect(on_message)
		peer.leaving.disconnect(clear)
	clear()
	peer = client
	if peer != null:
		peer.chat_received.connect(on_message)
		peer.leaving.connect(clear)

func available() -> bool:
	return game.active and not game.paused and not game.camp_menu_open 		and not game.ui.portrait and game.perk_choices.is_empty() 		and is_instance_valid(peer) and peer.in_room()

func sync() -> void:
	visible = available()
	if not visible and panel.visible:
		close_chat(false)

func is_open() -> bool:
	return panel.visible

func toggle() -> void:
	if panel.visible:
		close_chat(true)
	elif available():
		panel.show()
		mouse_filter = Control.MOUSE_FILTER_STOP
		unread = 0
		refresh_button()
		game.firing = false
		game.shoulder_aim = false
		game.look_finger = -1
		game.ui.reset_touch()
		game._sync_browser_pointer_prompt()
		game.release_mouse()
		entry.grab_focus()
		entry.edit()

func key_event(event: InputEvent) -> bool:
	if not event is InputEventKey or not event.pressed or event.echo:
		return false
	if panel.visible and event.physical_keycode == KEY_ESCAPE:
		close_chat(true)
		return true
	if not panel.visible and available() and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]:
		toggle()
		return true
	return panel.visible

func on_entry_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close_chat(true)

func close_chat(recapture: bool) -> void:
	if not panel.visible:
		return
	entry.release_focus()
	panel.hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	game._sync_browser_pointer_prompt()
	if recapture and available():
		game.capture_mouse()

func clear() -> void:
	room_key = ""
	lines.clear()
	unread = 0
	refresh_button()
	feed.clear()
	entry.clear()
	close_chat(false)

func submit() -> void:
	if not available() or not panel.visible:
		return
	if peer.send_chat(entry.text):
		entry.clear()
		entry.grab_focus()
		entry.edit()

func on_message(from: int, message: String) -> void:
	var key := str(peer.room_id) if not str(peer.room_id).is_empty() else str(peer.code)
	if not room_key.is_empty() and room_key != key:
		clear()
	room_key = key
	lines.append(peer.player_name(from) + ": " + message)
	if lines.size() > 24:
		lines.pop_front()
	feed.text = "\n".join(lines)
	if from != peer.me and not panel.visible:
		unread = mini(unread + 1, 24)
		refresh_button()
