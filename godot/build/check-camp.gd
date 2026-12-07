extends SceneTree
# Camp upgrades: config, refusals, every transition 1->2->3->4 with fade, lock, combat pause, teleport,
# one level in the scene at a time, failure rollback, and the room authority with two clients.
const Rules = preload("res://scripts/rules.gd")

class Bank:
	var gold := 0
	func gold_amount() -> int:
		return gold
	func spend(amount: int) -> void:
		gold -= amount
	func refund(amount: int) -> void:
		gold += amount

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var config := CampConfig.get_shared()
	assert(config.count() == 4 and config.spec(1).cost == 0 and config.spec(4).title == "Металлическая база")
	check_authority(config)

	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	await frames(3)
	assert(game.base_level == 1 and game.camp_level() is CampLevel and game.camp_holder.get_child_count() == 1)
	assert(not game.camp_level().blocked(game.hero_at, game.PLAYER_RADIUS), "hero starts on open floor")
	for b in game.buildings:
		assert(not game.camp_level().footprint.has_point(b.at), "starting buildings stand outside the camp")
	await frames(5)
	assert(game.camp_site.next_level == 2 and game.camp_site.next_instance.get_parent() == null, "level 2 preloaded, not in the scene")

	# refusals
	game.gold = 1000
	game.hero_at = Vector2(14, 14)
	game.upgrade_base()
	assert(game.base_level == 1 and game.gold == 1000 and not game.camp_site.transitioning(), "too far")
	game.hero_at = game.camp_level().interact_point() + Vector2(1.0, 0.0)
	game.gold = 10
	game.upgrade_base()
	assert(game.gold == 10 and not game.camp_site.transitioning(), "not enough gold")

	# a downed fighter stays down through an upgrade
	var downed = game.squad.fighters[0]
	downed.down = 9.0
	var downed_at: Vector2 = downed.at

	for target in [2, 3, 4]:
		game.gold = 1000
		game.camp_hp = game.camp_max_hp - 25
		game.hero_at = game.camp_level().interact_point() + Vector2(1.0, 0.0)
		var cost := config.spec(target).cost
		var fighters_before: int = game.squad.fighters.size()
		var old_level: CampLevel = game.camp_level()
		var fade_ms := (CampSite.FADE_OUT + CampSite.FADE_IN) * 1000.0 / float(game.ability.stats.construction)
		game.upgrade_base()
		assert(game.gold == 1000 - cost and game.controls_locked and game.camp_site.state == "fade_out", "started %d" % target)
		game.upgrade_base()
		assert(game.gold == 1000 - cost, "a second request while busy takes nothing")
		var hp: float = game.hero_hp
		game.invincible = 0.0
		game.hurt_hero(30.0)
		assert(game.hero_hp == hp, "no damage during the transition")
		var started := Time.get_ticks_msec()
		var saw_black := false
		var swapped_at := -1
		while game.camp_site.transitioning():
			await process_frame
			if game.camp_site.overlay.color.a >= 0.999:
				saw_black = true
			if swapped_at < 0 and game.camp_level() != old_level:
				swapped_at = Time.get_ticks_msec()
				assert(game.camp_site.overlay.color.a >= 0.999, "the camp is swapped only under a black screen")
			assert(Time.get_ticks_msec() - started < 6000, "transition hangs")
		var took := Time.get_ticks_msec() - started
		assert(saw_black and took >= fade_ms - 100 and took < 4000, "fade out + in: %d ms" % took)
		assert(not game.controls_locked and game.camp_site.overlay.visible == false)
		assert(game.base_level == target and game.camp_authority.level == target)
		assert(game.camp_max_hp == config.spec(target).max_hp and game.camp_hp == game.camp_max_hp - 25, "health up, damage kept")
		assert(game.squad.fighters.size() == mini(fighters_before + 1, Rules.SQUAD_MAX) and game.squad.fighters.size() <= 3, "a fighter joins up to three")
		assert(game.camp_holder.get_child_count() == 1 and not is_instance_valid(old_level) or old_level.is_queued_for_deletion(), "old camp freed")
		var level: CampLevel = game.camp_level()
		var spots := level.spawn_points()
		assert(game.hero_at.distance_to(spots[0]) < 0.01 and not level.blocked(game.hero_at, game.PLAYER_RADIUS), "hero on spawn 1")
		var taken: Array[Vector2] = [game.hero_at]
		for unit in game.squad.fighters:
			if unit.down > 0:
				continue
			assert(not level.blocked(unit.at, 0.3), "fighter clear of obstacles")
			for other in taken:
				assert(other.distance_to(unit.at) > 0.8, "nobody spawns inside another")
			taken.append(unit.at)
		assert(downed.down > 0 and downed.at == downed_at, "downed fighter not revived or moved")
		assert(game.world.fire == level.fire_light(), "fire light follows the camp")
		await frames(5)
		if target < 4:
			assert(game.camp_site.next_level == target + 1, "next level preloaded")
		print("CAMP %d -> %d ok in %d ms, swap at %d ms" % [target - 1, target, took, swapped_at - started])

	game.gold = 1000
	game.upgrade_base()
	assert(game.gold == 1000 and game.base_upgrade_cost() == 0 and not game.camp_site.transitioning(), "level 4 is the last")

	# failure: the next camp does not load -> old camp back, gold back, controls back, no black screen
	game.start_game()
	game.set_physics_process(false)
	await frames(3)
	game.camp_site.fail_level = 2
	game.gold = 500
	game.hero_at = game.camp_level().interact_point() + Vector2(1.0, 0.0)
	var level_one: CampLevel = game.camp_level()
	game.upgrade_base()
	assert(game.gold == 500 - config.spec(2).cost and game.camp_site.transitioning(), "the request itself goes through")
	var guard := 0
	while game.camp_site.transitioning() and guard < 2000:
		await process_frame
		guard += 1
	assert(game.base_level == 1 and game.camp_level() == level_one and game.gold == 500, "rolled back")
	assert(not game.controls_locked and not game.camp_site.overlay.visible and game.camp_authority.level == 1)
	game.camp_site.fail_level = 0
	print("PASS camp: config, refusals, 1->2->3->4 under fade, lock, combat pause, spawns, single scene, preload, rollback, room authority")
	quit()

