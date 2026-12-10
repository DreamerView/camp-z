## One level of the whole camp (CampConfig.camp_levels): the camp's territory and what building it takes. The
## five structures keep their own levels (StructureSpec); a camp level adds ground round them, its fence line,
## zones and people. Level 1 is the camp a run starts with; each next level is built once from the tent menu:
## paid up front, then a timer that runs day and night (CampState.start_camp_level). Data in assets/camp/camp.tres.
##
## The scene shows a level's objects by their `camp_level` metadata (Camp.tscn): nodes, NPC places, interaction
## points and lights of camp level N appear once the camp reaches N; `camp_level_until` hides what a later level
## replaces. Level 3 (the military outpost) was added this way; levels 4-5 come the same way: one more entry here
## and their nodes in Camp.tscn.
class_name CampLevelSpec
extends Resource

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
