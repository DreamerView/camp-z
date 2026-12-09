extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var library := load("res://assets/animations/mixamo_library.res") as AnimationLibrary
	assert(library != null)
	var clip := library.get_animation(library.get_animation_list()[0])
	print("TRACK ", clip.track_get_path(0), " tracks=", clip.get_track_count())
	var model: Node3D = (load(ModelSet.models() + "engineer.glb") as PackedScene).instantiate()
	root.add_child(model)
	var animator := CharacterAnimator.attach(model, library, AnimationProfile.mixamo_shooter())
	assert(animator != null and animator.tree.active)
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	print("SKELETON ", skeleton.name, " unique=", skeleton.unique_name_in_owner, " motion_scale=", skeleton.motion_scale)
	var second: Node3D = (load(ModelSet.models() + "engineer.glb") as PackedScene).instantiate()
	root.add_child(second)
	var other := CharacterAnimator.attach(second, library, AnimationProfile.mixamo_shooter())
	assert(other.tree.tree_root == animator.tree.tree_root)
	for i in 10:
		animator.move(4.0, true, 0.016)
		await process_frame
	assert(not animator.play("fire"))
	animator.die()
	assert(animator.state == "dead")
	print("PASS: animator attaches, shares its graph, accepts movement and states")
	quit()
