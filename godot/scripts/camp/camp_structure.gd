## The live state of one camp structure: level, health, damage taken from enemies and the running upgrade. Plain
## data, no node: it lives on whether the camp's scene is loaded or not (CampState).
class_name CampStructure
extends RefCounted

var spec: StructureSpec
var level := 1
var hp := 0.0
var max_hp := 0.0
## Health taken by enemies and not yet repaired (the engineer's XP counts only this back).
var enemy_damage := 0.0
## Seconds left of the running upgrade (0: none) and its full length.
var upgrade_left := 0.0
var upgrade_total := 0.0

func _init(source: StructureSpec) -> void:
	spec = source
	reset()

func reset() -> void:
	level = 1
	max_hp = spec.level(1).max_hp
	hp = max_hp
	enemy_damage = 0.0
	upgrade_left = 0.0
	upgrade_total = 0.0

func id() -> String:
	return spec.id

func operational() -> bool:
	return hp > 0.0

func destroyed() -> bool:
	return hp <= 0.0

func upgrading() -> bool:
	return upgrade_left > 0.0

func maxed() -> bool:
	return level >= spec.max_level()

func current() -> StructureLevel:
	return spec.level(level)

## The next level, or null at the top.
func next() -> StructureLevel:
	return null if maxed() else spec.level(level + 1)

## A benefit of the current level; nothing while destroyed.
func effect(key: String, fallback: Variant = null) -> Variant:
	return fallback if destroyed() else current().effects.get(key, fallback)

func to_dict() -> Dictionary:
	return {"level": level, "hp": hp, "max_hp": max_hp, "enemy_damage": enemy_damage, "upgrade_left": upgrade_left, "upgrade_total": upgrade_total}

func from_dict(data: Dictionary) -> void:
	level = clampi(int(data.get("level", 1)), 1, spec.max_level())
	max_hp = float(data.get("max_hp", spec.level(level).max_hp))
	hp = clampf(float(data.get("hp", max_hp)), 0.0, max_hp)
	enemy_damage = float(data.get("enemy_damage", 0.0))
	upgrade_left = float(data.get("upgrade_left", 0.0))
	upgrade_total = float(data.get("upgrade_total", 0.0))
