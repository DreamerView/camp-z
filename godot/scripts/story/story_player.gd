## Plays one hero intro story (scripts/story/story_library.gd, ADR-0022) as a motion comic: full-screen stills in a
## 16:9 stage (letterboxed, never stretched) with a slow Ken Burns move, crossfades or fades through black,
## subtitles one phrase at a time, the hero's voice lines, a few existing sound effects and the story music through
## MusicManager. Everything comes from story.json; nothing of a story is written here.
##
## Light on purpose (Web First): two TextureRects and a few Labels, no shaders, no particles, no 3D (the start menu
## switches the 3D viewport off while a story covers it). The next frame's picture and voice load a moment into
## the current frame, while the picture only drifts; a picture is released as soon as the next one has faded in,
## so at most three frame textures exist at a time. The clock runs on real time, stops while paused, while the tab
## is hidden (MusicManager.hidden) and while the screen is held upright; a step never exceeds 0.1 s.
##
## Controls: "Пропустить" (top right, Esc, Enter), "Пауза" (Space, P). Until story.pck is mounted the player shows
## a quiet loading line and the skip button only.
class_name StoryPlayer
extends CanvasLayer

signal finished(skipped: bool)

const Story = preload("res://scripts/story/story_library.gd")
const Style = preload("res://scripts/interface_style.gd")
const Rules = preload("res://scripts/rules.gd")
const ASPECT := 16.0 / 9.0
const PRELOAD_AT := 1.6        # seconds into a frame: the next frame's picture and voice load
const END_FADE := 0.6          # fade to black on skip
const SUBTITLE_FADE := 0.3
const MUSIC_RAMP := 2.0        # seconds for a frame's music level change
const MAX_STEP := 0.1

var story := {}
var plan := {}
var folder := ""
var t := 0.0
var started := false           # the files are there and the clock runs
var waited := 0.0              # seconds spent before the files arrived (the story pack never came: skip instead of waiting forever)
var paused := false
var ending := -1.0             # >= 0: fading out (skip or the end), seconds gone
var skipped := false
var ready_check := Callable()  # true once the story's files are mounted (story.pck)
var sound := true              # the "Звук" switch: voice and effects
var textures := {}             # frame index -> Texture2D or null (picture missing)
var voices := {}               # path -> AudioStream
var effects := {}              # id -> AudioStream
var current := -1              # frame on screen
var loaded_ahead := -1         # last frame whose files are loaded
var fired_lines := {}          # "frame:line" -> true
var fired_sounds := {}
var line_on := Vector2(-1, -1) # (frame, line) of the subtitle on screen

var back := ColorRect.new()
var stage := Control.new()
var under := TextureRect.new()
var over := TextureRect.new()
var curtain := ColorRect.new()
var subtitle_box := PanelContainer.new()
var subtitle := Label.new()
var title := Label.new()
var kicker := Label.new()      # credits: optional lines before the title ("kicker"), one after another
var tagline := Label.new()
var status := Label.new()
var hero_caption := Label.new()        # the hero's class over the subtitle (M11)
var shade_rect := TextureRect.new()
var chapter_caption := Label.new()     # "ГЛАВА 2 ИЗ 5" under the dots (M11)
var chapter_dots := HBoxContainer.new()
var dots: Array[PanelContainer] = []
var chapter_shown := -1
var sound_button := Button.new()
var controls := HBoxContainer.new()
var pause_button := Button.new()
var skip_button := Button.new()
var voice := AudioStreamPlayer.new()
var effect := AudioStreamPlayer.new()

## story: Story.load_story(hero). check: returns true once the story's files are there.
func setup(data: Dictionary, check := Callable(), sound_on := true) -> void:
	story = data
	folder = str(data.get("folder", ""))
	plan = Story.schedule(data)
	ready_check = check
	sound = sound_on

