extends SceneTree
# Enemy AI tick scaling (ADR-0028), approach phase: 90 zombies on the open road east of the camp walk in
# from 30-50 m, exactly where the decision rate drops (near the camp they decide every tick again). Times
# Game.step_enemies over 240 steps after a warm-up; run before/after the change in the same conditions.
#   godot --headless --path . -s build/profile-ai-lod.gd
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	seed(5)
	for i in 90:
		game.spawn_enemy()
	for e in game.enemies:
		e.at = Vector2(randf_range(62.0, 76.0), randf_range(318.0, 334.0))
	for n in 60:
		game.step_enemies(1.0 / 60.0)
	var t := Time.get_ticks_usec()
	for n in 240:
		game.step_enemies(1.0 / 60.0)
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	var decisions := 0
	for e in game.enemies:
		var d = e.get("ai_decisions")
		if d != null:
			decisions += int(d)
	print("AI-LOD enemies %d steps 240 total %.1f ms avg %.2f ms/step decisions %d (per enemy per s %.1f)" % [game.enemies.size(), ms, ms / 240.0, decisions, decisions / maxf(1.0, float(game.enemies.size())) / 4.0])
	quit()
