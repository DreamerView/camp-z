extends Camera3D

const NORMAL_ARM := 4.8
const AIM_ARM := 3.1
const GAME_FOV := 64.0
const Rules = preload("res://scripts/rules.gd")
## The start screen looks at the camp where it stands (Rules.CAMP_AT, ADR-0017).
const CAMP_EYE := Vector3(1.0 + Rules.CAMP_AT.x, 2.55, 8.2 + Rules.CAMP_AT.y)
const CAMP_LOOK := Vector3(-0.3 + Rules.CAMP_AT.x, 0.05, -1.1 + Rules.CAMP_AT.y)
const CAMP_FOV := 53.0
const MENU_CLOSE_FOV := 69.0
const MENU_CLOSE_ANGLE := -0.90
const MENU_CLOSE_EYE_HEIGHT := 1.38
const MENU_HERO_FOCUS_HEIGHT := 0.94
const MENU_TRAVEL_TIME := 0.82
## Saved view indices 0–3 stay stable; the new shoulder view follows first person in the V cycle.
const VIEWS: Array[float] = [3.0, NORMAL_ARM, 7.0, 0.0, 1.82]
const VIEW_NAMES: Array[String] = ["Камера: близко", "Камера: обычная", "Камера: далеко", "Камера: от первого лица", "Камера: у плеча"]
const FIRST_PERSON := 3
const TIGHT_SHOULDER := 4
const TIGHT_FOV := 70.0
const FP_FOV := 72.0
const FP_EYE_FORWARD := 0.14
const FP_EYE_LIFT := 0.08
const PITCH_RANGE := Vector2(-22, 62)        # positive looks down
const ELEVATED_PITCH_RANGE := Vector2(-22, 80)
const FP_PITCH_RANGE := Vector2(-75, 82)     # first person looks up at towers and down at the ground
const LOOK_SENSITIVITY := 0.004
## Touch look, per logical pixel of swipe (the UI canvas is ~420 px tall on any phone, so the feel does not
## depend on the screen's density): a full-width swipe turns about 740 degrees, a quarter of the screen turns
## the hero right around (a flick of the thumb), the very top of the look speeds mobile shooters offer;
## vertical is calmer. Applied 1:1 on the next frame, no easing.
const TOUCH_LOOK := Vector2(0.0165, 0.0085)

var yaw := 0.0
var pitch := deg_to_rad(15)
var focus := Vector3.ZERO
var arm := NORMAL_ARM
var look_pending := Vector2.ZERO      # swipe still to be applied, in radians
var recoil := 0.0                      # radians the view is kicked up by the last shots, settling back
var view := 1                          # index in VIEWS
var elevated := false
var head_eye := Vector3.INF            # first person: where the hero's head is this frame (Game sets it)
var menu_travel: Tween
var menu_blend := 0.0
var menu_subject := Vector3.ZERO
var menu_heading := 0.0
var menu_framing := Rect2()

## Next view (V); returns its name for the HUD.
func cycle_view() -> String:
	set_view((view + 1) % VIEWS.size())
	return VIEW_NAMES[view]

## A saved index past the list falls back to the normal view.
func set_view(index: int) -> void:
	view = index if index >= 0 and index < VIEWS.size() else 1
	pitch = clamp_pitch(pitch)

func is_first_person() -> bool:
	return view == FIRST_PERSON

func clamp_pitch(value: float) -> float:
	var range := FP_PITCH_RANGE if is_first_person() else (ELEVATED_PITCH_RANGE if elevated else PITCH_RANGE)
	return clampf(value, deg_to_rad(range.x), deg_to_rad(range.y))

func _ready() -> void:
	fov = GAME_FOV
	near = 0.08
	far = 85.0
	current = true

## The start screen: from inside the first camp level's south side, past the fire to the big tent and the
## camouflage nets; the menu sheet covers the left half, the hero (Game.show_menu_hero) stands right of centre.
func frame_camp() -> void:
	stop_menu_travel()
	fov = CAMP_FOV
	look_at_from_position(CAMP_EYE, CAMP_LOOK)

