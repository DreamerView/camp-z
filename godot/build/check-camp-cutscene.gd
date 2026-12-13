extends SceneTree
## The removed camp expansion cutscene has no runtime hooks or assets. Hero introduction stories remain available.



func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	assert(not FileAccess.file_exists("res://assets/story/camp/level_2/story.json"))
	assert(not FileAccess.get_file_as_string("res://scripts/story/story_library.gd").contains("load_camp"))
	assert(not FileAccess.get_file_as_string("res://scripts/story/story_library.gd").contains("play_camp"))
	var source := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(not source.contains("camp_story") and not source.contains("camp_level_built"))
	print("PASS check-camp-cutscene: removed level 2 cutscene assets and runtime hooks")
	quit()
