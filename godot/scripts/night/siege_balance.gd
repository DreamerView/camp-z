## Siege balance without changing stored HP: the existing level/segment economy is intact.
extends RefCounted

const KAMIKAZE := "zombie_kamikaze"
const FIRST_NIGHT := 4
const FUSE := 1.20
const REACH := 2.50
const PUSH := 0.50
const READY_COLOR := Color("#bc681e")
const FUSE_COLOR := Color("#ff3e18")

## Raw zombie damage multiplier for wood barricades, wood fence, metal fence and reinforced wall.
const FENCE_DAMAGE := [1.0, 0.88, 0.74, 0.60]

static func fence_damage_scale(fence_level: int) -> float:
	return FENCE_DAMAGE[clampi(fence_level, 1, FENCE_DAMAGE.size()) - 1]

static func kamikaze_chance(night: int) -> float:
	return 0.0 if night < FIRST_NIGHT else minf(0.08, 0.04 + (night - FIRST_NIGHT) * 0.008)

static func kamikaze_limit(night: int) -> int:
	return 2 if night < 9 else 3
