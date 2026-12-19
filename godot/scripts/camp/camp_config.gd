## The camp: its single scene, its five independent structures, the levels of the whole camp (territory, built
## from the tent menu) and the camp guards (assets/camp/camp.tres). Every balance number of the camp lives here,
## not in the scripts.
class_name CampConfig
extends Resource

static var PATH: String = ModelSet.camp_config()

@export_file("*.tscn") var scene := ""
@export var structures: Array[StructureSpec] = []
## The available camp stages. The game currently has only the level 1 shelter.
@export var camp_levels: Array[CampLevelSpec] = []

@export_group("Repair")
## Money per missing HP, before the level factor and the engineer's discount.
@export var repair_per_hp := 0.12
## Each level above the first makes a repair this much dearer (0.25: level 3 pays x1.5).
@export var repair_level_scale := 0.25
## A destroyed structure also pays this per level to stand up again.
@export var ruin_fee := 10

@export_group("Fence segments")
## Every fence panel, the gate and every watch post is its own segment with its own health (CampState): a blow
## hurts only the segment it lands on, and a destroyed one leaves a breach only where it stood. The segments'
## health budget is the fence level's max_hp times this factor, split by the shares below.
@export var segment_budget_factor := 2.0
## Share of the budget the panels, sandbags and barricades get together (split equally between them).
@export var segment_panel_share := 0.62
## Share the gate gets on its own (it is one segment, and the widest opening).
@export var segment_gate_share := 0.10
## Share the watch posts get together (split equally between the posts).
@export var segment_post_share := 0.28
## A destroyed segment also pays this flat fee to stand up again (on top of its missing health).
@export var segment_ruin_fee := 3

@export_group("Camp staff")
## Who can be hired in the tent menu's "Персонал" page, and what each role does. Nobody of the camp's people
## appears on their own: a role stands here only while its roster entry (CampState.staff) is hired and alive.
## Keys: medic, gunsmith, engineer (one post each, at their NPC place), guard (patrol slots: the tent's `guards`
## effect decides how many), sentry (one slot per watch post). "structure"/"min_level": the building that must
## stand at that level to hire. Effects are wired where they are used (step_medpost, weapon prices, repairs).
@export var staff_roles := {
	"medic": {"title": "Медик", "price": 100, "structure": "medpost", "min_level": 1,
			"effect": "Медпункт лечит на 60% быстрее; со 2-го ур. медпункта лечит и охрану рядом."},
	"gunsmith": {"title": "Оружейник", "price": 120, "structure": "armory", "min_level": 1,
			"effect": "Оружие у прилавка на 15% дешевле."},
	"engineer": {"title": "Инженер", "price": 140, "structure": "supply", "min_level": 2,
			"effect": "Ремонт сооружений на 25% дешевле, улучшения на 15% быстрее."},
	"guard": {"title": "Часовой", "price": 70, "structure": "hq", "min_level": 1,
			"effect": "Патрулирует лагерь и стреляет по зомби. Число постов даёт палатка."},
	"sentry": {"title": "Часовой на вышке", "price": 110, "structure": "fence", "min_level": 1,
			"effect": "Сторожит вышку и стреляет по зомби с платформы. Один на пост."},
}
## NPC place name (Camp.staff_places) -> staff role: the place's person stands only while hired.
@export var staff_places_role := {"Medic": "medic", "Gunsmith": "gunsmith", "Engineer": "engineer"}

@export_group("Camp levels")
## A finished camp level waits at most this many seconds for its ground to clear (nobody standing where its
## buildings appear) before it comes in anyway; whoever is still there is pushed out of the new boxes.
@export var level_clear_wait := 20.0

@export_group("Camp guards")
## Seconds before a fallen guard comes back.
@export var guard_respawn := 25.0
## The tent below this share of its health (or destroyed) pauses the guards' respawn; the living fight on.
@export var guard_pause_below := 0.35
## Weapon (Rules.WEAPONS id), hp, armor, speed (m/s), range (m), damage, interval (s), pellets.
@export var guard_stats := {"weapon": "m4", "hp": 130, "armor": 45, "speed": 4.6, "range": 15.0, "damage": 24.0, "interval": 0.72, "pellets": 1}
@export var guard_models := PackedStringArray(["staff_guard_1", "staff_guard_2"])
@export var guard_names := PackedStringArray(["Часовой", "Дозорный", "Караульный"])
## Guards look for zombies this far from themselves and chase them no further than `guard_leash` from the camp.
@export var guard_sight := 20.0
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
@export var sentry_sight := 25.0
@export var sentry_range := 23.0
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
