extends Camera3D

const NORMAL_ARM := 4.8
const AIM_ARM := 3.1
## Views the V key (and the touch eye button) cycles through, as in GTA: close, normal and far behind the
## shoulder, then first person. A boom length; 0 is first person.
const VIEWS: Array[float] = [3.0, NORMAL_ARM, 7.0, 0.0]
const VIEW_NAMES: Array[String] = ["Камера: близко", "Камера: обычная", "Камера: далеко", "Вид от первого лица"]
const FIRST_PERSON_FOV := 74.0
const FIRST_PERSON_AIM_FOV := 56.0
const THIRD_PERSON_FOV := 64.0
## Pitch range, in the third-person sense (positive looks down). First person looks further up and down.
const PITCH_RANGE := Vector2(-22, 62)
const FIRST_PERSON_PITCH := Vector2(-58, 82)
## First person looks this much higher than the third-person pitch, so the default view is near level.
const FIRST_PERSON_TILT := 12.0
const LOOK_SENSITIVITY := 0.004
## Touch look, per logical pixel of swipe (the UI canvas is ~420 px tall on any phone, so the feel does not
## depend on the screen's density): a full-width swipe turns about 250 degrees, a half-screen flick turns the
## hero around, as quick as a mouse; vertical is calmer. Applied 1:1 on the next frame, no easing.
const TOUCH_LOOK := Vector2(0.005, 0.0033)

var yaw := 0.0
var pitch := deg_to_rad(15)
var focus := Vector3.ZERO
var arm := NORMAL_ARM
var look_pending := Vector2.ZERO      # swipe still to be applied, in radians
var recoil := 0.0                      # radians the view is kicked up by the last shots, settling back
var view := 1                          # index in VIEWS

func first_person() -> bool:
	return VIEWS[view] == 0.0

## Next view (V); returns its name for the HUD.
func cycle_view() -> String:
	set_view((view + 1) % VIEWS.size())
	return VIEW_NAMES[view]

func set_view(index: int) -> void:
	view = clampi(index, 0, VIEWS.size() - 1)
	if first_person():
		arm = 0.0
	pitch = clamp_pitch(pitch)

func clamp_pitch(value: float) -> float:
	var limits := FIRST_PERSON_PITCH if first_person() else PITCH_RANGE
	return clampf(value, deg_to_rad(limits.x), deg_to_rad(limits.y))

func _ready() -> void:
	fov = THIRD_PERSON_FOV
	near = 0.08
	far = 85.0
	current = true

func frame_camp() -> void:
	look_at_from_position(Vector3(4.5, 2.95, 7.25), Vector3(-3.4, 1.84, -1.4))

func reset() -> void:
	yaw = 0.0
	pitch = deg_to_rad(15)
	arm = 0.0 if first_person() else VIEWS[view]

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

## `head`: where the hero's eyes are (the head bone, so the view moves with the clip); used in first person.
func track(at: Vector3, aiming: bool, delta: float, clip: Callable, immediate := false, head := Vector3.INF) -> void:
	apply_swipe()
	if first_person():
		look_first_person(at, aiming, delta, immediate, head)
	else:
		fov = THIRD_PERSON_FOV
		track_behind(at, aiming, delta, clip, immediate)
	# recoil: the view jumps up with a shot and settles in a fraction of a second; the aim follows the view
	recoil *= exp(-11.0 * delta) if not immediate else 0.0
	if recoil > 0.0001:
		rotate_object_local(Vector3.RIGHT, recoil)

func look_first_person(at: Vector3, aiming: bool, delta: float, immediate: bool, head: Vector3) -> void:
	var forward := forward_on_ground()
	var eye := head if head.is_finite() else at + Vector3(0, 1.6, 0)
	eye += Vector3(forward.x, 0, forward.y) * 0.14 + Vector3(0, 0.04, 0)   # just in front of the face
	focus = eye
	arm = 0.0
	var down := pitch - deg_to_rad(FIRST_PERSON_TILT)
	var look := Vector3(forward.x * cos(down), -sin(down), forward.y * cos(down))
	look_at_from_position(eye, eye + look)
	var target_fov := FIRST_PERSON_AIM_FOV if aiming else FIRST_PERSON_FOV
	fov = target_fov if immediate else lerpf(fov, target_fov, 1.0 - exp(-12.0 * delta))

func track_behind(at: Vector3, aiming: bool, delta: float, clip: Callable, immediate: bool) -> void:
	var blend := 1.0 if immediate else 1.0 - exp(-13.0 * delta)
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var right := right_on_ground()
	var shoulder := minf(0.65, aspect * 0.48)
	var target := at + Vector3(right.x * shoulder, 1.34, right.y * shoulder)
	focus = focus.lerp(target, blend)
	var forward := forward_on_ground()
	var boom := Vector3(-forward.x * cos(pitch), sin(pitch), -forward.y * cos(pitch))
	var desired_arm := (minf(AIM_ARM, VIEWS[view]) if aiming else VIEWS[view]) + maxf(0, 0.8 - aspect) * 1.2
	var end := focus + boom * desired_arm
	var clearance := float(clip.call(focus, end))
	var safe_arm := maxf(0.27, desired_arm * clearance - (0.15 if clearance < 1.0 else 0.0))
	arm = safe_arm if immediate or (clearance < 1.0 and arm > safe_arm) else lerpf(arm, safe_arm, blend)
	var eye := focus + boom * arm
	eye.y = maxf(0.16, eye.y)
	look_at_from_position(eye, focus)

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
