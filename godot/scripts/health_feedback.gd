extends ColorRect
## Local presentation only; damage, replicated state and automatic medkit logic never run here.

const WARNING := 0.30
const CRITICAL := 0.15
const AMBER := Color("#efb465")
const QUIET_DB := -8.0
const SCREEN_CODE := """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D world_color : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec2 strength = vec2(0.0);
void fragment() {
	vec3 world = texture(world_color, SCREEN_UV).rgb;
	float rim = smoothstep(0.23, 0.68, length(SCREEN_UV - vec2(0.5)));
	float luma = dot(world, vec3(0.2126, 0.7152, 0.0722));
	float saturation_loss = clamp(strength.x * rim + strength.y, 0.0, 0.90);
	COLOR = vec4(mix(world, vec3(luma), saturation_loss), 1.0);
}
"""

var effect := ShaderMaterial.new()
var strength := Vector2.ZERO
var duck := 0.0
var pulse: AudioStreamPlayer
var beat_left := 0.0

static func level(share: float) -> int:
	if share <= 0.0:
		return 0
	return 2 if share <= CRITICAL else (1 if share <= WARNING else 0)

static func color_for(share: float, normal: Color, critical: Color) -> Color:
	return critical if level(share) == 2 else (AMBER if level(share) == 1 else normal)

static func hint_for(share: float, active: bool, has_kit: bool, medpost_available := true, nearby := false) -> String:
	if not active or level(share) != 2:
		return ""
	if has_kit:
		return "Аптечка: авто"
	if not medpost_available:
		return "Медпункт разрушен"
	return "Идёт лечение" if nearby else "Лечись в медпункте"

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = SCREEN_CODE
	effect.shader = shader
	material = effect
	hide()
	pulse = AudioStreamPlayer.new()
	pulse.stream = heartbeat()
	pulse.volume_db = -26.0
	pulse.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(pulse)

## Used by the existing canvas warm-up. This samples only when the loader is already covering the game.
func warm_item() -> ColorRect:
	var card := ColorRect.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.material = effect
	card.size = Vector2(8.0, 8.0)
	return card

func update_local(share: float, active: bool, sound: bool, delta: float) -> void:
	var tier := level(share) if active else 0
	var wanted := Vector2(0.16, 0.73) if tier == 2 else (Vector2(0.20, 0.0) if tier == 1 else Vector2.ZERO)
	if strength != wanted:
		strength = strength.move_toward(wanted, maxf(0.0, delta) * 2.1)
		effect.set_shader_parameter("strength", strength)
		visible = active and strength != Vector2.ZERO
	elif not active and visible:
		hide()
	elif active and strength != Vector2.ZERO and not visible:
		show()
	var db := QUIET_DB if tier == 2 and sound else 0.0
	if duck != db:
		duck = move_toward(duck, db, maxf(0.0, delta) * 28.0)
		MusicManager.radio.set_health_duck_db(duck)
	if tier != 2 or not sound:
		if pulse.playing:
			pulse.stop()
		beat_left = 0.0
		return
	beat_left -= delta
	if beat_left <= 0.0:
		pulse.play()
		beat_left = lerpf(0.65, 0.88, clampf(share / CRITICAL, 0.0, 1.0))

func _exit_tree() -> void:
	if duck != 0.0 and is_instance_valid(MusicManager.radio):
		MusicManager.radio.set_health_duck_db(0.0)

static func heartbeat() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 16000
	var samples := PackedByteArray()
	samples.resize(5600 * 2)
	for i in 5600:
		var t := float(i) / wave.mix_rate
		var first := sin(TAU * 70.0 * t) * exp(-31.0 * t) * minf(t * 120.0, 1.0)
		var offset := maxf(0.0, t - 0.12)
		var second := sin(TAU * 54.0 * offset) * exp(-36.0 * offset) * minf(offset * 120.0, 1.0)
		samples.encode_s16(i * 2, int((first + second * 0.68) * 23000.0))
	wave.data = samples
	return wave
