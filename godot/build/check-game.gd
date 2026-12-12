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
	assert(game.phase == "day" and game.phase_time == Rules.DAY_TIME)
	var clock_skin: StyleBox = game.ui.clock_panel.get_theme_stylebox("panel")
	assert(clock_skin.get_content_margin(SIDE_TOP) == 10 and clock_skin.get_content_margin(SIDE_BOTTOM) == 10)
	# one permanent camp of five structures at level 1, each with its own health (CampState, check-structures)
	assert(game.camp.order.size() == 5 and game.camp_hp == game.camp.total_max_hp() and game.camp_hp > 0 and game.gold == 95)
	for id in game.camp.order:
		assert(game.camp.of(id).level == 1 and game.camp.of(id).operational())
	assert(game.weapon_model != null and game.ammo == 14)
	# the fence closes the plate: zombies stop at it and the hero inside is sheltered
	assert(game.camp_closed() and game.camp_shelters(Rules.CAMP_AT) and not game.camp_shelters(Rules.CAMP_AT + Vector2(9, 0)))
	var tent: Vector2 = game.camp_level().structure_rect("hq").get_center()
	assert(game.obstacle_hit(Vector3(tent.x - 3.0, 0.5, tent.y), Vector3(tent.x + 3.0, 0.5, tent.y), null, 0.0) <= 1.0, "camp modules stop shots")
	game.gold = 200
	assert(Rules.WEAPONS.keys() == ["pistol", "shotgun", "m4", "ak47", "m14"] and Rules.HEROES.keys() == ["engineer", "ranger", "doctor", "heavy"] and Rules.heroes().size() == 8)
	assert(game.hero_animator.profile == AnimationProfile.named("shooter"))
	game.ammo = 3
	game.place_hero(Rules.CAMP_AT + Vector2(4.15, -5.5))   # weapons are bought at the armory counter (ADR-0031)
	game.equip("shotgun")
	assert(game.weapon == "shotgun" and game.ammo == 6 and game.gold == 70 and game.reserve("shotgun") == 18)
	assert(game.hero_animator.profile == AnimationProfile.named("rifle") and game.hero_animator.has_role("run_fl"))
	assert(game.hero_model.find_children("*", "AnimationTree", true, false).size() == 1, "old pistol tree removed")
	assert(game.hero_model.find_children("*", "BoneAttachment3D", true, false).size() == 1)
	game.place_hero(Rules.CAMP_AT + Vector2(0, 2))   # open ground for the shot test: at the counter the stall blocks the muzzle line
	game.direction = Vector2.DOWN
	game.fire_delay = 0
	game.reload_time = 0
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
	assert(game.armor_block() != "", "vests need the supply point at level 3")
	game.buy_armor()
	assert(game.armor == 0 and game.gold == 200)
	game.camp.of("supply").level = 3
	game.buy_armor()
	assert(game.armor == 45 and game.gold == 145)
	game.start_night()
	assert(game.remaining == 15 and game.phase_time == 39 and not game.camp_menu_open)
	game.step_phase(0.7)
	assert(game.remaining == 14 and game.enemies.size() == 1)
	var foe = game.enemies[0]
	foe.at = Rules.CAMP_AT + Vector2(6, 3)
	game.hero_at = Rules.CAMP_AT + Vector2(4, 3)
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
	game.camp.damage("fence", 40.0)
	var gold_at_dusk: int = game.gold
	game.step_phase(0.0)
	assert(game.phase == "day" and game.night == 2 and game.hero_hp == 64)
	assert(game.camp.of("fence").hp == game.camp.of("fence").max_hp - 40.0, "dawn does not mend the camp")
	assert(game.gold > gold_at_dusk and int(game.economy.totals.get("dawn", 0)) > 0, "surviving the night pays")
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
	# the whole camp destroyed does not end the run: money, weapons, perks and the wave stay
	var gold_now: int = game.gold
	var night_now: int = game.night
	for id in game.camp.order:
		game.camp.damage(id, 99999.0)
	assert(game.camp.all_destroyed() and game.camp_hp == 0)
	game.tick(0.01)
	assert(game.active, "only the hero's death ends the run")
	assert(game.gold == gold_now and game.night == night_now and game.weapons.has("shotgun") and game.perks.vitality == 1)
	game.start_day()
	game.pick_perk(game.perk_choices[0])
	assert(game.camp.all_destroyed(), "dawn does not mend a broken camp")
	game.ui.refresh()
	assert(game.camp_status.visible and game.camp_status.health_label.text == "Разрушен" and game.camp_status.health_bar.value == 0.0)
	# the tent is always restorable at the tent; the others wait for it
	game.hero_at = game.camp_level().structure_rect("hq").get_center() + Vector2(0, 2.0)
	assert(game.near_tent())
	assert(game.camp.repair_block("armory") != "", "the other structures wait for the tent")
	assert(game.ui.context_action().get("do", "") == "tent")
	game.gold = 2
	game.interact_nearby()
	assert(game.camp.of("hq").destroyed() and game.gold == 2, "not enough money")
	game.gold = 1000
	var price: int = game.structure_repair_price("hq")
	game.interact_nearby()
	assert(game.camp.of("hq").operational() and game.gold == 1000 - price and game.repaired == 1)
	assert(game.camp.of("hq").level == 1, "the level stays")
	# E at a standing tent opens its menu
	game.interact_nearby()
	assert(game.camp_menu_open)
	game.ui.refresh()
	assert(game.ui.camp_menu.visible)
	game.set_camp_menu(false)
	game.ui.refresh()
	assert(not game.ui.camp_menu.visible)
	for id in game.camp.order:
		game.repair_structure(id)
	assert(game.camp_hp == game.camp_max_hp)
	game.hero_at = Rules.CAMP_AT + Vector2(9, 9)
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
	assert(game.camp.of("hq").level == 1 and game.camp_hp == game.camp_max_hp and game.camp.of("supply").level == 1 and game.squad.waiting.is_empty() and game.enemies.is_empty() and game.squad.fighters.is_empty())
	assert(int(game.settings.get_value("records", "nights", 0)) == records, "leaving writes no record")
	var menu_heroes := 0
	for child in game.field.get_children():
		if child.get_meta("menu_hero", false) and not child.is_queued_for_deletion():
			menu_heroes += 1
	assert(menu_heroes == 1, "the hero stands by the fire again")
	game.start_game()
	assert(game.active and game.night == 1 and game.camp.order.size() == 5 and game.gold == 95 and game.medkits == 0 and game.reserve("shotgun") == 0)
	game.finish()
	assert(not game.active and game.ui.menu_mode == "result")
	print("PASS: start, camp structures, shelter, weapon, reserve, armor gate, wave, damage, dawn pay, camp ruin without game over, tent restore, tent menu, stamina, pause, exit to menu, result")
	quit()

