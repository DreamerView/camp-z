extends SceneTree
## Whole-camp expansion was removed. Legacy saves remain readable and resolve to the sole level 1 scene.

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var config: CampConfig = CampConfig.get_shared()
	assert(config.max_camp_level() == 1 and config.camp_levels.size() == 1, "available camp stages")
	assert(config.scene == ModelSet.camp_config().replace("camp.tres", "CampLevel1.tscn"))
	assert(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/camp/Camp.tscn")))
	assert(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/camp-optimized/Camp.tscn")))
	var state := CampState.new().setup(config)
	state.restore({CampState.CAMP: {"level": 3, "left": 12.0, "total": 40.0, "waited": 5.0}})
	assert(state.camp_level == 1 and not state.camp_building() and state.camp_left == 0.0)
	assert(state.start_camp_level() == false)
	print("PASS check-camp-levels: one shelter level; legacy level 2/3 saves clamp safely to level 1")
	quit()
