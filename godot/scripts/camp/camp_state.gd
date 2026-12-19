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
##   * the whole camp uses its sole configured stage; legacy saved stages are clamped on restore.
## Money is not handled here: the game checks and spends it (Economy) around start_upgrade and repair.
class_name CampState
extends RefCounted

## Any value of a structure changed (level, health, upgrade): the view and the menu refresh.
signal changed(id: String)
signal upgraded(id: String, level: int)
signal destroyed(id: String)
signal restored(id: String)
## One fence segment changed state (its `destroyed_now` when it just fell): the view rebuilds that one's boxes
## and pieces only, and the camp counts a breach where it stood.
signal fence_segment(id: String, destroyed_now: bool)
## The whole camp reached a new level (its territory, zones and people come in).

const HQ := "hq"
const FENCE := "fence"
const FENCE_SIEGE = preload("res://scripts/night/siege_balance.gd")
## Short-lived host-only hit pressure by segment. Keep last clock in GDScript float precision.
## Never sent or saved, since it only tunes spacing between active strikes.
var fence_pressure: Dictionary = {}
## Metres gained along each edge for each completed fence upgrade.
const FENCE_TERRITORY_STEP := 0.5
const FENCE_TERRITORY_MAX := 3 * FENCE_TERRITORY_STEP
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
	fence_segments.clear()
	fence_def_order.clear()
	fence_pressure.clear()
	staff = {"single": {}, "patrol": [], "sentries": []}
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

# --- fence segments: every panel, the gate and every watch post has its own health -------------------------
## Segment id -> {"hp", "max_hp", "kind" ("panel"/"gate"/"post"), "center" (Vector2, camp space or world as the
## view registered it)}. A segment exists only once the view has registered its definition (Camp.fence_segment_
## defs); the fence structure's hp/max_hp are their sums, so the menu, the camp status and old saves keep working.
var fence_segments := {}
var fence_def_order := PackedStringArray()
## Hired camp staff (CampConfig.staff_roles): single posts by role, patrol by slot, sentries by post. Each entry
## is "none" (never hired / no slot), "alive" (hired and standing) or "dead" (hired before, fallen: rehire).
var staff := {"single": {}, "patrol": [], "sentries": []}

func staff_single(role: String) -> String:
	return String((staff.get("single", {}) as Dictionary).get(role, "none"))

func staff_set(role: String, state: String) -> void:
	(staff["single"] as Dictionary)[role] = state

## Patrol slots the camp may hire for: the tent's `guards` effect plus the camp level's (as CampGuards.wanted was).
func patrol_slots() -> int:
	return int(of(HQ).current().effects.get("guards", 0)) + int(camp_effect("guards", 0))

func _staff_array(key: String) -> Array:
	var list: Array = staff.get(key, [])
	return list

func staff_patrol_at(slot: int) -> String:
	var list := _staff_array("patrol")
	return String(list[slot]) if slot >= 0 and slot < list.size() else "none"

func staff_set_patrol(slot: int, state: String) -> void:
	var list := _staff_array("patrol")
	while list.size() <= slot:
		list.append("none")
	list[slot] = state
	staff["patrol"] = list

func staff_sentry_at(slot: int) -> String:
	var list := _staff_array("sentries")
	return String(list[slot]) if slot >= 0 and slot < list.size() else "none"

func staff_set_sentry(slot: int, state: String) -> void:
	var list := _staff_array("sentries")
	while list.size() <= slot:
		list.append("none")
	list[slot] = state
	staff["sentries"] = list

func ensure_sentry_slots(count: int) -> void:
	var list := _staff_array("sentries")
	while list.size() < count:
		list.append("none")
	staff["sentries"] = list

## The fence's health budget at its current level: the level's max_hp times the configured factor.
func fence_budget() -> float:
	var item := of(FENCE)
	return 0.0 if item == null else item.current().max_hp * config.segment_budget_factor