func _ready() -> void:
	layer = 60                                   # over the menu, the HUD and the loading screen (50)
	process_mode = Node.PROCESS_MODE_ALWAYS
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(back)
	stage.clip_contents = true
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	for picture in [under, over]:
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_SCALE
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		picture.visible = false
		stage.add_child(picture)
	title.text = str(story.get("credits", {}).get("title", "CAMP-Z"))
	tagline.text = str(story.get("credits", {}).get("text", ""))
	kicker.text = str(story.get("credits", {}).get("kicker", ""))
	for caption: Label in [kicker, title, tagline, status]:
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		caption.modulate.a = 0.0
		add_child(caption)
	title.add_theme_font_override("font", Style.display(700, 2))
	title.add_theme_color_override("font_color", Color(str(story.get("credits", {}).get("title_color", "#F3EEE2"))))
	kicker.add_theme_font_override("font", Style.display(600, 2))
	kicker.add_theme_color_override("font_color", Style.ORANGE)
	tagline.add_theme_font_override("font", Style.body())
	tagline.add_theme_color_override("font_color", Style.SOFT)
	status.add_theme_font_override("font", Style.display(500))
	status.add_theme_color_override("font_color", Style.SOFT)
	# the bottom shade the subtitles sit on (M11), no box behind the text itself
	var shade := shade_rect
	shade.texture = Style.shade_texture("bottom")
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -240
	hero_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hero_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hero_caption.add_theme_font_override("font", Style.display(600, 1))
	hero_caption.add_theme_font_size_override("font_size", 16)
	hero_caption.add_theme_color_override("font_color", Style.ORANGE)
	hero_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_caption.modulate.a = 0.0
	add_child(hero_caption)
	var hero_parts := folder.split("/")
	var hero_id := hero_parts[hero_parts.size() - 2] if hero_parts.size() >= 2 else ""
	if Rules.heroes().has(hero_id):
		hero_caption.text = str(Rules.heroes()[Rules.hero_class(hero_id)].title).to_upper()
	chapter_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chapter_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chapter_caption.add_theme_font_override("font", Style.display(500))
	chapter_caption.add_theme_font_size_override("font_size", 15)
	Style.outlined(chapter_caption, 6)
	chapter_caption.add_theme_color_override("font_color", Style.SOFT)
	chapter_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chapter_caption)
	chapter_dots.alignment = BoxContainer.ALIGNMENT_CENTER
	chapter_dots.add_theme_constant_override("separation", 6)
	chapter_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chapter_dots)
	for i in plan.frames.size():
		var dot := PanelContainer.new()
		dot.custom_minimum_size = Vector2(26, 4)
		dot.add_theme_stylebox_override("panel", Style.flat(Color(Style.LIGHT, 0.35), 0, 0, 2))
		chapter_dots.add_child(dot)
		dots.append(dot)
	var box := Style.flat(Color.TRANSPARENT, 14, 7)
	subtitle_box.add_theme_stylebox_override("panel", box)
	subtitle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_box.modulate.a = 0.0
	add_child(subtitle_box)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.max_lines_visible = 3
	subtitle.add_theme_font_override("font", Style.body(500))
	subtitle.add_theme_color_override("font_color", Color.WHITE)
	Style.outlined(subtitle, 6)
	subtitle_box.add_child(subtitle)
	curtain.color = Color.BLACK
	curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.modulate.a = 0.0
	add_child(curtain)
	controls.add_theme_constant_override("separation", 12)
	add_child(controls)
	pause_button.focus_mode = Control.FOCUS_NONE
	Style.icon_button(pause_button, "pause", 46, 20)
	darken(pause_button)
	controls.add_child(pause_button)
	pause_button.name = "Pause"
	pause_button.tooltip_text = "Пауза (пробел)"
	pause_button.pressed.connect(toggle_pause)
	pause_button.visible = false
	skip_button.focus_mode = Control.FOCUS_NONE
	skip_button.text = "Пропустить"
	Style.button(skip_button, "next")
	skip_button.custom_minimum_size = Vector2(154, 46)
	darken(skip_button)
	controls.add_child(skip_button)
	skip_button.name = "Skip"
	skip_button.pressed.connect(skip)
	sound_button.focus_mode = Control.FOCUS_NONE
	Style.icon_button(sound_button, "sound" if sound else "mute", 46, 20)
	sound_button.tooltip_text = "Звук"
	sound_button.pressed.connect(func():
		sound = not sound
		(sound_button.get_node("Glyph") as TextureRect).texture = Style.Icons.texture("sound" if sound else "mute")
		if not sound:
			voice.stop()
			effect.stop())
	darken(sound_button)
	add_child(sound_button)
	voice.name = "Voice"
	effect.name = "Effect"
	add_child(voice)
	add_child(effect)
	status.text = "Загрузка истории…"
	layout()

