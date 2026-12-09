## Lightweight animator for crowds (zombies, extras): one AnimationPlayer with cross-fades, no AnimationTree.
##
## Same idea and profile format as CharacterAnimator, a fraction of the cost per character, which matters
## when dozens of skinned characters animate in a single-threaded WASM build:
##   * locomotion uses an individual's preferred gait when it fits the real speed, otherwise the closest
##     clip, and sets the playback speed to match the stride;
##   * play(role, duration) runs a whole-body one-shot, stretched to game timing, then locomotion resumes;
##   * die() plays the death clip and holds its last frame;
##   * characters beyond `detail_distance` from the camera are evaluated at a lower rate.
##
##   var animator := CrowdAnimator.attach(model, library, AnimationProfile.named("zombie"))
##   animator.move(speed_m_s, delta)
##   animator.play("strike", 0.58)
##   animator.die()
class_name CrowdAnimator
extends Node

const LIBRARY := &"shared"
## Beyond this camera distance animation updates at `far_rate` instead of every frame.
static var detail_distance := 18.0
static var far_rate := 12.0
## Off screen the pose updates this many times a second.
static var hidden_rate := 4.0

var profile: AnimationProfile
var library: AnimationLibrary
var roles: Dictionary = {}
var player: AnimationPlayer
var ground: Array[String] = []          # idle first, then the available moving roles
var speeds: PackedFloat32Array          # their ground speeds (m/s)
var preferred_ground := 0
var preferred_min_speed := 0.0
var preferred_max_speed := 0.0
var current := ""
var action := ""
var action_left := 0.0
var dead := false
var motion_scale := 1.0
var pending := 0.0                      # time owed to the player while updating at the far rate
var smooth_speed := 0.0                 # eased input speed: one jerky frame must not swap the clip
## A looping role that replaces the ground clips while set (the hunter's running crawl); "" = idle/walk/run.
var gait := ""
## Seconds over which the input speed is eased, and the idle thresholds (start moving / stop) in m/s.
const SPEED_EASE := 0.12
const MOVE_START := 0.35
const MOVE_STOP := 0.12
## Log-ratio margin a new walk/run clip must win by before the crowd member changes clip.
const CLIP_HYSTERESIS := 0.3

static func attach(model: Node3D, shared: AnimationLibrary, use_profile: AnimationProfile,
		travel_speed := 0.0, gait_sample := 0.0) -> CrowdAnimator:
	if model == null or shared == null or use_profile == null:
		return null
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty() or (rigs[0] as Skeleton3D).find_bone(use_profile.root_bone) < 0:
		return null
	var found := use_profile.resolve(shared)
	if not found.has("idle"):
		return null
	var animator := CrowdAnimator.new()
	animator.name = "CrowdAnimator"
	animator.profile = use_profile
	animator.library = shared
	animator.roles = found
	animator.motion_scale = maxf((rigs[0] as Skeleton3D).motion_scale, 0.01)
	model.add_child(animator)
	animator.build(model, travel_speed, gait_sample)
	return animator

func build(model: Node3D, travel_speed: float, gait_sample: float) -> void:
	player = AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	var ground_roles: Array = AnimationProfile.LOCOMOTION
	if not profile.crowd_gaits.is_empty():
		ground_roles = ["idle"] + Array(profile.crowd_gaits)
	for role in ground_roles:
		if roles.has(role):
			ground.append(role)
			var clip := library.get_animation(roles[role])
			# Older Labrador libraries contain the single cycle of Walk with looping disabled.
			if role == "walk_slow" and clip.loop_mode != Animation.LOOP_LINEAR:
				clip.loop_mode = Animation.LOOP_LINEAR
			var measured := float(clip.get_meta("ground_speed", 0.0)) * motion_scale
			speeds.append(measured if measured > 0.05 else float(profile.default_speed.get(role, 0.0)))
	player.add_animation_library(LIBRARY, library)
	start(travel_speed, gait_sample)

## The individual's gait and a fresh idle at a random point of the clip (crowds should not move in step).
func start(travel_speed: float, gait_sample: float) -> void:
	preferred_ground = 0
	preferred_min_speed = 0.0
	preferred_max_speed = 0.0
	var fitting: Array[int] = []
	if not profile.crowd_gaits.is_empty() and travel_speed > 0.0:
		for i in range(1, ground.size()):
			if travel_speed >= speeds[i] * profile.min_time_scale and travel_speed <= speeds[i] * profile.max_time_scale:
				fitting.append(i)
	if not fitting.is_empty():
		preferred_ground = fitting[clampi(int(gait_sample * fitting.size()), 0, fitting.size() - 1)]
		preferred_min_speed = speeds[preferred_ground] * profile.min_time_scale
		preferred_max_speed = speeds[preferred_ground] * profile.max_time_scale
	switch_to("idle", 0.0, profile.idle_playback_rate)
	player.seek(randf() * player.current_animation_length, true)

## A pooled body walks in again (Game.pooled_enemy): the same player and clips, the state of a new one.
func reuse(travel_speed: float, gait_sample: float) -> void:
	if player == null:
		return
	action = ""
	action_left = 0.0
	dead = false
	gait = ""
	pending = 0.0
	smooth_speed = 0.0
	start(travel_speed, gait_sample)

