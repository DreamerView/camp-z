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
	var phases := [["walk", Vector2(0, 1), 3.9, 180], ["run", Vector2(0, 1), 6.4, 120], ["turn", Vector2(1, 0), 3.9, 150], ["diag", Vector2(-1, -1).normalized(), 3.9, 150], ["stop", Vector2.ZERO, 0.0, 120]]
	for ph in phases:
		var switches := {}
		var jerk := 0.0
		var speeds := {}
		for unit in game.squad.fighters:
			switches[unit] = 0
		var last := {}
		for unit in game.squad.fighters:
			last[unit] = unit.anim.current
		var prev_speed := {}
		for i in ph[3]:
			game.hero_at = game.resolve_hero(game.hero_at + ph[1] * ph[2] / 60.0)
			if ph[1] != Vector2.ZERO:
				game.direction = ph[1]
			var before := {}
			for unit in game.squad.fighters:
				before[unit] = unit.at
			game.squad.step(game, 1.0 / 60.0)
			for unit in game.squad.fighters:
				var v: float = unit.at.distance_to(before[unit]) * 60.0
				if i > 30 and prev_speed.has(unit):
					jerk = maxf(jerk, absf(v - prev_speed[unit]))
				prev_speed[unit] = v
				if unit.anim.current != last[unit]:
					switches[unit] += 1
					last[unit] = unit.anim.current
		var clips := []
		for unit in game.squad.fighters:
			clips.append("%s/%d/%.1f" % [unit.anim.current, switches[unit], prev_speed[unit]])
		print("FOLLOW %-5s max_speed_jump_after_0.5s=%.2f  clip/switches/speed: %s" % [ph[0], jerk, clips])
	quit()
