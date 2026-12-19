extends Node3D
## Spatial one-shots shared by the whole horde. Never attach players to individual enemies.
const PATH := "res://assets/zombie_sfx/"
const VOICES := 4
const NEAR_SQ := 24.0 * 24.0
const POOLS := {"idle": 6, "attack": 6, "female": 3, "death": 4, "tank": 4, "horde": 2, "special": 2}
const BASE_DB := {"idle": -15.0, "attack": -9.0, "female": -12.0, "death": -13.0, "tank": -9.0, "horde": -17.0, "special": -10.0}
var clips := {}
var last_pick := {}
var rng := RandomNumberGenerator.new() # never draw from simulation RNG
var voices: Array[AudioStreamPlayer3D] = []
var ranks: Array[int] = []
var bases: Array[float] = []
var warm_queue: Array[AudioStream] = []
var ambient_at := 0
var attack_at := 0
var death_at := 0
var horde_at := 0
var last_speaker := -1

func _ready() -> void:
	rng.randomize()
	for key: String in POOLS:
		var group: Array[AudioStream] = []
		for i in range(1, int(POOLS[key]) + 1):
			var filename := PATH + "%s_%02d.ogg" % [key, i]
			if not ResourceLoader.exists(filename):
				continue
			var sound := load(filename) as AudioStreamOggVorbis
			if sound != null:
				group.append(sound)
				if OS.has_feature("web"):
					warm_queue.append(sound)
		clips[key] = group
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.max_distance = 30.0
		voice.unit_size = 8.0
		voice.max_db = 0.0
		voice.panning_strength = 1.15
		if OS.has_feature("web"):
			voice.playback_type = AudioServer.PLAYBACK_TYPE_SAMPLE
		add_child(voice)
		voices.append(voice)
		ranks.append(0)
		bases.append(0.0)

func warm_one() -> void:
	if warm_queue.is_empty():
		return
	var sample: AudioStream = warm_queue.pop_back()
	if not AudioServer.is_stream_registered_as_sample(sample):
		AudioServer.register_stream_as_sample(sample)

func warmed() -> bool:
	return warm_queue.is_empty()

func silence() -> void:
	for voice in voices:
		if voice.playing:
			voice.stop()

func reset() -> void:
	silence()
	ambient_at = 0
	attack_at = 0
	death_at = 0
	horde_at = 0
	last_speaker = -1
	last_pick.clear()

func duck(db: float) -> void:
	for i in voices.size():
		if voices[i].playing:
			voices[i].volume_db = bases[i] + db

static func category(kind: String, fallback: String) -> String:
	if kind.begins_with("zombie_dog"):
		return ""
	if fallback == "death":
		return "death"
	if kind in ["tank", "mutant", "gromila", "zombie_shell"]:
		return "tank"
	if fallback == "attack" and kind in ["zombie_spitter", "zombie_kamikaze"]:
		return "special"
	if kind.ends_with("_woman") or kind == "zombie_crawler_fast":
		return "female"
	return fallback

func pick(group: String) -> AudioStream:
	if not clips.has(group):
		return null
	var entries: Array = clips[group]
	if entries.is_empty():
		return null
	var old := int(last_pick.get(group, -1))
	var index := rng.randi_range(0, entries.size() - (2 if old >= 0 and entries.size() > 1 else 1))
	if entries.size() > 1 and old >= 0 and index >= old:
		index += 1
	last_pick[group] = index
	return entries[index]

func emit_cue(group: String, at: Vector2, height: float, priority: int, duck_db: float, gain := 0.0) -> bool:
	var slot := -1
	var lowest := priority
	for i in voices.size():
		if not voices[i].playing:
			slot = i
			break
		if ranks[i] < lowest:
			slot = i
			lowest = ranks[i]
	if slot < 0:
		return false
	var clip := pick(group)
	if clip == null:
		return false
	var voice := voices[slot]
	if voice.playing:
		voice.stop()
	ranks[slot] = priority
	bases[slot] = float(BASE_DB[group]) + gain
	voice.global_position = Vector3(at.x, height, at.y)
	voice.stream = clip
	voice.pitch_scale = rng.randf_range(0.94, 1.06)
	voice.volume_db = bases[slot] + duck_db
	voice.play()
	return true

func event(kind: String, event_name: String, at: Vector2, ear: Vector2, height: float, duck_db: float, gain := 0.0) -> void:
	var limit := 16.0 if event_name == "attack" else 20.0
	if not at.is_finite() or at.distance_squared_to(ear) > limit * limit:
		return
	var now := Time.get_ticks_msec()
	if event_name == "attack":
		if now >= attack_at and emit_cue(category(kind, event_name), at, height, 2, duck_db, gain):
			attack_at = now + 550
	elif now >= death_at and emit_cue(category(kind, event_name), at, height, 1, duck_db, gain):
		death_at = now + 290

func nearby(enemies: Array, ear: Vector2, duck_db: float) -> void:
	var now := Time.get_ticks_msec()
	if now < ambient_at:
		return
	ambient_at = now + (500 if enemies.is_empty() else rng.randi_range(1250, 2300))
	var best = null
	var crowd := 0
	var distance := NEAR_SQ + 80.0
	for e in enemies:
		if e.retreating or e.hp <= 0.0 or e.kind.begins_with("zombie_dog"):
			continue
		var ds: float = ear.distance_squared_to(e.at)
		if ds > NEAR_SQ:
			continue
		crowd += 1
		var rank := ds + (75.0 if e.net_id == last_speaker else 0.0)
		if rank < distance:
			best = e
			distance = rank
	if best == null:
		return
	var height := float(best.node.position.y) if is_instance_valid(best.node) else 0.0
	height += 0.55 if best.kind.begins_with("zombie_crawler") else 1.25
	if crowd >= 6 and now >= horde_at and emit_cue("horde", best.at, height, 0, duck_db):
		horde_at = now + rng.randi_range(9500, 14000)
		return
	if emit_cue(category(best.kind, "idle"), best.at, height, 0, duck_db, -2.0):
		last_speaker = best.net_id
