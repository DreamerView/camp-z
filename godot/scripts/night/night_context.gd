## The state of the night that is on: which kinds, the seed, and the modifiers they add up to. The game reads
## only this (never the definitions), so a server can send it instead of rolling it (to_dict / from_dict).
## Difficulty and reward formulas live here too (docs/DYNAMIC_NIGHT_SYSTEM.md, "Формулы").
class_name NightContext
extends RefCounted

const MULTIPLIED := ["spawn_count", "spawn_interval", "enemy_speed", "enemy_hp", "attack_rate", "hero_focus",
	"camp_focus", "loot_chance", "loot_amount", "score", "dawn_bonus", "ambient", "sun"]

var night := 1
var seed_value := 0
var ids := PackedStringArray()
var started_msec := 0
## Combined modifiers (names as in NightDefinition).
var values := {}
## Rewards: every gold drop, score and the dawn bonus are multiplied by these (combos pay more).
var reward := 1.0
var difficulty := 0.0
## Seeded per night: packs, golden zombies, siege sides come out the same for the same seed.
var rng := RandomNumberGenerator.new()

static func neutral() -> Dictionary:
	return {
		"spawn_count": 1.0, "spawn_interval": 1.0, "enemy_speed": 1.0, "enemy_hp": 1.0, "attack_rate": 1.0,
		"hero_focus": 1.0, "camp_focus": 1.0, "dog_share": 0.0, "pack_size": 1, "spawn_sides": 4, "mutants": 0,
		"golden_share": 0.0, "loot_chance": 1.0, "loot_amount": 1.0, "score": 1.0, "dawn_bonus": 1.0,
		"tint": Color(1, 1, 1), "tint_strength": 0.0, "ambient": 1.0, "sun": 1.0, "fog_end": 0.0, "fire": 1.0,
		"headlamp": 1.0,
	}

static func make(catalog: NightCatalog, night_number: int, night_seed: int, kinds: PackedStringArray) -> NightContext:
	var context := NightContext.new()
	context.night = night_number
	context.seed_value = night_seed
	context.ids = kinds
	context.started_msec = Time.get_ticks_msec()
	context.rng.seed = night_seed
	var defs: Array[NightDefinition] = []
	for id in kinds:
		var d := catalog.find(id)
		if d != null:
			defs.append(d)
	context.values = combine(defs, catalog.limits)
	context.difficulty = 0.0
	for d in defs:
		context.difficulty += d.difficulty
	context.reward = reward_multiplier(defs.size(), context.difficulty)
	return context

## Adds the kinds up: multipliers multiply, shares and pack sizes take the largest, the fog the nearest, the
## fire the dimmest, the tint the blend of the tinted ones; then the safety limits (no impossible night).
static func combine(defs: Array[NightDefinition], limits: Dictionary) -> Dictionary:
	var v := neutral()
	var tint_sum := Color(0, 0, 0)
	var tint_weight := 0.0
	for d in defs:
		for key in MULTIPLIED:
			v[key] = float(v[key]) * float(d.get(key))
		v.dog_share = maxf(v.dog_share, d.dog_share)
		v.pack_size = maxi(v.pack_size, d.pack_size)
		v.spawn_sides = mini(v.spawn_sides, d.spawn_sides)
		v.mutants = int(v.mutants) + d.mutants
		v.golden_share = maxf(v.golden_share, d.golden_share)
		if d.fog_end > 0.0:
			v.fog_end = d.fog_end if v.fog_end <= 0.0 else minf(v.fog_end, d.fog_end)
		v.fire = minf(v.fire, d.fire)
		v.headlamp = maxf(v.headlamp, d.headlamp)
		if d.tint_strength > 0.0:
			tint_sum += d.tint * d.tint_strength
			tint_weight += d.tint_strength
			v.tint_strength = maxf(v.tint_strength, d.tint_strength)
	if tint_weight > 0.0:
		v.tint = Color(tint_sum.r / tint_weight, tint_sum.g / tint_weight, tint_sum.b / tint_weight)
	for key in ["spawn_count", "enemy_speed", "enemy_hp", "attack_rate", "loot_amount"]:
		if limits.has(key):
			v[key] = minf(float(v[key]), float(limits[key]))
	v.spawn_interval = maxf(v.spawn_interval, float(limits.get("spawn_interval_min", 0.0)))
	v.ambient = maxf(v.ambient, float(limits.get("ambient_min", 0.0)))
	return v

## Combined nights pay for the risk: +20 % per extra kind and +10 % per point of difficulty.
static func reward_multiplier(kinds: int, difficulty_sum: float) -> float:
	return 1.0 + 0.2 * maxi(0, kinds - 1) + 0.1 * maxf(0.0, difficulty_sum)

## A mutant's health for this night and this camp: grows with the night and the camp's level (a stronger camp
## has turrets and walls to lean on), so it is a fight on night 5 and on night 30.
static func mutant_hp(base: float, night_number: int, camp_level: int, weapons_owned: int) -> float:
	return base * (1.0 + 0.12 * maxi(0, night_number - 5)) * (1.0 + 0.1 * maxi(0, camp_level - 1)) * (1.0 + 0.06 * maxi(0, weapons_owned - 1))

func has(id: String) -> bool:
	return ids.has(id)

func value(key: String):
	return values.get(key, neutral().get(key))

## Plain values only: what a server would send to every client.
func to_dict() -> Dictionary:
	var plain := values.duplicate()
	plain.tint = values.get("tint", Color(1, 1, 1)).to_html()
	return {"night": night, "seed": seed_value, "ids": Array(ids), "values": plain, "reward": reward,
		"difficulty": difficulty, "started_msec": started_msec}

static func from_dict(data: Dictionary) -> NightContext:
	var context := NightContext.new()
	context.night = int(data.get("night", 1))
	context.seed_value = int(data.get("seed", 0))
	context.ids = PackedStringArray(data.get("ids", []))
	context.values = neutral()
	var incoming: Dictionary = data.get("values", {})
	for key in incoming:
		context.values[key] = incoming[key]
	if context.values.tint is String:
		context.values.tint = Color.html(context.values.tint)
	context.reward = float(data.get("reward", 1.0))
	context.difficulty = float(data.get("difficulty", 0.0))
	context.started_msec = int(data.get("started_msec", 0))
	context.rng.seed = context.seed_value
	return context
