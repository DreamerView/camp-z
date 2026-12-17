extends Node3D

const Rules = preload("res://scripts/rules.gd")
const OrbitCamera = preload("res://scripts/orbit_camera.gd")
const ResidenceLayout = preload("res://scripts/residence_layout.gd")
const LandmarkLayout = preload("res://scripts/landmark_layout.gd")
const ForestLayout = preload("res://scripts/forest_layout.gd")
const GROUND = preload("res://shaders/ground.gdshader")
const GROUND_MARKER = preload("res://shaders/ground_marker.gdshader")
const INFECTED = preload("res://shaders/infected.gdshader")
const SKY = preload("res://shaders/meadow_sky.gdshader")
const SCENERY = preload("res://shaders/scenery.gdshader")
const WorldSeason = preload("res://scripts/world_season.gd")
const TRAIL_SURFACE = preload("res://assets/textures/forest_floor.jpg")
const TURF_SURFACE = preload("res://assets/textures/meadow_turf.jpg")
## The town's road mask: loaded only with the town (ADR-0019; tools/build_web.py leaves it out of the build
## without). Off the town the ground samples its black edge anyway, so a black pixel draws the same.
const SETTLEMENT_TRACKS_PATH := "res://assets/textures/settlement_tracks.png"
const FOREST_TRACKS = preload("res://assets/textures/forest_tracks.png")
# The same overcast sky and warm forest light frame the camp in the menu and during the day.
const DAY_SKY := 0.55
const DAY_AMBIENT := Color("#abb8d1")
const DAY_AMBIENT_ENERGY := 0.46
const NIGHT_AMBIENT := Color("#8a90b0")
const DAY_FOG := Color("#687687")
const DAY_FOG_DENSITY := 0.56
const NIGHT_FOG := Color("#2c3142")
const DAY_SUN := Color("#ffd3a5")
const DAY_SUN_ENERGY := 0.84
const NIGHT_SUN := Color("#93a2e0")
const FOLIAGE := ["pine", "maple", "brush", "grass", "flowers_cream", "flowers_coral"]
const DECORATIONS := ["grass", "flowers_cream", "flowers_coral", "brush"]
# Models that keep the textured materials from their GLB instead of the shared vertex-colour paint.
const TEXTURED_MODELS := ["ranger", "doctor", "heavy", "woman_ranger", "woman_doctor", "woman_engineer", "woman_heavy", "tank", "gromila", "car", "car_1", "turret", "house", "house_1", "house_2", "house_3", "house_4", "house_5", "house_6", "electro_station", "med_station", "police_station", "zombie_woman", "zombie_kas", "zombie_afr", "zombie_afr_woman", "zombie_chiness", "zombie_chiness_woman", "zombie_dal", "zombie_dog", "zombie_dog_1", "zombie_dog_2", "zombie_dog_3", "zombie_hunter", "engineer", "zombie", "follower_1", "follower_2", "follower_3", "pistol", "shotgun", "m4", "ak47", "m14", "airdrop_plane", "airdrop_parachute", "airdrop_crate", "airdrop_crate_open"]
const CELL_SIZE := 4.0
## The forest: tools/build_foliage.py (Blender) makes these with painted textures - trees as trunks carrying
## spray and leaf cards, plants as crossed cards, rocks as meshes. They keep their own materials; see cut_out().
const REAL_FOLIAGE := ["pine", "maple", "brush", "grass", "flowers_cream", "flowers_coral", "rocks"]

class TerrainObstacle:
	var pos: Vector2
	var radius: float
	var height: float

	func _init(at: Vector2, size: float, height_limit: float) -> void:
		pos = at
		radius = size
		height = height_limit

class TerrainBox extends TerrainObstacle:
	var across: Vector2
	var along: Vector2
	var footprint: Rect2
	var section: Rect2
	var bottom := 0.0
	var walkable := false
	var surface_level := 0.0
	var surface_gradient := Vector2.ZERO

	func _init(at: Vector2, width_depth: Vector2, local_x: Vector2, local_z: Vector2, height_limit: float) -> void:
		super(at, width_depth.length() * 0.5, height_limit)
		across = local_x
		along = local_z
		footprint = Rect2(-width_depth * 0.5, width_depth)
		section = footprint

	func local_point(at: Vector2) -> Vector2:
		var offset := at - pos
		return Vector2(offset.dot(across), offset.dot(along))

	func overlaps(at: Vector2, clearance: float) -> bool:
		var point := local_point(at)
		return point.distance_squared_to(point.clamp(footprint.position, footprint.end)) < clearance * clearance

	func supports(at: Vector2) -> bool:
		return footprint.grow(0.005).has_point(local_point(at))

	func surface_at(at: Vector2) -> float:
		return surface_at_local(local_point(at))

	func surface_at_local(point: Vector2) -> float:
		return surface_level + (point.clamp(section.position, section.end) - section.get_center()).dot(surface_gradient)

	func blocks_actor(at: Vector2, feet: float, step: float) -> bool:
		if walkable:
			return supports(at) and feet + 1.88 > bottom and feet + step + 0.005 < surface_at(at)
		return feet + 1.88 > bottom and feet + 0.005 < height

	func wall_tangent(at: Vector2) -> Vector2:
		var point := local_point(at)
		var edge := point.clamp(section.position, section.end)
		var offset := point - edge
		return along if absf(offset.x) > absf(offset.y) else across

	func push_out(at: Vector2, clearance: float) -> Vector2:
		var reach := radius + clearance
		if at.distance_squared_to(pos) >= reach * reach:
			return at
		var point := local_point(at)
		if not footprint.grow(clearance).has_point(point):
			return at
		var edge := Camp.push_out_of_rect(point, clearance, section)
		return at if edge == point else pos + across * edge.x + along * edge.y

	func segment_hit(a: Vector3, b: Vector3, pad: float, none: float) -> float:
		var rect := footprint.grow(pad)
		var box := AABB(Vector3(rect.position.x, bottom, rect.position.y), Vector3(rect.size.x, height - bottom, rect.size.y))
		var start := local_point(Vector2(a.x, a.z))
		var end := local_point(Vector2(b.x, b.z))
		var local_start := Vector3(start.x, a.y, start.y)
		var local_end := Vector3(end.x, b.y, end.y)
		var hit: Variant = local_start if box.has_point(local_start) else box.intersects_segment(local_start, local_end)
		var length := a.distance_to(b)
		if not hit is Vector3 or length <= 0.0:
			return none
		if surface_gradient != Vector2.ZERO:
			var point := Vector2(hit.x, hit.z)
			var gap := float(hit.y) - surface_at_local(point)
			if gap > 0.0:
				var direction := local_end - local_start
				var closing := Vector2(direction.x, direction.z).dot(surface_gradient) - direction.y
				if closing <= 0.0:
					return none
				var crossing: Vector3 = hit + direction * (gap / closing)
				if not rect.has_point(Vector2(crossing.x, crossing.z)):
					return none
				hit = crossing
		var share := local_start.distance_to(hit) / length
		return share if share <= 1.0 else none

## The highest supported tread or floor that the actor can reach from its current foot level.
static func walk_height(at: Vector2, reachable: float, items: Array) -> float:
	var support := 0.0
	for item in items:
		if item is TerrainBox and item.walkable and item.supports(at):
			var top: float = item.surface_at(at)
			if top <= reachable + 0.005:
				support = maxf(support, top)
	return support

var model_cache: Dictionary = {}
var terrain_cells: Dictionary = {}
var camera := OrbitCamera.new()
var sun := DirectionalLight3D.new()
var fire := OmniLight3D.new()
var embers: CPUParticles3D
var flames: CPUParticles3D
var lantern: OmniLight3D
## The camp level's electric lamps (Camp.electric_lights): on, steady, from dusk to dawn; camp props only.
var electric: Array[OmniLight3D] = []
var headlamp := SpotLight3D.new()
## Quality.PRESETS night_lamps / lantern / fire_particles / decor_density (graphics only: no rule reads them).
var lamp_limit := 8
var lantern_allowed := true
var fire_particles := 1.0
var decor_batches: Array[MultiMesh] = []
var decor_kinds := {}
var decor_density := 1.0
var environment := Environment.new()
var paint := ShaderMaterial.new()
var grass_paint := ShaderMaterial.new()
var foliage_paint := ShaderMaterial.new()
var infected_paint := ShaderMaterial.new()
var ground_paint := ShaderMaterial.new()
var board_paint := ShaderMaterial.new()
var shadow_plane := PlaneMesh.new()
var horizon := ShaderMaterial.new()
var night_light := 0.0
var season := WorldSeason.SUMMER
var season_ambient := DAY_AMBIENT
var season_fog := DAY_FOG
var season_sun := DAY_SUN
## The quality level's sun shadow reach (Quality.PRESETS shadow_distance), set by Quality.apply_shadows.
## At night light_for_night scales it down (NIGHT_SHADOW_SCALE): moon shadows past ~15 m are invisible in the
## dark and fog, but their casters still cost the shadow pass.
var shadow_distance_base := 24.0
## Tonight's atmosphere (NightContext values: tint, ambient, sun, fog_end, fire, headlamp): `mood` eases toward
## `mood_target` over a few seconds and only shows as far as night has fallen, so dawn takes it away smoothly.
var mood := mood_of({})
var mood_target := mood_of({})
const MOOD_RATE := 0.45
const FAR := 85.0
## Beyond fog_depth_end the depth fog is saturated, so at night the sun's shadow reach and the camera's far
## plane both stop a little past it (ADR-0029): what is culled there was already pure fog colour. The forest's
## drawn range ends just past the fog wall too (apply_forest_range), under the quality level's own range.
const NIGHT_SHADOW_SCALE := 0.55
const FOG_FAR_MARGIN := 18.0
const FOG_RANGE_MARGIN := 10.0

