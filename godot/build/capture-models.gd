extends SceneTree
# Original (left) and optimized (right, tools/optimize_models.gd) models side by side in their idle pose, and
# the camp levels from the same camera: build/qa/models-<id>.png, build/qa/models-camp-<n>-{original,optimized}.png.
const Rules = preload("res://scripts/rules.gd")
var game

func _initialize() -> void:
	capture.call_deferred()

func capture() -> void:
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.sound_on = false
	game.ui.visible = false
	for i in 10:
		await process_frame
	game.set_physics_process(false)
	game.hero_model.visible = false
	for b in game.buildings:
		b.node.visible = false
	var spot := Vector3(14, 0, 14)
	for id in ["engineer", "doctor", "ranger", "follower_1", "zombie", "zombie_woman", "zombie_hunter", "gromila", "tank", "zombie_dog", "zombie_dog_2"]:
		var pair := []
		for k in 2:
			var folder := "res://assets/models/" if k == 0 else "res://assets/models-optimized/"
			var node: Node3D = load(folder + id + ".glb").instantiate()
			game.field.add_child(node)
			var big: bool = id in ["tank", "gromila"]
			node.position = spot + Vector3((k - 0.5) * (1.6 if big else 0.95), 0, 0)
			pair.append(node)
			animate(id, node)
		for i in 20:
			for node in pair:
				var anim = node.get_meta("anim", null)
				if anim != null:
					anim.move(0.0, 0.03)
			await process_frame
		var height: float = 2.6 if id in ["tank", "gromila"] else (0.9 if id.begins_with("zombie_dog") else 1.75)
		var look := spot + Vector3(0, height * 0.55, 0)
		game.world.camera.look_at_from_position(look + Vector3(0, height * 0.12, height * 1.25 + 0.9), look)
		await save("models-" + id)
		for node in pair:
			node.queue_free()
		await process_frame
	game.camp_holder.visible = false
	for level in [1, 4]:
		for k in 2:
			var folder := "res://assets/camp/" if k == 0 else "res://assets/camp-optimized/"
			var scene: Node3D = load(folder + "level_%d.tscn" % level).instantiate()
			game.field.add_child(scene)
			scene.position = Vector3.ZERO
			game.world.camera.look_at_from_position(Vector3(6.5, 3.6, 8.5), Vector3(0, 0.9, 0))
			await save("models-camp-%d-%s" % [level, "original" if k == 0 else "optimized"])
			scene.queue_free()
			await process_frame
	print("PASS models captured")
	quit()

func animate(id: String, node: Node3D) -> void:
	if Rules.HEROES.has(id) or id.begins_with("follower"):
		CharacterAnimator.attach(node, game.animation_library, AnimationProfile.mixamo_shooter())
		return
	for kind in Rules.ENEMIES:
		var p: Dictionary = Rules.ENEMIES[kind]
		if p.get("model", kind) == id:
			var clips: Array = game.ENEMY_ANIMATIONS[p.get("animation", "zombie")]
			var anim = CrowdAnimator.attach(node, game.library_at(clips[0]), AnimationProfile.named(clips[1]))
			anim.player.seek(0.0, true)       # same phase for both (crowds start at a random one)
			node.set_meta("anim", anim)
			return

func save(name: String) -> void:
	for i in 5:
		await RenderingServer.frame_post_draw
	assert(root.get_viewport().get_texture().get_image().save_png("res://build/qa/%s.png" % name) == OK)
