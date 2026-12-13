## The sequential quest chain (assets/quests.tres): one active quest at a time, each paid in coins on completion.
## The chain walks the whole camp progression — first night, the buildings in a sensible order, the first hires,
## repairs, the hero's dawn upgrades, then the long climb to level 4s and deep nights — so there is always a
## next, understood goal a few nights away. Data only; Game.quest_* measures and pays.
class_name QuestConfig
extends Resource

static var PATH := "res://assets/quests.tres"

@export var quests: Array[QuestDef] = []

static var shared: QuestConfig

static func get_shared() -> QuestConfig:
	if shared == null:
		shared = load(PATH) as QuestConfig
	return shared
