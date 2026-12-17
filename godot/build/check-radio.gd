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
	quit()

func fail(radio: Node, message: String) -> void:
	radio.free()
	push_error(message)
	quit(1)