func _ready() -> void:
	paint.shader = SCENERY
	paint.set_shader_parameter("ground_shade", 0.18)
	paint.set_shader_parameter("saturation", 0.5)
	paint.set_shader_parameter("roughness_base", 0.72)
	foliage_paint.shader = SCENERY
	foliage_paint.set_shader_parameter("saturation", 0.5)
	foliage_paint.set_shader_parameter("value", 0.74)
	foliage_paint.set_shader_parameter("mottle", 0.24)
	foliage_paint.set_shader_parameter("ground_shade", 0.42)
	foliage_paint.set_shader_parameter("sway", 0.09)
	foliage_paint.set_shader_parameter("roughness_base", 0.95)
	grass_paint.shader = SCENERY
	grass_paint.set_shader_parameter("saturation", 0.45)
	grass_paint.set_shader_parameter("value", 0.9)
	grass_paint.set_shader_parameter("ground_shade", 0.3)
	grass_paint.set_shader_parameter("sway", 0.22)
	grass_paint.set_shader_parameter("roughness_base", 0.97)
	infected_paint.shader = INFECTED
	board_paint.shader = SCENERY
	board_paint.set_shader_parameter("saturation", 0.42)
	board_paint.set_shader_parameter("value", 0.78)
	board_paint.set_shader_parameter("grain", 1.0)
	board_paint.set_shader_parameter("ground_shade", 0.2)
	shadow_plane.size = Vector2.ONE
	shadow_plane.material = make_marker_material(Color(0.07, 0.06, 0.04, 0.4), 0.02)
	var world_environment := WorldEnvironment.new()
	var sky := Sky.new()
	horizon.shader = SKY
	horizon.set_shader_parameter("night", DAY_SKY)
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.sky_material = horizon
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_sky_contribution = 0.0
	environment.ambient_light_color = DAY_AMBIENT
	environment.ambient_light_energy = DAY_AMBIENT_ENERGY
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = DAY_FOG
	environment.fog_depth_begin = 9.0
	environment.fog_depth_end = 58.0
	environment.fog_depth_curve = 1.25
	environment.fog_density = DAY_FOG_DENSITY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 0.98
	environment.tonemap_white = 6.0
	environment.fog_sky_affect = 0.0
	world_environment.environment = environment
	add_child(world_environment)
	sun.rotation_degrees = Vector3(-46, -34, 0)
	sun.light_color = DAY_SUN
	sun.light_energy = DAY_SUN_ENERGY
	sun.shadow_enabled = false             # Quality.apply sets it from Quality.PRESETS (shadows) before the first frame
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 34
	add_child(sun)
	fire.position = Vector3(0.0, 1.21, 0.0)
	fire.light_color = Color("#ff9b53")
	fire.light_energy = 0.75
	fire.omni_range = 11.5
	add_child(fire)
	make_embers()
	make_flames()
	headlamp.light_color = Color("#f1e9cf")
	headlamp.spot_range = 17
	headlamp.spot_angle = 32
	headlamp.spot_attenuation = 1.8
	headlamp.hide()
	add_child(headlamp)
	add_child(camera)
	camera.frame_camp()
	make_ground()
	make_forest()

static func mood_of(values: Dictionary) -> Dictionary:
	var fog_end := float(values.get("fog_end", 0.0))
	var tint: Color = values.get("tint", Color(1, 1, 1))
	return {"tint_r": tint.r, "tint_g": tint.g, "tint_b": tint.b, "tint": float(values.get("tint_strength", 0.0)),
		"ambient": float(values.get("ambient", 1.0)), "sun": float(values.get("sun", 1.0)),
		"fog": 1.0 if fog_end > 0.0 else 0.0, "fog_end": fog_end if fog_end > 0.0 else 46.0,
		"fire": float(values.get("fire", 1.0)), "headlamp": float(values.get("headlamp", 1.0))}

func frame_menu() -> void:
	light_for_night(false, 3.0)
	camera.frame_camp()

## Updates existing materials and lights once. Collision, shadows and visible range are unchanged.
func set_season(index: int) -> void:
	index = WorldSeason.valid(index)
	if season == index:
		return
	season = index
	season_ambient = WorldSeason.AMBIENT[season]
	season_fog = WorldSeason.FOG[season]
	season_sun = WorldSeason.SUN[season]
	ground_paint.set_shader_parameter("season", season)
	horizon.set_shader_parameter("season", season)
	foliage_paint.set_shader_parameter("season_tint", WorldSeason.FOLIAGE[season])
	grass_paint.set_shader_parameter("season_tint", WorldSeason.FOLIAGE[season])
	set_decor_density(decor_density)
	light_for_night(night_light > 0.5, 0.0)

func set_night_mood(values: Dictionary, immediate := false) -> void:
	mood_target = mood_of(values)
	if immediate:
		mood = mood_target.duplicate()

func light_for_night(is_night: bool, delta: float) -> void:
	for key in mood:
		mood[key] = move_toward(mood[key], mood_target[key], delta * MOOD_RATE * maxf(1.0, absf(mood_target[key] - mood[key])))
	var previous := night_light
	night_light = move_toward(night_light, float(is_night), delta * 0.62)
	if night_light != previous:
		horizon.set_shader_parameter("night", lerpf(DAY_SKY, 1.0, night_light))
		infected_paint.set_shader_parameter("night", night_light)
		ground_paint.set_shader_parameter("night", night_light)
		for material in [paint, foliage_paint, grass_paint, board_paint]:
			material.set_shader_parameter("night", night_light)
	# two unrelated waves: the fire breathes unevenly instead of pulsing (one light, no per-object script)
	var now := Time.get_ticks_msec()
	var glow := 0.08 * sin(now * 0.009) + 0.06 * sin(now * 0.0231 + 1.7) + 0.03 * sin(now * 0.057)
	var tint := Color(mood.tint_r, mood.tint_g, mood.tint_b)
	var tinted := float(mood.tint) * night_light
	var fogged := float(mood.fog) * night_light
	environment.ambient_light_color = season_ambient.lerp(NIGHT_AMBIENT, night_light).lerp(tint, tinted * 0.7)
	environment.ambient_light_energy = lerpf(DAY_AMBIENT_ENERGY, 0.52, night_light) * lerpf(1.0, mood.ambient, night_light)
	sun.light_color = season_sun.lerp(NIGHT_SUN, night_light).lerp(tint, tinted * 0.8)
	sun.light_energy = lerpf(DAY_SUN_ENERGY, 0.42, night_light) * lerpf(1.0, mood.sun, night_light)
	# fog night: a pale, near wall of fog; the camera stops drawing what the fog hides (cheaper on phones)
	environment.fog_light_color = season_fog.lerp(NIGHT_FOG, night_light).lerp(tint * 0.42, tinted * 0.6).lerp(Color("#5d6670"), fogged * 0.8)
	environment.fog_depth_begin = lerpf(9.0, 2.5, fogged)
	environment.fog_depth_end = lerpf(lerpf(58.0, 46.0, night_light), mood.fog_end, fogged)
	environment.fog_density = lerpf(lerpf(DAY_FOG_DENSITY, 0.94, night_light), 1.0, fogged)
	# the far plane stops just past the fog wall instead of always at FAR (ADR-0029): geometry beyond the
	# saturated fog was drawn but invisible; on foggy nights this is the same cut as before, a little deeper
	camera.far = minf(FAR, environment.fog_depth_end + FOG_FAR_MARGIN)
	apply_forest_range()
	sun.directional_shadow_max_distance = shadow_distance_base * lerpf(1.0, NIGHT_SHADOW_SCALE, night_light)
	if is_instance_valid(fire):
		fire.light_energy = (lerpf(0.69, 2.5, night_light) + glow) * lerpf(1.0, mood.fire, night_light)
	if embers != null:
		embers.emitting = mood.fire > 0.3 or night_light < 0.5
	if flames != null:
		flames.emitting = embers.emitting
	# the camp lantern: a small warm pool on the camp's props after dusk, off (and not drawn) by day
	if is_instance_valid(lantern):
		lantern.visible = lantern_allowed and night_light > 0.04
		lantern.light_energy = night_light * (0.85 + glow * 0.6)
	for index in electric.size():
		var lamp := electric[index]
		if is_instance_valid(lamp):
			lamp.visible = index < lamp_limit and night_light > 0.04
			lamp.light_energy = night_light * float(lamp.get_meta(&"energy", 1.0))
	headlamp.visible = night_light > 0.04
	headlamp.light_energy = night_light * 1.95 * mood.headlamp

