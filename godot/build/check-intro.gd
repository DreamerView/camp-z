extends SceneTree
# Hero intro stories (ADR-0022): story.json per hero under assets/story/<hero>/intro, frames as kept WebP within
# the web budget, voice lines and the looping story music as OGG, the schedule (every phrase readable, no overlap),
# the watched marks in the save file, StoryPlayer (waits for its pack, loads ahead, keeps at most three pictures,
# subtitles, pause, skip) and MusicManager's STORY state with the scene level.
# godot --headless --path . -s build/check-intro.gd
const Story = preload("res://scripts/story/story_library.gd")
const Rules = preload("res://scripts/rules.gd")
const Music = preload("res://scripts/music_manager.gd")
const MAX_STORY_BYTES := 3 * 1024 * 1024       # the owner's budget: eight frames up to ~3 MB

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	await process_frame
	var music = root.get_node_or_null("MusicManager")
	assert(music != null, "MusicManager is an autoload")
	var Player = load("res://scripts/story/story_player.gd")     # at run time: it names the MusicManager autoload
	# ---------------------------------------------------------------- the stories on disk
	var heroes := []
	var ids := {}
	for hero in Rules.heroes():
		if not Story.has_story(hero):
			continue
		heroes.append(hero)
		var story := Story.load_story(hero)
		assert(not story.is_empty(), "%s: story.json parses" % hero)
		assert(str(story.hero) == hero, "%s: story.json names its hero" % hero)
		assert(not ids.has(story.id), "%s: story id is unique" % hero)
		ids[story.id] = true
		var bytes := 0
		for frame in story.frames:
			var path: String = story.folder + "/" + str(frame.image)
			assert(path.ends_with(".webp"), "%s: frames are WebP" % path)
			assert(FileAccess.file_exists(path), "%s exists" % path)
			assert(FileAccess.get_file_as_string(path + ".import").contains('importer="keep"'), "%s ships as is" % path)
			bytes += FileAccess.get_file_as_bytes(path).size()
			var picture: Texture2D = Player.read_picture(path)
			assert(picture != null, "%s decodes" % path)
			assert(picture.get_width() <= 1920 and picture.get_height() <= 1080, "%s fits 1920x1080" % path)
			var zoom: Array = frame.get("zoom", [1.0, 1.0])
			assert(float(zoom[0]) >= 1.0 and float(zoom[1]) >= 1.0 and float(zoom[0]) <= 1.25 and float(zoom[1]) <= 1.25,
				"%s: gentle Ken Burns zoom, edges never show" % path)
			for line in frame.lines:
				assert(str(line.text).length() > 0, "phrases have text")
				var voice := str(line.get("voice", ""))
				assert(voice != "", "%s: every phrase is voiced (tools/build_story.py --voice)" % hero)
				var stream := load(story.folder + "/" + voice) as AudioStreamOggVorbis
				assert(stream != null, "%s/%s is OGG Vorbis" % [story.folder, voice])
				assert(not stream.loop, "voice lines do not loop")
				assert(absf(stream.get_length() - float(line.seconds)) < 0.15, "%s: story.json has its length" % voice)
		assert(bytes <= MAX_STORY_BYTES, "%s: frames %d bytes within the budget" % [hero, bytes])
		for name in DirAccess.get_files_at(story.folder):
			assert(not (name.ends_with(".png") or name.ends_with(".wav")), "no PNG/WAV masters in the project: " + name)
		# schedule: phrases in order, inside their frame, long enough to read and to be heard
		var plan := Story.schedule(story)
		var last_end := 0.0
		for frame in plan.frames:
			for line in frame.lines:
				assert(float(line.start) >= last_end, "%s: phrases never overlap" % hero)
				assert(float(line.start) >= float(frame.start) and float(line.end) <= float(frame.start) + float(frame.length),
					"%s: a phrase stays inside its frame" % hero)
				assert(float(line.end) - float(line.start) >= minf(str(line.text).length() / Story.READ_CPS, Story.MIN_LINE) - 0.01,
					"%s: a phrase stays long enough to read" % hero)
				last_end = float(line.end)
		assert(float(plan.total) > 40.0 and float(plan.total) < 180.0, "%s: %.0f s, an intro, not a film" % [hero, plan.total])
	assert(heroes.size() >= 2, "the owner's stories are in (found %s)" % [heroes])
	assert(not Story.has_story("no_such_hero") and Story.load_story("no_such_hero").is_empty())
	# story music: looping OGG, no WAV
	var story_music := ResourceLoader.load(Music.TRACKS[Music.State.STORY], "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamOggVorbis
	assert(story_music != null and story_music.loop, "story.ogg is looping OGG Vorbis")
	assert(story_music.get_length() > 20.0, "story.ogg is the whole track")
	# ---------------------------------------------------------------- watched marks, per story
	var save := ConfigFile.new()
	save.set_value("options", "hero", "ranger")
	var hero: String = heroes[0]
	var other: String = heroes[1]
	assert(Story.pending(hero, save) and Story.pending(other, save), "an unseen story is pending")
	Story.mark_watched(save, Story.load_story(hero).id)
	assert(not Story.pending(hero, save), "seen once: not shown before the next run")
	assert(Story.pending(other, save), "one hero's story does not mark another's")
	var reread := ConfigFile.new()
	assert(reread.parse(save.encode_to_text()) == OK)
	assert(reread.get_value("options", "hero") == "ranger", "the save keeps its other sections")
	assert(not Story.pending(hero, reread), "the mark survives the save file")
	# ---------------------------------------------------------------- MusicManager: STORY and the scene level
	music.set_muted(false)
	music.set_hidden(false)
	var saved_volume: float = music.volume
	music.set_volume(0.5)
	music.play_story()
	assert(music.state == Music.State.STORY)
	music.set_level(0.4, 0.0)
	var bus := AudioServer.get_bus_index(&"Music")
	assert(absf(db_to_linear(AudioServer.get_bus_volume_db(bus)) - 0.2) < 0.01, "the level multiplies the volume")
	assert(absf(music.volume - 0.5) < 0.001, "the player's volume is untouched")
	music.play_menu()
	assert(music.level_tween != null, "leaving STORY brings the level back")
	music.level_tween.custom_step(Music.FADE_TIME + 1.0)
	assert(is_equal_approx(music.level, 1.0))
	music.set_volume(saved_volume)
	# ---------------------------------------------------------------- StoryPlayer
	var files := [false]
	var player = Player.new()
	player.setup(Story.load_story(hero), func(): return files[0], false)
	var done := []
	player.finished.connect(func(skipped): done.append(skipped))
	root.add_child(player)
	await process_frame
	await process_frame
	assert(not player.started and player.textures.is_empty(), "waits for story.pck, loads nothing")
	assert(player.skip_button.visible, "skippable while it waits")
	files[0] = true
	await process_frame
	assert(player.started and music.state == Music.State.STORY, "starts with the story music")
	assert(player.textures.size() == 2, "the first two pictures, nothing more")
	var plan: Dictionary = player.plan
	var first_line: Dictionary = plan.frames[0].lines[0]
	var most := 0
	var seen_text := false
	while player.t < float(plan.credits_start) + 1.0:
		player._process(0.1)
		most = maxi(most, player.textures.size())
		if player.t > float(first_line.start) + 0.4 and player.t < float(first_line.end) - 0.4 and not seen_text:
			assert(player.subtitle.text == str(first_line.text) and player.subtitle_box.modulate.a > 0.9, "the phrase is shown")
			seen_text = true
	assert(seen_text, "subtitles come up on time")
	assert(most <= 3, "at most three pictures at a time (had %d)" % most)
	assert(player.textures.is_empty(), "credits: every picture let go")
	var paused_at: float = player.t
	player.toggle_pause()
	for i in 5:
		player._process(0.1)
	assert(is_equal_approx(player.t, paused_at), "pause stops the clock")
	player.toggle_pause()
	music.set_hidden(true)
	player._process(0.1)
	assert(is_equal_approx(player.t, paused_at), "a hidden tab stops the clock")
	music.set_hidden(false)
	player._process(1.0)
	assert(player.t - paused_at <= 0.1001, "one step is at most 0.1 s")
	player.skip()
	for i in 10:
		player._process(0.1)
	assert(done == [true], "skip ends the story once, as skipped")
	await process_frame
	assert(not is_instance_valid(player), "the player frees itself")
	music.stop_music()
	# ---------------------------------------------------------------- wiring
	var menu_source := FileAccess.get_file_as_string("res://scripts/start_menu.gd")
	assert(menu_source.contains("Story.pending(hero_id(), settings)"), "the first run of a hero starts with its story")
	assert(menu_source.contains("content.request_story(hero_id())"), "the menu requests the selected hero's story")
	assert(menu_source.contains("content.story_ready.bind(hero_id())"), "the player waits for the selected story and its music")
	assert(menu_source.contains("game.save_profile()"), "the mark goes through the game's save, not around it")
	var pack_source := FileAccess.get_file_as_string("res://scripts/content_pack.gd")
	assert(pack_source.contains("\"story\": \"res://assets/music/story.ogg\""), "story.pck has a marker")
	var web := FileAccess.open("res://tools/build_web.py", FileAccess.READ)
	if web != null:
		var web_source := web.get_as_text()
		assert(web_source.contains("story.pck"), "the web build makes story.pck")
		assert(web_source.contains("\"assets/story/*.webp\""), "frames stay out of index.pck")
	print("PASS check-intro: %d stories (%s)" % [heroes.size(), ", ".join(heroes)])
	quit()
