extends RefCounted

const Rules = preload("res://scripts/rules.gd")

const START_COUNT := 3
const WAITING_LIMIT := 6
const DAYS_AVAILABLE := 3
const DAWN_CHANCE := 0.65
const INDOOR_CHANCE := 0.65
const SPAWN_CLEARANCE := 10.0
const GUARD_SEARCH_INTERVAL := 0.32
const GUARD_MOVE_INTERVAL := 0.35
const GUARD_THREAT_RADIUS := 16.0
## Hired guards of the settlement's buildings. The camp has its own watch (CampGuards, assets/camp/camp.tres).
const GUARD_MODELS := {
	"hospital": ["staff_doctor_1", "staff_doctor_2"],
	"police": ["staff_cop_1", "staff_cop_2"],
	"power": ["staff_electric_1", "staff_electric_2"],
}

const ROLES := {
	"follower": {"title": "Последователь", "cost": Rules.RECRUIT_COST, "limit": Rules.SQUAD_MAX, "weight": 4},
	"hospital": {"title": "Охранник больницы", "cost": 40, "limit": 2, "weight": 2},
	"police": {"title": "Полицейский", "cost": 45, "limit": 2, "weight": 2},
	"power": {"title": "Охранник электростанции", "cost": 40, "limit": 2, "weight": 2},
}

const GUARD_STATS := {
	"weapon": "m4", "hp": 100, "armor": 25, "speed": 4.85, "range": 9.2,
	"damage": 18.0, "interval": 1.05, "pellets": 1,
}

## Without the town (Rules.TOWN_ENABLED, ADR-0019) survivors wait in the forest round the camp (OUTDOOR_CAMP, metres
## from Rules.CAMP_AT, outside the largest camp level's fence and inside the arena) and only followers are offered:
## the settlement's guards have no buildings to guard.
const OUTDOOR_CAMP := [
	Vector2(-22.0, 6.0), Vector2(24.0, -9.0), Vector2(-14.0, -24.0), Vector2(17.0, 21.0),
	Vector2(-34.0, -12.0), Vector2(37.0, 13.0), Vector2(6.0, -31.0), Vector2(-28.0, 25.0),
	Vector2(40.0, -22.0), Vector2(-41.0, 17.0), Vector2(-6.0, 33.0),
]
const GUARD_ROLES := Rules.TOWN_ENABLED

## Where survivors wait outdoors, in world X/Z metres.
static func outdoor_points() -> Array:
	if Rules.TOWN_ENABLED:
		return OUTDOOR
	return OUTDOOR_CAMP.map(func(offset: Vector2) -> Vector2: return Rules.CAMP_AT + offset)

# Ground positions by roads and building approaches, in world X/Z metres.
const OUTDOOR := [
	Vector2(-39.5, 13.4), Vector2(-28.2, 8.6), Vector2(-18.7, 15.4),
	Vector2(-9.8, 19.0), Vector2(11.9, -1.0), Vector2(21.8, 8.1), Vector2(32.1, 6.8),
	Vector2(47.2, 5.7), Vector2(61.0, 8.6), Vector2(74.8, 19.0), Vector2(89.0, 23.5),
]

const POSTS := {
	"hospital": [Vector2(33.7, 1.3), Vector2(39.5, 1.7)],
	"police": [Vector2(57.0, 2.3), Vector2(62.0, 2.5)],
	"power": [Vector2(86.7, 28.4), Vector2(93.0, 28.4)],
}