## Registers the view's segment definitions ([{"id", "kind", "center"}]): a new id starts whole, a known id keeps
## its health (clamped to its new maximum), and ids the view no longer has (another fence level's panels) go.
## The persistent gate keeps its damage over a fence upgrade; the new level's panels are newly built, whole.
func register_fence_segments(defs: Array) -> void:
	var counts := {"panel": 0, "gate": 0, "post": 0}
	for def: Dictionary in defs:
		var kind := String(def.get("kind", "panel"))
		counts[kind] = int(counts.get(kind, 0)) + 1
	var budget := fence_budget()
	var order := PackedStringArray()
	var next := {}
	for def: Dictionary in defs:
		var sid := String(def.get("id", ""))
		if sid == "" or next.has(sid):
			continue
		var kind := String(def.get("kind", "panel"))
		var share := config.segment_panel_share if kind == "panel" else config.segment_gate_share if kind == "gate" else config.segment_post_share
		var count := maxi(1, int(counts.get(kind, 1)))
		var max_hp := budget * share / count
		var old: Dictionary = fence_segments.get(sid, {})
		var hp := clampf(float(old.get("hp", max_hp)), 0.0, max_hp)
		next[sid] = {"hp": hp, "max_hp": max_hp, "kind": kind, "center": def.get("center", Vector2.INF)}
		order.append(sid)
	fence_segments = next
	fence_def_order = order
	sync_fence_aggregate()

## The fence structure's hp/max_hp/enemy damage follow the segments' sums (the menu and old saves read them).
func sync_fence_aggregate() -> void:
	var item := of(FENCE)
	if item == null or fence_segments.is_empty():
		return
	var hp := 0.0
	var max_hp := 0.0
	for sid in fence_segments:
		hp += float(fence_segments[sid].hp)
		max_hp += float(fence_segments[sid].max_hp)
	item.hp = hp
	item.max_hp = max_hp

func fence_segment_standing(sid: String) -> bool:
	return not fence_segments.has(sid) or float(fence_segments[sid].hp) > 0.0

func fence_breaches() -> Array[String]:
	var found: Array[String] = []
	for sid in fence_def_order:
		if float(fence_segments[sid].hp) <= 0.0:
			found.append(sid)
	return found

func fence_destroyed_count() -> int:
	return fence_breaches().size()

func fence_segment_hp() -> Dictionary:
	var out := {}
	for sid in fence_segments:
		out[sid] = float(fence_segments[sid].hp)
	return out

## The standing segment nearest `at` (by its registered centre), "" when none stands.
func fence_segment_at(at: Vector2) -> String:
	var best := ""
	var best_d := INF
	for sid in fence_def_order:
		if float(fence_segments[sid].hp) <= 0.0:
			continue
		var center: Vector2 = fence_segments[sid].get("center", Vector2.INF)
		var d := INF if not center.is_finite() else at.distance_squared_to(center)
		if d < best_d:
			best_d = d
			best = sid
	return best

## Authoritative enemy hit. Independent wear per section; a clear gap recovers the full
## force of the next strike. Every hit still counts, including a large simultaneous wave.
func strike_fence_segment(sid: String, raw: float, stamp: float) -> float:
	if raw <= 0.0 or not fence_segments.has(sid):
		return 0.0
	var seg: Dictionary = fence_segments[sid]
	if float(seg.hp) <= 0.0:
		return 0.0
	var tier := of(FENCE).level
	var damage := FENCE_SIEGE.fence_strike_damage(raw, tier, float(seg.max_hp))
	if tier <= 1:
		return damage_fence_segment(sid, damage)
	var before: Dictionary = fence_pressure.get(sid, {})
	var elapsed := stamp - float(before.get("stamp", stamp))
	var pressure := maxf(0.0, float(before.get("pressure", 0.0)) - elapsed * FENCE_SIEGE.FENCE_PRESSURE_DECAY) if elapsed >= 0.0 else 0.0
	var scaled := damage * FENCE_SIEGE.fence_pressure_multiplier(tier, pressure)
	before["stamp"] = stamp
	before["pressure"] = minf(FENCE_SIEGE.FENCE_PRESSURE_LIMIT, pressure + 1.0)
	fence_pressure[sid] = before
	var lost := damage_fence_segment(sid, scaled)
	if not fence_segment_standing(sid):
		fence_pressure.erase(sid)
	return lost

