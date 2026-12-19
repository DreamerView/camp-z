## Siege strike rules; segment HP and costs are configured in camp.tres.
extends RefCounted

const KAMIKAZE := "zombie_kamikaze"
const FIRST_NIGHT := 4
const FUSE := 1.20
const REACH := 2.50
const PUSH := 0.50
const READY_COLOR := Color("#bc681e")
const FUSE_COLOR := Color("#ff3e18")

## Raw zombie damage multiplier for wood barricades, wood fence, metal fence and reinforced wall.
const FENCE_DAMAGE := [1.0, 0.73, 0.54, 0.43]
## High-energy hits lose some power against reinforced panels. The knee is based on MAX HP,
## so a nearly broken wall never becomes harder to finish, and small hits still add up.
const FENCE_IMPACT_KNEE := [1.0, 0.50, 0.42, 0.34]
const FENCE_IMPACT_OVERFLOW := [1.0, 0.32, 0.26, 0.20]
## Sustained overlapping impacts are still damage, but eight synchronized actors should
## not all get a full heavy hit on the same batched panel in one instant.
const FENCE_PRESSURE_DAMPING := [0.0, 0.40, 0.55, 0.68]
const FENCE_PRESSURE_DECAY := 2.25
const FENCE_PRESSURE_LIMIT := 4.0

static func fence_pressure_multiplier(fence_level: int, recent: float) -> float:
	var tier := clampi(fence_level, 1, FENCE_DAMAGE.size()) - 1
	return 1.0 - float(FENCE_PRESSURE_DAMPING[tier]) * clampf(recent / 3.0, 0.0, 1.0)

static func fence_damage_scale(fence_level: int) -> float:
	return FENCE_DAMAGE[clampi(fence_level, 1, FENCE_DAMAGE.size()) - 1]

## Only for authoritative zombie hits to one fence segment, not direct repairs or saved damage.
## Smooth compression, not a hit cap: larger attacks always do more damage and can still breach.
static func fence_strike_damage(raw: float, fence_level: int, segment_max_hp: float) -> float:
	var tier := clampi(fence_level, 1, FENCE_DAMAGE.size()) - 1
	var damage := maxf(0.0, raw) * float(FENCE_DAMAGE[tier])
	if tier == 0 or segment_max_hp <= 0.0:
		return damage
	var knee := segment_max_hp * float(FENCE_IMPACT_KNEE[tier])
	return minf(damage, knee) + maxf(0.0, damage - knee) * float(FENCE_IMPACT_OVERFLOW[tier])

static func kamikaze_chance(night: int) -> float:
	return 0.0 if night < FIRST_NIGHT else minf(0.08, 0.04 + (night - FIRST_NIGHT) * 0.008)

static func kamikaze_limit(night: int) -> int:
	return 2 if night < 9 else 3