## The camp brings its own fire light (Camp Lighting/FireLight): the world drives that one from now on
## and moves the embers over it.
func set_fire(light: OmniLight3D) -> void:
	if light == null or light == fire:
		return
	var energy := fire.light_energy if is_instance_valid(fire) else 0.75
	if is_instance_valid(fire) and fire.get_parent() == self:
		fire.queue_free()
	fire = light
	fire.light_energy = energy
	var at := to_local(light.global_position) if light.is_inside_tree() and is_inside_tree() else light.position
	if embers != null:
		embers.position = at + Vector3(0.0, 0.59 - 1.21, 0.0)
	if flames != null:
		flames.position = at + Vector3(0.0, 0.16 - 1.21, 0.0)

## The camp's kerosene lantern (Camp Lighting/LanternLight), driven with the fire in light_for_night.
func set_lantern(light: OmniLight3D) -> void:
	lantern = light

## The camp's electric lamps of its level, driven with the fire in light_for_night (no generator fuel: they burn
## every night once built). The previous set is switched off.
func set_electric(lights: Array[OmniLight3D]) -> void:
	for lamp in electric:
		if is_instance_valid(lamp) and not lights.has(lamp):
			lamp.visible = false
	electric = lights
	for index in electric.size():
		var lamp := electric[index]
		lamp.visible = index < lamp_limit and night_light > 0.04
		lamp.light_energy = night_light * float(lamp.get_meta(&"energy", 1.0))

## Quality: how many electric lamps may burn at night and whether the lantern does (the next light update shows it).
func set_night_lights(lamps: int, with_lantern: bool) -> void:
	lamp_limit = lamps
	lantern_allowed = with_lantern
	for index in electric.size():
		if is_instance_valid(electric[index]) and index >= lamp_limit:
			electric[index].visible = false
	if is_instance_valid(lantern) and not lantern_allowed:
		lantern.visible = false

## Quality: share of the fire's flame and ember cards (a new amount restarts the emitters, so only on a change).
func set_fire_particles(share: float) -> void:
	if is_equal_approx(share, fire_particles):
		return
	fire_particles = share
	if flames != null:
		flames.amount = maxi(1, roundi(12 * share))
	if embers != null:
		embers.amount = maxi(1, roundi(18 * share))

## Quality: share of the grass, flower and brush cards drawn. Their order was shuffled (batch_props), so the first
## part of every batch is spread over all of its ground.
func set_decor_density(share: float) -> void:
	decor_density = clampf(share, 0.0, 1.0)
	for mesh in decor_batches:
		update_decor_density(mesh)

func update_decor_density(mesh: MultiMesh) -> void:
	var share := decor_density * WorldSeason.decor_share(season, str(decor_kinds[mesh]))
	mesh.visible_instance_count = -1 if share >= 1.0 else ceili(mesh.instance_count * share)

## Low flames over the camp fire's logs: a dozen soft additive cards, one shared material, no shadow.
func make_flames() -> void:
	flames = CPUParticles3D.new()
	flames.amount = maxi(1, roundi(12 * fire_particles))
	flames.lifetime = 0.62
	flames.preprocess = 0.62
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flames.emission_sphere_radius = 0.13
	flames.direction = Vector3.UP
	flames.spread = 12.0
	flames.gravity = Vector3(0.0, 0.55, 0.0)
	flames.initial_velocity_min = 0.25
	flames.initial_velocity_max = 0.5
	flames.scale_amount_min = 0.7
	flames.scale_amount_max = 1.1
	flames.scale_amount_curve = Curve.new()
	flames.scale_amount_curve.add_point(Vector2(0.0, 0.55))
	flames.scale_amount_curve.add_point(Vector2(0.35, 1.0))
	flames.scale_amount_curve.add_point(Vector2(1.0, 0.15))
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.78, 0.38, 0.9))
	ramp.set_color(1, Color(0.85, 0.22, 0.04, 0.0))
	flames.color_ramp = ramp
	var spot := GradientTexture2D.new()
	spot.width = 32
	spot.height = 32
	spot.fill = GradientTexture2D.FILL_RADIAL
	spot.fill_from = Vector2(0.5, 0.5)
	spot.fill_to = Vector2(0.5, 0.0)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	spot.gradient = fade
	var card := QuadMesh.new()
	card.size = Vector2(0.3, 0.42)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = spot
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	card.material = material
	flames.mesh = card
	flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flames)

func make_embers() -> void:
	embers = CPUParticles3D.new()
	embers.position = Vector3(0.0, 0.59, 0.0)
	embers.amount = maxi(1, roundi(18 * fire_particles))
	embers.lifetime = 1.9
	embers.preprocess = 1.9
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	embers.emission_sphere_radius = 0.27
	embers.direction = Vector3.UP
	embers.spread = 29.0
	embers.gravity = Vector3(0.14, 0.38, 0.09)
	embers.initial_velocity_min = 0.31
	embers.initial_velocity_max = 0.85
	embers.scale_amount_min = 0.45
	embers.scale_amount_max = 1.0
	embers.scale_amount_curve = Curve.new()
	embers.scale_amount_curve.add_point(Vector2(0.0, 0.85))
	embers.scale_amount_curve.add_point(Vector2(1.0, 0.0))
	var mesh := SphereMesh.new()
	mesh.radius = 0.032
	mesh.height = 0.064
	mesh.rings = 3
	mesh.radial_segments = 5
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#ffb365")
	mesh.material = material
	embers.mesh = mesh
	embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(embers)

func aim_headlamp(at: Vector3) -> void:
	if not headlamp.visible:
		return
	var view := camera.reticle_ray()
	var from := at + Vector3(0, 1.45, 0) + view * 0.38
	var ray := Vector3(view.x, clampf(view.y, -0.28, 0.10), view.z)
	headlamp.look_at_from_position(from, from + ray)

## Shader and asset warm-up. The Compatibility renderer (and WebGL far more slowly) compiles a material's
## shader the first time it is drawn under a given set of lights, in a given pass (colour, shadow depth) and vertex
## layout (skinned, instanced), and GLBs load on first use: each new combination stalls a whole frame (the first
## shot, nightfall's head lamp, the first zombie away from the fire).
## So every model and effect is drawn once on a warm-up stage: shrunk to a few millimetres and set where the camera
## surely looks (by the camp fire if it is in view), so nobody sees it, but the colour pass and the sun's shadow pass
## both draw it. It is drawn under the four light setups a run has (WARM_LIGHTS): the fire and the head lamp, the
## fire only (day by the fire), the head lamp only (night away from it), neither (day away from it); the lights reach
## the stage or not through their cull masks (the stage is on its own render layer). Loaded models stay in model_cache.
const WARM_LAYER := 1 << 19
const WARM_SCALE := 0.004
const WARM_LIGHTS := [[true, true], [true, false], [false, true], [false, false]]   # [fire, head lamp]
const WARM_FRAMES := 2          # frames drawn under each light setup

var stream_stage: Node3D
var warm_running := false
## Interface panels drawn on the warm-up stage's canvas layer (stage_canvas): [control, parent, index, visible,
## modulate], put back where they were when the stage is done.
var staged_canvas: Array = []

