extends SceneTree
# The start menu (boot.tscn): a still picture first with nothing of the game loaded, then the game is built behind
# the card and the picture fades into the live camp with the hero, the card shows the loading share; "Начать игру"
# before the end brings up the loading screen and the run starts by itself, pressed once everything is loaded it
# goes straight in.
func _initialize() -> void:
	verify.call_deferred()

func boot() -> Node:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	return menu

func menu_hero(game) -> bool:
	for child in game.field.get_children():
		if child.get_meta("menu_hero", false):
			return true
	return false

func verify() -> void:
	var menu := boot()
	assert(not menu.content.pending(), "desktop: one pack, nothing to download")
	assert(menu.game == null and is_instance_valid(menu.picture), "the still picture shows before the game is built")
	assert(not ResourceLoader.has_cached("res://assets/camp/level_1.tscn"), "the still menu loads nothing of the game")
	assert(menu.card.find_children("Hero_*", "Button", true, false).size() == 3, "three hero cards")
	assert(menu.meter_label.text.begins_with("Загрузка игры"), menu.meter_label.text)
	# the graphics choice is there before the game: saved, then taken by the game once it is up
	var graphics: Button = null
	for b in menu.card.find_children("*", "Button", true, false):
		if b.text.begins_with("Графика"):
			graphics = b
	assert(graphics != null, "graphics button on the start menu")
	var saved := str(menu.settings.get_value("options", "quality", "auto"))
	menu.settings.set_value("options", "quality", "auto")
	graphics.pressed.emit()
	assert(menu.settings.get_value("options", "quality") == "high" and graphics.text == "Графика: Высокая", graphics.text)
	for i in Quality.CHOICES.size() - 1:
		graphics.pressed.emit()
	assert(menu.settings.get_value("options", "quality") == "auto", "the cycle comes back to auto")
	menu.settings.set_value("options", "quality", saved)
	menu.settings.save(menu.SAVE_PATH)
	for i in 5:
		await process_frame
	assert(menu.game != null and menu.game.behind_menu and not menu.game.ui.visible, "the game is built behind the card, its HUD hidden")
	assert(menu_hero(menu.game), "the live menu shows the hero")
	var before := String(menu.game.quality.choice)
	graphics.pressed.emit()
	assert(menu.game.quality.choice == Quality.CHOICES[(Quality.CHOICES.find(before) + 1) % Quality.CHOICES.size()], "once built, the menu drives the game's Quality")
	for i in Quality.CHOICES.size() - 1:
		graphics.pressed.emit()
	assert(menu.game.quality.choice == before)
	assert(not menu.game.loaded() and menu.loading_progress() < 1.0)
	# pressed early: loading screen, then the run by itself
	menu.start()
	assert(menu.waiting and menu.loading.showing() and not menu.game.active)
	var share := 0.0
	for i in 900:
		if menu.game.active:
			break
		assert(menu.loading_progress() >= share, "the bar never goes back")
		share = menu.loading_progress()
		await process_frame
	assert(menu.game.active and menu.game.loaded() and menu.game.ui.visible, "the run starts once loading is done")
	assert(not menu_hero(menu.game), "the menu hero leaves with the menu")
	await create_timer(1.0).timeout
	assert(not menu.loading.visible and not is_instance_valid(menu.layer), "loading screen gone, the menu freed")
	menu.queue_free()
	await process_frame
	# pressed after everything is loaded: straight in, no loading screen
	var second := boot()
	for i in 1500:
		if second.ready_to_play():
			break
		await process_frame
	await create_timer(1.5).timeout
	assert(not is_instance_valid(second.picture), "the picture faded into the live camp")
	assert(second.meter_label.text == "Игра загружена" and not second.meter.visible, second.meter_label.text)
	second.choose_hero("ranger")
	second.start()
	assert(second.game.active and not second.loading.visible and second.game.hero_id == "ranger", "straight into the run")
	second.game.choose_hero("engineer")         # keep the saved hero as the other checks expect
	print("PASS menu: still picture first, graphics choice before and after the game is built, live camp with the hero once built, loading share, loading screen when early, straight in when loaded")
	quit()