## Damage to one segment only; returns the health lost. Emits fence_segment (and the fence's own destroyed when
## the last segment falls).
func damage_fence_segment(sid: String, amount: float) -> float:
	if not fence_segments.has(sid) or amount <= 0.0:
		return 0.0
	var seg: Dictionary = fence_segments[sid]
	if float(seg.hp) <= 0.0:
		return 0.0
	var item := of(FENCE)
	var was_aggregate := item.hp > 0.0
	var lost := minf(float(seg.hp), amount)
	seg.hp = float(seg.hp) - lost
	fence_segments[sid] = seg
	item.enemy_damage += lost
	sync_fence_aggregate()
	if float(seg.hp) <= 0.0:
		fence_segment.emit(sid, true)
		if was_aggregate and item.destroyed():
			destroyed.emit(FENCE)
	changed.emit(FENCE)
	return lost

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
	if item.id() == FENCE and not fence_segments.is_empty():
		fence_pressure.clear()
		# the new fence level's budget stretches the persistent segments (the gate): their growth is added to the
		# health they still have, a fallen segment stays fallen until repaired.
		var counts := {"panel": 0, "gate": 0, "post": 0}
		for sid in fence_segments:
			var kind := String(fence_segments[sid].get("kind", "panel"))
			counts[kind] = int(counts.get(kind, 0)) + 1
		var budget := fence_budget()
		for sid in fence_segments:
			var seg: Dictionary = fence_segments[sid]
			var kind := String(seg.get("kind", "panel"))
			var share := config.segment_panel_share if kind == "panel" else config.segment_gate_share if kind == "gate" else config.segment_post_share
			var new_max := budget * share / maxi(1, int(counts.get(kind, 1)))
			var growth := maxf(0.0, new_max - float(seg.max_hp))
			seg.max_hp = new_max
			if float(seg.hp) > 0.0:
				seg.hp = minf(new_max, float(seg.hp) + growth)
			fence_segments[sid] = seg
		sync_fence_aggregate()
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
	changed.emit(CAMP)

## A benefit of the camp's level (each level lists its full set).
func camp_effect(key: String, fallback: Variant = null) -> Variant:
	var spec := camp_spec()
	return fallback if spec == null else spec.effects.get(key, fallback)

## The camp's ground plate in camp space at its level.
func territory() -> Rect2:
	return config.territory(camp_level).grow((of(FENCE).level - 1) * FENCE_TERRITORY_STEP)

## Enemy damage; returns the health lost. For the fence, `at` (the blow's place) picks the one segment that
## takes it; without a place (benchmarks and tests) the damage walks the standing segments in order.
func damage(id: String, amount: float, at := Vector2.INF) -> float:
	var item: CampStructure = structures.get(id)
	if item == null or item.destroyed() or amount <= 0.0:
		return 0.0
	if id == FENCE and not fence_segments.is_empty():
		if at.is_finite():
			var sid := fence_segment_at(at)
			return damage_fence_segment(sid, amount) if sid != "" else 0.0
		var left := amount
		var lost := 0.0
		for sid in fence_def_order:
			if left <= 0.0:
				break
			var took := damage_fence_segment(sid, left)
			lost += took
			left -= took
		return lost
	var lost := minf(item.hp, amount)
	item.hp -= lost
	item.enemy_damage += lost
	if item.destroyed():
		destroyed.emit(id)
	changed.emit(id)
	return lost