## The HUD's 2D shapes (round buttons, icons, bars) compile their canvas shader variants the first time they are
## drawn, and the HUD is hidden behind the start menu: this draws each kind of shape once, almost transparent, in a
## corner while the stage is up.
class CanvasWarmUp:
	extends Control
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		position = Vector2(1, 1)
		size = Vector2(12, 12)
	func _draw() -> void:
		var tint := Color(1, 1, 1, 0.01)
		draw_line(Vector2(0, 0), Vector2(8, 8), tint)
		draw_line(Vector2(0, 8), Vector2(8, 0), tint, 2.0, true)
		draw_polyline(PackedVector2Array([Vector2(0, 0), Vector2(4, 6), Vector2(8, 2)]), tint, 1.5, true)
		draw_multiline(PackedVector2Array([Vector2(0, 2), Vector2(8, 2), Vector2(0, 5), Vector2(8, 5)]), tint)
		draw_arc(Vector2(5, 5), 4, 0, TAU, 24, tint, 2.0, true)
		draw_circle(Vector2(5, 5), 3, tint)
		draw_rect(Rect2(0, 0, 6, 6), tint)
		draw_rect(Rect2(0, 0, 6, 6), tint, false, 1.0)
		draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(6, 1), Vector2(3, 6)]), tint)
		draw_primitive(PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(3, 5)]), PackedColorArray([tint, tint, tint]), PackedVector2Array())
		draw_string(ThemeDB.fallback_font, Vector2(0, 10), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, tint)

func warm_up(ids: Array, meshes: Array) -> void:
	var stage := make_stage()
	for id in ids:
		if ResourceLoader.exists(model_path(id)):
			put_on_stage(stage, instance_model(id))
	for mesh in meshes:
		put_on_stage(stage, mesh_item(mesh))
	await draw_stage(stage)

## The streaming version of warm_up, spread over frames (Game.stream): begin with what is needed now, stage the
## rest one model at a time, end when the queue is empty.
func begin_warm_up(ids: Array, meshes: Array) -> void:
	stream_stage = make_stage()
	for id in ids:
		stage_model(id)
	for mesh in meshes:
		stage(mesh_item(mesh))
	var shadow := MeshInstance3D.new()       # the ground spot under people and zombies, on the warm-up layer too
	shadow.mesh = shadow_plane
	stage(shadow)
	stage_batches()

## A mesh, a material (drawn on a box) or a ready node.
func mesh_item(thing) -> Node3D:
	if thing is Node3D:
		return thing
	var item := MeshInstance3D.new()
	if thing is Material:
		item.mesh = BoxMesh.new()
		item.material_override = thing
	else:
		item.mesh = thing
	return item

func make_stage() -> Node3D:
	var stage := Node3D.new()
	stage.name = "WarmUp"
	stage.scale = Vector3.ONE * WARM_SCALE
	add_child(stage)
	stage.position = stage_spot()
	var shapes := CanvasLayer.new()
	shapes.layer = 100
	shapes.add_child(CanvasWarmUp.new())
	stage.add_child(shapes)
	return stage

## By the camp fire when the camera sees it (the fire then lights the stage), else just in front of the camera.
func stage_spot() -> Vector3:
	var by_fire := fire.global_position + Vector3(0.0, 0.9, 0.0) if is_instance_valid(fire) and fire.is_inside_tree() else Vector3(0.0, 1.0, 0.0)
	if camera.is_inside_tree() and camera.is_position_in_frustum(by_fire):
		return by_fire
	if camera.is_inside_tree():
		return camera.global_position - camera.global_transform.basis.z * 4.0
	return by_fire

## One instance of every scenery batch (MultiMesh) on the warm-up stage: an instanced mesh is its own shader
## variant (and the car's PBR material a new shader), compiled the first time it is drawn. Out on the map the
## car or a far kind of tree comes into view mid-game and the browser stalls on the compile; here it is done
## behind the loading screen.
func stage_batches() -> void:
	var staged := {}
	for batch in get_children():
		if not batch is MultiMeshInstance3D or batch.multimesh == null:
			continue
		var variant := [batch.multimesh.mesh, batch.material_override, batch.cast_shadow]
		if staged.has(variant):
			continue
		staged[variant] = true
		var one := MultiMesh.new()
		one.transform_format = MultiMesh.TRANSFORM_3D
		one.mesh = batch.multimesh.mesh
		one.instance_count = 1
		one.set_instance_transform(0, Transform3D.IDENTITY)
		var copy := MultiMeshInstance3D.new()
		copy.multimesh = one
		copy.material_override = batch.material_override
		copy.cast_shadow = batch.cast_shadow
		stage(copy)

## A throwaway canvas item drawn once with the stage and freed with it (the pause backdrop's screen-reading shader).
func stage_canvas_item(item: CanvasItem) -> void:
	if stream_stage == null:
		item.free()
		return
	var shapes: CanvasLayer = stream_stage.find_children("*", "CanvasLayer", false, false)[0]
	item.modulate = Color(1, 1, 1, 0.02)
	shapes.add_child(item)

## A built interface panel (the tent menu): its styles, fonts and bars are canvas shader variants compiled on first
## drawing - in the browser 12 programs and over a second on its first opening. Drawn faintly with the stage instead.
func stage_canvas(panel: Control) -> void:
	if stream_stage == null:
		return
	var shapes: CanvasLayer = stream_stage.find_children("*", "CanvasLayer", false, false)[0]
	staged_canvas.append([panel, panel.get_parent(), panel.get_index(), panel.visible, panel.modulate])
	panel.reparent(shapes, false)
	panel.modulate = Color(1, 1, 1, 0.02)
	panel.show()

func unstage_canvas() -> void:
	for entry in staged_canvas:
		var panel: Control = entry[0]
		if not is_instance_valid(panel):
			continue
		if is_instance_valid(entry[1]):
			panel.reparent(entry[1], false)
			entry[1].move_child(panel, mini(entry[2], entry[1].get_child_count() - 1))
		panel.visible = entry[3]
		panel.modulate = entry[4]
		if panel.has_method(&"show_all_pages"):
			panel.show_all_pages(false)
	staged_canvas.clear()

## Loads a model into model_cache ahead of its first use; drawn on the warm-up stage too while it runs.
func cache_model(id: String) -> void:
	if not ResourceLoader.exists(model_path(id)):
		return
	if not model_cache.has(id):
		model_cache[id] = load(model_path(id)) as PackedScene
	if stream_stage != null:
		stage(instance_model(id))

func stage_model(id: String) -> void:
	if stream_stage == null or not ResourceLoader.exists(model_path(id)):
		return
	stage(instance_model(id))

func stage(node: Node3D) -> void:
	put_on_stage(stream_stage, node)

## Side by side, a metre apart in the stage's own (shrunk) space, on the warm-up layer.
func put_on_stage(stage: Node3D, node: Node3D) -> void:
	var slot := stage.get_child_count()
	stage.add_child(node)
	node.position = Vector3((slot % 9) - 4.0, 0.0, float(slot / 9))
	for item in [node] + node.find_children("*", "VisualInstance3D", true, false):
		if item is VisualInstance3D:
			item.layers = WARM_LAYER

func staging() -> bool:
	return stream_stage != null

## A warm-up stage is still being filled or drawn: shaders are still compiling.
func warming() -> bool:
	return stream_stage != null or warm_running

func end_warm_up() -> void:
	var done := stream_stage
	stream_stage = null
	await draw_stage(done)

## Draws the stage under each light setup for a few frames, then frees it.
func draw_stage(stage: Node3D) -> void:
	while warm_running:                    # one stage at a time: both would fight over the lights
		await get_tree().process_frame
	warm_running = true
	var spot := stage.position
	var lamp := [headlamp.visible, headlamp.light_energy, headlamp.light_cull_mask, headlamp.global_transform]
	for setup in WARM_LIGHTS:
		var light: OmniLight3D = fire if is_instance_valid(fire) else null
		if light != null:
			light.light_cull_mask = light.light_cull_mask | WARM_LAYER if setup[0] else light.light_cull_mask & ~WARM_LAYER
		headlamp.visible = setup[1] or lamp[0]
		headlamp.light_cull_mask = (headlamp.light_cull_mask | WARM_LAYER) if setup[1] else (headlamp.light_cull_mask & ~WARM_LAYER)
		if setup[1] and not lamp[0]:
			headlamp.light_energy = 0.001
			headlamp.look_at_from_position(spot + Vector3(0.0, 1.2, 2.5), spot)
		for frame in WARM_FRAMES:
			await get_tree().process_frame
	if is_instance_valid(fire):
		fire.light_cull_mask = fire.light_cull_mask | WARM_LAYER
	headlamp.visible = lamp[0]
	headlamp.light_energy = lamp[1]
	headlamp.light_cull_mask = lamp[2]
	if not lamp[0]:
		headlamp.global_transform = lamp[3]
	unstage_canvas()
	stage.queue_free()
	warm_running = false

static func model_path(id: String) -> String:
	var directory := ModelSet.staff() if id.begins_with("staff_") else ModelSet.models()
	return directory + id + ".glb"

