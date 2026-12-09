## Loads the camp scene: once behind the start menu, and again whenever the camp's area comes back after being
## unloaded (game.gd load_camp_view). The scene only shows CampState; nothing of the run lives in it.
class_name CampSite
extends RefCounted

func setup(config: CampConfig, holder: Node3D) -> Camp:
	var scene := load(config.scene) as PackedScene
	var camp := scene.instantiate() as Camp
	holder.add_child(camp)
	return camp
