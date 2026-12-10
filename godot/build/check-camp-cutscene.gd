extends SceneTree
## The camp level 2 cutscene «Мы больше не одиноки» (ADR-0026): the hero intros' StoryPlayer over a paused run.
## Scenarios: the story on disk (kept WebP within the budget, subtitles on every frame, voice tracks per profile when
## built); the narrator from the hero table (four men, four women), a missing track plays subtitles only; built
## level 2 queues it, it waits through the night, outside the camp and with an enemy near, then starts; meanwhile
## the run is paused (no timer, no fight, the pause menu cannot unpause it); skip ends it and the run goes on from
## the same moment with the day's music; once per run (a second camp_grown does nothing), the next run shows it
## again, a dev run too; leaving the run drops a cutscene that waited.
# godot --headless --path . -s build/check-camp-cutscene.gd

const Rules = preload("res://scripts/rules.gd")
const Story = preload("res://scripts/story/story_library.gd")
const Music = preload("res://scripts/music_manager.gd")
const MAX_STORY_BYTES := 3 * 1024 * 1024

var path := "user://check-camp-cutscene-%d.cfg" % OS.get_process_id()

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	await process_frame
	var music = root.get_node_or_null("MusicManager")
	var Player = load("res://scripts/story/story_player.gd")
	# ---------------------------------------------------------------- the story on disk
	var story := Story.load_camp(2)
	assert(not story.is_empty(), "assets/story/camp/level_2/story.json parses")
	assert(str(story.id) == "camp_upgrade_level_02" and str(story.type) == "camp_upgrade" and int(story.camp_level) == 2)
	assert(str(story.credits.title) == "ЛАГЕРЬ ВЫЖИВШИХ" and str(story.credits.kicker).contains("УРОВЕНЬ II"))
	assert(Story.load_camp(1).is_empty(), "level 1 has no cutscene")
	var bytes := 0
	for frame in story.frames:
		var file: String = story.folder + "/" + str(frame.image)
		assert(file.ends_with(".webp") and FileAccess.file_exists(file), "%s is a WebP" % file)
		assert(FileAccess.get_file_as_string(file + ".import").contains('importer="keep"'), "%s ships as is" % file)
		bytes += FileAccess.get_file_as_bytes(file).size()
		var picture: Texture2D = Player.read_picture(file)
		assert(picture != null and picture.get_width() <= 1920 and picture.get_height() <= 1080, "%s decodes, fits 1920x1080" % file)
		assert(not frame.lines.is_empty(), "%s has subtitles" % file)
		for line in frame.lines:
			assert(str(line.text).length() > 0)
	assert(bytes <= MAX_STORY_BYTES, "frames %d bytes within the budget" % bytes)
	for name in DirAccess.get_files_at(story.folder):
		assert(not (name.ends_with(".png") or name.ends_with(".wav")), "no masters in the project: " + name)
	# ---------------------------------------------------------------- the narrator: one track per profile
	var women := 0
	for hero in Rules.heroes():
		var profile := Story.voice_profile(hero)
		assert(profile == ("female" if bool(Rules.heroes()[hero].get("woman", false)) else "male"), hero)
		assert((story.voices as Dictionary).has(profile), "%s: the story has a %s narrator" % [hero, profile])
		women += 1 if profile == "female" else 0
	assert(women == 4 and Rules.heroes().size() == 8, "four women, four men")
	assert(Story.voice_profile("no_such_hero") == "")
	var voiced := 0
	for profile in story.voices:
		var told := Story.with_voice(story, profile)
		for frame in told.frames:
			for line in frame.lines:
				if line.has("voice"):
					voiced += 1
					assert(str(line.voice).begins_with("voice/%s/" % profile), "the track of its profile")
					var stream := load(story.folder + "/" + str(line.voice)) as AudioStreamOggVorbis
					assert(stream != null and not stream.loop, "%s is OGG Vorbis" % line.voice)
					assert(absf(stream.get_length() - float(line.seconds)) < 0.15, "%s: story.json has its length" % line.voice)
	var silent := Story.with_voice(story, "robot")
	for frame in silent.frames:
		for line in frame.lines:
			assert(not line.has("voice") and not line.has("seconds"), "no track: subtitles only")
	assert(Story.schedule(silent).frames.size() == 8, "an unvoiced story still plays")
	var plan := Story.schedule(Story.with_voice(story, "female"))
	assert(float(plan.total) > 50.0 and float(plan.total) < 120.0, "%.0f s: a cutscene, not a film" % plan.total)

	# ---------------------------------------------------------------- a normal run: level 2 built
	var profile := ConfigFile.new()
	profile.set_value("options", "hero", "ranger")
	profile.set_value("options", "sound", false)
	assert(profile.save(path) == OK)
	var game = load("res://main.tscn").instantiate()
	game.profile_path = path
	root.add_child(game)
	game.set_physics_process(false)
	game.sound_on = false
	game.hero_id = "ranger"
	game.request_start()
	game.start_game()
	game.set_physics_process(false)
	build_level_2(game)
	assert(game.camp.camp_level == 2)
	assert(game.camp_story_due == 2 and game.camp_story == null and game.camp_story_state[2] == "pending",
		"level 2 built: the cutscene waits for a safe moment")
	assert(not game.camp_story_safe(), "the hero is outside the camp: it waits")
	game.place_hero(Rules.CAMP_AT + Vector2(0.0, 2.8))
	game.invincible = 0.0
	assert(game.camp_story_safe(), "by day, inside the camp, nobody near: safe")
	game.set_pause(true)
	assert(not game.camp_story_safe(), "not over the pause menu")
	game.set_pause(false)
	game.phase = "night"
	assert(not game.camp_story_safe(), "not during the night's wave")
	game.phase = "day"
	game.spawn_enemy()
	var zombie = game.enemies[game.enemies.size() - 1]
	zombie.at = game.hero_at + Vector2(6.0, 0.0)
	assert(not game.camp_story_safe(), "not with an enemy near")
	game.kill_enemy(game.enemies.find(zombie), zombie)
	game.invincible = 0.0
	assert(game.camp_story_safe())
	game.camp_story_check = 0.0
	game.step_camp_story(0.1)
	var player = game.camp_story
	assert(player != null and game.paused and game.camp_story_state[2] == "playing", "the cutscene starts and the run is paused")
	game.camp_level_built(2)
	assert(game.camp_story_due == 0, "a second build event queues nothing")
	assert(root.get_viewport().disable_3d, "the camp is not drawn behind it")
	game.set_pause(false)
	assert(game.paused, "the pause menu cannot unpause it")
	var phase_time: float = game.phase_time
	var camp_left: float = game.camp.camp_left
	var hero_at: Vector2 = game.hero_at
	for i in 10:
		game.tick(0.1)
	assert(game.phase_time == phase_time and game.hero_at == hero_at, "no timer, no move meanwhile")
	await process_frame
	await process_frame
	assert(player.started and music.state == Music.State.STORY, "the story runs with its music")
	for i in 30:
		player._process(0.1)
	assert(player.t > 2.0, "the clock runs")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	player._input(esc)
	assert(player.skipped, "Esc skips")
	for i in 10:
		player._process(0.1)
	await process_frame
	assert(not is_instance_valid(player) and game.camp_story == null, "skipped: the player is gone")
	assert(not game.paused and game.active and game.camp_story_state[2] == "skipped", "the run goes on")
	assert(not root.get_viewport().disable_3d, "the camp is drawn again")
	assert(music.state == Music.State.DAY, "the day's music is back")
	assert(game.phase_time == phase_time and game.camp.camp_left == camp_left, "from the same moment")
	game.tick(0.1)
	assert(game.phase_time < phase_time, "the day goes on")
	var saved := ConfigFile.new()
	assert(saved.load(path) == OK and Story.watched(saved, "camp_upgrade_level_02"), "the history mark is in the save file")
	game.camp_level_built(2)
	assert(game.camp_story_due == 0, "once per run")
	assert(saved.get_value("options", "hero") == "ranger", "the save keeps its other sections")

	# ---------------------------------------------------------------- the next run: seen, not shown again
	game.exit_to_menu()
	game.request_start()
	game.start_game()
	game.set_physics_process(false)
	build_level_2(game)
	assert(game.camp.camp_level == 2 and game.camp_story_due == 2, "a new run shows it again")
	game.exit_to_menu()

	# ---------------------------------------------------------------- dev run: every time, a new run drops a waiting one
	game.set_dev_mode(true)
	game.start_game()
	game.set_physics_process(false)
	assert(game.dev_run_on)
	game.place_hero(Rules.CAMP_AT + Vector2(0.0, 30.0))
	assert(game.upgrade_structure(CampState.HQ) and game.upgrade_camp() and game.camp.camp_level == 2, "instant level 2")
	assert(game.camp_story_due == 2, "a dev run shows it too")
	game.exit_to_menu()
	assert(game.camp_story_due == 0 and game.camp_story == null and game.camp_story_state.is_empty(), "leaving the run drops it")
	game.set_dev_mode(false)

	# ---------------------------------------------------------------- wiring
	var source := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(source.contains("camp.camp_grown.connect(camp_level_built)"), "the hook is the camp's own signal")
	assert(source.contains("coop_players.client.in_room()") and source.contains("func queue_camp_story"), "not in a co-op room")
	var web := FileAccess.open("res://tools/build_web.py", FileAccess.READ)
	if web != null:
		assert(web.get_as_text().contains("\"assets/story/*.webp\""), "the frames ship in story.pck")
	game.queue_free()
	await process_frame
	music.stop_music()
	DirAccess.remove_absolute(path)
	print("PASS check-camp-cutscene: %d frames, %d KB, %.0f s, %d voiced lines; safe moment, paused, skippable, the run goes on, once per run" % [
		story.frames.size(), bytes / 1024, plan.total, voiced])
	quit()

## The tent to level 2, then the camp's level 2, the hero away from the new buildings.
func build_level_2(game) -> void:
	var camp: CampState = game.camp
	var config: CampConfig = game.camp_config
	game.place_hero(Rules.CAMP_AT + Vector2(0.0, 30.0))
	game.gold = 5000
	assert(game.upgrade_structure(CampState.HQ))
	camp.step(config.spec(CampState.HQ).level(2).build_seconds + 0.01)
	game.gold = 5000
	assert(game.upgrade_camp())
	camp.step(config.camp_level(2).build_seconds + 0.01)
