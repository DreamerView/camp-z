extends SceneTree
const Squad = preload("res://scripts/squad.gd")
const Rules = preload("res://scripts/rules.gd")
const Supply = preload("res://scripts/supply_drop.gd")
func _initialize() -> void:
	verify.call_deferred()
func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.run_seed = 4521
	game.start_game()
	game.tutorial = null
	game.set_process(false)
	game.sound_on = false
	game.paused = false
	game.squad.sos_wait = 0.01
	game.squad.step_sos(game, 0.02)
	var unit: Squad.Fighter = game.squad.sos_unit()
	assert(unit != null)
	game.place_hero(game.resolve_ground_actor(unit.at + Vector2(1.15, 0.0), 0.44, 0.0))
	if not game.sos_in_reach():
		game.place_hero(game.resolve_ground_actor(unit.at + Vector2(-1.15, 0.0), 0.44, 0.0))
	assert(game.sos_in_reach())
	unit.sos_left = 6.0
	var action: Dictionary = game.ui.context_action()
	assert(action.get("do") == "sos" and action.disabled and action.text == "Не успеть")
	game.ui.has_touch = true
	assert(game.ui.context_action().disabled)
	game.ui.use_context()
	game.ui.has_touch = false
	assert(not game.try_rescue_signal() and not game.begin_field_task("sos", unit.net_id) and game.own_field_task().is_empty())
	unit.sos_left = 7.01
	assert(not game.ui.context_action().get("disabled", false))
	assert(game.try_rescue_signal() and game.own_field_task().left == 7.0)
	game.step_field_tasks(7.02)
	game.squad.step_sos(game, 7.02)
	assert(game.squad.sos_unit() == null and game.squad.fighters.size() == 1 and game.own_field_task().is_empty())
	print("PASS SOS rejection at 6s, later start and completion at 7.01s")
	var drop: Supply = game.supply_drop
	drop.remaining = 0.0
	drop.step(game, 0.05, true)
	drop.step(game, Supply.LAND + Supply.CLOSED_LIFE - 2.0, true)
	assert(is_equal_approx(drop.loot_left(), 2.0))
	game.place_hero(drop.at + Vector2(1.25, 0))
	action = game.ui.context_action()
	assert(action.get("do") == "supplies" and action.disabled and action.text == "Не успеть")
	game.ui.has_touch = true
	assert(game.ui.context_action().disabled)
	game.ui.use_context()
	game.ui.has_touch = false
	assert(not game.claim_supply_nearby() and not game.begin_field_task("supply", drop.serial))
	drop.age = Supply.LAND + Supply.CLOSED_LIFE - 3.01
	assert(not game.ui.context_action().get("disabled", false))
	assert(game.claim_supply_nearby() and game.own_field_task().left == 3.0)
	var money: int = game.gold
	game.step_field_tasks(3.02)
	drop.step(game, 3.02, true)
	assert(drop.opened and game.gold > money and game.own_field_task().is_empty())
	print("PASS crate rejection at 2s, later start and completion at 3.01s")
	game.queue_free()
	await process_frame
	quit()
