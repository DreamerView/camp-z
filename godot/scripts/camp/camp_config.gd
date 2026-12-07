## The first camp scene and its maximum health.
class_name CampConfig
extends Resource

static var PATH: String = ModelSet.camp_config()

@export var levels: Array[CampLevelSpec] = []

static var shared: CampConfig

static func get_shared() -> CampConfig:
	if shared == null:
		shared = load(PATH) as CampConfig
	return shared

func count() -> int:
	return levels.size()

## Level numbers start at 1.
func spec(level: int) -> CampLevelSpec:
	return levels[clampi(level, 1, levels.size()) - 1]
