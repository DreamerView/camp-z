extends RefCounted
## Pacing rules only. Game owns the clock and the host owns the simulation.
enum Stage { OPENING, PRESSURE, FINALE }

const MAX_NIGHT := 110.0
const SPAWN_STOP := 2.0
const REINFORCE_STOP := 5.0
const RETREAT_LIFE := 24.0
const PERK_BEAT := 2.6

static func duration(night: int) -> float:
	return minf(MAX_NIGHT, 34.0 + maxi(1, night) * 5.0)

static func progress(night: int, left: float) -> float:
	return clampf(1.0 - left / duration(night), 0.0, 1.0)

static func stage(night: int, left: float) -> int:
	var p := progress(night, left)
	return Stage.OPENING if p < 0.25 else (Stage.PRESSURE if p < 0.72 else Stage.FINALE)

static func field_limit(night: int, beat: int, modifier: float, hard_cap: int) -> int:
	var base := 8 + night * (2 if beat == Stage.OPENING else (3 if beat == Stage.PRESSURE else 4))
	return clampi(roundi(base * modifier), 6, hard_cap)

static func rest_factor(beat: int) -> float:
	return 1.0 if beat == Stage.OPENING else (0.88 if beat == Stage.PRESSURE else 0.72)

static func boss_due(progress_now: float, total: int, left: int) -> bool:
	if left <= 0 or total <= 0:
		return false
	# Guaranteed enough time to react. Several tanks are spread through the second half.
	var order := clampi(total - left, 0, total - 1)
	var at := 0.50 if total == 1 else lerpf(0.45, 0.76, float(order) / (total - 1))
	return progress_now >= at

static func mutant_due(progress_now: float) -> bool:
	return progress_now >= 0.38
