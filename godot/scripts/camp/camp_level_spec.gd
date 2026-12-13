class_name CampLevelSpec
extends Resource

## Available visual stage of the whole camp. The project currently configures only level 1.
@export var title := ""
## The benefit in a few words, for the tent menu.
@export var benefit := ""
## Money the level costs (level 1: none) and the seconds its building takes.
@export var cost := 0
@export var build_seconds := 0.0
## The camp's ground plate in camp space (x, z of the min corner and the size): while the fence stands zombies
## cannot step on it, and whoever is on it is sheltered.
@export var territory := Rect2(-5.0, -5.0, 10.0, 10.0)
## Structure levels the building needs first: structure id -> level ({"hq": 2}).
@export var requires := {}
## Health the level adds to structures when it is done: structure id -> HP (the new fence line is the fence's).
@export var hp_bonus := {}
## Camp-wide benefits (each level lists its full set):
##   guards           camp guards on patrol on top of the tent's
##   squad            followers the hero may lead on top of Rules.SQUAD_MAX, while the tent (the barracks' structure)
##                    stands
##   repair_discount  share off structure repairs while the supply point (the workshop's structure) stands
@export var effects := {}
## The guards' patrol route at this level in camp space (empty: the previous level's route).
@export var patrol := PackedVector2Array()
## Sentry posts on the watchtowers' platforms: x, floor height, z in camp space, one sentry each (empty: the
## previous level's posts). Sentries stand, look and shoot; they do not walk.
@export var posts := PackedVector3Array()