func frame_menu_hero(subject: Node3D, selecting: bool, framing: Rect2) -> void:
	if menu_travel != null:
		menu_travel.kill()
	menu_subject = subject.global_position
	menu_heading = subject.global_rotation.y
	menu_framing = framing
	var target := 1.0 if selecting else 0.0
	if is_equal_approx(menu_blend, target):
		apply_menu_frame(target)
		return
	var duration := MENU_TRAVEL_TIME * maxf(absf(menu_blend - target), 0.25)
	menu_travel = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	menu_travel.tween_method(apply_menu_frame, menu_blend, target, duration)

func resize_menu_framing(framing: Rect2) -> void:
	menu_framing = framing
	if menu_blend > 0.0:
		apply_menu_frame(menu_blend)

func apply_menu_frame(blend: float) -> void:
	menu_blend = blend
	fov = lerpf(CAMP_FOV, MENU_CLOSE_FOV, blend)
	var field_height_per_metre := 2.0 * tan(deg_to_rad(MENU_CLOSE_FOV * 0.5))
	var start_arm := CAMP_EYE - menu_subject
	var start_heading := atan2(start_arm.x, start_arm.z)
	# Approach through the opening between the fire and the covered barricade.
	var heading := lerp_angle(start_heading, menu_heading + MENU_CLOSE_ANGLE, blend)
	var close_radius := clampf(2.04 / (field_height_per_metre * menu_framing.size.y), 2.25, 3.85)
	var radius := lerpf(Vector2(start_arm.x, start_arm.z).length(), close_radius, blend)
	var eye := menu_subject + Vector3(sin(heading) * radius, lerpf(start_arm.y, MENU_CLOSE_EYE_HEIGHT, blend), cos(heading) * radius)
	look_at_from_position(eye, CAMP_LOOK.lerp(menu_subject + Vector3.UP * MENU_HERO_FOCUS_HEIGHT, blend))
	var focus_distance := Vector2(close_radius, MENU_CLOSE_EYE_HEIGHT - MENU_HERO_FOCUS_HEIGHT).length()
	var field_height := focus_distance * field_height_per_metre
	var offset := menu_framing.get_center() - Vector2(0.5, 0.5)
	h_offset = -offset.x * field_height * get_viewport().get_visible_rect().size.aspect() * blend
	v_offset = offset.y * field_height * blend

func stop_menu_travel() -> void:
	if menu_travel != null:
		menu_travel.kill()
		menu_travel = null
	menu_blend = 0.0
	h_offset = 0.0
	v_offset = 0.0

func reset() -> void:
	stop_menu_travel()
	fov = GAME_FOV
	yaw = 0.0
	pitch = deg_to_rad(15)
	arm = VIEWS[view]

func orbit(motion: Vector2) -> void:
	yaw = wrapf(yaw + motion.x * LOOK_SENSITIVITY, -PI, PI)
	pitch = clamp_pitch(pitch + motion.y * LOOK_SENSITIVITY)

## Touch swipe in logical (viewport) pixels; gathered between frames and applied by track().
func swipe(motion: Vector2) -> void:
	look_pending += motion * TOUCH_LOOK

func apply_swipe() -> void:
	if look_pending == Vector2.ZERO:
		return
	yaw = wrapf(yaw + look_pending.x, -PI, PI)
	pitch = clamp_pitch(pitch + look_pending.y)
	look_pending = Vector2.ZERO

func forward_on_ground() -> Vector2:
	return Vector2(sin(yaw), -cos(yaw))

func right_on_ground() -> Vector2:
	var forward := forward_on_ground()
	return Vector2(-forward.y, forward.x)

func track(at: Vector3, aiming: bool, delta: float, clip: Callable, immediate := false, shoulder_limit := 0.65) -> void:
	pitch = clamp_pitch(pitch)
	apply_swipe()
	if is_first_person() and head_eye.is_finite():
		track_first_person(clip)
	else:
		fov = TIGHT_FOV if view == TIGHT_SHOULDER else GAME_FOV
		near = 0.055 if view == TIGHT_SHOULDER else 0.08
		track_behind(at, aiming, delta, clip, immediate, shoulder_limit)
	# recoil: the view jumps up with a shot and settles in a fraction of a second; the aim follows the view
	recoil *= exp(-11.0 * delta) if not immediate else 0.0
	if recoil > 0.0001:
		rotate_object_local(Vector3.RIGHT, recoil)

