## The camp: its single scene, its five independent structures, the levels of the whole camp (territory, built
## from the tent menu) and the camp guards (assets/camp/camp.tres). Every balance number of the camp lives here,
## not in the scripts.
class_name CampConfig
extends Resource

static var PATH: String = ModelSet.camp_config()

@export_file("*.tscn") var scene := ""
## Level 1's own scene (ADR-0030): the first camp level is a standalone composition; levels 2+ still load
## `scene` (their standalone scenes come later, one per level).
@export_file("*.tscn") var scene_level1 := ""
@export var structures: Array[StructureSpec] = []
## The whole camp's levels, first one first (CampLevelSpec): territory, price, building time, guards.
@export var camp_levels: Array[CampLevelSpec] = []

@export_group("Repair")
## Money per missing HP, before the level factor and the engineer's discount.
@export var repair_per_hp := 0.12
## Each level above the first makes a repair this much dearer (0.25: level 3 pays x1.5).
@export var repair_level_scale := 0.25
## A destroyed structure also pays this per level to stand up again.
@export var ruin_fee := 10

@export_group("Camp levels")
## A finished camp level waits at most this many seconds for its ground to clear (nobody standing where its
## buildings appear) before it comes in anyway; whoever is still there is pushed out of the new boxes.
@export var level_clear_wait := 20.0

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
## Seconds a target may stay out of sight before a guard gives it up (then it walks back to the route).
@export var guard_lose_sight := 2.2
## Patrol pace as a share of the guard's speed, and how long it stands at a route point watching outwards.
@export var guard_patrol_mult := 0.6
@export var guard_pause_min := 0.8
@export var guard_pause_max := 2.4
## Ambient residents (CampGuards): unarmed-looking neighbours walking the scene's Residents routes between
## the camp's places. Visual only: zombies never hunt them, they never shoot, and while a zombie is near
## the camp they stop and watch instead of walking through the fight.
@export_group("Camp residents")
@export var resident_speed := 2.0
@export var resident_pause_min := 2.0
@export var resident_pause_max := 5.0
## Sentries on the watchtowers (CampLevelSpec.posts): how far they look and shoot from the platform, and the
## seconds between two sentries reporting when the towers are built (no hitch: one body a moment).
@export var sentry_sight := 17.0
@export var sentry_range := 15.0
@export var sentry_stagger := 0.6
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

func max_camp_level() -> int:
	return maxi(1, camp_levels.size())

## Camp levels start at 1 (null when the config has none).
func camp_level(number: int) -> CampLevelSpec:
	if camp_levels.is_empty():
		return null
	return camp_levels[clampi(number, 1, camp_levels.size()) - 1]

## The ground plate of camp level `number` in camp space.
func territory(number: int) -> Rect2:
	var spec := camp_level(number)
	return Rect2(-5.0, -5.0, 10.0, 10.0) if spec == null else spec.territory

## The guards' route at camp level `number`: the nearest level at or below it that has one, else `patrol`.
func patrol_route(number: int) -> PackedVector2Array:
	for n in range(mini(number, camp_levels.size()), 0, -1):
		if not camp_levels[n - 1].patrol.is_empty():
			return camp_levels[n - 1].patrol
	return patrol

## The sentry posts at camp level `number`: the nearest level at or below it that has some (none before).
func sentry_posts(number: int) -> PackedVector3Array:
	for n in range(mini(number, camp_levels.size()), 0, -1):
		if not camp_levels[n - 1].posts.is_empty():
			return camp_levels[n - 1].posts
	return PackedVector3Array()

func ids() -> PackedStringArray:
	var result := PackedStringArray()
	for item in structures:
		result.append(item.id)
	return result
