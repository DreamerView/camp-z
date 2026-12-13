## One step of the camp's quest chain (QuestConfig.quests): what to do, how the game measures it ("kind"), and
## what it pays. Pure data; Game reads the live state and counters to measure progress (check_quests).
class_name QuestDef
extends Resource

## Stable id: the saved "done" set (and nothing else) keys on it, so rewards never pay twice.
@export var id := ""
## The line the player reads ("Пережить первую ночь").
@export var title := ""
## nights / kills / repairs / hero (counters), level (a structure's level), hire (a staff role alive).
@export var kind := ""
## The structure for "level" quests.
@export var structure := ""
## The staff role for "hire" quests.
@export var role := ""
## Target: nights/kills/repairs/hero counts, or the structure level to reach.
@export var level := 1
## Coins for finishing it: enough to make a real dent in the next step, never the whole next step.
@export var reward := 0
