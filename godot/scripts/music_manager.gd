## Background music (autoload `MusicManager`): menu.ogg in the start menu, the co-op lobby and the hero page,
## day.ogg all day, night.ogg all night, silence on the result screen. Local only: nothing is sent to a co-op
## room, every player hears their own phase.
##
## Two players crossfade over FADE_TIME with one Tween; no _process and no polling. In the steady state one player
## plays and the other is stopped with no stream. A new request during a fade kills the running Tween and starts
## one new one from the volumes the players have reached, so quick switches never stack tracks or tweens; a request
## for the state that is already on does nothing. When a third track comes while both players still sound, the
## quieter one dips out over CUT_TIME first (no click) and takes the new track. Each track is loaded once (OGG
## Vorbis decodes as it plays) and played with the stream playback type, so the web build does not decode a whole
## track into a browser sample.
##
## Nothing decodes while the music cannot be heard: muted, volume 0, a hidden browser tab or a paused phone app
## pause the streams (`suspended()`). On the web the audio of the single-threaded build is driven by the audio
## worklet, not by frames, so without this the music would play on in a minimised tab.
##
## On the web, the .ogg files live in the later packs (tools/build_web.py): a track whose file is not mounted yet
## is remembered and starts on retry() (StartMenu.on_pack_mounted). The browser keeps audio suspended until the
## first click or key; the engine resumes it on that input and the track starts from its beginning.
##
## STORY is the hero intro (scripts/story/story_player.gd, ADR-0022): story.ogg loops under the motion comic, and
## the story lowers or raises it per scene with set_level (a second factor on the Music bus, its own Tween, so the
## player's volume and the crossfade stay as they are). Leaving STORY brings the level back to 1 over FADE_TIME.
extends Node

enum State { SILENT, MENU, DAY, NIGHT, STORY }

const BUS := &"Music"
const FADE_TIME := 3.0
const CUT_TIME := 0.25            # a quieter player's dip before it takes a third track
const DEFAULT_VOLUME := 0.3
const SAVE_PATH := "user://camp_z.cfg"
const TRACKS := {
	State.MENU: "res://assets/music/menu.ogg",
	State.DAY: "res://assets/music/day.ogg",
	State.NIGHT: "res://assets/music/night.ogg",
	State.STORY: "res://assets/music/story.ogg",
}

var radio := preload("res://scripts/audio/camp_radio.gd").new()
var state: State = State.SILENT
var volume := DEFAULT_VOLUME
var level := 1.0                  # the story's scene level, multiplies `volume` on the bus
var level_tween: Tween
var muted := false
var hidden := false               # the page or the app is not in view
var players: Array[AudioStreamPlayer] = []
var streams := {}                 # State -> AudioStream, loaded once
var tween: Tween
var active := -1                  # the player that carries `state`, -1 when silent
var waiting := false              # `state` asked for a track whose file is not there yet
var visibility_callback: JavaScriptObject   # kept alive: the page calls it on visibilitychange

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_bus_index(BUS) < 0:          # default_bus_layout.tres has it; a stripped project may not
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, BUS)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, &"Master")
	for i in 2:
		var player := AudioStreamPlayer.new()
		player.name = "Music%d" % i
		player.bus = BUS
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		player.volume_linear = 0.0
		add_child(player)
		players.append(player)
	add_child(radio)
	radio.changed.connect(sync_phase_suspension)
	load_settings(SAVE_PATH)
	if OS.has_feature("web"):
		visibility_callback = JavaScriptBridge.create_callback(on_visibility)
		JavaScriptBridge.get_interface("document").addEventListener("visibilitychange", visibility_callback)

## The saved volume (options/music_volume, written by Game.save_options) and the "Звук" switch (options/sound).
func load_settings(path: String) -> void:
	var settings := ConfigFile.new()
	settings.load(path)
	set_volume(float(settings.get_value("options", "music_volume", DEFAULT_VOLUME)))
	set_muted(not bool(settings.get_value("options", "sound", true)))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		set_hidden(true)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		set_hidden(false)

func on_visibility(_args: Array) -> void:
	set_hidden(bool(JavaScriptBridge.eval("document.hidden", true)))

func play_menu() -> void:
	switch_to(State.MENU)

func play_day() -> void:
	switch_to(State.DAY)

func play_night() -> void:
	switch_to(State.NIGHT)

func play_story() -> void:
	switch_to(State.STORY)

