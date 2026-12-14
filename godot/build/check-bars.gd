extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	preload("res://build/check-squad.gd").add_fighters(game)
	var unit = game.squad.fighters[0]
	assert(unit.anim != null and unit.pose == null and unit.anim.profile == AnimationProfile.named("assault"), "recruit plays the Shooter Pack")
	assert(unit.anim.has_role("fire") and unit.anim.has_role("walk_left") and unit.anim.has_role("dead"))
	assert(unit.model.find_children("*", "BoneAttachment3D", true, false).size() == 1, "rifle in the recruit's hand")
	assert(unit.spec.weapon == "m4" and unit.anim.play("fire") and unit.anim.is_playing("fire"))
	# the hero buys each rifle (the armory at its top level sells them all, at its counter: ADR-0031): Shooter Pack on the hero, the rifle in the hand
	game.camp.of("armory").level = 4
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	for id in ["m4", "ak47", "m14"]:
		game.gold = 1000
		game.equip(id)
		assert(game.weapon == id and game.weapons.has(id) and game.gold == 1000 - int(Rules.WEAPONS[id].cost), id)
		assert(game.hero_animator != null and game.hero_animator.profile == AnimationProfile.named("assault"), id)
		assert(game.weapon_model != null and game.weapon_model.get_parent() is BoneAttachment3D, id)
	game.equip("pistol")
	assert(unit.bar != null and is_equal_approx(unit.bar.health, 1.0) and is_equal_approx(unit.bar.armor, 1.0))
	game.squad.hurt(game, unit, 10.0)
	assert(unit.hp == unit.max_hp and unit.armor == unit.max_armor - 10.0, "armour soaks first")
	game.squad.hurt(game, unit, unit.armor + 30.0)
	assert(unit.armor == 0.0 and unit.hp == unit.max_hp - 30.0 and unit.bar.armor == 0.0 and unit.bar.health < 1.0)
	game.squad.hurt(game, unit, 999.0)
	assert(unit.down > 0 and not unit.model.visible and not game.squad.active(unit))
	game.squad.step(game, Rules.FIGHTER_RESPAWN + 0.1)
	assert(game.squad.active(unit) and unit.model.visible and unit.hp == unit.max_hp and unit.armor == unit.max_armor)
	# a broken camp: the living fight on, the fallen stay out however long it takes, until it is repaired
	var camp_hp: float = game.camp_hp
	game.camp.destroy_all()
	assert(game.squad.active(unit), "the living stay")
	game.squad.hurt(game, unit, 999.0)
	game.squad.step(game, Rules.FIGHTER_RESPAWN * 3.0)
	assert(not game.squad.active(unit) and not unit.model.visible, "no one rejoins a broken camp")
	for id in game.camp.order:
		game.camp.repair(id)
	game.squad.step(game, 0.05)
	assert(game.squad.active(unit) and unit.model.visible and unit.hp == unit.max_hp, "back once it is repaired")

	game.spawn_enemy()
	var zombie = game.enemies[0]
	assert(zombie.bar != null and not zombie.bar.visible and is_equal_approx(zombie.bar.health, 1.0) and zombie.bar.armor == 0.0)
	game.damage_enemy(zombie, zombie.max_hp * 0.5)
	assert(zombie.bar.visible and absf(zombie.bar.health - 0.5) < 0.01)
	unit.at = Vector2(9.0, 9.0)                    # outside the camp: its plate is solid for zombies
	zombie.at = unit.at + Vector2(0.3, 0)
	zombie.attack = 0
	game.hero_at = unit.at + Vector2(8, 8)
	game.resolve_enemy_hits(zombie)
	assert(zombie.strike_kind == "fighter" and zombie.strike_fighter == unit)
	var armor_before: float = unit.armor
	game.advance_enemy_strike(zombie, zombie.strike_impact + 0.01)
	assert(unit.armor < armor_before, "zombie strike hurts the fighter")
	game.kill_enemy(0, zombie)
	assert(zombie.bar == null)

	var hero = game.hero_animator
	assert(hero.gait_for(Vector2.ZERO) == "idle")
	assert(hero.gait_for(Vector2(0, 1.3)) == "walk" and hero.gait_for(Vector2(0, 6.0)) == "run")
	assert(hero.gait_for(Vector2(0, -1.2)) == "walk_back" and hero.gait_for(Vector2(0, -4.0)) == "run_back")
	assert(hero.gait_for(Vector2(3, 0.5)) == "walk_right" and hero.gait_for(Vector2(-3, 0.5)) == "walk_left")
	hero.move_local(Vector2(4.0, 4.0), true, 0.016)
	var picked: String = hero.gait
	hero.move_local(Vector2(4.2, 3.8), true, 0.016)
	assert(hero.gait == picked, "a diagonal keeps one clip")
	assert(not hero.tree.tree_root.has_node(&"locomotion"), "no blend space: one clip at a time")
	# Following a walking hero (slower than the fighter runs) must be smooth, not stop-go.
	var follower = game.squad.fighters[0]
	# on the forest road east of the camp (a north-south stretch inside the world, clear of trees)
	game.hero_at = Vector2(62.0, 288.0)
	game.squad.place(game, follower, game.hero_at + Vector2(0.0, -2.0))
	var switches := 0
	var last: String = follower.anim.current
	var stops := 0
	for i in 240:
		game.hero_at += Vector2(0, 3.9 / 60.0)
		game.direction = Vector2.DOWN * -1
		var before: Vector2 = follower.at
		game.squad.step(game, 1.0 / 60.0)
		if i > 90:
			if follower.anim.current != last:
				switches += 1
			if follower.at.distance_to(before) < 0.001:
				stops += 1
		last = follower.anim.current
	assert(switches <= 1 and stops == 0, "follower stop-go: %d clip switches, %d stopped ticks" % [switches, stops])
	# every weapon sits straight in the settled aim pose and in the idle carry: muzzle along the body,
	# the gun upright not rolled (the rifle pack poses the shotgun's hands differently in carry, so its
	# grip blends between the idle and aim fits with the animator's aim weight)
	game.shoulder_aim = true
	for wid in ["pistol", "shotgun", "m4", "ak47", "m14"]:
		game.set_weapon(wid)
		game.hero_animator.aim(true)
		for i in 6:
			game.hero_animator.move_local(Vector2.ZERO, true, 0.25)
		await process_frame
		await process_frame
		var mz: Vector3 = game.weapon_model.global_transform.basis.z.normalized()
		var fwd: Vector3 = game.hero_model.global_transform.basis.z.normalized()
		assert(rad_to_deg(acos(clampf(mz.dot(fwd), -1.0, 1.0))) < 16.0, "muzzle along the body: %s" % wid)
		assert(game.weapon_model.global_transform.basis.y.normalized().dot(Vector3.UP) > 0.45, "gun upright in aim, not rolled: %s" % wid)
		game.shoulder_aim = false
		game.hero_animator.aim(false)
		for i in 8:
			game.hero_animator.move_local(Vector2.ZERO, true, 0.25)
		await process_frame
		await process_frame
		game.world.refresh_weapon_grip(game.weapon_model, game.hero_animator.aiming)
		await process_frame
		assert(game.weapon_model.global_transform.basis.y.normalized().dot(Vector3.UP) > 0.45, "gun upright in carry, not rolled: %s" % wid)
		game.shoulder_aim = true
	game.shoulder_aim = false
	game.hero_animator.aim(false)
	print("PASS: followers carry rifles on the Shooter Pack, the hero buys M4 / AK-47 / M14, health and armour bars for fighters and zombies, armour soaks first, fighters drop out and rejoin (not to a broken camp), one pack clip per gait, smooth following, every weapon straight in the settled aim pose")
	quit()
