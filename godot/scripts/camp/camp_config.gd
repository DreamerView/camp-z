## Camp levels, in order. Adding a level = one more entry here + its scene (see README, "Развитие лагеря").
class_name CampConfig
extends Resource

const PATH := "res://assets/camp/camp_levels.tres"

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

func is_max(level: int) -> bool:
	return level >= levels.size()
