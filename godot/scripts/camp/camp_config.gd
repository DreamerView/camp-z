## The camp: its single scene, its five independent structures and the camp guards (assets/camp/camp.tres).
## Every balance number of the camp lives here, not in the scripts.
class_name CampConfig
extends Resource

static var PATH: String = ModelSet.camp_config()

@export_file("*.tscn") var scene := ""
@export var structures: Array[StructureSpec] = []

@export_group("Repair")
## Money per missing HP, before the level factor and the engineer's discount.
@export var repair_per_hp := 0.12
## Each level above the first makes a repair this much dearer (0.25: level 3 pays x1.5).
@export var repair_level_scale := 0.25
## A destroyed structure also pays this per level to stand up again.
@export var ruin_fee := 10

@export_group("Tent menu")
## The tent menu is at hand within this many metres of the tent.
@export var menu_reach := 2.6

@export_group("Camp guards")
## Seconds before a fallen guard comes back.
@export var guard_respawn := 25.0
## The tent below this share of its health (or destroyed) pauses the guards' respawn; the living fight on.
@export var guard_pause_below := 0.35
## Weapon (Rules.WEAPONS id), hp, armor, speed (m/s), range (m), damage, interval (s), pellets.
@export var guard_stats := {"weapon": "m4", "hp": 110, "armor": 30, "speed": 4.6, "range": 9.5, "damage": 18.0, "interval": 1.0, "pellets": 1}
@export var guard_models := PackedStringArray(["staff_guard_1", "staff_guard_2"])
@export var guard_names := PackedStringArray(["Часовой", "Дозорный", "Караульный"])
## Guards look for zombies this far from themselves and chase them no further than `guard_leash` from the camp.
@export var guard_sight := 14.0
@export var guard_leash := 17.0
## Seconds between two searches for a target.
@export var guard_search := 0.3
## Patrol route in camp space (x, z), walked in order.
@export var patrol := PackedVector2Array([Vector2(0.0, 3.0), Vector2(-2.2, 2.0), Vector2(-2.4, -0.6), Vector2(2.3, -1.2), Vector2(2.4, 1.9)])
## Farther than this from the hero, with no zombie near the camp, guards stand at their patrol point and only their
## respawn timers run (the simplified simulation).
@export var far_distance := 45.0

static var shared: CampConfig

static func get_shared() -> CampConfig:
	if shared == null:
		shared = load(PATH) as CampConfig
	return shared

func spec(id: String) -> StructureSpec:
	for item in structures:
		if item.id == id:
			return item
	return null

func ids() -> PackedStringArray:
	var result := PackedStringArray()
	for item in structures:
		result.append(item.id)
	return result
