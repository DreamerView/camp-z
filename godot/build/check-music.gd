extends SceneTree
# Background music (scripts/music_manager.gd, autoload MusicManager): the Music bus, looping OGG tracks, the
# MENU/DAY/NIGHT/SILENT states, one crossfading Tween, no stacked tracks on quick switches, each track loaded once,
# and the game calling it where the phase changes.
# godot --headless --path . -s build/check-music.gd
const Music = preload("res://scripts/music_manager.gd")

func _initialize() -> void:
	verify.call_deferred()

## Finish the running crossfade at once (the Tween ignores time scale and runs on real time).
func finish_fade(music) -> void:
	if music.tween != null and music.tween.is_valid():
		music.tween.custom_step(Music.FADE_TIME + 1.0)
	await process_frame

func playing_streams(music) -> Array:
	var list := []
	for player in music.players:
		if music.in_use(player):             # playing, or paused while the saved profile has the sound off
			list.append(player.stream)
	return list

func verify() -> void:
	var music = root.get_node_or_null("MusicManager")
	assert(music != null, "MusicManager is an autoload")
	await process_frame
	# bus
	var bus := AudioServer.get_bus_index(&"Music")
	assert(bus > 0, "a Music bus besides Master")
	assert(AudioServer.get_bus_send(bus) == &"Master", "Music sends to Master")
	assert(ResourceLoader.exists("res://default_bus_layout.tres"), "the bus lives in the project's bus layout")
	for player in music.players:
		assert(player.bus == &"Music", "music players play on the Music bus")
		assert(player.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "decoded as it plays, not as a whole sample")
	var saved_volume: float = music.volume
	music.set_volume(Music.DEFAULT_VOLUME)
	assert(absf(db_to_linear(AudioServer.get_bus_volume_db(bus)) - 0.3) < 0.01, "default volume is 30% linear")
	assert(Music.DEFAULT_VOLUME < 0.5, "music sits under the effects")
	music.set_volume(2.0)
	assert(music.volume == 1.0, "volume is clamped")
	music.set_volume(saved_volume)
	var saved_mute: bool = music.muted
	music.set_muted(true)
	assert(AudioServer.is_bus_mute(bus), "mute silences the Music bus")
	music.set_muted(false)
	assert(not AudioServer.is_bus_mute(bus))
	music.set_muted(saved_mute)
	# tracks: imported as looping OGG Vorbis; no WAV master in the project
	for which in Music.TRACKS:
		var path: String = Music.TRACKS[which]
		var stream := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamOggVorbis
		assert(stream != null, "%s is OGG Vorbis" % path)
		assert(stream.loop, "%s is imported with loop=true" % path)
		assert(stream.get_length() > 20.0, "%s is a whole track" % path)
	for name in DirAccess.get_files_at("res://assets/music"):
		assert(not name.ends_with(".wav"), "WAV masters stay out of the project: " + name)
	# states (heard: the saved profile may have the sound off, which pauses the streams)
	music.set_muted(false)
	music.set_hidden(false)
	music.set_volume(Music.DEFAULT_VOLUME)
	assert(music.state == Music.State.SILENT or music.state == Music.State.MENU)
	music.stop_music()
	await finish_fade(music)
	assert(music.playing_count() == 0, "silent: nothing plays")
	music.play_menu()
	assert(music.state == Music.State.MENU and music.fading(), "menu fades in")
	await finish_fade(music)
	assert(music.playing_count() == 1 and playing_streams(music)[0] == music.streams[Music.State.MENU], "one player carries the menu track")
	assert(music.players[music.active].volume_linear == 1.0, "faded in fully")
	var menu_player = music.players[music.active]
	var position: float = menu_player.get_playback_position()
	music.play_menu()
	assert(not music.fading() and music.playing_count() == 1 and music.players[music.active] == menu_player, "asking for the track that plays does nothing")
	assert(menu_player.get_playback_position() >= position, "and does not restart it")
	# crossfade
	music.play_day()
	assert(music.state == Music.State.DAY and music.fading(), "day crossfades in")
	assert(music.playing_count() == 2, "during the crossfade both tracks play")
	await finish_fade(music)
	assert(music.playing_count() == 1 and playing_streams(music)[0] == music.streams[Music.State.DAY], "after it only day plays")
	var idle = music.players[1 - music.active]
	assert(not idle.playing and idle.stream == null, "the other player is stopped and lets go of its stream")
	music.play_night()
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.NIGHT]], "night plays alone")
	# quick switches: never more than two players, one live Tween, the last request wins
	var tweens := []
	for which in [Music.State.DAY, Music.State.MENU, Music.State.NIGHT, Music.State.DAY, Music.State.MENU, Music.State.DAY]:
		music.switch_to(which)
		assert(music.playing_count() <= 2, "quick switches never stack tracks")
		if music.tween != null:
			tweens.append(music.tween)
		await process_frame
	var live := 0
	for tween in tweens:
		if tween.is_valid():
			live += 1
	assert(live <= 1, "older tweens are killed, not piled up (%d live)" % live)
	await finish_fade(music)
	assert(music.state == Music.State.DAY and playing_streams(music) == [music.streams[Music.State.DAY]], "the last request wins")
	# switching back during a fade reuses the player that still has the track
	var day_player = music.players[music.active]
	music.play_night()
	music.tween.custom_step(Music.FADE_TIME * 0.5)
	assert(day_player.playing and day_player.volume_linear > 0.2 and day_player.volume_linear < 0.8, "day half faded out")
	music.play_day()
	assert(music.players[music.active] == day_player, "back to day: the same player fades back in, no reload")
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.DAY]] and day_player.volume_linear == 1.0)
	# each track is loaded once
	var day_stream = music.streams[Music.State.DAY]
	music.play_menu()
	music.play_day()
	await finish_fade(music)
	assert(music.streams[Music.State.DAY] == day_stream and music.streams.size() == 3, "tracks are loaded once and kept")
	# the end of a run fades out to silence
	music.stop_music()
	assert(music.fading())
	await finish_fade(music)
	assert(music.state == Music.State.SILENT and music.playing_count() == 0 and music.active == -1, "silent")
	for player in music.players:
		assert(player.stream == null, "silence keeps no stream on the players")
	music.stop_music()
	assert(not music.fading(), "silence asked again does nothing")
	# a track whose pack is not mounted yet starts on retry()
	music.state = Music.State.SILENT
	music.waiting = true
	music.state = Music.State.NIGHT
	music.retry()
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.NIGHT]] and not music.waiting, "retry starts the remembered track")
	music.stop_music()
	await finish_fade(music)
	# a third track while both players sound: the quieter dips out over CUT_TIME, no hard cut (no click)
	music.play_day()
	await finish_fade(music)
	music.play_night()
	music.tween.custom_step(Music.FADE_TIME * 0.4)
	var night_player: AudioStreamPlayer = null
	for player in music.players:
		if player.stream == music.streams[Music.State.NIGHT]:
			night_player = player
	var night_level: float = night_player.volume_linear
	assert(night_level > 0.2, "night half faded in")
	music.play_menu()
	assert(music.players[music.active] == night_player, "the quieter player takes the third track")
	assert(night_player.stream == music.streams[Music.State.NIGHT] and is_equal_approx(night_player.volume_linear, night_level), "it is not cut at once")
	assert(music.playing_count() == 2)
	music.tween.custom_step(Music.CUT_TIME * night_level * 0.5)
	assert(night_player.volume_linear < night_level and night_player.volume_linear > 0.0, "it dips out")
	music.tween.custom_step(Music.CUT_TIME)
	assert(night_player.stream == music.streams[Music.State.MENU], "then it starts the menu track from silence")
	assert(music.playing_count() == 2, "still two players at most")
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.MENU]] and night_player.volume_linear == 1.0)
	# nothing decodes while nobody can hear it: muted, volume 0, hidden tab / paused app
	music.set_muted(true)
	assert(music.players[music.active].stream_paused, "muted: the stream is paused, not decoded into a muted bus")
	music.set_muted(false)
	assert(not music.players[music.active].stream_paused and music.players[music.active].playing, "unmuted: it goes on")
	music.set_volume(0.0)
	assert(music.players[music.active].stream_paused, "volume 0 pauses too")
	music.set_volume(Music.DEFAULT_VOLUME)
	music.set_hidden(true)
	assert(music.players[music.active].stream_paused, "a hidden tab pauses the music (the web worklet would play on)")
	music.play_day()
	assert(music.playing_count() == 2, "a paused player still counts as in use")
	for player in music.players:
		if player.stream != null:
			assert(player.stream_paused, "a track started while hidden starts paused")
	music.set_hidden(false)
	for player in music.players:
		if player.stream != null:
			assert(not player.stream_paused, "back in view everything plays")
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.DAY]])
	music.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert(music.hidden and music.players[music.active].stream_paused, "a paused phone app pauses the music")
	music.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert(not music.hidden and not music.players[music.active].stream_paused)
	music.stop_music()
	await finish_fade(music)
	# volume and the sound switch come back after a restart (options in user://camp_z.cfg)
	var temp := "user://check_music.cfg"
	var config := ConfigFile.new()
	config.set_value("options", "sound", false)
	config.set_value("options", "music_volume", 0.55)
	config.save(temp)
	music.load_settings(temp)
	assert(music.muted and AudioServer.is_bus_mute(bus) and is_equal_approx(music.volume, 0.55), "saved mute and volume are applied")
	assert(absf(db_to_linear(AudioServer.get_bus_volume_db(bus)) - 0.55) < 0.01)
	DirAccess.remove_absolute(temp)
	music.load_settings(temp)
	assert(not music.muted and music.volume == Music.DEFAULT_VOLUME, "no file: sound on, 30%")
	var game_source := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(game_source.contains('settings.set_value("options", "music_volume", MusicManager.volume)'), "Game.save_options keeps the volume")
	# web: a longer output buffer for the streamed music (effects play as browser samples and are not delayed)
	assert(int(ProjectSettings.get_setting("audio/driver/output_latency.web")) * 44100 / 1000 > 6144, "web audio buffer rounds to 8192 frames (~170 ms): rides out long frames")
	assert(int(ProjectSettings.get_setting("audio/general/default_playback_type.web")) == 1, "effects stay browser samples (setting hint: 0 Stream, 1 Sample)")
	# the game drives it where the phase and screens change (local only, no network messages)
	var game := FileAccess.get_file_as_string("res://scripts/game.gd")
	for pair in [["func start_night", "MusicManager.play_night()"], ["func start_day", "MusicManager.play_day()"],
			["func start_game", "MusicManager.play_day()"], ["func finish", "MusicManager.stop_music()"],
			["func exit_to_menu", "MusicManager.play_menu()"]]:
		var at := game.find(pair[0])
		var next := game.find("\nfunc ", at + 1)
		assert(at >= 0 and game.substr(at, next - at).contains(pair[1]), "%s calls %s" % pair)
	var menu := FileAccess.get_file_as_string("res://scripts/start_menu.gd")
	assert(menu.contains("MusicManager.play_menu()") and menu.contains("MusicManager.retry()"), "the start menu plays the menu track and retries on packs")
	for path in ["res://scripts/net/coop_client.gd", "res://scripts/net/remote_players.gd"]:
		if FileAccess.file_exists(path):
			assert(not FileAccess.get_file_as_string(path).contains("MusicManager"), "music is not synced over the network")
	await check_game_flow(music)
	music.set_volume(saved_volume)
	music.set_muted(saved_mute)
	print("PASS: music bus, looping tracks, states, crossfade, quick switches, one load per track, no hard cuts, nothing decoded when unheard, saved settings, game hooks, run flow menu -> day -> night -> dawn -> result -> menu")
	quit()