## The buttons lie on the pictures: a dark plate under them whatever the picture is.
func darken(widget: Button) -> void:
	(widget.get_theme_stylebox("normal") as StyleBoxFlat).bg_color = Color(Style.BG, 0.62)
	(widget.get_theme_stylebox("hover") as StyleBoxFlat).bg_color = Color("#3a4146e0")

func files_ready() -> bool:
	return not ready_check.is_valid() or bool(ready_check.call())

## The clock may run: not paused, the page in view, the screen not held upright, not fading out.
func running() -> bool:
	var size := get_viewport().get_visible_rect().size
	return started and not paused and ending < 0.0 and not MusicManager.hidden and size.x >= size.y

func _process(delta: float) -> void:
	layout()
	var step := minf(delta, MAX_STEP)
	if ending >= 0.0:
		ending += step
		curtain.modulate.a = maxf(curtain.modulate.a, clampf(ending / END_FADE, 0.0, 1.0))
		if ending >= END_FADE:
			finish()
		return
	if not started:
		status.modulate.a = minf(status.modulate.a + step, 0.8)
		if files_ready():
			begin()
		else:
			waited += step
			if waited >= 25.0:
				skip()        # the story pack never arrived: a black "loading" screen must not trap the player
		return
	var hold := MusicManager.hidden or paused
	if voice.stream_paused != hold:
		voice.stream_paused = hold
	if not running():
		return
	var before := t
	t += step
	fire(before, t)
	draw()
	if t >= float(plan.total):
		ending = END_FADE           # already black after the credits: hand over at once
		finish()

func begin() -> void:
	started = true
	status.modulate.a = 0.0
	pause_button.visible = true
	MusicManager.play_story()
	load_frame(0)
	load_frame(1)
	draw()

# ---------------------------------------------------------------- timeline

func frame_at(time: float) -> int:
	var frames: Array = plan.frames
	for i in range(frames.size() - 1, -1, -1):
		if time >= float(frames[i].start):
			return i
	return 0

## Events whose time falls in (from, to]: a frame starting (music level, files of the next one), a phrase's voice,
## a sound effect.
func fire(from: float, to: float) -> void:
	var frames: Array = plan.frames
	var index := frame_at(to)
	if index != current and to < float(plan.credits_start):
		current = index
		var spec: Dictionary = frames[index].spec
		if spec.has("music"):
			MusicManager.set_level(float(spec.music), float(spec.get("music_time", MUSIC_RAMP)))
		release_before(index - 1)
	if current >= 0 and to - float(frames[current].start) >= PRELOAD_AT:
		load_frame(current + 1)
	if from < float(plan.credits_start) and to >= float(plan.credits_start):
		var credits: Dictionary = story.get("credits", {})
		MusicManager.set_level(float(credits.get("music", 0.2)), float(plan.total) - float(plan.credits_start))
		release_before(frames.size())
	for i in range(maxi(index - 1, 0), mini(index + 2, frames.size())):
		var frame: Dictionary = frames[i]
		for j in frame.lines.size():
			var line: Dictionary = frame.lines[j]
			var key := "%d:%d" % [i, j]
			if float(line.start) <= to and not fired_lines.has(key):
				fired_lines[key] = true
				if float(line.end) > to:
					speak(str(line.voice))
		for j in frame.sounds.size():
			var sound_event: Dictionary = frame.sounds[j]
			var key := "%d:%d" % [i, j]
			if float(sound_event.at) <= to and not fired_sounds.has(key):
				fired_sounds[key] = true
				if float(sound_event.at) > from - 0.25:
					play_effect(str(sound_event.id), float(sound_event.volume_db))

