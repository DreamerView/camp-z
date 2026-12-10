## Hero intro stories (motion comic, ADR-0022). A story is data, not code: res://assets/story/<hero id>/intro/
## holds story.json (frames, subtitles, motion, sounds, voice), the frames as WebP kept as is (importer "keep")
## and the voice lines as OGG. A hero without that folder has no intro; a new hero's story is the folder alone
## (tools/build_story.py makes the WebP and the voice from the owner's material).
##
## story.json is small and ships in index.pck so the menu knows which heroes have a story at once; the frames, the
## voice and the story music come in story.pck, the last web pack (tools/build_web.py).
##
## Camp cutscenes (ADR-0026) are the same kind of story, in res://assets/story/camp/level_<N>/: one set of frames,
## subtitles, motion, sounds and music for every hero, and one voice track per profile ("voices": male, female) in
## voice/<profile>/. with_voice() picks the chosen hero's track; a story without it plays with subtitles only.
##
## Watched stories are remembered per story id in the [story] section of user://camp_z.cfg (no format change: one
## more section, older builds ignore it).
extends RefCounted

const Rules = preload("res://scripts/rules.gd")
const ROOT := "res://assets/story"
const SECTION := "story"
const READ_CPS := 14.0        # subtitle reading speed, characters a second
const MIN_LINE := 2.2         # a phrase stays at least this long
const LINE_GAP := 0.45        # silence between two phrases (a line's "pause" overrides it)
const FIRST_LINE := 0.9       # the first phrase of a frame comes after the fade-in
const VOICE_TAIL := 0.35      # a voiced phrase stays this long after its voice ends
const FRAME_TAIL := 1.1       # the picture holds this long after its last phrase
const FADE := 1.2             # crossfade / fade from black
const FADE_OUT := 0.9         # fade to black at the end of a frame with "fade_out"
const CREDITS := 6.0

static func folder(hero: String) -> String:
	return "%s/%s/intro" % [ROOT, hero]

static func has_story(hero: String) -> bool:
	return hero != "" and FileAccess.file_exists(folder(hero) + "/story.json")

## The parsed story.json of that hero, {} when there is none or it does not parse.
static func load_story(hero: String) -> Dictionary:
	if not has_story(hero):
		return {}
	return load_folder(folder(hero), hero + "_intro")

## The parsed story.json in that folder, {} when there is none or it does not parse; id: when the file names none.
static func load_folder(path: String, id: String) -> Dictionary:
	if not FileAccess.file_exists(path + "/story.json"):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path + "/story.json"))
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("frames")) != TYPE_ARRAY or data.frames.is_empty():
		push_warning("%s/story.json does not parse" % path)
		return {}
	data["folder"] = path
	if not data.has("id"):
		data["id"] = id
	return data

## The cutscene of the camp's level (ADR-0026), {} when that level has none.
static func camp_folder(level: int) -> String:
	return "%s/camp/level_%d" % [ROOT, level]

static func load_camp(level: int) -> Dictionary:
	return load_folder(camp_folder(level), "camp_level_%d" % level)

## The narrator's voice profile of a hero: from the hero table's own "woman" field (scripts/rules.gd), never from
## the id, the title or the model. "" for an unknown hero.
static func voice_profile(hero: String) -> String:
	var heroes := Rules.heroes()
	if not heroes.has(hero):
		return ""
	return "female" if bool(heroes[hero].get("woman", false)) else "male"

## The story with one narrator: each phrase's "voice" becomes voice/<profile>/<file> and its "seconds" that track's
## length. A profile the story has no track for (or a missing file) leaves the phrase unvoiced: subtitles, music and
## sounds still play. Stories with a single voice (the hero intros) come back as they are.
static func with_voice(story: Dictionary, profile: String) -> Dictionary:
	if not story.has("voices"):
		return story
	var out := story.duplicate(true)
	var voiced: bool = (story.voices as Dictionary).has(profile)
	for frame in out.get("frames", []):
		for line in frame.get("lines", []):
			var seconds = line.get("seconds", {})
			var file := "voice/%s/%s" % [profile, line.get("voice", "")]
			if voiced and str(line.get("voice", "")) != "" and typeof(seconds) == TYPE_DICTIONARY and seconds.has(profile) \
					and ResourceLoader.exists(str(out.folder) + "/" + file):
				line["voice"] = file
				line["seconds"] = float(seconds[profile])
			else:
				line.erase("voice")
				line.erase("seconds")
	out["voice_profile"] = profile if voiced else ""
	return out

static func watched(settings: ConfigFile, story_id: String) -> bool:
	return bool(settings.get_value(SECTION, story_id, false))

static func mark_watched(settings: ConfigFile, story_id: String) -> void:
	settings.set_value(SECTION, story_id, true)

## The hero has a story the player has not seen yet.
static func pending(hero: String, settings: ConfigFile) -> bool:
	return has_story(hero) and not watched(settings, hero + "_intro") and not watched(settings, str(load_story(hero).get("id", "")))

## How long a phrase stays on screen: its voice, else the time to read it.
static func line_length(line: Dictionary) -> float:
	var reading := maxf(str(line.get("text", "")).length() / READ_CPS, MIN_LINE)
	var voice := float(line.get("seconds", 0.0))
	return maxf(reading, voice + VOICE_TAIL) if voice > 0.0 else reading

## The story laid out on one clock: every frame's start and length, every phrase's and sound's time. A frame is
## at least as long as story.json asks and long enough for all its phrases (players must be able to read them).
static func schedule(story: Dictionary) -> Dictionary:
	var frames := []
	var at := 0.0
	for spec in story.get("frames", []):
		var lines := []
		var t := float(spec.get("first_line", FIRST_LINE))
		for i in spec.get("lines", []).size():
			var line: Dictionary = spec.lines[i]
			if i > 0:
				t += float(line.get("pause", LINE_GAP))
			var length := line_length(line)
			lines.append({"start": at + t, "end": at + t + length, "text": str(line.get("text", "")),
				"voice": str(line.get("voice", ""))})
			t += length
		var length := maxf(float(spec.get("duration", 6.0)), t + FRAME_TAIL)
		var sounds := []
		for sound in spec.get("sounds", []):      # "at" from the frame's start; negative: from its end
			var when := float(sound.get("at", 0.0))
			sounds.append({"at": at + (when if when >= 0.0 else length + when),
				"id": str(sound.get("id", "")), "volume_db": float(sound.get("volume_db", 0.0))})
		frames.append({"start": at, "length": length, "lines": lines, "sounds": sounds, "spec": spec})
		at += length
	var credits: Dictionary = story.get("credits", {})
	var credits_length := float(credits.get("duration", CREDITS)) if not credits.is_empty() else 0.0
	return {"frames": frames, "credits_start": at, "total": at + credits_length}
