## Loads the camp scene: once behind the start menu, and again whenever the camp's area comes back after being
## unloaded (game.gd load_camp_view). The scene only shows CampState; nothing of the run lives in it. The camp
## stays at its level 1 «Убежище» scene for the entire run.
class_name CampSite
extends RefCounted

const Rules = preload("res://scripts/rules.gd")

func setup(config: CampConfig, holder: Node3D) -> Camp:
	var scene := load(config.scene) as PackedScene
	var camp := scene.instantiate() as Camp
	camp.position = Rules.camp_3d(Vector3.ZERO)
	holder.add_child(camp)
	return camp
