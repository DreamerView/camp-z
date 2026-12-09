extends SceneTree
# Splits spawn_enemy's cost: model instance, animator, bar, shadow, glow lookup (finds what a pool must keep).
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.warm_up()
	for i in 5:
		await process_frame
	game.start_game()
	await process_frame
	var p: Dictionary = game.Rules.ENEMIES["zombie"]
	var clips: Array = game.ENEMY_ANIMATIONS[p.get("animation", "zombie")]
	var lib = game.library_at(clips[0])
	var sums := {"instance": 0.0, "add": 0.0, "animator": 0.0, "bar": 0.0, "shadow": 0.0, "find": 0.0, "readd": 0.0}
	var n := 40
	for i in n:
		var t := Time.get_ticks_usec()
		var node: Node3D = game.world.instance_model(p.get("model", "zombie"))
		sums.instance += Time.get_ticks_usec() - t; t = Time.get_ticks_usec()
		game.field.add_child(node)
		sums.add += Time.get_ticks_usec() - t; t = Time.get_ticks_usec()
		var anim = CrowdAnimator.attach(node, lib, AnimationProfile.named(clips[1]), 1.0, 0.5)
		sums.animator += Time.get_ticks_usec() - t; t = Time.get_ticks_usec()
		for mesh in node.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sums.find += Time.get_ticks_usec() - t; t = Time.get_ticks_usec()
		game.world.add_shadow(node, Vector2(0.5, 0.4))
		sums.shadow += Time.get_ticks_usec() - t; t = Time.get_ticks_usec()
		var bar = StatusBar.attach(node, 2.0, 0.62)
		sums.bar += Time.get_ticks_usec() - t; t = Time.get_ticks_usec()
		game.field.remove_child(node)
		game.field.add_child(node)
		sums.readd += Time.get_ticks_usec() - t
		node.queue_free()
		await process_frame
	for k in sums:
		print("%-9s %.3f ms" % [k, sums[k] / 1000.0 / n])
	quit()
