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
##     structures keep working.
## Money is not handled here: the game checks and spends it (Economy) around start_upgrade and repair.
class_name CampState
extends RefCounted

## Any value of a structure changed (level, health, upgrade): the view and the menu refresh.
signal changed(id: String)
signal upgraded(id: String, level: int)
signal destroyed(id: String)
signal restored(id: String)

const HQ := "hq"
const FENCE := "fence"

var config: CampConfig
var structures := {}                # id -> CampStructure, in config order
var order := PackedStringArray()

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
	var grown := item.next().max_hp - item.max_hp
	item.level += 1
	item.max_hp += grown
	item.hp = clampf(item.hp + grown, 0.0, item.max_hp)
	item.upgrade_left = 0.0
	item.upgrade_total = 0.0
	upgraded.emit(item.id(), item.level)
	changed.emit(item.id())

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
	return data

func restore(data: Dictionary) -> void:
	for id in order:
		if data.has(id):
			structures[id].from_dict(data[id])
		changed.emit(id)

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
