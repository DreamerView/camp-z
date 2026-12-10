extends SceneTree
## The dev mode (scripts/dev_mode.gd, ADR-0024). Scenarios: off by default (no URL, no command line flag) and only
## Ctrl+Shift+D toggles it; a normal run as before (start money, the pistol, camp level 1, the saved ability level);
## the dev mode on: the run opens everything (money topped up, every weapon with full spare rounds, a full vest and
## medkits, every camp level up to the military outpost and every structure level, built and whole, every ability at
## level 5) and the "DEV" mark is on screen; while it is on nothing is written to the save file (options, records,
## ability XP, the start menu's own saves); the dev mode off: the settings are the file's again and the next normal
## run is exactly the first one.

const Rules = preload("res://scripts/rules.gd")
const Data = preload("res://scripts/ability_config.gd")

var path := "user://check-dev-%d.cfg" % OS.get_process_id()

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	# ---- the way in: nothing asks for it here, only the exact combination toggles it
	assert(not DevMode.asked_by_launch(), "no --dev, no ?dev=1")
	assert(not DevMode.from_launch() and not DevMode.enabled)
	assert(DevMode.is_toggle(key(KEY_D, true, true)))
	assert(not DevMode.is_toggle(key(KEY_D, false, false)) and not DevMode.is_toggle(key(KEY_D, true, false)))
	assert(not DevMode.is_toggle(key(KEY_F, true, true)))

	# ---- a save with progress in it
	var profile := ConfigFile.new()
	profile.set_value("options", "hero", "ranger")
	profile.set_value("options", "sound", false)
	profile.set_value("records", "nights", 3)
	profile.set_value("records", "score", 500)
	profile.set_value("ability.ranger", "xp", 300.0)
	profile.set_value("ability.ranger", "level", 2)
	profile.set_value("story", "ranger_intro", true)
	assert(profile.save(path) == OK)
	var saved := FileAccess.get_file_as_string(path)

	var game = load("res://main.tscn").instantiate()
	game.profile_path = path
	root.add_child(game)
	game.set_physics_process(false)
	game.sound_on = false
	assert(game.find_child("DevMark", false, false) == null, "no mark in a normal session")

	# ---- a normal run
	game.request_start()
	game.start_game()
	var normal := snapshot(game)
	assert(normal.money == int(Rules.heroes()["ranger"].gold))
	assert(normal.weapons == ["pistol"] and normal.camp_level == 1 and normal.armor == 0.0 and normal.medkits == 0)
	assert(normal.ability_level == 2, "the saved ability level")
	assert(not game.dev_run_on)
	game.exit_to_menu()

	# ---- the dev mode on: everything open
	game.set_dev_mode(true)
	assert(DevMode.enabled)
	game.start_game()
	assert(game.dev_run_on)
	assert(game.gold >= DevMode.MONEY_FLOOR)
	for id in Rules.WEAPONS:
		assert(game.weapons.has(id), "%s owned" % id)
		assert(game.weapon_block(id) == "")
		if id != "pistol":
			assert(game.reserve(id) == game.reserve_cap(id) and game.reserve(id) > 0, "%s full spare rounds" % id)
	game.equip("m14")
	assert(game.weapon == "m14" and game.ammo == game.magazine("m14"))
	assert(game.armor == game.economy.config.armor_cap and game.medkits == game.economy.config.medkit_max)
	var camp: CampState = game.camp
	assert(camp.camp_maxed() and camp.camp_level == game.camp_config.max_camp_level() and camp.camp_level >= 3)
	assert(camp.camp_spec().title == "Военный аванпост")
	assert(not camp.camp_building())
	for id in camp.order:
		var item: CampStructure = camp.of(id)
		assert(item.maxed() and not item.upgrading() and item.hp == item.max_hp, "%s at the top, whole" % id)
	var view: Camp = game.camp_level()
	var outpost: Array = view.modules().filter(func(module): return Camp.camp_level_of(module) == 3)
	assert(not outpost.is_empty())
	for module in outpost:
		assert(module.visible, "%s of the outpost shown" % module.name)
	assert(game.ability.level == Data.XP.size())
	for id in Data.LEVELS:
		var probe = preload("res://scripts/hero_ability.gd").new()
		probe.select(id, game.settings)
		assert(probe.level == Data.XP.size(), "%s at level 5" % id)
	assert(game.ability.can_activate(game.ability.now()) or game.ability.id == "engineer")
	# the shop works by its own rules and prices; the wallet is topped up
	assert(game.economy.spend(game.gold - 10))
	assert(game.gold >= DevMode.MONEY_FLOOR, "money topped up")
	game.buy_medkit()
	assert(game.medkits == game.economy.config.medkit_max, "the medkit cap stays")
	# the mark, in a session of main.tscn on its own
	var mark: CanvasLayer = DevMode.make_mark()
	assert(mark.visible and (mark.find_child("Text", true, false) as Label).text == "DEV")
	mark.free()
	# nothing reaches the file: options, ability XP, records, the start menu's saves
	game.toggle_aim()
	game.ability.award(1000.0)
	game.save_options()
	game.score = 99999
	game.night = 30
	game.finish()
	var menu = load("res://scripts/start_menu.gd").new()     # loaded at run time: it names the MusicManager autoload
	menu.settings = game.settings
	menu.save_settings()
	for node in [menu.content, menu.loading, menu.orientation_prompt]:
		node.free()
	menu.free()
	assert(FileAccess.get_file_as_string(path) == saved, "the save file is untouched by the dev mode")
	assert(int(game.settings.get_value("records", "nights", 0)) == 29, "the dev run's record lives in memory only")

	# ---- the dev mode off: the file's settings and the first run again
	game.set_dev_mode(false)
	assert(not DevMode.enabled)
	assert(int(game.settings.get_value("records", "nights", 0)) == 3)
	assert(int(game.settings.get_value("records", "score", 0)) == 500)
	assert(float(game.settings.get_value("ability.ranger", "xp", 0.0)) == 300.0)
	assert(float(game.settings.get_value("ability.doctor", "xp", 0.0)) == 0.0)
	assert(game.ability.level == 2)
	game.request_start()
	game.start_game()
	assert(not game.dev_run_on)
	var again := snapshot(game)
	assert(again == normal, "the normal run is the same after the dev mode: %s vs %s" % [again, normal])
	assert(game.economy.spend(again.money))
	assert(game.gold == 0, "no top-up in a normal run")
	assert(game.weapon_block("m14") != "")
	game.exit_to_menu()
	assert(FileAccess.get_file_as_string(path) == saved)

	game.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("PASS check-dev: off by default, everything open in the dev mode, save and normal run untouched")
	quit()

func key(code: Key, ctrl: bool, shift: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	return event

func snapshot(game) -> Dictionary:
	var camp: CampState = game.camp
	var levels := {}
	for id in camp.order:
		levels[id] = [camp.of(id).level, camp.of(id).hp]
	return {
		"money": game.gold, "weapons": game.weapons.keys(), "camp_level": camp.camp_level, "structures": levels,
		"armor": game.armor, "medkits": game.medkits, "ability_level": game.ability.level, "reserves": game.reserves.duplicate(),
		"hero": game.hero_id,
	}
