extends SceneTree

const Radio = preload("res://scripts/audio/camp_radio.gd")

func _initialize() -> void:
	var radio := Radio.new()
	radio.rng.seed = 20261217
	var manifest := {"tracks": []}
	for i in 6:
		var id := str(i + 1).repeat(64)
		manifest.tracks.append({"id": id, "file": id + ".ogg", "title": "Track"})
	manifest.tracks.append({"id": "a".repeat(64), "file": "../" + "c".repeat(64) + ".ogg"})
	radio._read_manifest(JSON.stringify(manifest).to_utf8_buffer())
	if radio.tracks.size() != 6:
		fail(radio, "invalid paths must be rejected")
		return
	var prev := ""
	for round_index in 30:
		var round_ids := {}
		for draw in 6:
			var id := radio._pick()
			if id.is_empty() or id == prev or round_ids.has(id):
				fail(radio, "repeat or missing track in round %d" % round_index)
				return
			radio.heard[id] = true
			radio.last_id = id
			round_ids[id] = true
			prev = id
	radio.heard.clear()
	radio.failed[prev] = true
	for draw in 5:
		var id := radio._pick()
		if id.is_empty() or id == prev:
			fail(radio, "a failed track must be skipped")
			return
		radio.heard[id] = true
		radio.last_id = id
	if radio._pick() != "":
		fail(radio, "must stop rather than retry a bad track forever")
		return
	radio.free()
	print("PASS radio: manifest, 30 shuffle rounds, boundaries, and failed-track fallback")
	_check_output.call_deferred()

## Exercise the real sidecar/playback path if the checkout has a playlist.
## AudioEffectCapture on Music sees the actual processed stereo stream.
func _check_output() -> void:
	var radio := Radio.new()
	root.add_child(radio)
	if AudioServer.get_bus_index(Radio.RADIO_BUS) != -1:
		fail(radio, "radio effects must not be constructed before playback")
		return
	var candidates := ProjectSettings.globalize_path("res://../web-radio")
	if FileAccess.file_exists(candidates.path_join("manifest.json")):
		radio.base = candidates
	if not FileAccess.file_exists(radio.base.path_join("manifest.json")):
		radio.free()
		print("SKIP radio DSP: no local Ogg sidecars")
		quit()
		return
	var music_bus := AudioServer.get_bus_index(Radio.MUSIC_BUS)
	if music_bus < 0:
		fail(radio, "Music bus is required for radio volume/mute")
		return
	AudioServer.set_bus_mute(0, true)
	var recorder := AudioEffectCapture.new()
	recorder.buffer_length = 2.1
	AudioServer.add_bus_effect(music_bus, recorder)
	radio.set_allowed(true)
	radio.toggle()
	for i in 120:
		if radio.on_air:
			break
		await process_frame
	if not radio.on_air or radio.player.bus != Radio.RADIO_BUS:
		fail(radio, "Ogg must play through the dedicated radio bus")
		return
	var bus := AudioServer.get_bus_index(Radio.RADIO_BUS)
	if AudioServer.get_bus_send(bus) != Radio.MUSIC_BUS or AudioServer.get_bus_effect_count(bus) != 2 or radio._radio_bus() != Radio.RADIO_BUS:
		fail(radio, "radio EQ and reflections must be installed once, upstream of Music")
		return
	var reflection := AudioServer.get_bus_effect(bus, 1) as AudioEffectDelay
	if reflection == null or reflection.feedback_active or reflection.tap1_pan * reflection.tap2_pan >= 0.0:
		fail(radio, "radio room must use opposite soft taps with no repeating feedback")
		return
	if AudioServer.get_driver_name() == "Dummy":
		AudioServer.remove_bus_effect(music_bus, AudioServer.get_bus_effect_count(music_bus) - 1)
		radio.free()
		print("PASS radio DSP routing (PCM check requires a real audio driver)")
		quit()
		return
	await create_timer(2.0).timeout
	var mix := recorder.get_buffer(recorder.get_frames_available())
	AudioServer.remove_bus_effect(music_bus, AudioServer.get_bus_effect_count(music_bus) - 1)
	var samples := Vector3.ZERO
	for pair in mix:
		samples += Vector3(absf(pair.x), absf(pair.y), absf(pair.x - pair.y))
	if samples.x < 0.1 or samples.y < 0.1 or samples.z < 0.1:
		fail(radio, "mixed Ogg must be stereo: %d frames with energy %s, track %s" % [mix.size(), samples, radio.current_title])
		return
	radio.toggle()
	if not radio.player.stream_paused:
		fail(radio, "radio off must still pause the track")
		return
	radio.free()
	print("PASS radio DSP: Ogg through FX → Music; stereo energy L/R/difference = ", samples)
	quit()

func fail(radio: Node, message: String) -> void:
	radio.free()
	push_error(message)
	quit(1)
