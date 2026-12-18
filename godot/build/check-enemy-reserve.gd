extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.hero_id = "heavy"
	game.request_start()
	game.sound_on = false
	game.start_night()
	var kind: String = Rules.COMMON_ZOMBIES[0]
	var warmed: Array = game.enemy_reserve.get(kind, []).duplicate()
	if warmed.size() != 3:
		push_error("expected three initially staged common bodies")
		quit(1)
		return
	var expired: Array[Node3D] = []
	for i in 2:
		var enemy = game.spawn_enemy(kind)
		expired.append(enemy.node)
		game.kill_enemy(0, enemy)
	var live: Node3D = game.spawn_enemy(kind).node
	for corpse in game.corpses:
		corpse.life = 0.0
	game.step_corpses(0.001)
	game.exit_to_menu()
	if not game.enemies.is_empty() or not game.corpses.is_empty() or not live.is_queued_for_deletion():
		push_error("living gameplay state leaked to menu")
		quit(1)
		return
	for body in expired:
		if body.is_queued_for_deletion() or body.visible or body.get_parent() != game or body.process_mode != Node.PROCESS_MODE_DISABLED:
			push_error("finished bodies were not preserved as hidden inactive reserve")
			quit(1)
			return
	game.request_start()
	for i in 2:
		var reused = game.spawn_enemy(kind).node
		if reused not in expired or reused.get_parent() != game.field or not reused.visible or reused.process_mode != Node.PROCESS_MODE_INHERIT:
			push_error("a second run should reuse its prepared bodies normally")
			quit(1)
			return
		expired.erase(reused)
	print("PASS: restart reused two finished enemy bodies; active enemies were cleared")
	quit()