## The story's scene level, 0..1, reached over `time` seconds (real time). Only meant for STORY.
func set_level(value: float, time := FADE_TIME) -> void:
	if level_tween != null:
		level_tween.kill()
		level_tween = null
	value = clampf(value, 0.0, 1.0)
	if time <= 0.0 or is_equal_approx(value, level):
		apply_level(value)
		return
	level_tween = create_tween().set_ignore_time_scale(true)
	level_tween.tween_method(apply_level, level, value, time)

func apply_level(value: float) -> void:
	level = value
	set_volume(volume)

func stop_music() -> void:
	switch_to(State.SILENT)

## Linear 0..1 on the Music bus.
func set_volume(value: float) -> void:
	volume = clampf(value, 0.0, 1.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BUS), linear_to_db(maxf(volume * level, 0.0001)))
	apply_suspension()

func set_muted(value: bool) -> void:
	muted = value
	AudioServer.set_bus_mute(AudioServer.get_bus_index(BUS), muted)
	apply_suspension()

func set_hidden(value: bool) -> void:
	hidden = value
	apply_suspension()

## Nobody can hear the music: its streams stay where they are and decode nothing.
func suspended() -> bool:
	return muted or hidden or volume <= 0.0

func apply_suspension() -> void:
	radio.set_suspended(suspended())
	sync_phase_suspension()

func sync_phase_suspension() -> void:
	var pause := suspended() or radio.on_air
	for player in players:
		if player.stream_paused != pause:
			player.stream_paused = pause

## A pack came in: the track asked for before its file was there can start now.
func retry() -> void:
	if waiting:
		waiting = false
		fade_to(state)

func switch_to(next: State) -> void:
	if next == state:
		return
	state = next
	radio.set_allowed(next in [State.DAY, State.NIGHT])
	waiting = false
	if next != State.STORY and (level < 1.0 or level_tween != null):
		set_level(1.0, FADE_TIME)
	fade_to(next)

func fade_to(next: State) -> void:
	if tween != null:
		tween.kill()
		tween = null
	var stream := track(next)
	if next != State.SILENT and stream == null:
		waiting = true
	active = -1
	var cut_delay := 0.0
	if stream != null:
		for i in players.size():
			if players[i].stream == stream:
				active = i              # switched back during a fade: that player fades back in
		if active < 0:
			active = free_player()
			var player := players[active]
			if in_use(player) and player.volume_linear > 0.01:
				cut_delay = CUT_TIME * player.volume_linear     # both sound: the quieter dips out first
			else:
				start(player, stream)
	var fading := false
	for i in players.size():
		var player := players[i]
		var target := 1.0 if i == active else 0.0
		if i == active and cut_delay > 0.0:
			ensure_tween()
			tween.tween_property(player, "volume_linear", 0.0, cut_delay)
			tween.tween_callback(start.bind(player, stream)).set_delay(cut_delay)
			tween.tween_property(player, "volume_linear", 1.0, FADE_TIME).from(0.0).set_delay(cut_delay)
			fading = true
			continue
		if not in_use(player) or is_equal_approx(player.volume_linear, target):
			continue
		ensure_tween()
		tween.tween_property(player, "volume_linear", target, FADE_TIME * absf(target - player.volume_linear))
		fading = true
	if fading:
		tween.chain().tween_callback(settle)
	else:
		settle()

func ensure_tween() -> void:
	if tween == null:
		tween = create_tween().set_parallel(true).set_ignore_time_scale(true)

func start(player: AudioStreamPlayer, stream: AudioStream) -> void:
	player.stop()
	player.stream = stream
	player.volume_linear = 0.0
	player.play()
	player.stream_paused = suspended() or radio.on_air

## The fade is over: only `active` keeps playing, the other player lets go of its stream.
func settle() -> void:
	tween = null
	for i in players.size():
		if i != active:
			players[i].stop()
			players[i].stream = null

## A stopped player, else the quieter one (it dips out; the louder keeps fading out).
func free_player() -> int:
	for i in players.size():
		if not in_use(players[i]):
			return i
	return 0 if players[0].volume_linear <= players[1].volume_linear else 1

func track(which: State) -> AudioStream:
	if which == State.SILENT:
		return null
	if streams.has(which):
		return streams[which]
	var path: String = TRACKS[which]
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream is AudioStreamOggVorbis:
		stream.loop = true
	streams[which] = stream
	return stream

func playing_count() -> int:
	var count := 0
	for player in players:
		if in_use(player):
			count += 1
	return count

## A player is in use while it holds a stream (playing, or paused while the music cannot be heard); settle()
## takes the stream away when it stops. `playing` alone is false for a paused stream.
func in_use(player: AudioStreamPlayer) -> bool:
	return player.stream != null

func fading() -> bool:
	return tween != null and tween.is_valid()
