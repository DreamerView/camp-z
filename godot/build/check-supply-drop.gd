extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Supply = preload("res://scripts/supply_drop.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.hero_id = "engineer"
	game.run_seed = 1337
	game.start_game()
	game.sound_on = false
	var drop: Supply = game.supply_drop
	assert(not drop.running and drop.remaining >= 48.0 and drop.remaining <= 82.0)
	drop.remaining = 0.0
	drop.step(game, 10.0, false)
	assert(not drop.running, "guest never spawns a drop independently")
	drop.step(game, 0.05, true)
	assert(drop.running and drop.serial == 1, "scheduled supply flight starts")
	var point := drop.at
	assert(point.distance_to(Rules.CAMP_AT) >= 23.0 and Rules.WORLD.has_point(point))
	assert(game.obstacle_hit(World.to_3d(point, 5), World.to_3d(point, 0.04), null, 1.30) > 1.0, "clear landing")
	assert(drop.plane.visible and not drop.crate.visible)
	for node in [drop.plane, drop.canopy, drop.closed_model, drop.opened_model]:
		assert(not node.find_children("*", "MeshInstance3D", true, false).is_empty(), "real models, not missing placeholders")
	assert(drop.claim(game, point) == 0, "not collectible in the air")
	drop.step(game, Supply.LEAD + 1.0, true)
	assert(drop.closed_model.visible and drop.canopy.visible and drop.crate.position.y > 5.0)
	game.paused = true
	var held := drop.age
	game.tick(0.05)
	assert(is_equal_approx(drop.age, held), "pausing does not advance the drop")
	game.paused = false
	drop.step(game, Supply.FALL, true)
	assert(drop.ready_at(point) and not drop.canopy.visible and drop.marker.visible)
	assert(is_zero_approx(drop.crate.position.y) and not drop.ready_at(point + Vector2(7, 0)))
	game.place_hero(point)
	assert(game.supply_in_reach() and game.ui.context_action().get("do") == "supplies", "same prompt on keyboard and touch")
	var wallet: int = game.economy.money
	game.interact_nearby()
	var payout: int = game.economy.money - wallet
	assert(payout >= 45 and payout <= 75 and drop.opened and drop.opened_model.visible and not drop.closed_model.visible)
	assert(game.medkits == 1 and not drop.marker.visible, "open crate is empty; pistol carrier receives a medkit")
	assert(not game.collect_supply_drop(point) and game.economy.money == wallet + payout, "crate can be claimed once")

	drop.step(game, Supply.OPEN_LIFE + 1, true)
	assert(not drop.running and not drop.crate.visible and not drop.plane.visible and drop.remaining >= 80.0)
	drop.remaining = 0.0
	drop.step(game, 0.05, true)
	assert(drop.running and drop.serial == 2 and drop.at.distance_squared_to(point) > 0.02, "next landing is independently randomized")
	drop.step(game, Supply.LAND + Supply.CLOSED_LIFE, true)
	assert(not drop.running, "unclaimed loot expires")
	drop.remaining = 0.0
	drop.step(game, 0.05, true)
	drop.step(game, Supply.LAND + 0.1, true)
	var host := CoopWorld.new()
	host.game = game
	var packet := host.build_snapshot()
	var snapshot := CoopWorld.decode_snapshot(packet)
	assert(snapshot.supply.id == drop.serial and not snapshot.supply.opened and is_equal_approx(snapshot.supply.x, drop.at.x))
	var old_format := CoopWorld.decode_snapshot(packet.slice(0, packet.size() - 26))
	assert(not old_format.has("supply"), "tail is optional for older builds")
	var mirror := Supply.new()
	mirror.reset(20)
	mirror.apply_state(game, snapshot.supply, false)
	assert(mirror.ready_at(drop.at) and mirror.crate.visible and not mirror.canopy.visible, "late client mirrors landed crate")
	assert(not game.collect_supply_drop(drop.at + Vector2(7, 0)), "host rejects a claimant out of reach")
	assert(game.collect_supply_drop(drop.at))
	mirror.apply_state(game, CoopWorld.decode_snapshot(host.build_snapshot()).supply, false)
	assert(mirror.opened and not mirror.ready_at(drop.at), "claim is mirrored to clients")
	mirror.apply_state(game, {}, false)
	assert(not mirror.running and not mirror.crate.visible, "retired drop is cleared on clients")
	host.free()
	print("PASS supply drop: safe random landing, aircraft/parachute, pause, touch/E, one claim, expiry, co-op snapshot")
	quit()
