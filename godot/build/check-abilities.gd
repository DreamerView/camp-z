extends SceneTree

const Ability = preload("res://scripts/hero_ability.gd")
const Hud = preload("res://scripts/hud.gd")
const XP := [0, 250, 750, 1750, 3500]
const COOLDOWN := [60, 55, 50, 45, 40]
const RANGER_SPEED := [0.6, 0.55, 0.5, 0.45, 0.4]
const RANGER_DURATION := [3, 4, 5, 6, 8]
const HEAL := [0.15, 0.2, 0.3, 0.4, 0.5]
const CONSTRUCTION := [1.2, 1.4, 1.6, 1.8, 2.0]
const REPAIR := [1.5, 1.8, 2.0, 2.5, 3.0]
const DISCOUNT := [0.2, 0.3, 0.4, 0.5, 0.7]
const TANK_DURATION := [5, 6, 7, 8, 10]

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	Hud.force_touch = true
	var game = load("res://main.tscn").instantiate()
	game.profile_path = "user://check-abilities-%d.cfg" % OS.get_process_id()
	root.add_child(game)
	game.sound_on = false
	game.set_physics_process(false)
	game.ui.root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	game.ui.root.size = Vector2(863, 420)
	check_thresholds()
	check_ranger(game)
	check_medic(game)
	await check_engineer(game)
	check_tank(game)
	game.ui.ability_header.pressed.emit()
	await process_frame
	await process_frame
	assert(game.ui.ability_panel.expanded and game.ui.ability_close.visible)
	assert(game.ui.ability_panel.get_global_rect().size.y < 200.0)
	assert(is_equal_approx(game.ui.ability_panel.get_global_rect().size.x, game.ui.vital_panel.size.x))
	game.ui.ability_close.pressed.emit()
	await process_frame
	await process_frame
	assert(not game.ui.ability_panel.expanded and game.ui.ability_header.visible)
	assert(game.ui.ability_panel.get_global_rect().size.y < 90.0)
	assert(is_equal_approx(game.ui.ability_panel.get_global_rect().size.x, game.ui.vital_panel.size.x))
	var path: String = game.profile_path
	game.stop_ability()
	game.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("PASS check-abilities: all five levels, real-time effects, XP, save, death, touch and repair")
	quit()

func start(game, id: String) -> void:
	game.hero_id = id
	game.start_game()
	game.quest = {}
	game.ui.adapt_layout()

func check_thresholds() -> void:
	var ability := Ability.new()
	var profile := ConfigFile.new()
	for id in ["ranger", "doctor", "engineer", "heavy"]:
		ability.select(id, profile)
		assert(ability.level == 1 and ability.xp == 0.0)
		for index in range(1, XP.size()):
			ability.award(XP[index] - ability.xp - 0.25)
			assert(ability.level == index)
			ability.award(0.25)
			assert(ability.level == index + 1 and profile.get_value("ability." + id, "level") == index + 1)
		ability.award(1000.0)
		assert(ability.xp == XP[-1])

func set_level(game, index: int) -> void:
	game.stop_ability()
	var id: String = game.ability.id
	var section := "ability." + id
	game.settings.set_value(section, "xp", float(XP[index]))
	game.settings.set_value(section, "ready_at", 0.0)
	game.ability.select(id, game.settings)
	assert(game.ability.level == index + 1)

func check_ranger(game) -> void:
	start(game, "ranger")
	assert(game.ability.level == 1)
	for index in XP.size():
		set_level(game, index)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_X
		key.pressed = true
		game._unhandled_input(key)
		var start_at: float = game.ability.ends_at - RANGER_DURATION[index]
		assert(game.ability.is_running())
		assert(is_equal_approx(game.ability.ready_at - game.ability.ends_at, COOLDOWN[index]))
		game.ability.step(start_at + 0.15, 0.15, true)
		assert(game.ability.time_scale < 1.0 and game.ability.time_scale > RANGER_SPEED[index])
		game.ability.step(start_at + 0.3, 0.15, true)
		assert(is_equal_approx(game.ability.time_scale, RANGER_SPEED[index]) and game.ability.duck_db == -12.0)
		game.ability.step(game.ability.ends_at, 0.15, true)
		assert(not game.ability.is_running() and game.ability.time_scale < 1.0)
		game.ability.step(game.ability.ends_at + 0.15, 0.15, true)
		assert(game.ability.time_scale == 1.0 and game.ability.duck_db == 0.0)
		assert(not game.ability.can_activate(game.ability.ready_at - 0.01))
		assert(game.ability.can_activate(game.ability.ready_at))
	set_level(game, 0)
	game.ability.award(248.0)
	game.activate_ability()
	game.spawn_enemy("zombie")
	var enemy = game.enemies.back()
	game.damage_enemy(enemy, 1.0, false)
	assert(game.ability.xp == 248.0)
	game.damage_enemy(enemy, 1.0, true)
	assert(game.ability.xp == 250.0 and game.ability.level == 2)
	assert(game.ui.toast_label.text.contains("уровня 2"))
	game.damage_enemy(enemy, 1000.0, true)
	game.damage_enemy(enemy, 1000.0, true)
	assert(game.ability.xp == 262.0)
	game.ability.step(game.ability.now(), 0.3, true)
	game.apply_ability_presentation()
	assert(Engine.time_scale < 1.0)
	var persisted := ConfigFile.new()
	assert(persisted.load(game.profile_path) == OK)
	var reloaded := Ability.new()
	reloaded.select("ranger", persisted)
	assert(not reloaded.is_running() and not reloaded.can_activate(reloaded.now()))
	game.hero_hp = 0.0
	game.tick(0.01)
	assert(not game.active and not game.ability.is_running() and Engine.time_scale == 1.0)
	assert(persisted.load(game.profile_path) == OK)
	assert(persisted.get_value("ability.ranger", "level") == 2)
	reloaded.select("ranger", persisted)
	assert(reloaded.xp == 262.0 and reloaded.level == 2 and not reloaded.can_activate(reloaded.now()))
	start(game, "woman_ranger")
	assert(game.ability.xp == 262.0 and not game.ability.can_activate(game.ability.now()))

