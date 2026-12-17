extends SceneTree

const Season = preload("res://scripts/world_season.gd")
const World = preload("res://scripts/world.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var settings := ConfigFile.new()
	if Season.load_choice(settings) != Season.SUMMER:
		fail("old profiles must keep summer")
		return
	settings.set_value("options", "season", "invalid")
	if Season.load_choice(settings) != Season.SUMMER:
		fail("unknown seasons must fall back to summer")
		return
	for index in Season.IDS.size():
		Season.save_choice(settings, index)
		var roundtrip := ConfigFile.new()
		if roundtrip.parse(settings.encode_to_text()) != OK or Season.load_choice(roundtrip) != index:
			fail("profile serialization failed")
			return
		if Season.next(index) != (index + 1) % Season.IDS.size():
			fail("selector cycle is broken")
			return
	var world := World.new()
	root.add_child(world)
	world.light_for_night(false, 3.0)
	world.set_decor_density(0.6)
	var day_far: float = world.camera.far
	var day_fog: float = world.environment.fog_depth_end
	var terrain_count: int = world.terrain_cells.size()
	var children: int = world.get_child_count()
	var summer_sun: Color = world.sun.light_color
	for index: int in [Season.AUTUMN, Season.WINTER]:
		world.set_season(index)
		if world.ground_paint.get_shader_parameter("season") != index or world.horizon.get_shader_parameter("season") != index:
			fail("season did not reach existing shaders")
			return
		if world.sun.light_color == summer_sun or world.camera.far != day_far or world.environment.fog_depth_end != day_fog:
			fail("season must change light color, never visibility range")
			return
		if world.terrain_cells.size() != terrain_count or world.get_child_count() != children:
			fail("season added geometry/collision")
			return
	world.light_for_night(true, 3.0)
	var night_far: float = world.camera.far
	world.set_season(Season.SUMMER)
	if not is_equal_approx(world.night_light, 1.0) or world.camera.far != night_far:
		fail("switching season must not reset night or its clipping")
		return
	for mesh: MultiMesh in world.decor_batches:
		if mesh.visible_instance_count != ceili(mesh.instance_count * 0.6):
			fail("restoring summer failed to restore the active quality density")
			return
	world.free()
	print("PASS seasons: profile, all palettes, stable topology/visibility, nighttime and density restoration")
	quit()

func fail(reason: String) -> void:
	push_error(reason)
	quit(1)
