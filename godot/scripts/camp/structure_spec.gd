## A camp structure (tent, medical post, armory, supply point, fence): its name and levels. Every structure has its
## own progression; nothing here depends on another structure. Data in assets/camp/camp.tres (CampConfig).
class_name StructureSpec
extends Resource

## Stable id: state, saves of a run, detection targets ("camp_<id>") and the Camp.tscn module metadata use it.
@export var id := ""
@export var title := ""
## UiIcons kind for the tent menu.
@export var icon := "build"
## What the structure is for, one line.
@export var role := ""
@export var levels: Array[StructureLevel] = []

func max_level() -> int:
	return levels.size()

## Levels start at 1.
func level(number: int) -> StructureLevel:
	return levels[clampi(number, 1, levels.size()) - 1]
