extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.start_game()
	game.set_physics_process(false)
	var camp: CampLevel = game.camp_level()
	assert(game.camp_config.count() == 1 and camp != null and game.camp_holder.get_child_count() == 1)
	assert(game.camp_hp == 380 and game.camp_max_hp == 380 and game.squad.fighters.is_empty())
	assert(game.camp_status.visible)
	game.place_hero(camp.interact_point())
	game.gold = 100
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F
	key.pressed = true
	game._unhandled_input(key)
	assert(game.gold == 100 and game.camp_level() == camp and game.squad.fighters.is_empty())
	game.hurt_camp(100.0)
	assert(game.camp_hp == 280 and game.can_repair_camp())
	game.repair_camp()
	assert(game.camp_hp > 280 and game.camp_hp < 380 and game.gold < 100)
	assert(game.camp_level() == camp and game.camp_max_hp == 380)
	game.exit_to_menu()
	assert(game.camp_level() == camp and game.camp_holder.get_child_count() == 1 and game.squad.waiting.is_empty())
	game.start_game()
	assert(game.camp_level() == camp and game.camp_hp == 380 and game.squad.fighters.is_empty())
	print("PASS camp: first scene only, stable site between runs, health, damage, repair and empty starting squad")
	quit()