func instance_model(id: String) -> Node3D:
	var pack := model_cache.get(id) as PackedScene
	if pack == null:
		pack = load(model_path(id)) as PackedScene
		if pack == null:            # not in the packs loaded so far: an empty node, never a null-pack crash
			push_warning("model %s is not in the loaded packs" % id)
			return Node3D.new()
		model_cache[id] = pack
	var node := pack.instantiate() as Node3D
	if node == null:
		push_warning("model %s did not instantiate" % id)
		return Node3D.new()
	if TEXTURED_MODELS.has(id) or id.begins_with("staff_") or ResidenceLayout.PARKED_VEHICLES.has(id) or (REAL_FOLIAGE.has(id) and is_real(node)):
		return node
	var finish := model_material(id)
	if node is MeshInstance3D:
		node.material_override = finish
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = finish
	return node

## GLB weapons have the firing grip at the origin and the muzzle on +Z. Fit them once on the settled aim
## pose (not the clip's first frame, which is often still lowering the weapon), then let the right hand
## carry the socket through movement, firing and reloads. A two-handed weapon whose pack's idle carry
## poses the hands differently from its aim (the rifle pack) also stores an idle fit; refresh_weapon_grip
## blends between the two with the animator's aim weight, so the gun sits straight in both stances.
## `correction` (Rules.WEAPONS "grip_pitch" / "grip_roll" degrees and "grip_offset" metres, in weapon
## space) squares a model's own grip against the pack.
func hold_weapon(model: Node3D, weapon: Node3D, two_handed: bool, animator: Node, correction: Dictionary = {}) -> void:
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	var skeleton := rigs[0] as Skeleton3D if not rigs.is_empty() else null
	var hand := skeleton.find_bone("RightHand") if skeleton != null else -1
	if hand < 0:
		model.add_child(weapon)
		weapon.position = Vector3(0.232, 1.205, 0.403)
		return
	var socket := skeleton.get_node_or_null(^"RightHandSocket") as BoneAttachment3D
	if socket == null:
		socket = BoneAttachment3D.new()
		socket.name = "RightHandSocket"
		socket.bone_name = "RightHand"
		skeleton.add_child(socket)
	socket.add_child(weapon)
	var support := skeleton.find_bone("LeftHand")
	var aim_clip := _role_clip(animator, "aim")
	weapon.transform = _fit_grip(skeleton, hand, support, aim_clip, two_handed, correction, weapon)
	if two_handed and animator != null:
		var idle_clip := _role_clip(animator, "idle")
		if idle_clip != null and idle_clip != aim_clip:
			weapon.set_meta("grip_aim", weapon.transform)
			weapon.set_meta("grip_idle", _fit_grip(skeleton, hand, support, idle_clip, two_handed, correction))

## Blend a two-handed weapon between its idle-carry and aim fits by the animator's aim weight (0..1);
## called by Game after the hero animator steps. One transform compose a frame for the hero's gun only.
func refresh_weapon_grip(weapon: Node3D, aiming: float) -> void:
	if weapon == null or not weapon.has_meta("grip_aim"):
		return
	weapon.transform = (weapon.get_meta("grip_idle") as Transform3D).interpolate_with(
		weapon.get_meta("grip_aim") as Transform3D, clampf(aiming, 0.0, 1.0))

func _role_clip(animator: Node, role: String) -> Animation:
	if animator == null:
		return null
	var key: String = animator.roles.get(role, animator.roles["idle"])
	return animator.library.get_animation(key)

## The weapon transform in the hand socket that puts the grip in the trigger palm on the settled pose
## of `clip`: the sample where the support hand reaches furthest along the gun (two-handed) or the
## trigger palm is pushed furthest forward and up (one-handed; a close support palm then centres the grip
## between both hands). t=0 alone is a transition frame in
## several packs (the rifle pack's aiming idle still lowers the gun there), which canted every weapon.
func _fit_grip(skeleton: Skeleton3D, hand: int, support: int, clip: Animation, two_handed: bool, correction: Dictionary, view_socket: Node3D = null) -> Transform3D:
	var times: Array[float] = [0.0]
	if clip != null and clip.length > 0.01:
		times = [0.0, 0.25, 0.5, 0.75]
	var grip := Transform3D.IDENTITY
	var palm := Vector3.ZERO
	var forward := Vector3.BACK
	var best_span := Vector3.ZERO
	var best := -INF
	for fraction in times:
		var at := fraction * (clip.length if clip != null else 0.0)
		var cached: Dictionary[int, Transform3D] = {}
		var pose := grip_pose.bind(skeleton, clip, at, cached)
		var sample_grip: Transform3D = pose.call(hand)
		var sample_palm := palm_of(skeleton, hand, "Right", pose)
		var sample_forward := Vector3.BACK
		var score := sample_palm.z + sample_palm.y * 0.35
		var span := Vector3.ZERO
		if support >= 0 and clip != null:
			span = palm_of(skeleton, support, "Left", pose) - sample_palm
		if two_handed:
			score = span.z
			if span.z > 0.12:
				# The support palm is underneath the fore-end. Its height relative to the trigger hand is
				# mostly the shape of the gun, so clamp the pitch while matching its sideways position.
				sample_forward = Vector3(span.x, clampf(span.y - 0.04, -0.18 * span.z, 0.18 * span.z), span.z).normalized()
		if score > best:
			best = score
			if view_socket != null:
				view_socket.set_meta("aim_sample_time", at)
			grip = sample_grip
			palm = sample_palm
			best_span = span
			forward = sample_forward
	var side := Vector3.UP.cross(forward).normalized()
	var basis := Basis(side, forward.cross(side), forward)
	var origin := palm
	# A close two-handed grip played one-handed (the pistol pack): both palms meet at the grip, but the
	# retargeted span between them grows with the model's proportions (4-13 cm across the heroes), so a grip
	# fitted to the trigger palm alone leaves the support hand floating beside it. Centre the grip between
	# the palms: each hand then cups the grip from its own side, together.
	if not two_handed and best_span.length() >= 0.03 and best_span.length() <= 0.17:
		origin += best_span * 0.5
	var fitted := grip.affine_inverse() * Transform3D(basis, origin)
	if not correction.is_empty():
		var corr := Basis(Vector3.RIGHT, deg_to_rad(float(correction.get("pitch", 0.0)))) * Basis(Vector3.BACK, deg_to_rad(float(correction.get("roll", 0.0))))
		fitted = fitted * Transform3D(corr, correction.get("offset", Vector3.ZERO) as Vector3)
	return fitted

## Sample just the grip's bone chains at clip time `at`. Retargeted position keys use the skeleton's motion scale.
func grip_pose(bone: int, skeleton: Skeleton3D, clip: Animation, at: float, cached: Dictionary[int, Transform3D]) -> Transform3D:
	if cached.has(bone):
		return cached[bone]
	var local := skeleton.get_bone_rest(bone)
	if clip != null:
		var path := NodePath("%%GeneralSkeleton:%s" % skeleton.get_bone_name(bone))
		var rotate := clip.find_track(path, Animation.TYPE_ROTATION_3D)
		var translate := clip.find_track(path, Animation.TYPE_POSITION_3D)
		if rotate >= 0:
			local.basis = Basis(clip.rotation_track_interpolate(rotate, at)).scaled_local(local.basis.get_scale())
		if translate >= 0:
			local.origin = clip.position_track_interpolate(translate, at) * skeleton.motion_scale
	var parent := skeleton.get_bone_parent(bone)
	var global := grip_pose(parent, skeleton, clip, at, cached) * local if parent >= 0 else local
	cached[bone] = global
	return global

## The grip passes through the palm behind the base of the index and middle fingers.
func palm_of(skeleton: Skeleton3D, hand: int, side: String, pose: Callable) -> Vector3:
	var wrist: Vector3 = (pose.call(hand) as Transform3D).origin
	var index := skeleton.find_bone(side + "IndexProximal")
	if index < 0:
		return wrist
	var knuckle := (pose.call(index) as Transform3D).origin
	var middle := skeleton.find_bone(side + "MiddleProximal")
	if middle >= 0:
		knuckle = knuckle.lerp((pose.call(middle) as Transform3D).origin, 0.5)
	var offset := knuckle - wrist
	if offset.length_squared() < 0.0015:
		# Some simplified hands place the first index joint right at the wrist.
		var finger := skeleton.find_bone(side + "IndexIntermediate")
		if finger >= 0:
			var tip := (pose.call(finger) as Transform3D).origin
			offset = wrist.direction_to(tip) * maxf(0.042, offset.length())
	return wrist + offset * 0.65

func model_material(id: String) -> Material:
	if Rules.ENEMIES.has(id):
		return infected_paint
	if id.begins_with("wall_") or id.begins_with("gate_"):
		return board_paint
	if id in FOLIAGE:
		return foliage_paint
	return paint