func check_medic(game) -> void:
	start(game, "doctor")
	assert(game.ability.xp == 0)
	var ally = game.squad.fighters[0]
	game.activate_ability()
	assert(game.ability.ready_at == 0.0)
	for index in XP.size():
		set_level(game, index)
		game.hero_hp = 1.0
		ally.hp = 1.0
		ally.at = game.hero_at + Vector2(index + 2.05, 0)
		game.activate_ability()
		var self_heal: float = game.hero_max_hp * HEAL[index]
		assert(is_equal_approx(game.hero_hp, 1.0 + self_heal) and ally.hp == 1.0)
		assert(not game.ability.is_running() and absf(game.ability.ready_at - game.ability.now() - COOLDOWN[index]) < 0.3)
		set_level(game, index)
		game.hero_hp = game.hero_max_hp - 1.0
		ally.at = game.hero_at + Vector2(index + 1.95, 0)
		game.activate_ability()
		var squad_heal: float = ally.max_hp * HEAL[index]
		assert(game.hero_hp == game.hero_max_hp and is_equal_approx(ally.hp, 1.0 + squad_heal))
		assert(is_equal_approx(game.ability.xp, minf(XP[-1], XP[index] + 1 + squad_heal)))
		ally.hp = 0.0
		ally.down = 2.0
		set_level(game, index)
		game.activate_ability()
		assert(ally.hp == 0.0 and game.ability.ready_at == 0.0)
		ally.down = 0.0

func check_engineer(game) -> void:
	start(game, "engineer")
	assert(game.ability.xp == 0.0 and not game.ui.ability_touch.visible)
	game.hero_at = game.camp_level().interact_point()
	var wall = game.buildings[0]
	for index in XP.size():
		set_level(game, index)
		game.gold = 50
		game.hurt_camp(250.0)
		var hp: float = game.camp_hp
		var restored: float = 60.0 * REPAIR[index]
		var price := ceili(restored / 20.0 * (1.0 - DISCOUNT[index]))
		assert(game.camp_repair() == Vector2i(restored, price))
		game.repair_camp()
		assert(is_equal_approx(game.camp_hp, hp + restored) and game.gold == 50 - price)
		assert(is_equal_approx(game.ability.xp, minf(XP[-1], XP[index] + restored / 10.0)))
		game.camp_hp = game.camp_max_hp
		game.camp_enemy_damage = 0.0
		wall.hp = wall.max_hp
		wall.enemy_damage = 0.0
		wall.hp -= 1.0
		var xp_before: float = game.ability.xp
		assert(game.building_repair_cost(wall) == 1)
		game.interact(wall)
		assert(wall.hp == wall.max_hp and game.ability.xp == xp_before)
		game.hurt_building(wall, 70.0)
		hp = wall.hp
		game.interact(wall)
		assert(is_equal_approx(wall.hp - hp, minf(70.0, 45.0 * REPAIR[index])))
		assert(is_equal_approx(game.ability.stats.construction, CONSTRUCTION[index]))
		assert(not game.ability.can_activate(game.ability.now()))
	set_level(game, 0)
	wall.hp = wall.max_hp
	game.interact(wall)
	assert(game.ability.xp == 50.0)
	game.gold = 1000
	game.choose_building("gate")
	game.hero_at = Vector2(-7.0, 4.2)
	game.aiming_point = Vector2(-8.4, 2.8)
	game.try_build()
	game.try_build()
	assert(game.ability.xp == 100.0)
	game.hero_at = game.camp_level().interact_point()
	game.upgrade_base()
	assert(is_equal_approx(game.camp_site.upgrade_speed, 1.2) and game.ability.xp == 100.0)
	while game.controls_locked:
		await process_frame
	assert(game.base_level == 2 and game.ability.xp == 150.0)

func check_tank(game) -> void:
	start(game, "heavy")
	assert(game.ability.xp == 0.0 and game.ui.ability_touch.visible)
	for index in XP.size():
		set_level(game, index)
		var touch := InputEventScreenTouch.new()
		touch.index = 1
		touch.pressed = true
		touch.position = game.ui.ability_touch.size / 2.0
		game.ui.ability_touch._gui_input(touch)
		touch.pressed = false
		game.ui.ability_touch._gui_input(touch)
		assert(game.ability.is_running())
		assert(absf(game.ability.ends_at - game.ability.now() - TANK_DURATION[index]) < 0.3)
		assert(is_equal_approx(game.ability.ready_at - game.ability.ends_at, COOLDOWN[index]))
		game.hero_hp = game.hero_max_hp
		game.armor = 5.0
		game.invincible = 0.0
		var reduction := 0.2 + index * 0.1
		game.hurt_hero(25.0)
		assert(game.armor == 0.0 and is_equal_approx(game.hero_hp, game.hero_max_hp + 5.0 - 25.0 * (1.0 - reduction)))
		assert(is_equal_approx(game.ability.xp, minf(XP[-1], XP[index] + 25.0 * reduction / 5.0)))
		var hp: float = game.hero_hp
		game.hurt_hero(25.0)
		assert(game.hero_hp == hp)
	game.invincible = 0.0
	game.hurt_hero(1000.0)
	assert(game.hero_hp == 0.0)