## Picture and voice of frame i, loaded once (the decode is the cost: done while the current picture only drifts).
func load_frame(i: int) -> void:
	var frames: Array = plan.frames
	if i < 0 or i >= frames.size() or i <= loaded_ahead:
		return
	loaded_ahead = i
	var spec: Dictionary = frames[i].spec
	textures[i] = read_picture(folder + "/" + str(spec.get("image", "")))
	for line in frames[i].lines:
		var path := str(line.voice)
		if path != "" and not voices.has(path):
			var full := path if path.begins_with("res://") else folder + "/" + path
			voices[path] = load(full) if ResourceLoader.exists(full) else null

static func read_picture(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	var image := Image.new()
	var error := image.load_webp_from_buffer(bytes) if path.get_extension().to_lower() == "webp" else image.load_png_from_buffer(bytes)
	if error != OK or image.is_empty():
		return null
	return ImageTexture.create_from_image(image)

## Pictures before frame i are not drawn any more: let them go (and their voice lines).
func release_before(i: int) -> void:
	for key in textures.keys():
		if int(key) < i:
			textures.erase(key)

func speak(path: String) -> void:
	if not sound or path == "" or voices.get(path) == null:
		return
	voice.stream = voices[path]
	voice.play()

func play_effect(id: String, volume_db: float) -> void:
	if not sound or id == "":
		return
	if not effects.has(id):
		var path := "res://assets/audio/%s.wav" % id
		effects[id] = load(path) if ResourceLoader.exists(path) else null    # a missing sound never stops the story
	if effects[id] == null:
		return
	effect.stream = effects[id]
	effect.volume_db = volume_db
	effect.play()

# ---------------------------------------------------------------- drawing

func layout() -> void:
	var size := get_viewport().get_visible_rect().size
	var stage_size := Vector2(size.x, size.x / ASPECT) if size.x / maxf(size.y, 1.0) < ASPECT else Vector2(size.y * ASPECT, size.y)
	stage.position = ((size - stage_size) * 0.5).round()
	stage.size = stage_size.round()
	var text_size := int(clampf(size.y * 0.029, 15.0, 26.0))
	subtitle.add_theme_font_size_override("font_size", text_size)
	var width := minf(size.x * 0.82, text_size * 34.0)
	subtitle_box.custom_minimum_size.x = 0.0
	subtitle.custom_minimum_size.x = 0.0
	subtitle_box.size = Vector2.ZERO
	subtitle.custom_minimum_size.x = minf(width, subtitle.get_theme_font("font").get_string_size(subtitle.text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x + 4.0)
	subtitle_box.reset_size()
	var box_size := subtitle_box.get_combined_minimum_size()
	subtitle_box.size = box_size
	subtitle_box.position = Vector2((size.x - box_size.x) * 0.5, minf(stage.position.y + stage.size.y, size.y) - box_size.y - size.y * 0.07)
	title.add_theme_font_size_override("font_size", int(clampf(size.y * 0.12, 40.0, 110.0)))
	tagline.add_theme_font_size_override("font_size", int(clampf(size.y * 0.032, 15.0, 30.0)))
	kicker.add_theme_font_size_override("font_size", int(clampf(size.y * 0.03, 14.0, 28.0)))
	status.add_theme_font_size_override("font_size", int(clampf(size.y * 0.028, 14.0, 24.0)))
	var middle := size.y * 0.5
	title.position = Vector2(0, middle - size.y * 0.16)
	title.size = Vector2(size.x, size.y * 0.16)
	tagline.position = Vector2(size.x * 0.1, middle + size.y * 0.02)
	tagline.size = Vector2(size.x * 0.8, size.y * 0.12)
	status.position = Vector2(0, middle - 20.0)
	status.size = Vector2(size.x, 40.0)
	kicker.position = Vector2(0, middle - size.y * 0.31)
	kicker.size = Vector2(size.x, size.y * 0.14)
	# M11 chrome, scaled from the 1280x720 board: chapter dots and caption top-centre,
	# the skip chip top-right, the sound chip bottom-left, the class caption over the subtitles.
	var s := size.y / 720.0
	shade_rect.offset_top = -240.0 * s
	chapter_dots.set_anchors_preset(Control.PRESET_CENTER_TOP)
	chapter_dots.offset_left = -200.0 * s
	chapter_dots.offset_right = 200.0 * s
	chapter_dots.offset_top = 34.0 * s
	chapter_dots.offset_bottom = 43.0 * s
	chapter_caption.set_anchors_preset(Control.PRESET_CENTER_TOP)
	chapter_caption.offset_left = -150.0 * s
	chapter_caption.offset_right = 150.0 * s
	chapter_caption.offset_top = 52.0 * s
	chapter_caption.offset_bottom = 67.0 * s
	controls.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	controls.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	controls.offset_left = -20.0
	controls.offset_right = -20.0
	controls.offset_top = 18.0
	sound_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	sound_button.offset_left = 20.0
	sound_button.offset_right = 66.0
	sound_button.offset_top = -64.0
	sound_button.offset_bottom = -18.0
	hero_caption.position = Vector2(0, subtitle_box.position.y - 34.0 * s)
	hero_caption.size = Vector2(size.x, 22.0)

func draw() -> void:
	var frames: Array = plan.frames
	var credits_start := float(plan.credits_start)
	if t >= credits_start:
		under.visible = false
		over.visible = false
		subtitle_box.modulate.a = 0.0
		hero_caption.modulate.a = 0.0
		chapter_caption.modulate.a = 0.0
		chapter_dots.modulate.a = 0.0
		var c := t - credits_start
		var length := float(plan.total) - credits_start
		var out := clampf((length - c) / 1.2, 0.0, 1.0)
		var lead := 1.0 if kicker.text != "" else 0.0     # the kicker first, then the title and the line
		kicker.modulate.a = clampf(c / 1.0, 0.0, 1.0) * out if lead > 0.0 else 0.0
		title.modulate.a = clampf((c - lead) / 1.2, 0.0, 1.0) * out
		tagline.modulate.a = clampf((c - lead - 1.6) / 1.2, 0.0, 1.0) * out
		return
	var i := frame_at(t)
	var frame: Dictionary = frames[i]
	var into := t - float(frame.start)
	var alpha := clampf(into / float(frame.spec.get("fade", Story.FADE)), 0.0, 1.0) if into < Story.FADE * 2.0 else 1.0
	var previous_black := i == 0 or bool(frames[i - 1].spec.get("fade_out", false))
	show_frame(over, i, alpha * frame_out(i))
	if alpha < 1.0 and not previous_black:
		show_frame(under, i - 1, 1.0)
		stage.move_child(under, 0)
	else:
		under.visible = false
	draw_subtitle(frame)
	hero_caption.modulate.a = subtitle_box.modulate.a if hero_caption.text != "" else 0.0
	_update_chapter(i)

func _update_chapter(index: int) -> void:
	if index == chapter_shown:
		return
	chapter_shown = index
	chapter_caption.modulate.a = 1.0
	chapter_dots.modulate.a = 1.0
	chapter_caption.text = "Глава %d из %d" % [index + 1, dots.size()]
	for j in dots.size():
		var filled := j <= index
		dots[j].add_theme_stylebox_override("panel", Style.flat(Style.ORANGE if filled else Color(Style.LIGHT, 0.35), 0, 0, 2))

## A frame that ends in black ("fade_out", and the last one) dims over its last seconds.
func frame_out(i: int) -> float:
	var frame: Dictionary = plan.frames[i]
	var last: bool = i == plan.frames.size() - 1
	if not last and not bool(frame.spec.get("fade_out", false)):
		return 1.0
	var left := float(frame.start) + float(frame.length) - t
	return clampf(left / Story.FADE_OUT, 0.0, 1.0)

## Ken Burns: the picture covers the stage at zoom >= 1 and drifts by "pan" (the point looked at, -1..1: left/top to
## right/bottom of the spare margin), so its edges never show; "shake" adds a short jolt.
func show_frame(picture: TextureRect, i: int, alpha: float) -> void:
	var texture: Texture2D = textures.get(i)
	if texture == null or alpha <= 0.0:
		picture.visible = false
		return
	var frame: Dictionary = plan.frames[i]
	var spec: Dictionary = frame.spec
	var u := clampf((t - float(frame.start)) / (float(frame.length) + Story.FADE), 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u) * 0.6 + u * 0.4                # gentle ease, never standing still
	var zoom: Array = spec.get("zoom", [1.04, 1.12])
	var pan: Array = spec.get("pan", [[0, 0], [0, 0]])
	var scale := maxf(lerpf(float(zoom[0]), float(zoom[1]), u), 1.0)
	var from := Vector2(float(pan[0][0]), float(pan[0][1]))
	var to := Vector2(float(pan[1][0]), float(pan[1][1]))
	var drift := from.lerp(to, u).clamp(Vector2(-1, -1), Vector2(1, 1))
	var size := stage.size * scale
	var spare := (size - stage.size) * 0.5
	var offset := -spare - drift * spare             # pan -1: the left / top of the picture
	var shake: Dictionary = spec.get("shake", {})
	if not shake.is_empty():
		var since := t - float(frame.start) - float(shake.get("at", 0.0))
		var span := float(shake.get("time", 0.4))
		if since >= 0.0 and since < span:
			var strength := float(shake.get("strength", 6.0)) * (1.0 - since / span) * stage.size.y / 720.0
			offset += Vector2(sin(since * 71.0), cos(since * 53.0)) * strength
	picture.texture = texture
	picture.size = size
	picture.position = offset
	picture.modulate.a = alpha
	picture.visible = true

func draw_subtitle(frame: Dictionary) -> void:
	var shown := -1
	for j in frame.lines.size():
		var line: Dictionary = frame.lines[j]
		if t >= float(line.start) and t < float(line.end):
			shown = j
	if shown < 0:
		subtitle_box.modulate.a = maxf(subtitle_box.modulate.a - get_process_delta_time() / SUBTITLE_FADE, 0.0)
		return
	var line: Dictionary = frame.lines[shown]
	subtitle.text = str(line.text)
	var edge := minf(t - float(line.start), float(line.end) - t)
	subtitle_box.modulate.a = clampf(edge / SUBTITLE_FADE, 0.0, 1.0)

# ---------------------------------------------------------------- controls

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
		skip()
	elif event.keycode in [KEY_SPACE, KEY_P] and started:
		toggle_pause()
	else:
		return
	get_viewport().set_input_as_handled()

func toggle_pause() -> void:
	paused = not paused
	pause_button.tooltip_text = "Дальше (пробел)" if paused else "Пауза (пробел)"
	status.text = "Пауза"
	status.modulate.a = 0.8 if paused else 0.0

func skip() -> void:
	if ending >= 0.0:
		return
	skipped = true
	ending = 0.0
	voice.stop()

func finish() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	voice.stop()
	effect.stop()
	textures.clear()
	voices.clear()
	finished.emit(skipped)
	queue_free()
