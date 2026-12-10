extends SceneTree
## The dev mode (scripts/dev_mode.gd, ADR-0024). Scenarios: off by default (no URL, no command line flag) and only
## Ctrl+Shift+D toggles it; a normal run as before (start money, the pistol, camp level 1, the saved ability level);
## the dev mode on: the run starts the same (nothing opened) with four allowances: endless money (whatever is spent
## comes back), an unbreakable camp (no structure is hurt), endless health (no loss, no death) and instant building
## (upgrades and camp levels 2 and 3 done as soon as bought); the "DEV" mark is
## on screen; while it is on nothing is written to the save file (options, records, ability XP, the start menu's own
## saves); the dev mode off: the settings are the file's again, the next normal run is exactly the first one and
## money, the camp and the hero lose as usual.

const Rules = preload("res://scripts/rules.gd")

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

	# ---- the dev mode on: a normal start with three allowances
	game.set_dev_mode(true)
	assert(DevMode.enabled)
	game.start_game()
	assert(game.dev_run_on)
	var dev := snapshot(game)
	assert(dev.weapons == ["pistol"] and dev.camp_level == 1 and dev.armor == 0.0 and dev.medkits == 0, "a dev run starts as a normal one")
	assert(dev.structures == normal.structures and dev.ability_level == 2 and dev.reserves == normal.reserves)
	assert(game.gold == DevMode.MONEY)
	var camp: CampState = game.camp
	# endless money: an upgrade and the camp level are paid by the usual rules and the wallet stays full
	assert(game.upgrade_structure(CampState.HQ), "the tent upgrade is bought")
	assert(not camp.of(CampState.HQ).upgrading() and camp.of(CampState.HQ).level == 2, "instant building: the tent is level 2 at once")
	assert(game.gold == DevMode.MONEY, "money back after the upgrade")
	assert(game.economy.spend(DevMode.MONEY))
	assert(game.gold == DevMode.MONEY, "money back after spending all of it")
	game.economy.earn(50, "kill")
	assert(game.gold == DevMode.MONEY + 50)
	# endless camp: enemies' blows do nothing to any structure
	for id in camp.order:
		var hp := camp.of(id).hp
		game.hurt_structure(id, 1.0e6)
		assert(camp.of(id).hp == hp and camp.operational(id), "%s unbroken" % id)
	assert(not camp.all_destroyed())
	# endless health: no loss, no death, the vest stays too
	game.invincible = 0.0
	game.armor = 20.0
	game.hurt_hero(1.0e6)
	assert(game.hero_hp == game.hero_max_hp and game.armor == 20.0 and game.active, "the hero is unhurt")
	game.invincible = 0.0
	game.hurt_hero(game.hero_max_hp * 3.0, 0.0)
	assert(game.hero_hp == game.hero_max_hp)
	assert(game.camp_level() != null and camp.camp_level == 1, "nothing opened: camp level 1")
	# instant building: the camp's next levels come in as soon as they are bought (the hero away from their sites)
	game.place_hero(Rules.CAMP_AT + Vector2(0.2, 2.8))
	assert(game.upgrade_camp() and camp.camp_level == 2 and not camp.camp_building(), "camp level 2 at once")
	assert(game.camp_level().get_node("Defense/Palisade").visible and game.camp_gated())
	assert(game.upgrade_structure(CampState.HQ) and camp.of(CampState.HQ).level == 3)
	assert(game.upgrade_camp() and camp.camp_level == 3 and not camp.camp_building(), "camp level 3 at once")
	assert(game.camp_level().get_node("Defense/MetalGate").visible and game.gold == DevMode.MONEY)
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
	game.economy.earn(1000, "kill")
	assert(game.upgrade_structure(CampState.HQ) and game.camp.of(CampState.HQ).upgrading(), "a normal run waits for the timer")
	assert(game.weapon_block("m14") != "")
	var fence: CampStructure = game.camp.of(CampState.FENCE)
	var fence_hp := fence.hp
	game.hurt_structure(CampState.FENCE, 10.0)
	assert(fence.hp < fence_hp, "the camp is hurt in a normal run")
	game.invincible = 0.0
	game.hurt_hero(10.0, 0.0)
	assert(game.hero_hp < game.hero_max_hp, "the hero is hurt in a normal run")
	game.exit_to_menu()
	assert(FileAccess.get_file_as_string(path) == saved)

	game.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("PASS check-dev: off by default, a normal start with endless money, camp, health and instant building in the dev mode, save and normal run untouched")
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