static func settlement_tracks() -> Texture2D:
	if Rules.TOWN_ENABLED and ResourceLoader.exists(SETTLEMENT_TRACKS_PATH):
		return load(SETTLEMENT_TRACKS_PATH) as Texture2D
	var black := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	black.fill(Color.BLACK)
	return ImageTexture.create_from_image(black)

func make_ground() -> void:
	ground_paint.shader = GROUND
	ground_paint.set_shader_parameter("trail_surface", TRAIL_SURFACE)
	ground_paint.set_shader_parameter("turf_surface", TURF_SURFACE)
	ground_paint.set_shader_parameter("settlement_tracks", settlement_tracks())
	ground_paint.set_shader_parameter("forest_tracks", FOREST_TRACKS)
	var mask := ForestLayout.MASK
	ground_paint.set_shader_parameter("forest_rect", Vector4(mask.position.x, mask.position.y, mask.size.x, mask.size.y))
	ground_paint.set_shader_parameter("track_extent", Rules.TOWN.size + 2.0 * ResidenceLayout.ROAD_MARGIN)
	var plane := PlaneMesh.new()
	plane.size = Rules.WORLD.size + Vector2.ONE * FAR * 2.0
	plane.material = ground_paint
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.position = to_3d(Rules.WORLD.get_center())
	add_child(ground)

## Half-size of the square kept free of grass and flowers: the camp levels' plates (about 9.2 m) and a margin.
const CAMP_CLEAR := 5.3

const TREE_CLEAR := 15.0
const ROCK_CLEAR := 11.0
const VILLAGE_GROVES := [
	[Vector2(-91, -44), Vector2(38, 31), 48], [Vector2(-22, -59), Vector2(35, 23), 39],
	[Vector2(82, -52), Vector2(43, 27), 51], [Vector2(-93, 54), Vector2(35, 31), 46],
	[Vector2(1, 66), Vector2(43, 16), 38], [Vector2(90, 56), Vector2(36, 28), 47],
]
const STREET_VERGES := Rect2(-60.0, -3.0, 125.0, 21.0)
const CAMP_FORECOURT := Rect2(-12.5, -9.0, 25.0, 29.0)
const STREET_TREES := [Vector2(-51, 6.0), Vector2(-35.7, 4.0), Vector2(-17.7, 2.8),
	Vector2(17.3, 4.4), Vector2(27.8, 2.0), Vector2(29.4, 16.6), Vector2(-32.7, 17.2)]

static func in_arena(at: Vector2) -> bool:
	return Rules.in_world(at)

func make_forest() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 839971
	var instances := {"pine": [], "maple": [], "rocks": [], "grass": [],
		"flowers_cream": [], "flowers_coral": [], "brush": []}
	var paths := ResidenceLayout.roads() if Rules.TOWN_ENABLED else []
	if Rules.TOWN_ENABLED:
		make_town(rng, instances, paths)
	# flowers round the camp's plate, in the forest: their own small batches, culled with the camp's clearing
	var camp_flowers := {"flowers_cream": [], "flowers_coral": [], "brush": []}
	# outside the largest camp level's fence (ForestLayout.GROUNDS), clear of the road to the entrance
	for spot: Vector2 in [Vector2(-13.8, 3.2), Vector2(13.9, 3.6), Vector2(-6.0, -13.6), Vector2(5.2, -13.7),
			Vector2(-13.6, -4.8), Vector2(7.4, 13.9), Vector2(-7.6, 13.6), Vector2(13.6, -5.4)]:
		spot = Rules.CAMP_AT + spot
		add_scenery(camp_flowers, "flowers_cream", spot, rng.randf_range(0, TAU), 1.17, 0.0, 0.0)
		add_scenery(camp_flowers, "flowers_coral", spot + Vector2(0.61, -0.19), rng.randf_range(0, TAU), 1.24, 0.0, 0.0)
		add_scenery(camp_flowers, "brush", spot + Vector2(-0.70, -0.52), rng.randf_range(0, TAU), 0.74, 0.0, 0.0)
	for id: String in camp_flowers:
		batch_props(id, camp_flowers[id], "camp_" + id)
	if Rules.TOWN_ENABLED:
		make_parked_vehicles()
		add_outer_groves(rng, paths)
	make_wild_forest(rng, paths)

## The town (Rules.TOWN_ENABLED, ADR-0011): its houses and stations, the wood and meadow among them and the street
## trees. Off by default (ADR-0019): nothing of it is placed or loaded.
func make_town(rng: RandomNumberGenerator, instances: Dictionary, paths: Array) -> void:
	for house: Array in SCENERY_BUILDINGS:
		instances[house[0]] = []
		add_house(instances, house)
	for index in 1150:
		var at := Vector2(rng.randf_range(-77, 77), rng.randf_range(-43, 43))
		var distance := at.length()
		var yaw := rng.randf_range(0.0, TAU)
		var variation := rng.randf()
		var id := "grass"
		var size := lerpf(0.62, 1.38, variation)
		var radius := 0.0
		var height := 0.0
		if index < 370:
			# an open field round the camp (TREE_CLEAR) and a thinner wood on the rest of the arena, so the
			# defenders see a wave coming and can shoot before it is at the fence
			if distance < TREE_CLEAR or STREET_VERGES.has_point(at) or CAMP_FORECOURT.has_point(at) \
					or ResidenceLayout.clear_ground(at, 1.45, paths) \
					or (absf(at.x) < 57.0 and absf(at.y) < 36.0 and index % 2 == 1):
				continue
			id = "maple" if index % 4 == 0 else "pine"
			size = lerpf(0.77, 1.44, variation)
			radius = 0.28
			height = 5.4
		elif index < 460:
			if distance < ROCK_CLEAR or CAMP_FORECOURT.has_point(at) or ResidenceLayout.clear_ground(at, 0.80, paths):
				continue
			id = "rocks"
			size = lerpf(0.50, 1.15, variation)
			radius = 0.49
			height = 0.58
		elif (absf(at.x) < CAMP_CLEAR and absf(at.y) < CAMP_CLEAR) or ResidenceLayout.clear_ground(at, -0.2, paths):
			continue
		elif index % 10 == 0:
			id = "flowers_cream"
		elif index % 10 == 1:
			id = "flowers_coral"
		elif index % 13 == 0:
			id = "brush"
		var yard := 4.0 if id in ["pine", "maple"] else (1.5 if id == "rocks" else 0.3)
		if near_building(at, yard, SCENERY_BUILDINGS):
			continue
		add_scenery(instances, id, at, yaw, size, radius, height)
	for at: Vector2 in STREET_TREES:
		if not ResidenceLayout.clear_ground(at, 1.25, paths):
			add_scenery(instances, "maple", at, rng.randf_range(0, TAU), rng.randf_range(0.92, 1.14), 0.28, 5.4)
	for id in instances:
		batch_props(id, instances[id])

