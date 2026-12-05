extends SceneTree
# The still start menu (boot.tscn): it shows before anything of the game is loaded, builds the game behind
# itself, "Начать игру" before the end brings up the loading screen and the run starts by itself; pressed once
# everything is loaded, it goes straight in.
func _initialize() -> void:
	verify.call_deferred()

func boot() -> Node:
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	return menu

func verify() -> void:
	var menu := boot()
	assert(not menu.content.pending, "desktop: one pack, nothing to download")
	assert(menu.game == null, "the menu shows before the game is built")
	assert(not ResourceLoader.has_cached("res://assets/camp/level_1.tscn"), "the menu loads nothing of the game")
	var hero_buttons := 0
	for node in menu.card.find_children("Hero_*", "Button", true, false):
		hero_buttons += 1
	assert(hero_buttons == 3, "three hero cards")
	for i in 5:
		await process_frame
	assert(menu.game != null and menu.game.behind_menu and not menu.game.ui.visible, "the game is built behind the menu, its HUD hidden")
	assert(not menu.game.streamed(), "and still streaming")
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
	assert(menu.game.active and menu.game.streamed() and menu.game.ui.visible, "the run starts once loading is done")
	await create_timer(1.0).timeout
	assert(not menu.loading.visible and not is_instance_valid(menu.layer), "loading screen gone, the menu freed")
	menu.queue_free()
	await process_frame
	# pressed after everything is loaded: straight in, no loading screen
	var second := boot()
	for i in 900:
		if second.game != null and second.game.streamed():
			break
		await process_frame
	second.choose_hero("ranger")
	second.start()
	assert(second.game.active and not second.loading.visible and second.game.hero_id == "ranger", "straight into the run")
	second.game.choose_hero("engineer")         # keep the saved hero as the other checks expect
	print("PASS menu: still picture first, game built behind it, loading screen when early, straight in when loaded, hero kept")
	quit()
