extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.hero_id = "ranger"
	game.start_game()
	game.quest = {}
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
	preload("res://build/check-squad.gd").add_fighters(game)
	var ally = game.squad.fighters[0]
	var inside := camp.footprint.get_center()
	game.place_hero(inside)
	game.squad.place(game, ally, inside + Vector2(0.6, 0))
	game.spawn_enemy("zombie")
	var enemy = game.enemies[-1]
	enemy.at = inside + Vector2(0, 0.7)
	enemy.floor_height = game.hero_floor
	game.invincible = 0.0
	var hero_hp: float = game.hero_hp
	var ally_hp: float = ally.hp + ally.armor
	assert(game.camp_shelters(inside) and not game.camp_shelters(camp.footprint.end + Vector2.ONE))
	assert(not game.can_pin(enemy, 1.0))
	game.hit_around(enemy, 1.4, 12.0, 0.6, false)
	assert(game.hero_at == inside and game.hero_hp == hero_hp and ally.hp + ally.armor == ally_hp)
	game.hurt_camp(500.0)
	assert(not game.camp_shelters(inside) and game.can_pin(enemy, 1.0))
	game.hit_around(enemy, 1.4, 12.0, 0.0, false)
	assert(game.hero_hp < hero_hp and ally.hp + ally.armor < ally_hp and game.squad.fighters == [ally])
	game.exit_to_menu()
	assert(game.camp_level() == camp and game.camp_holder.get_child_count() == 1 and game.squad.waiting.is_empty())
	game.start_game()
	assert(game.camp_level() == camp and game.camp_hp == 380 and game.squad.fighters.is_empty())
	print("PASS camp: first scene, repair, protection while standing, lost protection after destruction and retained squad")
	quit()
