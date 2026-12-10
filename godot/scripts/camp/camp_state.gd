## The camp's state for a run: its five structures, their upgrades, damage and repairs. Plain data that ticks with
## the game clock wherever the hero is and whether or not the camp's scene is loaded; the scene (Camp) only shows
## it (Camp.show_structures) when a level, a ruin or a restoration changes.
##
## Rules:
##   * every structure has its own level, health and upgrade; nothing here is global;
##   * an upgrade is paid up front and runs on a timer, day and night; when it ends the level, maximum health and
##     benefits rise at once (damage taken stays taken);
##   * a destroyed structure loses its benefits (CampStructure.effect) and its upgrade waits; a repair brings it
##     back at the same level;
##   * a destroyed tent (hq) stops every upgrade: development waits until the tent is restored. The other
##     structures keep working;
##   * the whole camp has a level too (CampConfig.camp_levels): its territory, fence line, zones and people. It is
##     built like an upgrade (paid once, a timer day and night, waiting while the tent lies in ruins) and adds
##     to the structures, never replaces them: their levels, health and timers stay as they are.
## Money is not handled here: the game checks and spends it (Economy) around start_upgrade and repair.
class_name CampState
extends RefCounted

## Any value of a structure changed (level, health, upgrade): the view and the menu refresh.
signal changed(id: String)
signal upgraded(id: String, level: int)
signal destroyed(id: String)
signal restored(id: String)
## The whole camp reached a new level (its territory, zones and people come in).
signal camp_grown(level: int)

const HQ := "hq"
const FENCE := "fence"
## changed(CAMP): the camp level or its building changed.
const CAMP := "camp"

var config: CampConfig
var structures := {}                # id -> CampStructure, in config order
var order := PackedStringArray()
## The whole camp's level, and the seconds left of its building (0: none) and its full length.
var camp_level := 1
var camp_left := 0.0
var camp_total := 0.0
## The finished level waits for its ground to clear: seconds waited so far. `site_busy(level) -> bool` (the game's
## Game.camp_site_busy) says whether someone stands where the level's buildings appear; unset: never.
var camp_waited := 0.0
var site_busy: Callable

func setup(source: CampConfig) -> CampState:
	config = source
	structures.clear()
	order = source.ids()
	for spec in source.structures:
		structures[spec.id] = CampStructure.new(spec)
	return self

## A new run: every structure at level 1, whole.
func reset() -> void:
	for id in order:
		structures[id].reset()
		changed.emit(id)
	camp_level = 1
	camp_left = 0.0
	camp_total = 0.0
	camp_waited = 0.0
	changed.emit(CAMP)

func of(id: String) -> CampStructure:
	return structures.get(id)

func operational(id: String) -> bool:
	var item: CampStructure = structures.get(id)
	return item != null and item.operational()

## The tent standing: upgrades run and can start.
func developing() -> bool:
	return operational(HQ)

func step(delta: float) -> void:
	if not developing():
		return
	for id in order:
		var item: CampStructure = structures[id]
		if not item.upgrading() or item.destroyed():
			continue
		item.upgrade_left = maxf(0.0, item.upgrade_left - delta)
		if item.upgrade_left == 0.0:
			finish_upgrade(item)
	if camp_left > 0.0:
		camp_left = maxf(0.0, camp_left - delta)
		if camp_left == 0.0:
			if camp_site_waits(delta):
				camp_left = WAIT_LEFT
			else:
				finish_camp_level()

## The timer is out, but someone stands where the level's buildings appear: it waits (up to
## CampConfig.level_clear_wait seconds) instead of building over them.
const WAIT_LEFT := 0.0001

func camp_site_waits(delta: float) -> bool:
	if not site_busy.is_valid() or camp_waited >= config.level_clear_wait or not site_busy.call(camp_level + 1):
		return false
	camp_waited += delta
	return true

## Waiting for the ground to clear (the menu says so).
func camp_site_waiting() -> bool:
	return camp_building() and camp_waited > 0.0

