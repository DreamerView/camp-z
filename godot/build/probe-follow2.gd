extends SceneTree
func _initialize() -> void:
	go.call_deferred()
func go() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.start_game()
	game.sound_on = false
	game.set_physics_process(false)
	game.set_process(false)
	game.gold = 1000
	game.hero_at = Vector2(0, 3.3)
	preload("res://build/check-squad.gd").add_fighters(game, game.Rules.SQUAD_MAX)
	var unit = game.squad.fighters[2]
	var out := []
	var last := ""
	var prev := 0.0
	for i in 330:
		var dir := Vector2(0, 1) if i < 180 else Vector2(1, 0)
		game.hero_at = game.resolve_hero(game.hero_at + dir * 3.9 / 60.0)
		game.direction = dir
		var before: Vector2 = unit.at
		var path_before: int = unit.path.size()
		game.squad.step(game, 1.0 / 60.0)
		var v: float = unit.at.distance_to(before) * 60.0
		if unit.anim.current != last or absf(v - prev) > 0.8:
			out.append("%d:%s v=%.1f pace=%.1f path=%d smooth=%.1f" % [i, unit.anim.current, v, unit.pace, unit.path.size(), unit.anim.smooth_speed])
			last = unit.anim.current
		prev = v
	print("TRACE ", "\n".join(out))
	quit()