func has_role(role: String) -> bool:
	return roles.has(role)

## Horizontal speed in m/s. Call every frame; it also advances the animation.
func move(speed: float, delta: float) -> void:
	if player == null:
		return
	if action != "":
		action_left -= delta
		if action_left <= 0.0:
			action = ""
	smooth_speed = lerpf(smooth_speed, speed, 1.0 - exp(-delta / SPEED_EASE)) if delta > 0.0 else speed
	speed = smooth_speed
	if action == "" and not dead and gait != "" and roles.has(gait):
		var own := float(library.get_animation(roles[gait]).get_meta("ground_speed", 0.0)) * motion_scale
		if own <= 0.05:
			own = float(profile.default_speed.get(gait, 1.0))
		var gait_rate := clampf(speed / own, profile.min_time_scale, profile.max_time_scale) if speed > MOVE_STOP else profile.min_time_scale
		if current != gait:
			switch_to(gait, profile.state_blend, gait_rate)
		else:
			player.speed_scale = gait_rate
	elif action == "" and not dead:
		var pick := locomotion_for(speed)
		var rate := profile.idle_playback_rate if pick == 0 else 1.0
		if pick > 0 and speeds[pick] > 0.05:
			rate = clampf(speed / speeds[pick], profile.min_time_scale, profile.max_time_scale)
		if ground[pick] != current:
			switch_to(ground[pick], profile.state_blend, rate)
		else:
			player.speed_scale = rate
	advance(delta)

## Whole-body one-shot (strike, bite, scream ...). `duration` > 0 stretches the clip to that many seconds.
## `from` starts the clip that far in (a stretch of it, e.g. the hunter's gnawing on the ground); `rate` > 0
## plays it at that rate instead of fitting the rest of the clip into `duration`.
func play(role: String, duration := -1.0, from := 0.0, rate := -1.0) -> bool:
	if player == null or dead or not has_role(role):
		return false
	var length := library.get_animation(roles[role]).length
	from = clampf(from, 0.0, length)
	action = role
	action_left = duration if duration > 0.0 else (length - from)
	switch_to(role, profile.action_fade, rate if rate > 0.0 else (length - from) / maxf(action_left, 0.001))
	if from > 0.0:
		player.seek(from, true)
	return true

func is_playing(role: String) -> bool:
	return action == role

func die(role := "dead") -> void:
	if player == null or dead:
		return
	dead = true
	action = ""
	if has_role(role):
		switch_to(role, profile.action_fade, 1.0)
		if profile.death_start > 0.0:
			player.seek(profile.death_start, true)

func switch_to(role: String, blend: float, rate: float) -> void:
	current = role
	player.play(StringName("%s/%s" % [LIBRARY, roles[role]]), blend, 1.0)
	player.speed_scale = rate

## Keep the chosen gait when its stride can match the movement. Otherwise pick the closest stock clip.
func locomotion_for(speed: float) -> int:
	var standing := current == ground[0]
	if speed < (MOVE_START if standing else MOVE_STOP) or ground.size() == 1:
		return 0
	if preferred_ground > 0 and speed >= preferred_min_speed and speed <= preferred_max_speed:
		return preferred_ground
	var best := 0
	var best_cost := INF
	for i in range(1, ground.size()):
		if speeds[i] <= 0.05:
			continue
		var cost := absf(log(speed / speeds[i]))
		if ground[i] == current:
			cost -= CLIP_HYSTERESIS      # the clip already playing keeps going unless another fits clearly better
		if cost < best_cost:
			best_cost = cost
			best = i
	return best

## The camera and where it stands, looked up once a frame for the whole crowd (not once per member).
static var view_camera: Camera3D
static var view_at := Vector3.ZERO
static var view_viewport: Viewport
static var view_frame := -1

func advance(delta: float) -> void:
	pending += delta
	var camera: Camera3D = null
	if is_inside_tree():
		var viewport := get_viewport()
		if view_frame != Engine.get_process_frames() or view_viewport != viewport or not is_instance_valid(view_camera):
			view_frame = Engine.get_process_frames()
			view_viewport = viewport
			view_camera = viewport.get_camera_3d()
			view_at = view_camera.global_position if view_camera != null else Vector3.ZERO
		camera = view_camera
	if camera != null:
		var at := (get_parent() as Node3D).global_position
		# off screen (with a body-sized margin) the pose is not seen at all: update rarely, just to keep the
		# clip's time running; far away a dozen poses a second read as smooth (open-world crowd LOD)
		var near := view_at.distance_squared_to(at)
		if near >= 9.0 and pending < 1.0 / hidden_rate and not camera.is_position_in_frustum(at + Vector3(0, 0.9, 0)):
			return
		if near > detail_distance * detail_distance and pending < 1.0 / far_rate \
				and (near < 9.0 or camera.is_position_in_frustum(at + Vector3(0, 0.9, 0))):
			return
	player.advance(pending)
	pending = 0.0
