extends RefCounted
## A run preset is independent of hero, graphics and the rolled kind of night.
## Only the host owns gameplay difficulty in a synchronized room.
const DEFAULT := "normal"
const ORDER := ["easy", DEFAULT, "hard", "hardcore"]
const TITLES := {"easy": "Лёгкая", DEFAULT: "Средняя", "hard": "Сложная", "hardcore": "Хардкор"}
const DESCRIPTIONS := {
	"easy": "Меньше заражённых. Они слабее, медленнее и реже атакуют.",
	DEFAULT: "Классический баланс CAMP-Z без изменений.",
	"hard": "Больше заражённых. Они живучее, а подкрепления подходят быстрее.",
	"hardcore": "Самые плотные волны. Заражённые быстрее и чаще бьют.",
}

const FACTORS := {
	"easy": {"enemy_hp": 0.80, "enemy_speed": 0.92, "attack_rate": 0.86, "spawn_count": 0.78, "spawn_interval": 1.18},
	"hard": {"enemy_hp": 1.18, "enemy_speed": 1.06, "attack_rate": 1.08, "spawn_count": 1.16, "spawn_interval": 0.91},
	"hardcore": {"enemy_hp": 1.35, "enemy_speed": 1.12, "attack_rate": 1.18, "spawn_count": 1.32, "spawn_interval": 0.82},
}
# The combined night/event limits still guard the base roll. A preset is bounded again here;
# Game's existing MAX_ENEMIES and MAX_WAVE remain the hard field and wave budgets.
const MAXIMUM := {"enemy_hp": 1.85, "enemy_speed": 1.60, "attack_rate": 1.65, "spawn_count": 1.80}

static func valid_id(value: Variant) -> String:
	if (value is String or value is StringName) and TITLES.has(str(value)):
		return str(value)
	return DEFAULT

static func from_settings(settings: ConfigFile) -> String:
	return valid_id(settings.get_value("options", "difficulty", DEFAULT))

static func title(value: Variant) -> String:
	return TITLES[valid_id(value)]

static func apply(base: Dictionary, value: Variant) -> Dictionary:
	var result := base.duplicate()
	var id := valid_id(value)
	if id == DEFAULT:
		return result
	for key in FACTORS[id]:
		var scaled := float(base.get(key, 1.0)) * float(FACTORS[id][key])
		result[key] = maxf(0.20, scaled) if key == "spawn_interval" else minf(scaled, float(MAXIMUM[key]))
	return result