## Keep the eye just above and ahead of the head, along yaw only. Pitch moves the look direction, not
## the eye; there is no shoulder boom and looking down does not sweep the camera through the body.
func track_first_person(clip: Callable) -> void:
	fov = FP_FOV
	near = 0.05
	var forward := forward_on_ground()
	var dir := Vector3(forward.x * cos(pitch), -sin(pitch), forward.y * cos(pitch))
	# Do not sweep the pitched camera through a wall or a low roof. Stop the
	# small cosmetic eye offset on the same side as the actual head.
	var offset := Vector3(forward.x * FP_EYE_FORWARD, FP_EYE_LIFT, forward.y * FP_EYE_FORWARD)
	var fraction := float(clip.call(head_eye, head_eye + offset))
	var eye := head_eye + offset * maxf(0.0, fraction - (0.20 if fraction < 1.0 else 0.0))
	focus = eye
	arm = 0.0
	look_at_from_position(eye, eye + dir)

func track_behind(at: Vector3, aiming: bool, delta: float, clip: Callable, immediate: bool, shoulder_limit := 0.65) -> void:
	var blend := 1.0 if immediate else 1.0 - exp(-13.0 * delta)
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var right := right_on_ground()
	var tight := view == TIGHT_SHOULDER
	var shoulder := minf(shoulder_limit, aspect * (0.34 if tight else 0.48))
	var center := at + Vector3.UP * (1.48 if tight else 1.34)
	var side := Vector3(right.x * shoulder, 0.0, right.y * shoulder)
	var target := center + side
	var forward := forward_on_ground()
	var boom := Vector3(-forward.x * cos(pitch), sin(pitch), -forward.y * cos(pitch))
	var desired_arm := (minf(AIM_ARM, VIEWS[view]) if aiming else VIEWS[view]) + maxf(0, 0.8 - aspect) * 1.2
	var boom_offset := boom * desired_arm
	# A smoothed shoulder can cross cover even when the hero never can. Find
	# a better sightline while keeping yaw/pitch: the alternate shoulder or
	# center often clears a post, and a lower pivot fits beneath an awning.
	var candidate := focus.lerp(target, blend)
	var displaced := float(clip.call(center, candidate)) < 1.0
	if displaced:
		candidate = center
	var clearance := float(clip.call(candidate, candidate + boom_offset))
	var pinched_arm := minf(desired_arm, 1.30 if tight else 1.65)
	if clearance * desired_arm < pinched_arm:
		for offset in [side, -side, Vector3.ZERO, -Vector3.UP * 0.28, -side - Vector3.UP * 0.28, side - Vector3.UP * 0.28]:
			var alternative: Vector3 = center + offset
			if alternative.is_equal_approx(candidate) or float(clip.call(center, alternative)) < 1.0:
				continue
			var free := float(clip.call(alternative, alternative + boom_offset))
			if free * desired_arm > clearance * desired_arm + 0.23:
				candidate = alternative
				clearance = free
				if clearance * desired_arm >= pinched_arm:
					break
	focus = candidate
	# Only the actual distance to the obstruction is safe; a fixed minimum
	# arm could place the camera on the far side of a thin awning.
	var safe_arm := maxf(0.0, desired_arm * clearance - (0.15 if clearance < 1.0 else 0.0))
	arm = safe_arm if immediate or arm > safe_arm else lerpf(arm, safe_arm, blend)
	var eye := focus + boom * arm
	eye.y = maxf(0.16, eye.y)
	look_at_from_position(eye, focus if eye.distance_squared_to(focus) > 0.000001 else eye - boom)

## A shot's kick, in radians (Rules.WEAPONS "kick"); a few quick shots add up, to a limit.
func kick(amount: float) -> void:
	recoil = minf(recoil + amount, 0.09)

func reticle_ray() -> Vector3:
	return -global_basis.z

func reticle_ground(at: Vector2, reach: float) -> Vector2:
	var ray := reticle_ray()
	if ray.y >= -0.04:
		return at + forward_on_ground() * reach
	var hit := global_position - ray * (global_position.y / ray.y)
	var planar := Vector2(hit.x, hit.z) - at
	if planar.dot(forward_on_ground()) < 0:
		return at + forward_on_ground() * minf(2.0, reach)
	return at + planar.limit_length(reach)
