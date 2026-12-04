## Picks tonight's night kinds: weighted random over the kinds available on this night, fewer repeats, more
## kinds together on later nights, never two that conflict or a stack harder than the night allows.
## Deterministic for a given RandomNumberGenerator state (the run seed and the night number seed it).
class_name NightSelector
extends RefCounted

## `history`: the ids picked on earlier nights, oldest first (Array of PackedStringArray).
static func pick(catalog: NightCatalog, night: int, history: Array, rng: RandomNumberGenerator) -> PackedStringArray:
	if night <= 1 and catalog.find(catalog.first_night) != null:
		return PackedStringArray([catalog.first_night])
	var pool := available(catalog, night)
	if pool.is_empty():
		return PackedStringArray([catalog.first_night])
	var chosen := PackedStringArray()
	var first := weighted(pool, rng, history, catalog.repeat_penalty)
	chosen.append(first.id)
	if not first.combinable:
		return chosen
	var count := combo_count(catalog, night, rng)
	var budget := catalog.difficulty_base + catalog.difficulty_per_night * night
	var stacked := first.difficulty
	while chosen.size() < count:
		var options: Array[NightDefinition] = []
		for d in pool:
			if not d.combinable or chosen.has(d.id) or stacked + d.difficulty > budget:
				continue
			if compatible(catalog, chosen, d):
				options.append(d)
		if options.is_empty():
			break
		var next := weighted(options, rng, history, catalog.repeat_penalty)
		chosen.append(next.id)
		stacked += next.difficulty
	return chosen

static func available(catalog: NightCatalog, night: int) -> Array[NightDefinition]:
	var out: Array[NightDefinition] = []
	for d in catalog.nights:
		if d.enabled and d.weight > 0.0 and night >= d.min_night:
			out.append(d)
	return out

## How many kinds come together tonight: 1 up to night 10, maybe 2 from night 11, maybe 3 from night 21
## (catalog.combo_from / combo_chance).
static func combo_count(catalog: NightCatalog, night: int, rng: RandomNumberGenerator) -> int:
	var count := 1
	for n in [3, 2]:
		if night >= int(catalog.combo_from.get(n, 1 << 30)) and rng.randf() < float(catalog.combo_chance.get(n, 0.0)):
			return n
	return count

## Both ways: a kind's conflicts list names the other, or the other names it.
static func compatible(catalog: NightCatalog, chosen: PackedStringArray, candidate: NightDefinition) -> bool:
	for id in chosen:
		var other := catalog.find(id)
		if other == null or not other.combinable:
			return false
		if candidate.conflicts.has(id) or other.conflicts.has(candidate.id):
			return false
	return true

static func weighted(options: Array[NightDefinition], rng: RandomNumberGenerator, history: Array, penalty: float) -> NightDefinition:
	var weights: Array[float] = []
	var total := 0.0
	var last: PackedStringArray = history[history.size() - 1] if history.size() >= 1 else PackedStringArray()
	var before: PackedStringArray = history[history.size() - 2] if history.size() >= 2 else PackedStringArray()
	for d in options:
		var w := d.weight
		if last.has(d.id):
			w *= 0.0 if before.has(d.id) else penalty
		weights.append(w)
		total += w
	if total <= 0.0:
		return options[rng.randi() % options.size()]
	var roll := rng.randf() * total
	for i in options.size():
		roll -= weights[i]
		if roll < 0.0:
			return options[i]
	return options[options.size() - 1]
