## Loads the existing first camp scene once. The same site stays in place between runs.
class_name CampSite
extends RefCounted

func setup(spec: CampLevelSpec, holder: Node3D) -> CampLevel:
	var scene := load(spec.scene) as PackedScene
	var camp := scene.instantiate() as CampLevel
	holder.add_child(camp)
	return camp
