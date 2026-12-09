## One level of a camp structure (StructureSpec.levels): what reaching it costs, how long the work takes, the health
## it gives and what it does. Pure data in assets/camp/camp.tres; the game reads `effects` by key, so a new benefit
## is a new key there plus the one place that uses it.
##
## Effects by structure (each level lists its full set, not the difference):
##   hq       guards (camp guards on patrol)
##   medpost  heal (HP/s for the hero within radius), radius (m), medkits (sells medkits), allies (heals fighters too)
##   armory   weapons (Rules.WEAPONS ids on sale; the pistol is always the hero's)
##   supply   ammo (rounds for the weapon in hand), ammo_all (rounds for every owned weapon), armor (vests),
##            reserve (x the spare rounds a weapon can carry), discount (share off ammo and vests)
##   fence    nothing but health: while it stands the camp's plate keeps zombies out
class_name StructureLevel
extends Resource

## Money the upgrade to this level costs (level 1: none, it stands from the start).
@export var cost := 0
## Seconds the upgrade takes; it runs day and night, wherever the hero is.
@export var build_seconds := 0.0
@export var max_hp := 200.0
## The benefit in a few words, for the tent menu ("+1 охранник").
@export var benefit := ""
@export var effects := {}