## Why `id` cannot start an upgrade now ("" when it can). Money is the caller's to check.
func upgrade_block(id: String) -> String:
	var item: CampStructure = structures.get(id)
	if item == null:
		return "Нет такой постройки"
	if item.maxed():
		return "Максимальный уровень"
	if item.upgrading():
		return "Уже улучшается"
	if item.destroyed():
		return "Сначала восстанови"
	if not developing():
		return "Палатка разрушена"
	return ""

func upgrade_cost(id: String) -> int:
	var next := of(id).next()
	return 0 if next == null else next.cost

func start_upgrade(id: String) -> bool:
	if upgrade_block(id) != "":
		return false
	var item: CampStructure = structures[id]
	item.upgrade_total = maxf(0.0, item.next().build_seconds)
	item.upgrade_left = item.upgrade_total
	if item.upgrade_left <= 0.0:
		finish_upgrade(item)
	else:
		changed.emit(id)
	return true

func finish_upgrade(item: CampStructure) -> void:
	# the level's own growth: health a camp level added (hp_bonus) or a benchmark's fortify stays on top
	var grown := maxf(0.0, item.next().max_hp - item.current().max_hp)
	item.level += 1
	item.max_hp += grown
	item.hp = clampf(item.hp + grown, 0.0, item.max_hp)
	item.upgrade_left = 0.0
	item.upgrade_total = 0.0
	upgraded.emit(item.id(), item.level)
	changed.emit(item.id())

# --- the whole camp's level --------------------------------------------------------------------------------

func camp_spec() -> CampLevelSpec:
	return config.camp_level(camp_level)

## The next camp level, or null at the top.
func camp_next() -> CampLevelSpec:
	return null if camp_maxed() else config.camp_level(camp_level + 1)

func camp_maxed() -> bool:
	return camp_level >= config.max_camp_level()

func camp_building() -> bool:
	return camp_left > 0.0

func camp_cost() -> int:
	var next := camp_next()
	return 0 if next == null else next.cost

## Why the next camp level cannot be started now ("" when it can). Money is the caller's to check.
func camp_block() -> String:
	var next := camp_next()
	if next == null:
		return "Максимальный уровень лагеря"
	if camp_building():
		return "Уже строится"
	if not developing():
		return "Палатка разрушена"
	for id in next.requires:
		var item: CampStructure = structures.get(id)
		if item != null and item.level < int(next.requires[id]):
			return "Нужно: %s ур. %d" % [item.spec.title, int(next.requires[id])]
	return ""

## Starts building the next camp level (paid by the caller). False when blocked, so a second press does nothing.
func start_camp_level() -> bool:
	if camp_block() != "":
		return false
	camp_total = maxf(0.0, camp_next().build_seconds)
	camp_left = camp_total
	camp_waited = 0.0
	if camp_left <= 0.0:
		finish_camp_level()
	else:
		changed.emit(CAMP)
	return true

## The level is built: the territory grows, structures get the level's extra health (a ruin only its maximum: no
## free repair), the scene shows the level's objects and people.
func finish_camp_level() -> void:
	if camp_maxed():
		return
	camp_level += 1
	camp_left = 0.0
	camp_total = 0.0
	camp_waited = 0.0
	var spec := camp_spec()
	for id in spec.hp_bonus:
		var item: CampStructure = structures.get(id)
		if item == null:
			continue
		var bonus := float(spec.hp_bonus[id])
		item.max_hp += bonus
		if item.operational():
			item.hp = minf(item.max_hp, item.hp + bonus)
		changed.emit(id)
	camp_grown.emit(camp_level)
	changed.emit(CAMP)

## The dev mode (DevMode): every camp level and every structure level at once, whole, without build timers and
## without each step's signals (no notices, no XP); the caller shows the camp afterwards.
func complete_all() -> void:
	set_block_signals(true)
	while not camp_maxed():
		finish_camp_level()
	for id in order:
		var item: CampStructure = structures[id]
		item.upgrade_left = 0.0
		item.upgrade_total = 0.0
		while not item.maxed():
			finish_upgrade(item)
		item.hp = item.max_hp
		item.enemy_damage = 0.0
	set_block_signals(false)
	for id in order:
		changed.emit(id)
	changed.emit(CAMP)