## The room authority alone, as a server with two clients: one charge, one transition, everyone waits for
## everyone, late joiners get the level, a failing client rolls the room back.
func check_authority(config: CampConfig) -> void:
	var bank := Bank.new()
	bank.gold = 200
	var room := CampAuthority.new(config, bank)
	var started := []
	var finished := []
	var failed := []
	room.upgrade_started.connect(func(e): started.append(e))
	room.upgrade_finished.connect(func(e): finished.append(e))
	room.upgrade_failed.connect(func(e): failed.append(e))
	var players := [{"id": 1, "at": Vector2.ZERO, "alive": true}, {"id": 2, "at": Vector2(1, 0), "alive": true}, {"id": 3, "at": Vector2(9, 9), "alive": false}]
	var spawns := [Vector2(1, 1), Vector2(2, 2), Vector2(3, 3)]
	assert(room.request_upgrade(2, players, Vector2.ZERO, 3.8, spawns, [1, 2]) == "")
	assert(bank.gold == 140 and started.size() == 1 and room.combat_paused())
	var spots: Dictionary = started[0].spawns
	assert(spots[2] == [1.0, 1.0] and spots[1] == [2.0, 2.0] and not spots.has(3), "requester first, the dead get none")
	assert(room.request_upgrade(1, players, Vector2.ZERO, 3.8, spawns, [1, 2]) == "busy" and bank.gold == 140)
	room.client_ready(1, started[0].seq)
	assert(finished.is_empty() and room.busy(), "waits for every client")
	room.client_ready(2, started[0].seq)
	assert(finished.size() == 1 and room.level == 2 and not room.busy())
	assert(room.snapshot().level == 2, "late joiner gets level 2")
	# a client fails to load level 3: everyone back, gold returned
	assert(room.request_upgrade(1, players, Vector2.ZERO, 3.8, spawns, [1, 2]) == "")
	assert(bank.gold == 45)
	room.client_ready(1, started[1].seq)
	room.client_failed(2, started[1].seq, "load")
	assert(failed.size() == 1 and room.level == 2 and bank.gold == 140 and not room.busy())
	# a client that never answers does not hold the room forever
	assert(room.request_upgrade(1, players, Vector2.ZERO, 3.8, spawns, [1, 2]) == "")
	room.client_ready(1, started[2].seq)
	room.step(CampAuthority.CLIENT_TIMEOUT + 0.1)
	assert(room.level == 3 and not room.busy())
	assert(room.check(1, players, Vector2(20, 0), 3.8) == "far" and room.check(3, players, Vector2.ZERO, 3.8) == "dead")
	print("PASS room authority: one charge, busy guard, all clients ready, snapshot, rollback, timeout")

func frames(n: int) -> void:
	for i in n:
		await process_frame
