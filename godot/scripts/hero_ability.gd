extends RefCounted
## One selected class per run. ConfigFile is shared with options and records.

signal level_changed(level: int)

const Data = preload("res://scripts/ability_config.gd")
const BLEND_TIME := 0.3

var id := ""
var level := 1
var xp := 0.0
var stats: Dictionary = {}
var effect: Dictionary = {}
var ends_at := 0.0
var ready_at := 0.0
var time_scale := 1.0
var duck_db := 0.0
var save_due := 0
var _blend := 0.0
var _slow_speed := 1.0
var _cooldown := 0.0
var _config: ConfigFile
var _section := ""
## Wall-clock deadlines survive a reload. Within a session the clock is monotonic.
var _epoch := Time.get_unix_time_from_system() - Time.get_ticks_msec() * 0.001

func select(class_id: String, config: ConfigFile) -> void:
	id = class_id
	_config = config
	_section = "ability." + id
	xp = float(config.get_value(_section, "xp", 0.0))
	xp = clampf(xp, 0.0, Data.XP[-1]) if is_finite(xp) else 0.0
	level = 1
	_update_level()
	ready_at = float(config.get_value(_section, "ready_at", 0.0))
	ready_at = clampf(ready_at, 0.0, now() + Data.COOLDOWN[0] + 10.0) if is_finite(ready_at) else 0.0

func now() -> float:
	return _epoch + Time.get_ticks_msec() * 0.001

func is_running() -> bool:
	return not effect.is_empty()

func can_activate(at: float) -> bool:
	return id != "engineer" and not is_running() and at >= ready_at

func begin(at: float) -> void:
	_cooldown = Data.COOLDOWN[level - 1]
	var duration: float = stats.get("duration", 0.0)
	if duration > 0.0:
		effect = stats
		ends_at = at + duration
		_slow_speed = stats.get("world_speed", 1.0)
	# Save the planned cooldown before the active effect can be lost in a reload.
	_set_deadline(at + duration + _cooldown)

func step(at: float, real_delta: float, playing: bool) -> void:
	if is_running() and at >= ends_at:
		effect = {}
	if _slow_speed == 1.0:
		return
	_blend = move_toward(_blend, 1.0 if playing and is_running() else 0.0, real_delta / BLEND_TIME)
	var eased := smoothstep(0.0, 1.0, _blend)
	time_scale = lerpf(1.0, _slow_speed, eased)
	duck_db = -12.0 * eased
	if _blend == 0.0 and not is_running():
		_slow_speed = 1.0

func stop(at: float) -> void:
	if is_running() and at < ends_at:
		_set_deadline(at + _cooldown)
	effect = {}
	_slow_speed = 1.0
	_blend = 0.0
	time_scale = 1.0
	duck_db = 0.0

func award(amount: float) -> void:
	if amount <= 0.0 or level == Data.XP.size():
		return
	var previous := level
	xp = minf(float(Data.XP[-1]), xp + amount)
	_update_level()
	_config.set_value(_section, "xp", xp)
	_config.set_value(_section, "level", level)
	if save_due == 0:
		save_due = Time.get_ticks_msec() + 1000
	if previous != level:
		level_changed.emit(level)

func _update_level() -> void:
	while level < Data.XP.size() and xp + 0.000001 >= Data.XP[level]:
		level += 1
		xp = maxf(xp, Data.XP[level - 1])
	stats = Data.LEVELS[id][level - 1]

func _set_deadline(deadline: float) -> void:
	ready_at = deadline
	_config.set_value(_section, "ready_at", ready_at)
	_config.set_value(_section, "level", level)
	_config.set_value(_section, "xp", xp)
	save_due = Time.get_ticks_msec() + 1
