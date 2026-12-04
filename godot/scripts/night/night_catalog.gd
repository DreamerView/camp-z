## The registry of night kinds: assets/nights/nights.tres lists every NightDefinition. Adding a night = one
## more sub-resource there (docs/DYNAMIC_NIGHT_SYSTEM.md, "Новый тип ночи").
class_name NightCatalog
extends Resource

const PATH := "res://assets/nights/nights.tres"

@export var nights: Array[NightDefinition] = []
## Combination rules by night number: up to how many kinds come together, and how likely each count is.
@export var combo_from := {2: 11, 3: 21}
@export var combo_chance := {2: 0.35, 3: 0.25}
## Nights 1..tutorial_nights are always "normal"-safe: only nights with min_night <= the night count, and
## night 1 is always the plain one.
@export var first_night := "normal"
## A night kind that came last night weighs this much less tonight; two nights running, it is skipped.
@export var repeat_penalty := 0.3
## Combined difficulty allowed: base + per_night * night (no impossible stacks early on).
@export var difficulty_base := 1.0
@export var difficulty_per_night := 0.06
## Safety limits on the combined modifiers, whatever the combination.
@export var limits := {
	"spawn_count": 1.6, "enemy_speed": 1.45, "enemy_hp": 1.5, "attack_rate": 1.5,
	"spawn_interval_min": 0.55, "ambient_min": 0.4, "loot_amount": 3.0,
}

static var shared: NightCatalog

static func get_shared() -> NightCatalog:
	if shared == null:
		shared = load(PATH) as NightCatalog
	return shared

func find(id: String) -> NightDefinition:
	for d in nights:
		if d.id == id:
			return d
	return null

func ids() -> PackedStringArray:
	var out := PackedStringArray()
	for d in nights:
		out.append(d.id)
	return out
