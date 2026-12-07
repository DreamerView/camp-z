## Class ability names, icons and the five levels of gameplay parameters.
const XP := [0, 250, 750, 1750, 3500]
const COOLDOWN := [60, 55, 50, 45, 40]
const TITLES := {"ranger": "Bullet Time", "doctor": "Лечение", "engineer": "Строительство и ремонт", "heavy": "Защитный режим"}
const ICONS := {"ranger": "aim", "doctor": "heart", "engineer": "build", "heavy": "armor"}
const LEVELS := {
	"ranger": [
		{"duration": 3, "world_speed": 0.60},
		{"duration": 4, "world_speed": 0.55},
		{"duration": 5, "world_speed": 0.50},
		{"duration": 6, "world_speed": 0.45},
		{"duration": 8, "world_speed": 0.40},
	],
	"doctor": [
		{"heal": 0.15, "radius": 2.0},
		{"heal": 0.20, "radius": 3.0},
		{"heal": 0.30, "radius": 4.0},
		{"heal": 0.40, "radius": 5.0},
		{"heal": 0.50, "radius": 6.0},
	],
	"engineer": [
		{"construction": 1.2, "repair": 1.5, "discount": 0.20},
		{"construction": 1.4, "repair": 1.8, "discount": 0.30},
		{"construction": 1.6, "repair": 2.0, "discount": 0.40},
		{"construction": 1.8, "repair": 2.5, "discount": 0.50},
		{"construction": 2.0, "repair": 3.0, "discount": 0.70},
	],
	"heavy": [
		{"reduction": 0.20, "duration": 5},
		{"reduction": 0.30, "duration": 6},
		{"reduction": 0.40, "duration": 7},
		{"reduction": 0.50, "duration": 8},
		{"reduction": 0.60, "duration": 10},
	],
}

static func describe(id: String, level: int) -> String:
	var stats: Dictionary = LEVELS[id][level - 1]
	var cooldown: int = COOLDOWN[level - 1]
	match id:
		"ranger": return "%d с · мир %d%% · откат %d с" % [stats.duration, roundi(stats.world_speed * 100), cooldown]
		"doctor": return "%d%% HP · %d м · откат %d с" % [roundi(stats.heal * 100), int(stats.radius), cooldown]
		"heavy": return "−%d%% урона · %d с · откат %d с" % [roundi(stats.reduction * 100), stats.duration, cooldown]
		_: return "Лагерь ×%.1f · ремонт ×%.1f\nСкидка %d%%" % [stats.construction, stats.repair, roundi(stats.discount * 100)]
