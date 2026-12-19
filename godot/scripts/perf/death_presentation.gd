extends RefCounted
const Rules = preload("res://scripts/rules.gd")
const DeathMotion = preload("res://scripts/perf/hero_death_motion.gd")
## Local solo defeat presentation. Never owns results, scoring or the character's state.
const MIN_FALL := 1.65
const MAX_FALL := 2.15
const MAX_CLIP := 2.2

static func play(game) -> void:
	var model: Node3D = game.hero_model
	var camera: Camera3D = game.world.camera
	var animator: CharacterAnimator = game.hero_animator
	var was_first_person: bool = game.world.camera.is_first_person()
	game.ui.status.hide()
	game.ui.close_shop()
	var title := make_caption(game)
	if game.qa_trace_enabled and OS.has_feature("web"):
		JavaScriptBridge.eval("performance.mark('camp-z-qa-death-start')", true)
	var long_weapon := bool(Rules.WEAPONS.get(game.weapon, {}).get("two_handed", false))
	var seconds := DeathMotion.play(model, animator, long_weapon)
	var duration := clampf(seconds + 0.35, MIN_FALL, MAX_FALL)
	var use_clip := seconds > 0.0
	if use_clip and game.qa_trace_enabled and OS.has_feature("web"):
		JavaScriptBridge.eval("performance.mark('camp-z-death-%s')" % ("long" if long_weapon else "sidearm"), true)
	if not use_clip and is_instance_valid(animator) and is_instance_valid(animator.tree) and animator.has_role("dead"):
		var clip: Animation = animator.library.get_animation(animator.roles["dead"])
		use_clip = clip != null and clip.length > 0.0 and clip.length <= MAX_CLIP
		if use_clip:
			duration = clampf(clip.length + 0.18, MIN_FALL, MAX_FALL)
			animator.die()
	if not use_clip and is_instance_valid(animator) and is_instance_valid(animator.tree):
		# Hold its current pose while the existing character falls; do not load another model or clip.
		animator.tree.active = false

	var feet: Vector3 = model.global_position
	var pose: Vector3 = model.rotation
	var camera_start: Vector3 = camera.global_position
	var camera_basis := camera.global_transform.basis
	var camera_end := camera_start
	var eye_target := feet + Vector3.UP * 0.47
	if was_first_person:
		var forward: Vector2 = game.world.camera.forward_on_ground()
		var right: Vector2 = game.world.camera.right_on_ground()
		var offset := -forward * 2.65 + right * 0.85
		var desired := feet + Vector3(offset.x, 1.58, offset.y)
		var clip_start := feet + Vector3.UP * 1.02
		var allowed: float = game.clip_camera(clip_start, desired)
		camera_end = clip_start.lerp(desired, clampf(allowed - 0.055, 0.0, 1.0))
		# If the player is pressed into a wall, stay at the old angle instead of showing a clipped face.
		was_first_person = camera_end.distance_squared_to(eye_target) > 0.85
	var tween: Tween = game.create_tween().set_ignore_time_scale(true)
	tween.tween_method(func(t: float) -> void:
		if not is_instance_valid(model) or not is_instance_valid(camera):
			return
		if not use_clip:
			var fall := smoothstep(0.02, 0.53, t)
			model.rotation = pose + Vector3(0.18 * fall, 0.0, -PI * 0.48 * fall)
			model.global_position = feet + Vector3.UP * 0.13 * fall
		if was_first_person:
			var pull := smoothstep(0.0, 0.60, t)
			camera.global_position = camera_start.lerp(camera_end, pull)
			var target := eye_target + Vector3.UP * 0.62 * (1.0 - pull)
			# Basis slerp preserves the original look angle on the first frame.
			if camera.global_position.distance_squared_to(target) > 0.05:
				var separation := camera.global_position - target
				if absf(separation.normalized().dot(Vector3.UP)) < 0.98:
					var target_basis := Basis.looking_at(-separation, Vector3.UP)
					camera.global_transform = Transform3D(camera_basis.slerp(target_basis, pull), camera.global_position)
		title.modulate.a = smoothstep(0.15, 0.34, t)
	, 0.0, 1.0, duration)
	tween.tween_callback(func() -> void:
		var layer := title.get_parent()
		if is_instance_valid(layer):
			layer.queue_free()
		if game.qa_trace_enabled and OS.has_feature("web"):
			JavaScriptBridge.eval("performance.mark('camp-z-qa-death-result')", true)
		game.ui.show_menu("result")
	)

static func make_caption(game) -> Label:
	var layer := CanvasLayer.new()
	layer.layer = 30
	game.add_child(layer)
	var title := Label.new()
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.text = "ТЫ ПОГИБ"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color("#f0d5cc"))
	title.add_theme_color_override("font_outline_color", Color("#250d0c"))
	title.add_theme_constant_override("outline_size", 8)
	layer.add_child(title)
	var viewport_size: Vector2 = game.get_viewport().get_visible_rect().size
	title.position = Vector2(0.0, viewport_size.y * 0.72)
	title.size = Vector2(viewport_size.x, viewport_size.y * 0.13)
	title.modulate.a = 0.0
	return title
