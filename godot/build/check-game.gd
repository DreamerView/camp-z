extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.settings.set_value("ability.engineer", "xp", 0.0)
	# on its own (no start menu in front) "Начать игру" loads the rest and starts at once (check-menu covers the menu)
	assert(not game.behind_menu and not game.streamed())
	game.request_start()
	assert(game.active and game.streamed())
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.quest = {}
	assert(game.phase == "day" and game.phase_time == 48)
	var clock_skin: StyleBox = game.ui.clock_panel.get_theme_stylebox("panel")
	assert(clock_skin.get_content_margin(SIDE_TOP) == 10 and clock_skin.get_content_margin(SIDE_BOTTOM) == 10)
	assert(game.buildings.size() == 5 and game.camp_hp == 380 and game.gold == 95)
	assert(game.weapon_model != null and game.ammo == 14)
	var price_before: int = game.gold
	game.choose_building("gate")
	game.hero_at = Vector2(-7.0, 4.2)
	game.aiming_point = Vector2(-8.4, 2.8)
	game.try_build()
	assert(game.buildings.size() == 6 and game.gold == price_before - 10)
	var gate = game.buildings[-1]
	var entry: Vector2 = gate.at
	var post := entry + Vector2(0.55, 0)
	assert(game.push_building(entry, game.PLAYER_RADIUS, gate) == entry)
	assert(game.push_building(post, game.PLAYER_RADIUS, gate).distance_to(post) > 0.35)
	for y in [0.8, 1.53]:
		var start := Vector3(entry.x, y, entry.y - 0.35)
		var end := start + Vector3.BACK * 0.7
		assert((game.obstacle_hit(start, end, null, 0.0) <= 1.0) == (y > 1.0))
		assert(game.obstacle_hit(start + Vector3.RIGHT * 0.55, end + Vector3.RIGHT * 0.55, null, 0.0) <= 1.0)
	var wall = game.buildings[0]
	game.hero_at = wall.at + Vector2(0, -1.0)
	wall.hp -= 20
	game.interact(wall)
	assert(game.repaired == 1 and wall.hp == wall.max_hp)
	game.interact(wall)
	assert(game.upgraded == 1 and wall.level == 2)
	assert(game.segment_box(Vector3(-2, 0.5, 0), Vector3(2, 0.5, 0), Vector2.ZERO, 0.6, 1.0) < 1.0)
	game.gold = 200
	assert(Rules.WEAPONS.keys().slice(0, 5) == ["pistol", "shotgun", "m4", "ak47", "m14"] and Rules.HEROES.keys() == ["engineer", "ranger", "doctor", "heavy"] and Rules.heroes().size() == 8)
	assert(game.hero_animator.profile == AnimationProfile.named("shooter"))
	game.ammo = 3
	game.equip("shotgun")
	assert(game.weapon == "shotgun" and game.ammo == 6 and game.gold == 70)
	assert(game.hero_animator.profile == AnimationProfile.named("rifle") and game.hero_animator.has_role("run_fl"))
	assert(game.hero_model.find_children("*", "AnimationTree", true, false).size() == 1, "old pistol tree removed")
	assert(game.hero_model.find_children("*", "BoneAttachment3D", true, false).size() == 1)
	game.fire_delay = 0
	game.reload_time = 0
	game.set_build_mode(false)
	var shots_before: int = game.projectiles.size()
	game.shoot()
	assert(game.projectiles.size() - shots_before == 6 and game.ammo == 5)
	for shot in game.projectiles:
		shot.node.queue_free()
	game.projectiles.clear()
	game.switch_weapon(0)
	assert(game.weapon == "pistol" and game.ammo == 3 and game.hero_animator.profile == AnimationProfile.named("shooter"))
	game.switch_weapon(1)
	assert(game.weapon == "shotgun" and game.ammo == 5 and game.gold == 70)
	game.equip("pistol")
	game.gold = 200
	game.buy_armor()
	assert(game.armor == 45 and game.gold == 145)
	game.start_night()
	assert(game.remaining == 15 and game.phase_time == 39 and not game.build_mode)
	game.step_phase(0.7)
	assert(game.remaining == 14 and game.enemies.size() == 1)
	var foe = game.enemies[0]
	foe.at = Vector2(6, 3)
	game.hero_at = Vector2(4, 3)
	game.direction = Vector2.RIGHT
	game.equip("pistol")
	game.fire_delay = 0
	game.shoot(0.0, Vector3(foe.at.x, game.aim_height(foe), foe.at.y))
	assert(game.projectiles.size() == 1)
	var old_hp: float = foe.hp
	game.step_projectiles(0.14)
	assert(foe.hp < old_hp)
	game.remaining = 0
	game.phase_time = 0.0
	game.step_phase(0.0)
	assert(game.phase == "night")
	game.kill_enemy(0, foe)
	game.hero_hp = 50
	game.camp_hp = 300
	game.step_phase(0.0)
	assert(game.phase == "day" and game.night == 2 and game.camp_hp == 318 and game.hero_hp == 64)
	# dawn offers perks and waits for the pick: no pause menu meanwhile, the pick makes the hero stronger
	assert(game.paused and game.perk_choices.size() == 3 and game.ui.overlay.visible, "dawn offers three perks")
	game.set_pause(false)
	assert(game.paused, "the perk card is not dismissed by the pause key")
	var hp_before: float = game.hero_max_hp
	game.perk_choices[0] = "vitality"
	game.pick_perk("vitality")
	assert(not game.paused and game.perk_choices.is_empty() and game.hero_max_hp == hp_before + 20 and game.perks.vitality == 1)
	game.perks["firepower"] = 2
	assert(is_equal_approx(game.perk_value("firepower"), 0.24))
	game.perks.erase("firepower")
	# a broken camp does not end the run; the hero mends it at the fire for gold
	game.camp_hp = 5
	game.hurt_camp(50)
	assert(game.camp_hp == 0)
	game.tick(0.01)
	assert(game.active, "only the hero's death ends the run")
	game.hurt_camp(50)
	assert(game.camp_hp == 0)
	game.start_day()
	game.pick_perk(game.perk_choices[0])
	assert(game.camp_hp == 0, "dawn does not mend a broken camp")
	game.ui.refresh()
	assert(game.camp_status.visible and game.camp_status.health_label.text == "Разрушен" and game.camp_status.health_bar.value == 0.0)
	game.quest = {}                 # the day's random quest may pay out for a repair and skew the gold
	game.hero_at = game.camp_level().interact_point() + Vector2(1.0, 0)
	assert(game.can_repair_camp())
	game.gold = 2
	game.interact_nearby()
	assert(game.camp_hp == 0 and game.gold == 2, "not enough gold")
	game.gold = 100
	var fix: Vector2i = game.camp_repair()
	assert(fix == Vector2i(90, 4))
	game.interact_nearby()
	assert(game.camp_hp == 90 and game.gold == 96)
	assert(game.ui.context_action().get("do", "") == "camp_repair")
	while game.camp_hp < game.camp_max_hp:
		game.contextual_action()
	assert(game.camp_hp == game.camp_max_hp and not game.can_repair_camp())
	# stamina: running drains it, empty means winded (slow, no run or jump) until it refills to the threshold
	assert(game.stamina == game.STAMINA_MAX and not game.winded)
	game.ui.refresh()
	assert(not game.ui.stamina_panel.visible)
	for i in 30:
		game.step_stamina(0.25, true, true)
	assert(game.stamina == 0.0 and game.winded, "about 6 s of running empties it")
	var before_jump: float = game.jump_speed
	game.jump()
	assert(game.jump_speed == before_jump, "no jump while winded")
	game.step_stamina(0.5, false, true)
	assert(game.stamina == 0.0, "a breath before it refills")
	for i in 8:
		game.step_stamina(0.5, false, false)
	assert(not game.winded and game.stamina >= game.STAMINA_RECOVER, "standing refills it")
	game.ui.refresh()
	assert(game.ui.stamina_panel.visible)
	assert(game.ui.stamina.value == game.stamina and game.ui.stamina_caption.text == "Выносливость")
	assert(game.ui.stamina_value.text == str(floori(game.stamina)))
	game.set_build_mode(false)
	await process_frame
	assert(game.ui.stamina_panel.get_global_rect().end.y <= game.ui.action_panel.get_global_rect().position.y)
	game.stamina = 0.0
	game.winded = true
	game.ui.refresh()
	assert(game.ui.stamina_caption.text == "Выдохся" and game.ui.stamina_value.text == "0")
	game.stamina = game.STAMINA_MAX
	game.winded = false
	game.ui.refresh()
	assert(not game.ui.stamina_panel.visible)
	game.camp_hp = 318
	game.set_pause(true)
	assert(game.paused and game.ui.overlay.visible)
	game.set_pause(false)
	assert(not game.paused and game.ui.status.visible)
	# the pause menu leads back to the start menu: the run ends without a record, the camp is the first one
	var records: int = int(game.settings.get_value("records", "nights", 0))
	game.set_pause(true)
	var leave = game.ui.overlay.find_child("ExitToMenu", true, false)
	assert(leave != null, "the pause menu has «Выйти в меню»")
	leave.pressed.emit()
	assert(not game.active and not game.paused and game.ui.menu_mode == "start" and game.ui.overlay.visible)
	assert(game.camp_config.count() == 1 and game.squad.waiting.is_empty() and game.enemies.is_empty() and game.squad.fighters.is_empty())
	assert(int(game.settings.get_value("records", "nights", 0)) == records, "leaving writes no record")
	var menu_heroes := 0
	for child in game.field.get_children():
		if child.get_meta("menu_hero", false) and not child.is_queued_for_deletion():
			menu_heroes += 1
	assert(menu_heroes == 1, "the hero stands by the fire again")
	game.start_game()
	assert(game.active and game.night == 1 and game.buildings.size() == 5)
	game.camp_hp = 0
	game.finish()
	assert(not game.active and game.ui.menu_mode == "result")
	print("PASS: start, building, gates, collision, repair, upgrade, weapon, armor, wave, damage, dawn, stamina, pause, exit to menu, result")
	quit()

