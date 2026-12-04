## The night's life cycle, decisions only (no nodes, no visuals): rolls the night when it falls, keeps it until
## dawn, remembers what came before (fewer repeats), and clears everything on dawn, death or a new run.
## Rolling depends only on the run seed and the night number: pressing "start night" twice, or starting the
## same night again with the same seed, gives the same night. A future server calls apply_state instead of
## begin, and the game runs on what it sends.
class_name NightManager
extends RefCounted

signal night_began(context: NightContext)
signal night_ended(context: NightContext)

var catalog: NightCatalog
var run_seed := 0
var history: Array = []                 # PackedStringArray per night, oldest first
var context: NightContext               # null by day
## Developer override: these kinds instead of a roll (cleared by clear_force). Debug builds only set it.
var forced := PackedStringArray()

func _init(source: NightCatalog = null) -> void:
	catalog = source if source != null else NightCatalog.get_shared()

## A new run: a fresh seed (or the given one, for tests and replays) and no history.
func new_run(seed_value := 0) -> void:
	end(false)
	run_seed = seed_value if seed_value != 0 else randi()
	history.clear()

static func night_seed(run: int, night: int) -> int:
	return hash([run, night]) & 0x7fffffff

## Rolls tonight once; while the night is on, asking again returns the same night (no rerolls).
func begin(night: int) -> NightContext:
	if context != null:
		return context
	var seed_value := night_seed(run_seed, night)
	var kinds := forced.duplicate()
	if kinds.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		kinds = NightSelector.pick(catalog, night, history, rng)
	context = NightContext.make(catalog, night, seed_value, kinds)
	history.append(kinds)
	night_began.emit(context)
	return context

## Dawn (or the end of the run): the night's modifiers stop.
func end(notify := true) -> void:
	if context == null:
		return
	var finished := context
	context = null
	if notify:
		night_ended.emit(finished)

func active() -> bool:
	return context != null

func force(kinds: PackedStringArray) -> void:
	forced = kinds

func clear_force() -> void:
	forced = PackedStringArray()

## What a server would keep and send: the seed, what came before, the night that is on.
func state() -> Dictionary:
	return {"run_seed": run_seed, "history": history.map(func(k): return Array(k)),
		"night": context.to_dict() if context != null else {}}

func apply_state(data: Dictionary) -> void:
	run_seed = int(data.get("run_seed", run_seed))
	history = []
	for k in data.get("history", []):
		history.append(PackedStringArray(k))
	var night_data: Dictionary = data.get("night", {})
	var was := context
	context = NightContext.from_dict(night_data) if not night_data.is_empty() else null
	if context != null and was == null:
		night_began.emit(context)
	elif context == null and was != null:
		night_ended.emit(was)
