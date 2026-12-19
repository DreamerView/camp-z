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
	game.set_process(false)
	game.tutorial = null
	game.hero_id = "engineer"
	game.run_seed = 1337
	game.start_game()
	game.sound_on = false
	var drop: Supply = game.supply_drop
	assert(not drop.running and drop.remaining >= 48.0 and drop.remaining <= 82.0)
	var hud = game.ui
	hud.refresh_supply(true)
	assert(hud.supply_panel.visible and hud.supply_bar.visible and not hud.supply_bar.show_percentage)
	hud.place_supply_status()
	assert(hud.supply_panel.position.y >= hud.quest_panel.position.y + hud.quest_panel.size.y)
	var hud_position: Vector2 = hud.supply_panel.position
	assert(is_equal_approx(drop.wait_progress(), 0.07))
	drop.remaining = drop.wait_total * 0.33
	var plateau := drop.wait_progress()
	drop.remaining = drop.wait_total * 0.23
	assert(is_equal_approx(drop.wait_progress(), plateau) and plateau < 0.95, "fake progress plateaus")
	var idle_host := CoopWorld.new()
	idle_host.game = game
	var idle_packet := idle_host.build_snapshot()
	assert(is_equal_approx(CoopWorld.decode_snapshot(idle_packet).supply_preview, plateau))
	assert(not CoopWorld.decode_snapshot(idle_packet.slice(0, idle_packet.size() - (25 if game.squad.uses_sos(game) else 2))).has("supply_preview"))
	idle_host.free()
	drop.remaining = 0.0
	drop.step(game, 10.0, false)
	assert(not drop.running, "guest never spawns a drop independently")
	drop.step(game, 0.05, true)
	assert(drop.running and drop.serial == 1, "scheduled supply flight starts")
	hud.refresh_supply(true)
	assert(not hud.supply_bar.visible and hud.supply_panel.visible and not hud.supply_detail.visible and hud.supply_seen == 0)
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
	hud.refresh_supply(true)
	assert(hud.supply_seen == 0, "a day/night announcement gets priority")
	hud.signal_time = 0.0
	hud.refresh_supply(true)
	var coords: String = hud.coordinates_text(point)
	assert(hud.signal_title.text == "ПОМОЩЬ С НЕБА ПРИШЛА")
	assert(hud.signal_subtitle.text.contains(coords) and hud.supply_status.text == coords)
	assert(hud.supply_detail.visible and hud.supply_detail.text.ends_with("01:21"))
	assert(not hud.supply_bar.visible and hud.supply_panel.position == hud_position, "countdown replaces forecast in place")
	var initial_signal: float = hud.signal_time
	drop.step(game, 2.0, true)
	hud.refresh_supply(true)
	assert(hud.signal_time == initial_signal and hud.supply_detail.text.ends_with("01:19"), "one banner; then real countdown")
	hud.refresh_supply(false)
	assert(not hud.supply_panel.visible, "journal does not get covered")
	assert(is_zero_approx(drop.crate.position.y) and not drop.ready_at(point + Vector2(7, 0)))
	game.place_hero(point)
	assert(game.supply_in_reach() and game.ui.context_action().get("do") == "supplies", "same prompt on keyboard and touch")
	var wallet: int = game.economy.money
	game.interact_nearby()
	assert(not drop.opened and game.economy.money == wallet and game.own_field_task().left == 3.0)
	game.step_field_tasks(1.3)
	game.ui.refresh()
	assert(game.ui.field_panel.visible and game.ui.field_bar.value > 0.0)
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var eye := World.to_3d(point + Vector2(3.6, 3.6), 2.7)
		game.world.camera.look_at_from_position(eye, World.to_3d(point, 0.55))
		await process_frame
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(args[0].path_join("field-crate-progress.png")) == OK)
	game.place_hero(point + Vector2(8, 0))
	game.step_field_tasks(3.0)
	assert(game.own_field_task().is_empty() and not drop.opened and game.economy.money == wallet)
	game.place_hero(point)
	game.interact_nearby()
	game.step_field_tasks(2.95)
	assert(not drop.opened and game.economy.money == wallet)
	game.step_field_tasks(0.05)
	var payout: int = game.economy.money - wallet
	assert(payout >= 45 and payout <= 75 and drop.opened and drop.opened_model.visible and not drop.closed_model.visible)
	assert(game.medkits == 1 and not drop.marker.visible, "open crate is empty; pistol carrier receives a medkit")
	hud.refresh_supply(true)
	assert(not hud.supply_detail.visible and hud.supply_bar.visible)
	assert(is_equal_approx(drop.wait_progress(), 0.07), "forecast starts while the opened model is still visible")
	var new_wait: float = drop.remaining
	assert(not game.collect_supply_drop(point) and game.economy.money == wallet + payout, "crate can be claimed once")

	drop.step(game, Supply.OPEN_LIFE + 1, true)
	assert(not drop.running and not drop.crate.visible and not drop.plane.visible and is_equal_approx(drop.remaining, new_wait - Supply.OPEN_LIFE - 1))
	hud.refresh_supply(true)
	assert(hud.supply_panel.visible and hud.supply_bar.visible, "removing an opened model does not restart the cycle")
	drop.remaining = 0.0
	drop.step(game, 0.05, true)
	assert(drop.running and drop.serial == 2 and drop.at.distance_squared_to(point) > 0.02, "next landing is independently randomized")
	drop.step(game, Supply.LAND + Supply.CLOSED_LIFE, true)
	assert(not drop.running, "unclaimed loot expires")
	hud.refresh_supply(true)
	assert(hud.supply_panel.visible and hud.supply_bar.visible and not hud.supply_detail.visible)
	assert(is_equal_approx(drop.wait_progress(), 0.07), "unclaimed expiry also resets forecast")
	drop.remaining = 0.0
	drop.step(game, 0.05, true)
	drop.step(game, Supply.LAND + 0.1, true)
	var host := CoopWorld.new()
	host.game = game
	var packet := host.build_snapshot()
	var snapshot := CoopWorld.decode_snapshot(packet)
	assert(snapshot.supply.id == drop.serial and not snapshot.supply.opened and is_equal_approx(snapshot.supply.x, drop.at.x))
	var old_format := CoopWorld.decode_snapshot(packet.slice(0, packet.size() - (49 if game.squad.uses_sos(game) else 26)))
	assert(not old_format.has("supply"), "tail is optional for older builds")
	var mirror := Supply.new()
	mirror.reset(20)
	mirror.apply_state(game, snapshot.supply, false)
	assert(mirror.ready_at(drop.at) and mirror.crate.visible and not mirror.canopy.visible, "late client mirrors landed crate")
	assert(not game.collect_supply_drop(drop.at + Vector2(7, 0)), "host rejects a claimant out of reach")
	assert(game.collect_supply_drop(drop.at))
	var opened_packet := host.build_snapshot()
	var opened_snapshot := CoopWorld.decode_snapshot(opened_packet)
	assert(is_equal_approx(opened_snapshot.supply_preview, 0.07) and opened_snapshot.supply.opened)
	var opened_legacy := CoopWorld.decode_snapshot(opened_packet.slice(0, opened_packet.size() - (25 if game.squad.uses_sos(game) else 2)))
	assert(opened_legacy.supply.opened and not opened_legacy.has("supply_preview"))
	mirror.apply_state(game, opened_snapshot.supply, false)
	assert(mirror.opened and not mirror.ready_at(drop.at), "claim is mirrored to clients")
	mirror.apply_state(game, {}, false)
	assert(not mirror.running and not mirror.crate.visible, "retired drop is cleared on clients")
	host.free()
	print("PASS supply drop: safe landing, fake HUD progress, banner, coordinates, expiry countdown, touch/E, co-op snapshot")
	quit()