## The real game: the run starts on day music, a night (whatever kind) on night music, dawn back to day, the end
## of a run fades to silence, leaving to the menu brings the menu track.
func check_game_flow(music) -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	assert(music.state == Music.State.MENU, "the game's own start menu plays the menu track")
	game.hero_id = "engineer"
	game.run_seed = 4242
	game.start_game()
	game.set_physics_process(false)
	assert(music.state == Music.State.DAY, "a run starts on day music")
	await finish_fade(music)
	game.start_night()
	assert(music.state == Music.State.NIGHT, "night music at nightfall")
	game.start_night()
	assert(music.state == Music.State.NIGHT and music.playing_count() <= 2)
	await finish_fade(music)
	game.nights.force(["blood"])
	game.start_day()
	assert(music.state == Music.State.DAY, "dawn brings the day music back")
	game.perk_choices.clear()
	game.paused = false
	game.start_night()
	assert(music.state == Music.State.NIGHT, "every night kind plays the same night track")
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.NIGHT]])
	game.finish()
	assert(music.state == Music.State.SILENT and music.fading(), "the end of a run fades out")
	await finish_fade(music)
	assert(music.playing_count() == 0)
	game.request_start()
	assert(music.state == Music.State.DAY, "a new run from the result screen")
	game.exit_to_menu()
	assert(music.state == Music.State.MENU, "back in the menu the menu track plays")
	await finish_fade(music)
	assert(playing_streams(music) == [music.streams[Music.State.MENU]])
	game.queue_free()
	await process_frame