## The wild wood south of town round the camp's clearing (ForestLayout, ADR-0017): chunk by chunk, each its own
## batch per kind, so the camera culls what is out of view and past its far plane (85 m: the town is not drawn from
## the camp, nor the camp's wood from town). Trees are obstacles
## like the town's (terrain cells, the squad's grid).
func make_wild_forest(rng: RandomNumberGenerator, town_paths: Array) -> void:
	# without the town (ADR-0019) the same scatter goes into one batch per kind (ForestLayout.CHUNKED)
	var road := ForestLayout.road_segments()
	var columns := ceili(ForestLayout.AREA.size.x / ForestLayout.CHUNK)
	var rows := ceili(ForestLayout.AREA.size.y / ForestLayout.CHUNK)
	var whole := {"pine": [], "maple": [], "rocks": [], "brush": [], "grass": []}
	for row in rows:
		for column in columns:
			var corner := ForestLayout.AREA.position + Vector2(column, row) * ForestLayout.CHUNK
			var instances: Dictionary = whole if not ForestLayout.CHUNKED else {"pine": [], "maple": [], "rocks": [], "brush": [], "grass": []}
			var tries := {"pine": ForestLayout.TREES, "rocks": ForestLayout.ROCKS, "brush": ForestLayout.BRUSH, "grass": ForestLayout.GRASS}
			for kind: String in tries:
				for n in int(tries[kind]):
					var at := corner + Vector2(rng.randf(), rng.randf()) * ForestLayout.CHUNK
					if not ForestLayout.CHUNKED and not ForestLayout.AREA.has_point(at):
						continue                      # the last row and column of cells overhang the compact forest
					var camp := at.distance_to(Rules.CAMP_AT)
					var tree := kind == "pine"
					if camp < (ForestLayout.OPEN if tree or kind == "rocks" else 6.5):
						continue
					if tree and ForestLayout.in_siege(at) and n % 4 != 0:
						continue                      # a thin wood round the camp: the waves are seen coming
					if ForestLayout.clear_ground(at, 1.4 if tree else 0.3, road):
						continue
					if Rules.TOWN_ENABLED and at.y < 105.0 and (ResidenceLayout.clear_ground(at, 1.4, town_paths) or near_building(at, 5.0, SCENERY_BUILDINGS)):
						continue
					var variation := rng.randf()
					var yaw := rng.randf_range(0.0, TAU)
					if ForestLayout.in_grounds(at):
						continue                      # no brush or grass inside the camp's fence (trees and rocks: OPEN)
					match kind:
						"pine":
							var id := "maple" if n % 4 == 0 else "pine"
							add_scenery(instances, id, at, yaw, lerpf(0.82, 1.48, variation), 0.28, 5.4)
						"rocks":
							add_scenery(instances, "rocks", at, yaw, lerpf(0.55, 1.2, variation), 0.49, 0.58)
						_:
							add_scenery(instances, kind, at, yaw, lerpf(0.62, 1.38, variation), 0.0, 0.0)
			if not ForestLayout.CHUNKED:
				continue
			for id: String in instances:
				var label := "forest_%d_%d_%s" % [column, row, id]
				batch_props(id, instances[id], label)
				var batch := get_node_or_null(label) as MultiMeshInstance3D
				if batch != null:
					forest_chunks.append(batch)
	if not ForestLayout.CHUNKED:
		# the same scatter, binned into a few large cells (ForestLayout.CULL_CELLS) so the camera and the sun's
		# shadow cascades skip the wood behind and beside the view instead of drawing every tree each pass
		var cells: Vector2i = ForestLayout.CULL_CELLS
		var cell_size := ForestLayout.AREA.size / Vector2(cells)
		for id: String in whole:
			var binned := {}
			for transform: Transform3D in whole[id]:
				var cell := ((Vector2(transform.origin.x, transform.origin.z) - ForestLayout.AREA.position) / cell_size).floor()
				var key := Vector2i(clampi(int(cell.x), 0, cells.x - 1), clampi(int(cell.y), 0, cells.y - 1))
				if not binned.has(key):
					binned[key] = []
				binned[key].append(transform)
			for key: Vector2i in binned:
				var label := "forest_%d_%d_%s" % [key.x, key.y, id]
				batch_props(id, binned[key], label)
				var batch := get_node_or_null(label) as MultiMeshInstance3D
				if batch != null:
					forest_chunks.append(batch)
	set_forest_range(forest_range)

## The forest's chunk batches (both scatter paths register them), drawn out to the quality level's range and
## never past the fog wall + FOG_RANGE_MARGIN (apply_forest_range, ADR-0029; probe-visrange.gd).
var forest_chunks: Array[MultiMeshInstance3D] = []
var forest_range := 0.0
var forest_range_applied := -1.0

func set_forest_range(metres: float) -> void:
	forest_range = metres
	apply_forest_range()

func apply_forest_range() -> void:
	var limit := forest_range if forest_range > 0.0 else FAR
	var effective := minf(limit, environment.fog_depth_end + FOG_RANGE_MARGIN)
	if is_equal_approx(effective, forest_range_applied):
		return
	forest_range_applied = effective
	for batch in forest_chunks:
		batch.visibility_range_end = effective

## The small backdrop groves can be culled by the camera without redrawing the central forest per grove.
func add_outer_groves(rng: RandomNumberGenerator, paths: Array) -> void:
	for index in VILLAGE_GROVES.size():
		var grove: Array = VILLAGE_GROVES[index]
		var center: Vector2 = grove[0]
		var radii: Vector2 = grove[1]
		var instances := {"pine": [], "maple": []}
		for sample in int(grove[2]):
			var at := center + Vector2.from_angle(rng.randf_range(0.0, TAU)) * sqrt(rng.randf()) * radii
			if ResidenceLayout.clear_ground(at, 1.4, paths) or near_building(at, 5.0, SCENERY_BUILDINGS):
				continue
			var id := "maple" if sample % 5 == 0 else "pine"
			add_scenery(instances, id, at, rng.randf_range(0.0, TAU), rng.randf_range(0.78, 1.40), 0.28, 5.4)
		for id: String in instances:
			batch_props(id, instances[id], "%s_grove_%d" % [id, index])

const CAR_AT := ResidenceLayout.CAMP_CAR

## Parked vehicles share the scenery renderer and the terrain index used by movement and hits.
func make_parked_vehicles() -> void:
	var shadows := []
	for id: String in ResidenceLayout.PARKED_VEHICLES:
		var slot: Array = ResidenceLayout.PARKED_VEHICLES[id]
		var at: Vector2 = slot[0]
		var facing := Basis(Vector3.UP, slot[1])
		var placed := Transform3D(facing, to_3d(at))
		var source := instance_model(id)
		var geometry := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		batch_mesh(id, geometry.mesh, [placed], geometry.transform, null, true)
		var bounds := geometry.transform * geometry.get_aabb()
		source.free()
		var across := Vector2(facing.x.x, facing.x.z)
		var along := Vector2(facing.z.x, facing.z.z)
		var footprint := Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))
		var body_top := bounds.end.y * 0.62
		add_building_obstacle(at, across, along, footprint.grow(-0.06), body_top)
		var cabin := footprint.grow(-0.17)
		cabin.position.y += footprint.size.y * 0.18
		cabin.size.y -= footprint.size.y * 0.36
		add_building_obstacle(at, across, along, cabin, bounds.end.y, body_top)
		var shadow_size := Vector3(bounds.size.x + 0.48, 1.0, bounds.size.z + 0.56)
		shadows.append(placed * Transform3D(Basis.from_scale(shadow_size), Vector3(0.17, 0, 0.14)))
	batch_mesh("parked_vehicle_shadows", shadow_plane, shadows, Transform3D.IDENTITY, null)

const HOUSES := ResidenceLayout.HOUSES

const STATIONS := ResidenceLayout.STATIONS
const SCENERY_BUILDINGS := HOUSES + STATIONS

## Station-local X/Z footprints and heights measured from each model's base.
const STATION_LAYOUTS := {
	"med_station": {
		"floor": 0.065,
		"sections": [
			# Yard rail, gate pillars and the two leaves opened toward the approach.
			[Rect2(-3.56, -3.69, 0.13, 7.03), 0.75],
			[Rect2(-3.56, -3.68, 6.35, 0.13), 0.75],
			[Rect2(-3.56, 3.23, 6.35, 0.13), 0.75],
			[Rect2(2.64, -3.69, 0.13, 1.80), 0.75],
			[Rect2(2.64, -0.07, 0.13, 3.42), 0.75],
			[Rect2(2.50, -1.93, 0.37, 0.25), 0.96],
			[Rect2(2.50, -0.32, 0.37, 0.26), 0.96],
			[Rect2(2.62, -1.77, 0.80, 0.15), 0.79],
			[Rect2(2.62, -0.38, 0.84, 0.15), 0.79],
			# Clinic walls, the recessed doorway, and the equipment in the yard.
			[Rect2(-3.30, -2.88, 0.16, 6.14), 1.95],
			[Rect2(-3.23, -2.88, 2.24, 0.20), 1.95],
			[Rect2(-3.23, 2.91, 2.24, 0.35), 1.95],
			[Rect2(-1.12, -2.85, 0.34, 2.37), 1.95],
			[Rect2(-1.12, 0.49, 0.34, 2.64), 1.95],
			[Rect2(-1.12, -0.48, 0.43, 0.97), 2.48, 1.27],
			[Rect2(-1.13, -0.88, 0.48, 0.40), 2.48],
			[Rect2(-1.13, 0.49, 0.48, 0.40), 2.48],
			[Rect2(-3.04, -2.39, 0.68, 1.13), 0.53, 0.071],
			[Rect2(-3.03, 1.49, 0.68, 1.13), 0.53, 0.071],
			[Rect2(-3.05, 0.63, 1.02, 0.34), 1.25, 0.071],
			[Rect2(-2.02, 2.48, 0.97, 0.30), 1.26, 0.071],
			[Rect2(-1.00, -2.54, 0.70, 0.43), 0.56],
			[Rect2(-1.00, -1.69, 0.70, 0.45), 0.56],
			[Rect2(-1.00, 1.31, 0.69, 0.45), 0.56],
			[Rect2(-1.00, 2.04, 0.69, 0.45), 0.56],
			[Rect2(0.13, 2.10, 1.32, 0.71), 0.65],
			[Rect2(1.32, -3.10, 0.50, 0.49), 1.26],
		],
	},
}

static func building_layout(id: String) -> Dictionary:
	return LandmarkLayout.LAYOUTS.get(id, STATION_LAYOUTS.get(id, ResidenceLayout.LAYOUTS.get(id, {})))

