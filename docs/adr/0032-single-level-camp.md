# ADR-0032: Keep the camp at level 1

**Status:** accepted

## Decision

The whole camp remains at level 1, «Убежище», for the run. The level 2 survivors' camp and level 3 military outpost, their expansion purchase flow, scene replacement, and the level 2 expansion cutscene are removed. The five existing structures keep their independent upgrades and existing visuals.

The active camp is `godot/assets/camp/CampLevel1.tscn` (and its optimized counterpart). Legacy saves remain readable without changing the save format: saved whole-camp levels above 1 resolve to level 1, and obsolete whole-camp construction timers are discarded. Structure levels, health, and timers remain independent and are restored as before.

## Consequences

- `CampConfig` exposes one available camp stage and uses the shelter scene directly.
- The expansion menu row and runtime cutscene hooks are removed.
- `Camp.tscn` and its optimized copy, along with the camp expansion story assets, are removed.
- The forest clearing only needs to preserve the shelter footprint.
- Camp placement and legacy save compatibility are covered by the camp checks.

This supersedes the current-product behavior described in ADR-0018, ADR-0023, ADR-0026, and ADR-0030. Those records remain as historical decisions.