## A benefit of the camp's level (each level lists its full set).
func camp_effect(key: String, fallback: Variant = null) -> Variant:
	var spec := camp_spec()
	return fallback if spec == null else spec.effects.get(key, fallback)

## The camp's ground plate in camp space at its level.
func territory() -> Rect2:
	return config.territory(camp_level)

## Enemy damage; returns the health lost.
func damage(id: String, amount: float) -> float:
	var item: CampStructure = structures.get(id)
	if item == null or item.destroyed() or amount <= 0.0:
		return 0.0
	var lost := minf(item.hp, amount)
	item.hp -= lost
	item.enemy_damage += lost
	if item.destroyed():
		destroyed.emit(id)
	changed.emit(id)
	return lost

## Money a full repair costs, before the engineer's discount: the missing health priced by level, and a fee per
## level when it lies in ruins. 0 when whole.
func repair_price(id: String) -> float:
	var item: CampStructure = structures.get(id)
	if item == null or item.hp >= item.max_hp:
		return 0.0
	var price := (item.max_hp - item.hp) * config.repair_per_hp * (1.0 + (item.level - 1) * config.repair_level_scale)
	if item.destroyed():
		price += config.ruin_fee * item.level
	return price

## Why `id` cannot be repaired now ("" when it can). The tent can always be restored; while it lies in ruins the
## others wait for it.
func repair_block(id: String) -> String:
	var item: CampStructure = structures.get(id)
	if item == null:
		return "Нет такой постройки"
	if item.hp >= item.max_hp:
		return "Цела"
	if id != HQ and not developing():
		return "Сначала палатка"
	return ""

## A full repair; returns the health restored. The level stays.
func repair(id: String) -> float:
	if repair_block(id) != "":
		return 0.0
	var item: CampStructure = structures[id]
	var was_destroyed := item.destroyed()
	var restored_hp := item.max_hp - item.hp
	item.hp = item.max_hp
	item.enemy_damage = maxf(0.0, item.enemy_damage - restored_hp)
	if was_destroyed:
		restored.emit(id)
	changed.emit(id)
	return restored_hp

func total_hp() -> float:
	var sum := 0.0
	for id in order:
		sum += structures[id].hp
	return sum

func total_max_hp() -> float:
	var sum := 0.0
	for id in order:
		sum += structures[id].max_hp
	return sum

func all_destroyed() -> bool:
	for id in order:
		if structures[id].operational():
			return false
	return true

## Health, levels and timers as plain data (the camp area unloaded and loaded again, checks).
func snapshot() -> Dictionary:
	var data := {}
	for id in order:
		data[id] = structures[id].to_dict()
	data[CAMP] = {"level": camp_level, "left": camp_left, "total": camp_total, "waited": camp_waited}
	return data

func restore(data: Dictionary) -> void:
	for id in order:
		if data.has(id):
			structures[id].from_dict(data[id])
		changed.emit(id)
	var whole: Dictionary = data.get(CAMP, {})
	camp_level = clampi(int(whole.get("level", 1)), 1, config.max_camp_level())
	camp_left = float(whole.get("left", 0.0))
	camp_total = float(whole.get("total", 0.0))
	camp_waited = float(whole.get("waited", 0.0))
	changed.emit(CAMP)

## Benchmarks and checks: every structure gets `hp` of health, so a long horde run keeps the camp standing.
func fortify(hp: float) -> void:
	for id in order:
		var item: CampStructure = structures[id]
		item.max_hp = maxf(item.max_hp, hp)
		item.hp = item.max_hp
		changed.emit(id)

## Checks: every structure in ruins at once (the signals fire as for real damage).
func destroy_all() -> void:
	for id in order:
		damage(id, structures[id].hp)