## Money a full repair costs, before the engineer's discount: the missing health priced by level, and a fee per
## level when it lies in ruins. 0 when whole. The fence prices its missing health against the level's own max_hp
## (its segments' budget is that times the factor), plus a flat fee per segment that lies in ruins.
func repair_price(id: String) -> float:
	var item: CampStructure = structures.get(id)
	if item == null or item.hp >= item.max_hp:
		return 0.0
	if id == FENCE and not fence_segments.is_empty():
		var sum_max := 0.0
		var sum_hp := 0.0
		for sid in fence_segments:
			sum_max += float(fence_segments[sid].max_hp)
			sum_hp += float(fence_segments[sid].hp)
		var missing := (sum_max - sum_hp) / maxf(sum_max, 1.0) * item.current().max_hp
		var price := missing * config.repair_per_hp * (1.0 + (item.level - 1) * config.repair_level_scale)
		return price + fence_destroyed_count() * config.segment_ruin_fee
	var price := (item.max_hp - item.hp) * config.repair_per_hp * (1.0 + (item.level - 1) * config.repair_level_scale)
	if item.destroyed():
		price += config.ruin_fee * item.level
	return price

## The damaged fence segment nearest `at` within `reach` metres of its centre ("" when none is hurt there):
## the segment the hero standing at the fence (or in the breach) repairs with E.
func fence_segment_damaged_near(at: Vector2, reach: float) -> String:
	var best := ""
	var best_d := reach * reach
	for sid in fence_def_order:
		var seg: Dictionary = fence_segments[sid]
		if float(seg.hp) >= float(seg.max_hp):
			continue
		var center: Vector2 = seg.get("center", Vector2.INF)
		if not center.is_finite():
			continue
		var d := at.distance_squared_to(center)
		if d <= best_d:
			best_d = d
			best = sid
	return best

## Money one fence segment's repair costs, before the engineer's discount: its share of the fence formula in
## repair_price (missing health priced against the level's own max_hp), plus the ruin fee when it lies in ruins.
func fence_segment_repair_price(sid: String) -> float:
	if not fence_segments.has(sid):
		return 0.0
	var seg: Dictionary = fence_segments[sid]
	var missing_seg := float(seg.max_hp) - float(seg.hp)
	if missing_seg <= 0.0:
		return 0.0
	var item := of(FENCE)
	var sum_max := 0.0
	for other in fence_segments:
		sum_max += float(fence_segments[other].max_hp)
	var missing := missing_seg / maxf(sum_max, 1.0) * item.current().max_hp
	var price := missing * config.repair_per_hp * (1.0 + (item.level - 1) * config.repair_level_scale)
	if float(seg.hp) <= 0.0:
		price += config.segment_ruin_fee
	return price

## Why one fence segment cannot be repaired now ("" when it can); the same standing-tent rule as repair_block.
func fence_segment_block(sid: String) -> String:
	if not fence_segments.has(sid):
		return "Нет такой части ограждения"
	var seg: Dictionary = fence_segments[sid]
	if float(seg.hp) >= float(seg.max_hp):
		return "Цела"
	if not developing():
		return "Сначала палатка"
	return ""

## Repair one fence segment whole, where it stands; returns the health restored. A rebuilt breach fires the same
## signals as the full fence repair in repair(), so the view redraws the piece and drops its breach status.
func repair_fence_segment(sid: String) -> float:
	if fence_segment_block(sid) != "":
		return 0.0
	var seg: Dictionary = fence_segments[sid]
	var was_destroyed := float(seg.hp) <= 0.0
	var restored_hp := float(seg.max_hp) - float(seg.hp)
	seg.hp = float(seg.max_hp)
	fence_segments[sid] = seg
	var item := of(FENCE)
	item.enemy_damage = maxf(0.0, item.enemy_damage - restored_hp)
	sync_fence_aggregate()
	if was_destroyed:
		restored.emit(FENCE)
		fence_segment.emit(sid, false)
	changed.emit(FENCE)
	return restored_hp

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

