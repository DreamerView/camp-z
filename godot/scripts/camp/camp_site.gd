## Loads the camp scene: once behind the start menu, and again whenever the camp's area comes back after being
## unloaded (game.gd load_camp_view). The scene only shows CampState; nothing of the run lives in it. It stands at
## Rules.CAMP_AT, in the forest far from town (ADR-0017). Camp level 1 has its own scene (ADR-0030); levels 2+
## still load the one modular scene until their standalone scenes come.
class_name CampSite
extends RefCounted

const Rules = preload("res://scripts/rules.gd")

func setup(config: CampConfig, holder: Node3D, camp_level := 1) -> Camp:
	var path := config.scene_level1 if camp_level <= 1 and config.scene_level1 != "" else config.scene
	var scene := load(path) as PackedScene
	var camp := scene.instantiate() as Camp
	camp.position = Rules.camp_3d(Vector3.ZERO)
	holder.add_child(camp)
	return camp