## Static buildings share the arena's terrain index and the existing actor and ray queries.
func add_house(instances: Dictionary, house: Array) -> void:
	var at: Vector2 = house[1]
	var yaw: float = house[2]
	var id: String = house[0]
	var scale := building_scale(id)
	add_scenery(instances, id, at, yaw, scale, 0.0, 0.0)
	var across := Vector2(cos(yaw), -sin(yaw))
	var along := Vector2(sin(yaw), cos(yaw))
	var layout := building_layout(id)
	var offset: float = layout.get("floor", layout.get("floor_offset", 0.0))
	for section: Array in layout.sections:
		var rect: Rect2 = section[0]
		var bottom: float = section[2] if section.size() > 2 else 0.0
		add_building_obstacle(at, across, along, Rect2(rect.position * scale, rect.size * scale),
			(float(section[1]) - offset) * scale, maxf(0.0, (bottom - offset) * scale))
	for floor: Array in layout.get("floors", []):
		var rect: Rect2 = floor[0]
		var top := float(floor[1]) * scale
		add_building_obstacle(at, across, along, Rect2(rect.position * scale, rect.size * scale),
			top, float(floor[2]) * scale, top)
	for stair: Array in layout.get("stairs", []):
		var rect: Rect2 = stair[0]
		var low := float(stair[1]) * scale
		var high := float(stair[2]) * scale
		var uphill: Vector2 = stair[3]
		var gradient := uphill * (high - low) / rect.size.dot(uphill.abs()) / scale
		add_building_obstacle(at, across, along, Rect2(rect.position * scale, rect.size * scale),
			high, 0.0, (low + high) * 0.5, gradient)

## Keep each box within the terrain query's search padding. Tiles share the shape of the original section.
func add_building_obstacle(at: Vector2, across: Vector2, along: Vector2, rect: Rect2, height: float,
		bottom := 0.0, floor_level := -1.0, gradient := Vector2.ZERO) -> void:
	var count := Vector2i((rect.size / 2.35).ceil())
	var part_size := rect.size / Vector2(count)
	for x in count.x:
		for z in count.y:
			var point := rect.position + part_size * (Vector2(x, z) + Vector2(0.5, 0.5))
			var center := at + across * point.x + along * point.y
			var box := TerrainBox.new(center, part_size, across, along, height)
			box.section = Rect2(rect.position - point, rect.size)
			box.bottom = bottom
			box.walkable = floor_level >= 0.0
			box.surface_level = floor_level
			box.surface_gradient = gradient
			index_obstacle(box)

static func building_scale(id: String) -> float:
	return ResidenceLayout.SCALES.get(id, 1.0)

static func building_footprint(house: Array) -> Vector2:
	return house[3] * building_scale(house[0])

## Inside (or within margin of) any of these footprints.
static func near_building(at: Vector2, margin: float, buildings: Array) -> bool:
	for house: Array in buildings:
		var offset: Vector2 = at - house[1]
		var yaw: float = house[2]
		var half := building_footprint(house) * 0.5 + Vector2.ONE * margin
		if absf(offset.dot(Vector2(cos(yaw), -sin(yaw)))) < half.x and absf(offset.dot(Vector2(sin(yaw), cos(yaw)))) < half.y:
			return true
	return false

func add_obstacle(at: Vector2, radius: float, height: float) -> void:
	index_obstacle(TerrainObstacle.new(at, radius, height))

func index_obstacle(obstacle: TerrainObstacle) -> void:
	var key := cell(obstacle.pos)
	if not terrain_cells.has(key):
		terrain_cells[key] = []
	terrain_cells[key].append(obstacle)

func add_scenery(instances: Dictionary, id: String, at: Vector2, yaw: float, size: float, radius: float, height: float) -> void:
	var transform := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), to_3d(at))
	instances[id].append(transform)
	if radius > 0:
		add_obstacle(at, radius * size, height * size)

func batch_props(id: String, transforms: Array, batch_name := "") -> void:
	if transforms.is_empty():
		return
	var source := instance_model(id)
	var geometry := source as MeshInstance3D
	if geometry == null:
		geometry = source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	# Textured models keep their PBR surfaces under the same scenery MultiMesh.
	var real := REAL_FOLIAGE.has(id) and is_real(source)
	var material: Material = null if TEXTURED_MODELS.has(id) or real else (grass_paint if id == "grass" else model_material(id))
	if real:
		cut_out(geometry.mesh)
	var local := geometry.transform
	var layout := building_layout(id)
	local.origin.y -= float(layout.get("floor", layout.get("floor_offset", 0.0)))
	var label := id if batch_name.is_empty() else batch_name
	if id in DECORATIONS:
		# a fixed shuffle (seeded by the batch's name): any first part of the batch covers all of its ground, so
		# set_decor_density thins it evenly by drawing fewer instances
		transforms = transforms.duplicate()
		var order := RandomNumberGenerator.new()
		order.seed = hash(label)
		for i in range(transforms.size() - 1, 0, -1):
			var j := order.randi_range(0, i)
			var swap = transforms[i]
			transforms[i] = transforms[j]
			transforms[j] = swap
	var batch := batch_mesh(label, geometry.mesh, transforms, local, material, id not in DECORATIONS)
	if id in DECORATIONS:
		decor_batches.append(batch.multimesh)
		decor_kinds[batch.multimesh] = id
		update_decor_density(batch.multimesh)
	if id not in DECORATIONS and batch_name.is_empty():
		var size := Vector3(1.78, 1.0, 1.20)
		for house: Array in SCENERY_BUILDINGS:
			if house[0] == id:
				size = Vector3(house[3].x + 1.0, 1.0, house[3].y + 1.0)
				break
		var shape := Transform3D(Basis.from_scale(size), Vector3(0.23, 0, 0.16))
		batch_mesh(id + "_shadows", shadow_plane, transforms, shape, null)
	source.free()

## A real (textured) foliage model, or one of the old vertex-coloured ones (no textures in their materials).
static func is_real(model: Node3D) -> bool:
	for mesh in model.find_children("*", "MeshInstance3D", true, false) + ([model] if model is MeshInstance3D else []):
		for s in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(s) as BaseMaterial3D
			if material != null and material.albedo_texture != null:
				return true
	return false

## Leaves, needles and blades: glTF "blend" becomes a hard cut-out (alpha scissor). Their back sides are real
## faces (the tools add a reversed copy with up normals), so back faces stay culled.
## Blending would sort hundreds of cards every frame and break their depth; a cut-out costs one draw like
## any solid mesh. Materials with an opaque colour image stay opaque (the cheapest).
static func cut_out(mesh: Mesh) -> void:
	for s in mesh.get_surface_count():
		var material := mesh.surface_get_material(s) as BaseMaterial3D
		if material == null:
			continue
		if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			material.alpha_scissor_threshold = 0.5
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

func batch_mesh(id: String, geometry: Mesh, transforms: Array, local: Transform3D, material: Material, casts_shadow := false) -> MultiMeshInstance3D:
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.mesh = geometry
	mesh.instance_count = transforms.size()
	for i in transforms.size():
		mesh.set_instance_transform(i, transforms[i] * local)
	var batch := MultiMeshInstance3D.new()
	batch.name = id
	batch.multimesh = mesh
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	return batch

func add_shadow(parent: Node3D, size: Vector2) -> void:
	var shadow := MeshInstance3D.new()
	shadow.mesh = shadow_plane
	shadow.scale = Vector3(size.x, 1.0, size.y)
	parent.add_child(shadow)

static func make_marker_material(tint: Color, height: float, inner := 0.0) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = GROUND_MARKER
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("ground_height", height)
	material.set_shader_parameter("ring_inner", inner)
	return material

func cell(at: Vector2) -> Vector2i:
	return Vector2i(floori(at.x / CELL_SIZE), floori(at.y / CELL_SIZE))

func terrain_near(a: Vector2, b: Vector2, pad: float) -> Array:
	return terrain_near_into([], a, b, pad)

## terrain_near into a caller-owned buffer (cleared first): the enemy step queries this for every enemy every
## tick, so reusing Enemy.nearby_terrain avoids an allocation per enemy per tick. Same contents, same order.
func terrain_near_into(out: Array, a: Vector2, b: Vector2, pad: float) -> Array:
	out.clear()
	var lower := cell(a.min(b) - Vector2.ONE * pad)
	var upper := cell(a.max(b) + Vector2.ONE * pad)
	for x in range(lower.x, upper.x + 1):
		for z in range(lower.y, upper.y + 1):
			var key := Vector2i(x, z)
			if terrain_cells.has(key):
				out.append_array(terrain_cells[key])
	return out

static func to_3d(at: Vector2, height := 0.0) -> Vector3:
	return Vector3(at.x, height, at.y)