## A full repair; returns the health restored. The level stays. For the fence every segment is restored whole in
## the place it fell (and `restored` fires if any segment lay in ruins).
func repair(id: String) -> float:
	if repair_block(id) != "":
		return 0.0
	var item: CampStructure = structures[id]
	if id == FENCE and not fence_segments.is_empty():
		var was_broken := fence_destroyed_count() > 0
		var restored_hp := 0.0
		for sid in fence_segments:
			var seg: Dictionary = fence_segments[sid]
			restored_hp += float(seg.max_hp) - float(seg.hp)
			seg.hp = float(seg.max_hp)
			fence_segments[sid] = seg
		item.enemy_damage = 0.0
		sync_fence_aggregate()
		if was_broken:
			restored.emit(id)
			for sid in fence_def_order:
				fence_segment.emit(sid, false)
		changed.emit(id)
		return restored_hp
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

## Health, levels and timers as plain data (the camp area unloaded and loaded again, checks). The fence's
## segments and the hired staff ride along, so a camp comes back exactly as it was left between sessions.
func snapshot() -> Dictionary:
	var data := {}
	for id in order:
		data[id] = structures[id].to_dict()
	if not fence_segments.is_empty():
		var segs := {}
		for sid in fence_segments:
			var seg: Dictionary = fence_segments[sid]
			var center: Vector2 = seg.get("center", Vector2.INF)
			segs[sid] = {"hp": float(seg.hp), "max_hp": float(seg.max_hp), "kind": String(seg.get("kind", "panel")),
					"center": [center.x, center.y] if center.is_finite() else []}
		(data[FENCE] as Dictionary)["segments"] = segs
	data[CAMP] = {"level": camp_level, "left": camp_left, "total": camp_total, "waited": camp_waited}
	data["staff"] = staff.duplicate(true)
	return data

func restore(data: Dictionary) -> void:
	for id in order:
		if data.has(id):
			structures[id].from_dict(data[id])
		changed.emit(id)
	var whole: Dictionary = data.get(CAMP, {})
	var saved_level := int(whole.get("level", 1))
	camp_level = clampi(saved_level, 1, config.max_camp_level())
	camp_left = float(whole.get("left", 0.0)) if saved_level <= config.max_camp_level() else 0.0
	camp_total = float(whole.get("total", 0.0)) if saved_level <= config.max_camp_level() else 0.0
	camp_waited = float(whole.get("waited", 0.0)) if saved_level <= config.max_camp_level() else 0.0
	# the fence segments: their centres are re-registered by the view; until then the saved ones aim the blows
	fence_segments.clear()
	fence_def_order.clear()
	fence_pressure.clear()
	var segs: Dictionary = (data.get(FENCE, {}) as Dictionary).get("segments", {})
	for sid in segs:
		var seg: Dictionary = segs[sid]
		var raw_center: Array = seg.get("center", [])
		var center := Vector2(float(raw_center[0]), float(raw_center[1])) if raw_center.size() == 2 else Vector2.INF
		fence_segments[sid] = {"hp": float(seg.get("hp", 0.0)), "max_hp": float(seg.get("max_hp", 0.0)),
				"kind": String(seg.get("kind", "panel")), "center": center}
		fence_def_order.append(sid)
	sync_fence_aggregate()
	var saved_staff: Dictionary = data.get("staff", {})
	staff = {"single": (saved_staff.get("single", {}) as Dictionary).duplicate(),
			"patrol": (saved_staff.get("patrol", []) as Array).duplicate(),
			"sentries": (saved_staff.get("sentries", []) as Array).duplicate()}
	changed.emit(CAMP)

## Benchmarks and checks: every structure gets `hp` of health, so a long horde run keeps the camp standing.
func fortify(hp: float) -> void:
	for id in order:
		var item: CampStructure = structures[id]
		item.max_hp = maxf(item.max_hp, hp)
		item.hp = item.max_hp
		changed.emit(id)
	if not fence_segments.is_empty():
		for sid in fence_segments:
			var seg: Dictionary = fence_segments[sid]
			seg.max_hp = maxf(float(seg.max_hp), hp)
			seg.hp = float(seg.max_hp)
			fence_segments[sid] = seg
		sync_fence_aggregate()

## Checks: every structure in ruins at once (the signals fire as for real damage).
func destroy_all() -> void:
	for id in order:
		damage(id, structures[id].hp)
