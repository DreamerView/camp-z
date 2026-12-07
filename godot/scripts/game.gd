extends Node3D

signal returned_to_menu

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Hud = preload("res://scripts/hud.gd")
const ActorPose = preload("res://scripts/actor_pose.gd")
const Squad = preload("res://scripts/squad.gd")
const HeroAbility = preload("res://scripts/hero_ability.gd")
const PLAYER_RADIUS := 0.425
const STEP_HEIGHT := 0.26
const BASE_REACH := 3.8
const STRIKE_DURATION := 0.58
const STRIKE_IMPACT := 0.27
const ARMOR_CAP := 100.0
const NO_HIT := 2.0
const SAVE_PATH := "user://camp_z.cfg"
# Shared clips for every Mixamo character (tools/build_animations.py). Without it heroes use ActorPose.
const ANIMATION_LIBRARY := "res://assets/animations/mixamo_library.res"
const ZOMBIE_LIBRARY := "res://assets/animations/zombie_library.res"
const RIFLE_LIBRARY := "res://assets/animations/rifle_library.res"
const ASSAULT_LIBRARY := "res://assets/animations/assault_library.res"
const TANK_LIBRARY := "res://assets/animations/tank_library.res"
const DOG_LIBRARY := "res://assets/animations/dog_library.res"
## Rules.ENEMIES "animation" -> [clip library, AnimationProfile name].
const HUNTER_LIBRARY := "res://assets/animations/hunter_library.res"
## Every zombie dog has its own library: the Labrador rig is fitted to each model, so its position keys are in
## that dog's scale (tools/import_quadruped.py).
const ENEMY_ANIMATIONS := {"tank": [TANK_LIBRARY, "tank"], "zombie": [ZOMBIE_LIBRARY, "zombie"], "dog": [DOG_LIBRARY, "dog"],
	"crawler": [ZOMBIE_LIBRARY, "crawler"], "crawler_fast": [ZOMBIE_LIBRARY, "crawler_fast"],
	"dog_1": ["res://assets/animations/zombie_dog_1_library.res", "dog"],
	"dog_2": ["res://assets/animations/zombie_dog_2_library.res", "dog"],
	"dog_3": ["res://assets/animations/zombie_dog_3_library.res", "dog"],
	"hunter": [HUNTER_LIBRARY, "hunter"]}
## Hunter pin: the stretch of "zombie biting" where it gnaws at something on the ground (probe-hunter-clips.gd),
## and the stretch after it where it gets up.
const MAUL_FROM := 0.9
const MAUL_RISE := 4.8
## Longest roar a boss stands still for when it arrives (the clip is slowed down or cut to this).
const BOSS_ROAR := 2.2
## Rules.WEAPONS[...].animation -> [library, AnimationProfile name]: the clip pack the hero plays with that weapon.
const ANIMATION_SETS := {
	"pistol": [ANIMATION_LIBRARY, "shooter"],
	"rifle": [RIFLE_LIBRARY, "rifle"],
	"assault": [ASSAULT_LIBRARY, "assault"],
}
const CORPSE_TIME := 2.6
const ENEMY_MOVE_SCALE := 1.12
const BUILD_REACH := 7.0
## The turret model's barrel axis (tools/import_prop.py, 1.3 m tall minigun): shots leave at this height.
const TURRET_HEIGHT := 1.0
## The camp can be broken (0 HP: the zombies leave it alone) but never ends the run: only the hero's death
## does. At the fire the hero mends it for gold: up to CAMP_REPAIR_HP (+ per camp level) a press, one gold
## per CAMP_REPAIR_PER_GOLD HP.
const CAMP_REPAIR_HP := 60.0
const CAMP_REPAIR_LEVEL_HP := 20.0
const CAMP_REPAIR_PER_GOLD := 20.0
const GATE_POSTS := [Rect2(-0.66, -0.17, 0.19, 0.34), Rect2(0.47, -0.17, 0.19, 0.34)]
const GATE_HEIGHT := 1.62
const GATE_HEADER := Rect2(-0.66, -0.17, 1.32, 0.34)

class Building:
	var kind: String
	var at: Vector2
	var node: Node3D
	var model: Node3D
	var level := 1
	var hp: float
	var max_hp: float
	var enemy_damage := 0.0
	var cooldown := 0.0
	var shake := 0.0

class Enemy:
	var detection_id := 0
	## Setting the kind also keeps its moves and hunting reach at hand: looked up in Rules for every enemy every
	## tick, they cost more than the moving itself.
	var kind: String:
		set(value):
			kind = value
			var spec: Dictionary = Rules.ENEMIES.get(value, {})
			moves = spec.get("moves", {})
			hunts = float(spec.get("hunts", 0.0))
	var moves: Dictionary = {}
	var hunts := 0.0
	var at: Vector2
	var node: Node3D
	var pose: ActorPose
	var anim: CrowdAnimator
	var bar: StatusBar
	var hp: float
	var max_hp: float
	var armor := 0.0
	var max_armor := 0.0
	var radius: float
	var damage: float
	var speed: float
	var attack := 0.0
	var strike_time := -1.0
	var strike_kind := ""
	var strike_building: Building
	var strike_fighter
	var strike_duration := STRIKE_DURATION
	var strike_impact := STRIKE_IMPACT
	var strike_move := "strike"
	var jump_from := Vector2.ZERO
	var jump_to := Vector2.ZERO
	var jump_cooldown := 0.0
	var windup := false                 # screamed: the next jump check pounces
	var pinning := false                # holding the hero down (see start_pin)
	var height := 1.73
	var floor_height := 0.0
	var hold := 0.0
	var step := 0.0
	var golden := false                 # golden night's glowing zombie: tougher, pays much more
	var flank := 0.0                    # -1..1: how far round the hero it swings to come at him from the side
	var stuck := 0.0                    # seconds it has barely moved while walking (an obstacle in the way)
	var detour := Vector2.ZERO          # sideways push while it walks round what blocks it
	var detour_time := 0.0
	var detour_path := PackedVector2Array()
	var detour_goal := Vector2.ZERO
	var detour_index := 0
	var detour_distance := INF

class Corpse:
	var node: Node3D
	var anim: CrowdAnimator
	var life := CORPSE_TIME

class Projectile:
	var at: Vector3
	var velocity: Vector3
	var life: float
	var damage: float
	var node: MeshInstance3D
	var source: Building
	var by_player := false
	var travelled := 0.0          # metres flown: the streak never reaches back past the muzzle
	var pierce := 0               # zombies it still goes through after this one (M14)
	var last_hit: Enemy           # the one it is passing through: not hit twice

var detection := preload("res://scripts/detection/enemy_detection.gd").new()
var world := World.new()
var ui := Hud.new()
var squad := Squad.new()
var field := Node3D.new()
var settings := ConfigFile.new()
var profile_path := SAVE_PATH
var ability := HeroAbility.new()
var frame_time_scale := 1.0
var camp_model: Node3D                # the current CampLevel (camp_site.current)
var camp_status := preload("res://scripts/camp_status.gd").new()
var camp_config: CampConfig
var camp_authority: CampAuthority     # host-side camp state (see scripts/camp/camp_authority.gd)
var camp_site := CampSite.new()       # client side: level in the world, preload, transition
## Built behind the start menu's card (scripts/start_menu.gd) once menu.pck is in: the live camp with the chosen
## hero is the menu's background, the HUD stays hidden, the run's models load behind the menu once content.pck is
## in (content_arrived), and the menu's loading screen covers "Начать игру" until loaded().
## false when main.tscn runs on its own (checks, the editor): the HUD start menu works as before.
var behind_menu := false
## content.pck (zombies, rifles, the squad...) is mounted; the start menu sets it false while it is on its way.
var content_ready := true
var camp_holder := Node3D.new()
## Name of the fighter the last camp upgrade recruited ("" = none: the squad is full).
var camp_recruit := ""
var controls_locked := false          # true while the camp upgrade transition plays
var hero_model: Node3D
var hero_pose: ActorPose
var hero_animator: CharacterAnimator
var animation_library: AnimationLibrary
var animation_libraries := {}       # library path -> AnimationLibrary (loaded once, shared)
var weapon_model: Node3D
var preview: MeshInstance3D
var preview_material := StandardMaterial3D.new()
var tracer := BoxMesh.new()
var turret_tracer := BoxMesh.new()
var muzzle_flash: MeshInstance3D
var flash_time := 0.0
var muzzle_tips := {}               # weapon id -> barrel tip in the weapon model's own space
var tracer_pool: Array[MeshInstance3D] = []
var effect_pool: Array[MeshInstance3D] = []
var hero_id := "engineer"
var auto_aim := false
var sound_on := true
var active := false
var paused := false
var phase := "day"
var phase_time := Rules.DAY_TIME
var night := 1
var remaining := 0
var spawn_delay := 0.0
var spawn_interval := 0.0
var bosses_left := 0
var boss_at := 0
var score := 0
var kills := 0
const KILL_STREAK_WINDOW := 5.0
var kill_streak := 0
var kill_streak_left := 0.0
var built := 0
var repaired := 0
var upgraded := 0
var gold := 0
var base_level := 1
var camp_max_hp := 380.0
var camp_hp := camp_max_hp
var camp_enemy_damage := 0.0
var camp_shake := 0.0
var camp_warning := 0.0
var hero_at := Vector2(0, 2.85)
var move_velocity := Vector2.ZERO
var move_local := Vector2.ZERO          # the hero's velocity in the camera's frame (x right, y back)
var hero_height := 0.0
var hero_floor := 0.0
var jump_speed := 0.0
var hero_hp := 100.0
var hero_speed := 6.625
var hero_max_hp := 100.0
## Stamina: running (Shift, the stick pushed to the edge, the left stick click) spends it, walking and standing
## refill it after a short breath. Run it dry and the hero is winded: a slow trudge (dogs catch him, the brute
## closes in) and no running or jumping until it is back to STAMINA_RECOVER. Kiting the horde round the map at
## full speed is no longer free.
const STAMINA_MAX := 100.0
const STAMINA_RUN := 17.0             # per second of running: about 6 s from full
const STAMINA_WALK := 10.0            # refill per second while walking
const STAMINA_REST := 22.0            # refill per second standing still
const STAMINA_BREATH := 0.9           # seconds after running or jumping before it refills
const STAMINA_JUMP := 14.0
const STAMINA_RECOVER := 35.0
const WINDED_SPEED := 0.45            # of hero_speed (walking is 0.62, running 1.03)
var stamina := STAMINA_MAX
var winded := false
var stamina_breath := 0.0
var armor := 0.0
var invincible := 0.0
var pinned_by: Enemy                  # the hunter holding the hero down, or null
var pin_left := 0.0
var pin_tick := 0.0
var direction := Vector2.UP
var aiming_point := Vector2.UP
var firing := false
var shoulder_aim := false
var look_finger := -1
var stepping := 0.0
var weapons: Dictionary = {}
var magazines: Dictionary = {}
var weapon := "pistol"
var ammo := 14
var reload_time := 0.0
var aim_facing := Vector2.UP           # where the last auto-aimed shot went
var aim_hold := 0.0                    # seconds the hero keeps facing it
var aim_search := 0.0                  # auto aim found nobody in sight: seconds before it looks again
## A search that found no enemy in sight (all behind walls, the camp, trees) waits this long before the next:
## it casts a sight line to every enemy in range, and a horde out of sight made that every tick.
const SEARCH_AGAIN := 0.1
var fire_delay := 0.0
var quest: Dictionary
var quest_progress := 0
var build_mode := false
var build_kind := "wall"
var buildings: Array[Building] = []
var enemies: Array[Enemy] = []
var corpses: Array[Corpse] = []
var projectiles: Array[Projectile] = []
var coins_paid := 0                     # loot rolls paid out this run: kills pay gold straight to the hero
var gold_sound := 0.0                   # the coin sound plays at most this often in a crowd of kills
var perks := {}                         # perk id -> times taken this run (Rules.PERKS)
var perk_choices: Array[String] = []    # offered at dawn, waiting for the pick (the game is paused meanwhile)
var impact_mesh := SphereMesh.new()
var blood_mesh := SphereMesh.new()
var effects: Array[MeshInstance3D] = []
var sounds: Dictionary = {}
var audio_players: Array[AudioStreamPlayer] = []
var next_audio := 0
var voice_levels := PackedFloat32Array()
var ability_duck_db := 0.0
var hud_delay := 0.0
## Graphics level (scripts/perf/quality.gd) and the F3 performance overlay.
var quality := Quality.new()
var perf_overlay: PerfOverlay
## Dynamic nights (scripts/night, docs/DYNAMIC_NIGHT_SYSTEM.md): the manager rolls tonight's kinds, the game
## reads only the combined modifiers in `night_mods` (neutral by day).
var nights := NightManager.new()
var night_mods := NightContext.neutral()
var run_seed := 0                       # 0: a random run; tests and replays set it
var mutants_left := 0
var mutant_at := 0
var pack_left := 0                      # dogs still to come in the current pack
var pack_from := Vector2.ZERO
var spawn_sides: Array[int] = [0, 1, 2, 3]
var group_left := 0                     # zombies still to come in the current group
var group_edge := 0                     # its side of the siege (0 east, 1 west, 2 south, 3 north)
var group_along := 0.0                  # and where along that side it comes out
const GROUP_GAP := 3.6                  # seconds between two groups of a wave
const GROUP_SPREAD := 11.0              # metres along the edge a group comes out over
static var glow_materials := {}

func _ready() -> void:
	settings.load(profile_path)
	hero_id = settings.get_value("options", "hero", "engineer")
	if not Rules.heroes().has(hero_id):
		hero_id = Rules.heroes().keys()[0]
	ability.select(Rules.hero_class(hero_id), settings)
	ability.level_changed.connect(func(level: int): ui.notice("Способность повышена до уровня %d" % level))
	auto_aim = settings.get_value("options", "auto_aim", DisplayServer.is_touchscreen_available())
	sound_on = settings.get_value("options", "sound", true)
	add_child(world)
	world.camera.set_view(int(settings.get_value("options", "view", 1)))
	quality.name = "Quality"
	add_child(quality)
	quality.setup(get_viewport(), world, str(settings.get_value("options", "quality", "auto")))
	perf_overlay = PerfOverlay.new(self)
	add_child(perf_overlay)
	if PerfOverlay.wanted_by_page():
		perf_overlay.toggle()
	add_child(field)
	camp_holder.name = "Camp"
	add_child(camp_holder)
	set_up_camp()
	set_up_visuals()
	set_up_audio()
	add_child(ui)
	ui.bind(self)
	camp_status.hide()
	world.add_child(camp_status)
	make_starting_camp()
	squad.update_navigation(self)
	warm_up()
	world.frame_menu()
	if behind_menu:
		ui.hide()                   # the start menu's card is the menu until the run starts
	else:
		ui.show_menu("start")
	show_menu_hero()
	set_physics_process(true)       # the switch _process looks at (see there)

# The chosen hero stands beside the start menu in his idle pose with his pistol. He lives in `field`,
# so start_game clears him with the rest of the menu scene.
## The pistol idle is a bladed stance (back foot turned out): seen at three quarters it reads as a stance, not a twisted leg.
const MENU_HERO_TURN := 0.75
const MENU_HERO_SPOT := Vector2(2.1, 1.5)
var menu_hero: Node3D

func show_menu_hero() -> void:
	var model := place_model(hero_id, MENU_HERO_SPOT)
	menu_hero = model
	model.set_meta("menu_hero", true)
	var eye: Vector3 = world.camera.CAMP_EYE
	model.rotation.y = facing(Vector2(eye.x, eye.z) - MENU_HERO_SPOT) + MENU_HERO_TURN
	world.add_shadow(model, Vector2(0.93, 0.78))
	CharacterAnimator.attach(model, animation_library, AnimationProfile.mixamo_shooter())
	world.hold_weapon(model, world.instance_model("pistol"))

## Loading: the start menu (scripts/start_menu.gd) builds this game behind its card once menu.pck is in; the camp
## and the hero are the menu's background. Once content.pck is in too, everything else a run can show (zombies,
## weapons, buildings, the squad and their clips) loads a slice of each frame and is drawn once under the ground
## (World.begin_warm_up), so no shader compiles mid-game. The slice is small behind the live menu (the hero idles
## there); "Начать игру" before the end shows the menu's loading screen and takes a bigger slice until loaded().
const STREAM_BEHIND_MENU_MS := 6
const STREAM_LOADING_MS := 50
var stream_queue: Array[String] = []     # "lib:<path>", "zombies" or a model id, in load order
var stream_total := 0                    # queue length when streaming began: the menu shows how much is loaded
var start_waiting := false               # "Начать игру" was pressed before everything was in: start once it is
## Co-op room (scripts/net): the other players' heroes in this world; null in a solo run.
var coop_players: RemotePlayers

func warm_up() -> void:
	if ResourceLoader.exists(ANIMATION_LIBRARY):
		animation_library = load(ANIMATION_LIBRARY) as AnimationLibrary
	if not content_ready:
		return                      # content_arrived() queues the run's models
	stream_queue.clear()
	for pack in ENEMY_ANIMATIONS.values() + ANIMATION_SETS.values():
		var item: String = "lib:" + pack[0]
		if not stream_queue.has(item):
			stream_queue.append(item)
	var ids := ["gold", "turret", "medic_post"]
	# Only the chosen hero is loaded (begin_warm_up below): every hero shares one textured skinned material, so
	# its warm-up compiles the others' shaders too, and eight 2048 px heroes kept in memory would cost ~100 MB of
	# video memory. Another hero loads when picked in the menu (or when a co-op friend plays it).
	for kind in Rules.ENEMIES:
		if not ids.has(Rules.ENEMIES[kind].model):
			ids.append(Rules.ENEMIES[kind].model)
	ids.append_array(Rules.WEAPONS.keys())
	for level in range(1, 4):
		ids.append_array(["wall_%d" % level, "gate_%d" % level])
	for fighter in Rules.FIGHTERS:
		ids.append(fighter.model)
	stream_queue.append_array(ids)
	stream_queue.append("camp")
	stream_queue.append("glow")
	stream_total = stream_queue.size()
	var tag := Label3D.new()              # co-op names over the other players' heroes (RemotePlayers)
	tag.text = "Игрок 2"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	var camp_tag := camp_status.warm_up_sprite()
	world.begin_warm_up([hero_id, "pistol"], [tracer, turret_tracer, impact_mesh, blood_mesh, muzzle_flash.mesh, preview_material, StatusBar.quad(), tag, camp_tag])

## Loads from the queue for up to `budget_ms`; when it runs dry the warm-up stage is drawn and cleared.
func stream(budget_ms: int) -> void:
	var until := Time.get_ticks_msec() + budget_ms
	while not stream_queue.is_empty() and Time.get_ticks_msec() < until:
		var item: String = stream_queue.pop_front()
		if item.begins_with("lib:"):
			library_at(item.substr(4))
		elif item == "camp":
			preload_camp()
		elif item == "glow" and world.staging():
			# golden zombies and the mutant glow (material_overlay): compile the overlay on a skinned model now,
			# not when the first golden zombie walks in
			# (one shader, but compiled per vertex layout: every enemy model gets its copy)
			var models := []
			for kind in Rules.ENEMIES:
				if not models.has(Rules.ENEMIES[kind].model):
					models.append(Rules.ENEMIES[kind].model)
			for id in models:
				var model := world.instance_model(id)
				glow(model, Color(1.0, 0.76, 0.22))
				world.stage(model)
		else:
			world.stage_model(item)
	if stream_queue.is_empty() and world.staging():
		world.end_warm_up()

## The second camp level, loaded behind the menu and kept: CampSite asks for the level after the current one
## as a run starts, and on the web (no threads) that load decodes the camp's textures in a single frame, a
## quarter of a second just as the run begins. Loaded here it is already in memory then. Its model is drawn on
## the warm-up stage too, so its textures and shaders are on the GPU before the first upgrade. Later levels
## load during the upgrade itself, under the black screen; only one level ahead is ever held.
var camp_ahead: PackedScene

func preload_camp() -> void:
	if camp_config == null or camp_config.count() < 2:
		return
	var path := camp_config.spec(2).scene
	if path == "" or not ResourceLoader.exists(path):
		return
	camp_ahead = load(path) as PackedScene
	if camp_ahead == null or not world.staging():
		return
	var level := camp_ahead.instantiate()
	var model := level.get_node_or_null("Model") as Node3D
	if model != null:
		model.owner = null
		level.remove_child(model)
		world.stage(model)
	level.free()

func streamed() -> bool:
	return stream_queue.is_empty()

## content.pck is mounted (start menu): queue the run's models.
func content_arrived() -> void:
	if content_ready:
		return
	content_ready = true
	warm_up()

## Everything a run shows is there, loaded and drawn once.
## Everything a run needs is loaded and its shaders compiled: the warm-up stage is drawn under every light setup
## before "Начать игру" lets the run start, so not one compile falls into the first seconds of play.
func loaded() -> bool:
	return content_ready and streamed() and not world.warming()

## Share of the run's models and clips already loaded, 0..1.
func stream_progress() -> float:
	return 1.0 if stream_total == 0 else 1.0 - float(stream_queue.size()) / stream_total

## "Начать игру": at once if everything is loaded; behind the start menu otherwise the run waits (the menu shows
## its loading screen) and starts by itself once streamed(). On its own (checks, editor) it loads the rest now.
func request_start() -> void:
	if ui.portrait:
		start_waiting = true
		return
	if loaded() or not behind_menu:
		start_waiting = false
		start_game()
	else:
		start_waiting = true

func set_up_visuals() -> void:
	# A tracer is a thin bright streak, one metre long at full length (scaled to the distance flown).
	tracer.size = Vector3(0.022, 0.022, 1.0)
	tracer.material = glowing(Color(1.0, 0.86, 0.5), true)
	turret_tracer.size = tracer.size
	turret_tracer.material = glowing(Color(0.55, 0.9, 1.0), true)
	impact_mesh.radial_segments = 8
	impact_mesh.rings = 3
	impact_mesh.material = glowing(Color("#fbc789"))
	blood_mesh.radial_segments = 8
	blood_mesh.rings = 3
	blood_mesh.material = glowing(Color(0.42, 0.04, 0.03))
	muzzle_flash = MeshInstance3D.new()
	var flash_quad := QuadMesh.new()
	flash_quad.size = Vector2(0.34, 0.34)
	var flash_material := ShaderMaterial.new()
	flash_material.shader = MUZZLE_FLASH
	flash_quad.material = flash_material
	muzzle_flash.mesh = flash_quad
	muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle_flash.hide()
	add_child(muzzle_flash)
	preview = MeshInstance3D.new()
	var floor_mark := BoxMesh.new()
	floor_mark.size = Vector3(1.32, 0.025, 1.32)
	preview.mesh = floor_mark
	preview_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	preview_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	preview.material_override = preview_material
	preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview.hide()
	add_child(preview)

func set_up_audio() -> void:
	for id in Rules.WEAPONS.keys() + ["turret", "hit", "gold", "phase", "build"]:
		sounds[id] = load("res://assets/audio/%s.wav" % id)
	for i in 8:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		audio_players.append(voice)
		voice_levels.append(0.0)

## The web build hands a sound to the browser the first time it plays (the first shot, the first coin):
## play each once, silent, on the "start" click (a user gesture, so the browser allows audio).
var sounds_primed := false
func prime_sounds() -> void:
	if sounds_primed or not sound_on:
		return
	sounds_primed = true
	var i := 0
	for id in sounds:
		var voice := audio_players[i % audio_players.size()]
		voice.stream = sounds[id]
		voice.volume_db = -80.0
		voice.play()
		i += 1
	for voice in audio_players:
		voice.stop.call_deferred()

func play_sound(id: String, volume := 0.0, pitch := 1.0) -> void:
	if not sound_on:
		return
	var voice := audio_players[next_audio]
	voice_levels[next_audio] = volume
	next_audio = (next_audio + 1) % audio_players.size()
	voice.stream = sounds[id]
	voice.volume_db = volume + ability_duck_db
	voice.pitch_scale = pitch
	voice.play()

func save_options() -> void:
	settings.set_value("options", "hero", hero_id)
	settings.set_value("options", "auto_aim", auto_aim)
	settings.set_value("options", "sound", sound_on)
	settings.set_value("options", "view", world.camera.view)
	settings.set_value("options", "quality", quality.choice)
	save_profile()

func save_profile() -> void:
	var error := settings.save(profile_path)
	if error == OK:
		if OS.has_feature("web") and ability.save_due != 0:
			JavaScriptBridge.force_fs_sync()
		ability.save_due = 0
	elif ability.save_due != 0:
		ability.save_due = Time.get_ticks_msec() + 1000

func abilities_enabled() -> bool:
	return coop_players == null or not coop_players.client.in_room()

func activate_ability() -> void:
	if not active or paused or ui.portrait or controls_locked or hero_hp <= 0 or not abilities_enabled():
		return
	var at := ability.now()
	if not ability.can_activate(at):
		return
	var healed := 0.0
	if ability.id == "doctor":
		var part: float = ability.stats.heal
		var self_heal := minf(hero_max_hp - hero_hp, hero_max_hp * part)
		hero_hp += self_heal
		healed = self_heal + squad.heal_near(hero_at, ability.stats.radius, part)
		if healed <= 0.0:
			ui.notice("У тебя и бойцов рядом полное здоровье")
			return
	ability.begin(at)
	var previous_level := ability.level
	ability.award(healed)
	save_profile()
	if healed > 0.0:
		play_sound("build", -8.0)
		if ability.level == previous_level:
			ui.notice("Восстановлено %d HP" % roundi(healed))
	ui.refresh()

func stop_ability() -> void:
	ability.stop(ability.now())
	apply_ability_presentation()
	if ability.save_due != 0:
		save_profile()

func apply_ability_presentation() -> void:
	if Engine.time_scale != ability.time_scale:
		Engine.time_scale = ability.time_scale
	if ability_duck_db != ability.duck_db:
		ability_duck_db = ability.duck_db
		for i in audio_players.size():
			if audio_players[i].playing:
				audio_players[i].volume_db = voice_levels[i] + ability_duck_db

func engineer_in_run() -> bool:
	return active and ability.id == "engineer" and abilities_enabled()

func award_construction() -> void:
	if engineer_in_run():
		ability.award(50.0)

func choose_hero(id: String) -> void:
	var previous := hero_id
	hero_id = id
	if previous != id:
		world.model_cache.erase(previous)   # one hero kept loaded: flicking through them frees the last one
	if not content_ready:
		world.warm_up([id], [])
	if not active:
		ability.select(Rules.hero_class(hero_id), settings)
		if is_instance_valid(menu_hero):
			menu_hero.hide()
			menu_hero.queue_free()
		show_menu_hero()
	save_options()

## The menu's "Графика" button: auto, high, medium, low, minimal, auto ...
func cycle_quality() -> String:
	quality.choose(quality.next_choice())
	save_options()
	return quality.title()

func toggle_aim() -> void:
	auto_aim = not auto_aim
	save_options()
	ui.refresh()

func toggle_sound() -> void:
	sound_on = not sound_on
	if not sound_on:
		for voice in audio_players:
			voice.stop()
	save_options()

## The start menu hands over its room connection before a co-op run starts.
func join_coop(client: CoopClient) -> void:
	if coop_players == null:
		coop_players = RemotePlayers.new()
		coop_players.name = "RemotePlayers"
		add_child(coop_players)
		coop_players.bind(self, client)

func start_game() -> void:
	stream(1 << 30)                 # a quick start does not wait a frame per model: load the rest now
	if coop_players != null:
		coop_players.clear()
	if behind_menu:
		ui.show()
	clear_run()
	ability.select(Rules.hero_class(hero_id), settings)
	var hero: Dictionary = Rules.heroes()[hero_id]
	hero_hp = hero.hp
	stamina = STAMINA_MAX
	winded = false
	stamina_breath = 0.0
	hero_max_hp = hero.hp
	hero_speed = hero.speed
	gold = hero.gold
	armor = 0
	base_level = 1
	camp_authority.reset()
	camp_max_hp = float(camp_config.spec(1).max_hp)
	camp_hp = camp_max_hp
	controls_locked = false
	camp_shake = 0
	squad.reset()
	night = 1
	reset_nights()
	nights.new_run(run_seed)
	score = 0
	kills = 0
	kill_streak = 0
	kill_streak_left = 0.0
	built = 0
	repaired = 0
	upgraded = 0
	remaining = 0
	bosses_left = 0
	phase = "day"
	phase_time = Rules.DAY_TIME
	camp_warning = 0
	fire_delay = 0
	invincible = 1.2
	pinned_by = null
	pin_left = 0.0
	stepping = 0
	active = true
	paused = false
	build_mode = false
	build_kind = "wall"
	firing = false
	shoulder_aim = false
	look_finger = -1
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	hero_height = 0
	hero_floor = 0.0
	jump_speed = 0
	weapons = {"pistol": true}
	magazines.clear()
	weapon_model = null
	hero_model = null
	set_weapon("pistol")
	make_starting_camp()
	var spots := camp_level().spawn_points()
	hero_at = spots[0] if not spots.is_empty() else Vector2(0, 2.85)
	if coop_players != null and not spots.is_empty():
		hero_at = spots[(coop_players.client.me - 1) % spots.size()]     # players of a room start apart
	direction = Vector2.UP
	hero_model = place_model(hero_id, hero_at)
	hero_model.rotation.y = facing(direction)
	hero_pose = ActorPose.new(hero_model)
	if animation_library == null and ResourceLoader.exists(ANIMATION_LIBRARY):
		animation_library = load(ANIMATION_LIBRARY) as AnimationLibrary
	hero_animator = null
	world.add_shadow(hero_model, Vector2(0.93, 0.78))
	squad.recruit(self)
	update_weapon_model()
	world.camera.reset()
	update_camera(0, true)
	world.light_for_night(false, 3)
	roll_quest()
	ui.hide_menu()
	ui.announce("ДЕНЬ  01", "Подготовь оборону лагеря")
	prime_sounds()
	capture_mouse()

## Everything a run left on the field: models, buildings, bullets, effects and their pools.
func clear_run() -> void:
	stop_ability()
	camp_enemy_damage = 0.0
	detection.reset()
	separation_grid.clear()
	for child in field.get_children():
		field.remove_child(child)
		child.queue_free()
	buildings.clear()
	enemies.clear()
	corpses.clear()
	projectiles.clear()
	coins_paid = 0
	perks.clear()
	perk_choices.clear()
	effects.clear()
	tracer_pool.clear()            # their nodes lived in `field`, freed above
	effect_pool.clear()

## The pause menu's "Выйти в меню": the run ends without a result (no record), the room is left, and the
## start menu comes back over the first camp with the chosen hero by the fire.
func exit_to_menu() -> void:
	if not active:
		return
	if pinned_by != null:
		release_pin(false)
	if coop_players != null:
		coop_players.client.leave()
		coop_players.clear()
	active = false
	paused = false
	firing = false
	shoulder_aim = false
	build_mode = false
	controls_locked = false
	reset_nights()
	clear_run()
	squad.reset()
	remaining = 0
	bosses_left = 0
	phase = "day"
	night = 1
	base_level = 1
	camp_authority.reset()
	camp_max_hp = float(camp_config.spec(1).max_hp)
	camp_hp = camp_max_hp
	make_starting_camp()
	hero_at = Vector2(0, 2.85)
	hero_height = 0.0
	hero_floor = 0.0
	world.frame_menu()
	ui.reset_touch()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show_menu_hero()
	if behind_menu:
		ui.hide()
		returned_to_menu.emit()
	else:
		ui.show_menu("start")

func make_starting_camp() -> void:
	update_camp_model()
	# The first buildings stand just outside the camp's plate: a wall row to the north, a turret by the
	# south side (clear of the gate), the medic post to the east.
	var plate := camp_level().footprint
	var north := floorf((plate.position.y - 0.9) / Rules.GRID) * Rules.GRID
	var south := ceilf((plate.end.y + 0.9) / Rules.GRID) * Rules.GRID
	var east := ceilf((plate.end.x + 0.9) / Rules.GRID) * Rules.GRID
	for column in [-1, 0, 1]:
		make_building("wall", Vector2(column * Rules.GRID, north))
	make_building("turret", Vector2(2 * Rules.GRID, south))
	# The turret is in the foreground of the menu camera. The run builds its visible turret in the same spot.
	buildings.back().node.visible = active
	make_building("medic", Vector2(east, 0))

# --- camp levels ---------------------------------------------------------------------------------------
# The camp is one upgradable object: CampConfig (assets/camp/camp_levels.tres) holds every level's scene,
# cost and health; CampAuthority decides upgrades for the room; CampSite swaps the level under a fade.

func set_up_camp() -> void:
	camp_config = CampConfig.get_shared()
	camp_authority = CampAuthority.new(camp_config, self)
	camp_authority.upgrade_started.connect(on_camp_upgrade_started)
	camp_site.name = "CampSite"
	add_child(camp_site)
	camp_site.setup(camp_config, camp_authority, camp_holder, self)
	camp_site.swapped.connect(on_camp_swapped)
	camp_site.confirmed.connect(on_camp_confirmed)
	camp_site.transition_done.connect(on_camp_transition_done)

func camp_level() -> CampLevel:
	return camp_site.current

## Show the camp of the current level at once (new game; a player joining a room would use the
## authority's snapshot level here).
func update_camp_model() -> void:
	if not camp_site.show_level(base_level):
		push_error("camp level %d cannot be loaded" % base_level)
		return
	camp_model = camp_site.current
	sync_camp_fire()
	squad.navigation_dirty = true

func sync_camp_fire() -> void:
	var fire_light := camp_level().fire_light()
	world.set_fire(fire_light)
	camp_status.visible = active and fire_light != null
	if fire_light != null:
		camp_status.global_position = fire_light.global_position + Vector3.UP * 1.05

func refresh_camp_status() -> void:
	if camp_status.visible:
		camp_status.set_values(camp_hp, camp_max_hp, squad.fighters.size())

# The room's bank for CampAuthority (shared resources; in this single-player build the hero's gold).
func gold_amount() -> int:
	return gold

func spend(amount: int) -> void:
	gold -= amount

func refund(amount: int) -> void:
	gold += amount

## Everyone the upgrade moves: the hero (player 1) and the squad (1000 + slot); the knocked-out stay down.
func camp_players() -> Array:
	var players := [{"id": 1, "at": hero_at, "alive": hero_hp > 0}]
	for slot in squad.fighters.size():
		var unit = squad.fighters[slot]
		players.append({"id": 1000 + slot, "at": unit.at, "alive": unit.down <= 0})
	return players

func base_upgrade_cost() -> int:
	return camp_authority.next_cost()

func upgrade_base() -> void:
	if struggle():
		return
	if not active or paused or controls_locked:
		return
	var players := camp_players()
	var spot := camp_level().interact_point()
	var refusal := camp_authority.check(1, players, spot, BASE_REACH)
	if refusal == "":
		camp_site.upgrade_speed = ability.stats.construction if engineer_in_run() else 1.0
		refusal = camp_authority.request_upgrade(1, players, spot, BASE_REACH, camp_site.next_spawn_points(), [camp_site.client_id])
	match refusal:
		"":
			play_sound("build")
		"max":
			ui.notice("Лагерь достиг максимального уровня")
		"far":
			ui.notice("Подойди к костру в лагере")
		"gold":
			ui.notice("Для улучшения лагеря нужно %d золота" % base_upgrade_cost())

func on_camp_upgrade_started(_event: Dictionary) -> void:
	release_pin()
	controls_locked = true
	firing = false
	shoulder_aim = false
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	set_build_mode(false)
	ui.reset_touch()

## Screen black, the new camp in place: everything that was on its plate moves out of the way, players go
## to their spawn points, paths and collision are rebuilt.
func on_camp_swapped(event: Dictionary) -> void:
	camp_model = camp_site.current
	sync_camp_fire()
	squad.navigation_dirty = true
	clear_camp_plate()
	var spawns: Dictionary = event.spawns
	if spawns.has(1):
		place_hero(safe_spot(Vector2(spawns[1][0], spawns[1][1]), PLAYER_RADIUS))
	for slot in squad.fighters.size():
		if spawns.has(1000 + slot):
			squad.place(self, squad.fighters[slot], safe_spot(Vector2(spawns[1000 + slot][0], spawns[1000 + slot][1]), Squad.RADIUS))

## The room confirmed the upgrade (still dark): the camp's new health and the recruit of this level.
func on_camp_confirmed(level: int) -> void:
	var upgraded_camp := level > base_level
	var spec := camp_config.spec(level)
	camp_hp += float(spec.max_hp) - camp_max_hp       # the damage taken so far stays
	camp_max_hp = float(spec.max_hp)
	base_level = level
	if upgraded_camp:
		award_construction()
	camp_recruit = ""
	if spec.recruits and squad.fighters.size() < Rules.SQUAD_MAX:
		squad.recruit(self)
		camp_recruit = squad.fighters[-1].spec.name
		var spots := camp_level().spawn_points()
		var slot := squad.fighters.size()             # spawn 0 is the hero's, then the squad in order
		if slot < spots.size():
			squad.place(self, squad.fighters[-1], safe_spot(spots[slot], Squad.RADIUS))
	ui.refresh()

func on_camp_transition_done(level: int, ok: bool) -> void:
	controls_locked = false
	camp_model = camp_site.current
	sync_camp_fire()
	if ok:
		var joined := ""
		if camp_recruit != "":
			joined = " · %s вступает в отряд" % camp_recruit
		ui.announce("Лагерь улучшен! Уровень %d" % level, camp_config.spec(level).title + joined)
	else:
		ui.notice("Улучшение не удалось: лагерь не загрузился, золото возвращено")
		hero_at = resolve_hero(hero_at)
	ui.refresh()

func place_hero(at: Vector2) -> void:
	hero_at = at
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	jump_speed = 0.0
	hero_height = 0.0
	hero_floor = 0.0
	firing = false
	hero_model.position = World.to_3d(hero_at)
	update_camera(0.0, true)

## The spot itself if a body of `radius` fits there, else the nearest free spot on rings around it.
func safe_spot(at: Vector2, radius: float) -> Vector2:
	var level := camp_level()
	if level == null or not level.blocked(at, radius + 0.05):
		return at
	for ring in range(1, 6):
		for step in 12:
			var test := at + Vector2(0.4 * ring, 0.0).rotated(step * TAU / 12.0)
			if not level.blocked(test, radius + 0.05):
				return test
	return resolve_hero(at)

## Buildings standing on the new plate are returned (their price refunded), enemies pushed off it,
## shots in flight dropped.
func clear_camp_plate() -> void:
	var plate := camp_level().footprint.grow(0.7)
	for i in range(buildings.size() - 1, -1, -1):
		var b := buildings[i]
		if plate.has_point(b.at):
			gold += int(Rules.BUILDINGS[b.kind].cost)
			b.node.queue_free()
			buildings.remove_at(i)
	for e in enemies:
		if camp_level().plate_distance(e.at) < e.radius:
			e.at = camp_level().push_off_plate(e.at, e.radius)
			e.node.position = World.to_3d(e.at)
	for shot in projectiles:
		shot.node.queue_free()
	projectiles.clear()

## Fights are suspended for the whole room during an upgrade transition.
func combat_paused() -> bool:
	return camp_site.transitioning() or camp_authority.combat_paused()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if active and not paused:
			set_pause(true)
		if ability.save_due != 0:
			save_profile()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and ability.save_due != 0:
		save_profile()

func _exit_tree() -> void:
	stop_ability()

func _unhandled_input(event: InputEvent) -> void:
	if ui.portrait:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		perf_overlay.toggle()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and not perk_choices.is_empty():
		var pick: int = event.physical_keycode - KEY_1
		if pick >= 0 and pick < perk_choices.size():
			pick_perk(perk_choices[pick])
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if not active or controls_locked:
			return
		if event.physical_keycode in [KEY_ESCAPE, KEY_P]:
			if build_mode and event.physical_keycode == KEY_ESCAPE:
				set_build_mode(false)
			else:
				set_pause(not paused)
			get_viewport().set_input_as_handled()
		elif not paused:
			match event.physical_keycode:
				KEY_E: interact_nearby()
				KEY_F: upgrade_base()
				KEY_B: set_build_mode(not build_mode)
				KEY_SPACE: jump()
				KEY_TAB:
					if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
						Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
					else:
						capture_mouse()
					get_viewport().set_input_as_handled()
				KEY_Q: toggle_aim()
				KEY_V: cycle_view()
				KEY_R: start_reload()
				KEY_X:
					activate_ability()
					get_viewport().set_input_as_handled()
				KEY_C:
					ui.toggle_ability_details()
					get_viewport().set_input_as_handled()
				KEY_N: start_night()
				KEY_F6, KEY_F7, KEY_F8, KEY_F9, KEY_F10:
					if OS.is_debug_build():
						night_dev_key(event.physical_keycode)
				KEY_1, KEY_2, KEY_3, KEY_4:
					if build_mode:
						choose_building(["wall", "turret", "medic", "gate"][event.physical_keycode - KEY_1])
					else:
						switch_weapon(event.physical_keycode - KEY_1)
				KEY_5:
					if build_mode: buy_armor()
					else: switch_weapon(4)
				KEY_6, KEY_7, KEY_8, KEY_9, KEY_0:
					# Build menu: buy or take a weapon, in Rules.WEAPONS order (6, 7, 8, 9, 0).
					var index: int = 4 if event.physical_keycode == KEY_0 else event.physical_keycode - KEY_6
					if build_mode and index < Rules.WEAPONS.size():
						equip(Rules.WEAPONS.keys()[index])
	elif controls_locked:
		return
	elif event is InputEventJoypadButton and event.pressed and active:
		match event.button_index:
			JOY_BUTTON_START: set_pause(not paused)
			JOY_BUTTON_X:
				if not paused: start_reload()
			JOY_BUTTON_Y:
				if not paused: contextual_action()
			JOY_BUTTON_DPAD_UP:
				if not paused: upgrade_base()
			JOY_BUTTON_BACK:
				if not paused: cycle_view()
			JOY_BUTTON_DPAD_RIGHT: activate_ability()
			JOY_BUTTON_A:
				if not paused: jump()
			JOY_BUTTON_B:
				if not paused and build_mode: try_build()
	elif active and not paused:
		if event is InputEventMouseMotion:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or shoulder_aim:
				world.camera.orbit(event.screen_relative)
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if build_mode:
					try_build()
				elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not shoulder_aim and not ui.has_touch:
					capture_mouse()
				else:
					firing = true
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				shoulder_aim = true
		elif event is InputEventScreenTouch and event.pressed:
			if look_finger < 0:
				look_finger = event.index
		elif event is InputEventScreenDrag and event.index == look_finger:
			world.camera.swipe(event.relative)       # viewport pixels: same feel on any screen density

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		fix_touch_motion(event)
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			firing = false
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			shoulder_aim = false
	elif event is InputEventScreenTouch and not event.pressed and event.index == look_finger:
		look_finger = -1

## Godot's web build gets a drag's `relative` wrong with two fingers down: it measures each move from the last
## point of whichever finger came first in the browser's list of fingers that moved, not from this finger's
## own last point. A thumb resting on the stick always twitches, so the camera finger's swipe was measured from
## the stick, hundreds of pixels away, and the view spun (fine while standing: one finger). Here, before the
## buttons, the stick or the camera see it, every drag is re-measured from its own finger's last point. The same
## event object then goes to the GUI and to _unhandled_input.
var touch_points := {}

func fix_touch_motion(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			touch_points[event.index] = event.position
		else:
			touch_points.erase(event.index)
		return
	var drag := event as InputEventScreenDrag
	var last: Vector2 = touch_points.get(drag.index, drag.position)
	touch_points[drag.index] = drag.position
	drag.relative = drag.position - last
	drag.screen_relative = drag.relative

func capture_mouse() -> void:
	if not ui.has_touch and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## Longest frame the game catches up on (longer ones slow the game down instead of freezing it) and the
## longest single step it is cut into.
const MUZZLE_FLASH := preload("res://shaders/muzzle_flash.gdshader")
const MAX_FRAME := 0.1
const MAX_STEP := 1.0 / 30.0

## The game steps once per rendered frame, so the camera, the hero and everything around move at the screen's
## own rate (60, 90 or 120 Hz on phones) instead of a fixed 60 Hz tick that judders against it. A long frame
## is cut into short steps. set_physics_process(false) still freezes the game: captures and checks rely on it.
func _process(delta: float) -> void:
	frame_time_scale = Engine.time_scale
	var real_delta := delta / frame_time_scale
	quality.observe(real_delta, active and not paused and not controls_locked and is_physics_processing())
	if not stream_queue.is_empty() and (start_waiting or behind_menu):
		stream(STREAM_LOADING_MS if start_waiting else STREAM_BEHIND_MENU_MS)
	if start_waiting and loaded() and not ui.portrait:
		request_start()
	if ability.save_due != 0 and Time.get_ticks_msec() >= ability.save_due:
		save_profile()
	if not is_physics_processing():
		return
	if ability.is_running() or ability.time_scale < 1.0:
		ability.step(ability.now(), real_delta, active and not paused and not ui.portrait)
		# The frame's scaled delta has already been calculated by Godot.
		apply_ability_presentation()
	var left := minf(delta, MAX_FRAME)
	while left > 0.00001:
		var step := minf(left, MAX_STEP)
		tick(step)
		left -= step
	if active and not paused and not ui.portrait and not combat_paused():
		detection.step(self, minf(delta, MAX_FRAME))

func tick(delta: float) -> void:
	if not active or paused or ui.portrait:
		return
	camp_authority.step(delta)
	step_player(delta)
	if not combat_paused():
		if kill_streak_left > 0.0:
			kill_streak_left = maxf(0.0, kill_streak_left - delta / frame_time_scale)
			if kill_streak_left == 0.0:
				kill_streak = 0
		step_phase(delta)
		step_buildings(delta)
		step_projectiles(delta)
		step_enemies(delta)
		squad.step(self, delta)
	gold_sound = maxf(0.0, gold_sound - delta)
	step_effects(delta)
	world.light_for_night(phase == "night", delta)
	update_preview()
	if hero_hp <= 0:
		finish()
		return
	hud_delay -= delta / frame_time_scale
	if hud_delay <= 0:
		hud_delay = 0.10
		ui.refresh()

func set_pause(value: bool) -> void:
	if not active or not perk_choices.is_empty():
		return
	paused = value
	firing = false
	shoulder_aim = false
	look_finger = -1
	ui.reset_touch()
	if paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		ui.show_menu("pause")
		if ability.save_due != 0:
			save_profile()
	else:
		ui.hide_menu()
		capture_mouse()

func step_phase(delta: float) -> void:
	phase_time = maxf(0, phase_time - delta)
	if phase == "day":
		if phase_time <= 0:
			start_night()
		return
	if remaining > 0 and enemies.size() < Rules.MAX_ENEMIES:
		spawn_delay -= delta
		if spawn_delay <= 0:
			spawn_enemy()
			remaining -= 1
			# a dog pack runs in together, a moment apart; the wave comes in groups, each from one side
			# with a breather between them, so it builds up over the night instead of one crowd at once
			group_left -= 1
			if pack_left > 0:
				spawn_delay = 0.14
			elif group_left <= 0:
				start_group()
				spawn_delay = GROUP_GAP * randf_range(0.8, 1.25)
			else:
				spawn_delay = spawn_interval * randf_range(0.4, 0.8)
	if bosses_left > 0 and remaining <= boss_at and enemies.size() < Rules.MAX_ENEMIES:
		spawn_enemy("tank")
		bosses_left -= 1
		boss_at = remaining / 3
	if mutants_left > 0 and remaining <= mutant_at and enemies.size() < Rules.MAX_ENEMIES:
		spawn_enemy("mutant")
		mutants_left -= 1
		mutant_at = remaining / 3
	if remaining == 0 and bosses_left == 0 and mutants_left == 0 and enemies.is_empty() and phase_time <= Rules.NIGHT_END_THRESHOLD:
		start_day()

func start_night() -> void:
	if not active or paused or phase != "day":
		return
	set_build_mode(false)
	phase = "night"
	# rolled once here; a second press can not reroll it (the manager keeps tonight until dawn)
	var tonight := nights.begin(night)
	night_mods = tonight.values
	phase_time = maxf(Rules.NIGHT_END_THRESHOLD, 34 + night * 5)
	var wave_size := floori(8 + night * 5 + pow(night, 1.25) * 2.2)
	remaining = mini(Rules.MAX_WAVE, roundi(mini(Rules.MAX_ENEMIES, wave_size) * float(night_mods.spawn_count)))
	spawn_delay = 0.65
	spawn_interval = maxf(0.2, maxf(0.24, 1.18 - night * 0.085) * float(night_mods.spawn_interval))
	bosses_left = Rules.bosses(night)
	boss_at = remaining / 2
	mutants_left = int(night_mods.mutants)
	mutant_at = remaining * 2 / 3
	pack_left = 0
	spawn_sides = [0, 1, 2, 3]
	group_left = 0
	if int(night_mods.spawn_sides) < 4:
		# siege: the wave comes from fewer sides, the same ones all night (seeded)
		spawn_sides.clear()
		var sides := [0, 1, 2, 3]
		while spawn_sides.size() < maxi(1, int(night_mods.spawn_sides)):
			spawn_sides.append(sides.pop_at(tonight.rng.randi() % sides.size()))
	start_group()
	var wave := "Волна приближается · %d заражённых" % remaining
	if bosses_left > 0:
		wave += " · Танк" if bosses_left == 1 else " · Танков: %d" % bosses_left
	if mutants_left > 0:
		wave += " · Мутант"
	world.set_night_mood(night_mods)
	ui.show_night(tonight, wave)
	play_sound("phase", -5.0, night_pitch(tonight))

## The next group of the wave: its size grows with the night, its side and spot are rolled.
func start_group() -> void:
	group_left = mini(18, 5 + night)
	group_edge = spawn_sides[randi() % spawn_sides.size()]
	var half := Rules.WAVE_BOUNDS.y if group_edge < 2 else Rules.WAVE_BOUNDS.x
	group_along = randf_range(-half * 0.8, half * 0.8)

func start_day() -> void:
	var reward := nights.context.reward if nights.context != null else 1.0
	var bonus := roundi((20 + mini(50, night * 5)) * float(night_mods.dawn_bonus) * reward)
	reset_nights()
	gold += bonus
	night += 1
	phase = "day"
	phase_time = Rules.DAY_TIME
	hero_hp = minf(hero_max_hp, hero_hp + 14)
	if camp_hp > 0:                 # a broken camp stands up only by repairs at the fire (or an upgrade)
		var restored := minf(18.0, camp_max_hp - camp_hp)
		camp_hp += restored
		camp_enemy_damage = maxf(0.0, camp_enemy_damage - restored)
	ammo = magazine(weapon)
	reload_time = 0
	roll_quest()
	ui.announce("РАССВЕТ", "Награда за ночь   +%d золота" % bonus)
	play_sound("phase", -8.0)
	offer_perks()

# ---------------------------------------------------------------- perks

func perk_value(id: String) -> float:
	return int(perks.get(id, 0)) * float(Rules.PERKS[id].step)

## Dawn: PERK_OFFER perks not maxed out; the game waits for the pick (pick_perk), like the pause menu.
func offer_perks() -> void:
	var open: Array = []
	for id in Rules.PERKS:
		if int(perks.get(id, 0)) < int(Rules.PERKS[id].max):
			open.append(id)
	open.shuffle()
	perk_choices.clear()
	for id in open.slice(0, Rules.PERK_OFFER):
		perk_choices.append(id)
	if perk_choices.is_empty() or not active:
		return
	paused = true
	firing = false
	shoulder_aim = false
	ui.reset_touch()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.show_menu("perk")

func pick_perk(id: String) -> void:
	if not perk_choices.has(id):
		return
	perk_choices.clear()
	perks[id] = int(perks.get(id, 0)) + 1
	match id:
		"vitality":
			hero_max_hp += float(Rules.PERKS.vitality.step)
			hero_hp += float(Rules.PERKS.vitality.step)
		"legs":
			hero_speed = float(Rules.heroes()[hero_id].speed) * (1.0 + perk_value("legs"))
		"mags":
			ammo = magazine(weapon)
	ui.notice("%s  ·  %s" % [Rules.PERKS[id].title, Rules.PERKS[id].text])
	play_sound("build", -6.0)
	paused = false
	ui.hide_menu()
	capture_mouse()

## Rounds in a full magazine of this weapon, with the hero's perks.
func magazine(id: String) -> int:
	return roundi(int(Rules.WEAPONS[id].size) * (1.0 + perk_value("mags")))

# ---------------------------------------------------------------- dynamic nights

## Day, death or a new run: tonight's modifiers stop, the light eases back, the banner and chips go.
func reset_nights() -> void:
	nights.end()
	night_mods = NightContext.neutral()
	mutants_left = 0
	pack_left = 0
	spawn_sides = [0, 1, 2, 3]
	world.set_night_mood(night_mods)
	ui.clear_night()

## Every enemy, body and coin off the field at once (tests and the developer tools).
func clear_field() -> void:
	if pinned_by != null:
		release_pin(false)
	for e in enemies:
		if e.bar != null:
			e.bar.queue_free()
		e.node.queue_free()
	for body in corpses:
		body.node.queue_free()
	enemies.clear()
	corpses.clear()

## Seeded per night when a night is on, so the same seed gives the same packs and golden zombies.
func night_roll() -> float:
	return nights.context.rng.randf() if nights.context != null else randf()

## The next of the wave: the rest of a dog pack, a new pack (wild night), or the usual mix.
func wave_kind() -> String:
	if pack_left > 0 or (float(night_mods.dog_share) > 0.0 and night_roll() < float(night_mods.dog_share)):
		pack_left = maxi(0, (pack_left if pack_left > 0 else int(night_mods.pack_size)) - 1)
		return Rules.DOGS[randi() % Rules.DOGS.size()]
	return Rules.enemy_type(night)

## The night's sting: the existing horn, pitched by the night kinds (lower = more menacing).
func night_pitch(tonight: NightContext) -> float:
	var pitch := 1.0
	for id in tonight.ids:
		var d := nights.catalog.find(id)
		if d != null:
			pitch *= d.sound_pitch
	return clampf(pitch, 0.45, 1.6)

## A soft additive glow over a model (golden zombies, the mutant): one shared material per colour.
func glow(node: Node3D, color: Color) -> void:
	var key := color.to_html()
	if not glow_materials.has(key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.albedo_color = Color(color.r, color.g, color.b, 0.32)
		glow_materials[key] = material
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = glow_materials[key]

## Developer keys (debug builds only, never on the web release): F6 force the next night kind (cycles),
## F7 force a random combo, F8 skip a night (by day), F9 night info overlay, F10 clear the forcing.
func night_dev_key(key: int) -> void:
	var ids := nights.catalog.ids()
	match key:
		KEY_F6:
			var current := ids.find(nights.forced[0]) if nights.forced.size() == 1 else -1
			nights.force(PackedStringArray([ids[(current + 1) % ids.size()]]))
			ui.notice("DEV: следующая ночь — %s" % nights.forced[0])
		KEY_F7:
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			var kinds := PackedStringArray()
			while kinds.size() < 2:
				kinds = NightSelector.pick(nights.catalog, 40, [], rng)
			nights.force(kinds)
			ui.notice("DEV: следующая ночь — %s" % " + ".join(kinds))
		KEY_F8:
			if phase == "day":
				night += 1
				ui.notice("DEV: ночь %d" % night)
		KEY_F9:
			ui.toggle_night_debug()
		KEY_F10:
			nights.clear_force()
			ui.notice("DEV: случайные ночи")

func roll_quest() -> void:
	var choices: Array[Dictionary] = []
	for entry in Rules.QUESTS:
		if entry.action == "armor" and armor >= ARMOR_CAP:
			continue
		if entry.action == "weapon" and weapons.size() >= Rules.WEAPONS.size():
			continue
		choices.append(entry)
	quest = choices.pick_random()
	quest_progress = 0

func progress(action: String) -> void:
	if quest.is_empty() or quest.action != action or quest_progress >= int(quest.count):
		return
	quest_progress += 1
	if quest_progress == int(quest.count):
		gold += quest.reward
		ui.notice("Задание выполнено   +%d золота" % quest.reward)

func finish() -> void:
	stop_ability()
	active = false
	camp_status.hide()
	nights.end()
	firing = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.reset_touch()
	var survived := night - 1
	var best := int(settings.get_value("records", "nights", 0))
	var best_score := int(settings.get_value("records", "score", 0))
	if survived > best or (survived == best and score > best_score):
		settings.set_value("records", "nights", survived)
		settings.set_value("records", "score", score)
		save_profile()
	ui.show_menu("result")

func step_player(delta: float) -> void:
	var aim_delta := delta / frame_time_scale
	world.camera.apply_swipe()      # this frame's swipe turns this frame's run
	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
	)
	var joy_fire := false
	var running := Input.is_physical_key_pressed(KEY_SHIFT) or ui.touch_move.length_squared() > 0.98
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var pad := pads[0]
		var stick := Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
		var look := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		joy_fire = Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > 0.35
		running = running or Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_STICK)
		if stick.length() > 0.2:
			input += stick
		if look.length() > 0.20:
			world.camera.orbit(look * aim_delta * 510)
	input = (input + ui.touch_move).limit_length()
	if controls_locked or pinned_by != null:
		input = Vector2.ZERO
		joy_fire = false
	var move := world.camera.right_on_ground() * input.x - world.camera.forward_on_ground() * input.y
	var moving := input.length_squared() > 0.04
	var sprinting := running and moving and not winded
	step_stamina(delta, sprinting, moving)
	var speed := hero_speed * (WINDED_SPEED if winded else (1.03 if sprinting else 0.62))
	if shoulder_aim:
		speed *= 0.67
	if strafing() and input.y > 0.0:
		speed *= lerpf(1.0, 0.72, minf(1.0, input.y))     # backing up is slower than running ahead
	# Speed builds up in the camera's frame, not the world's: turning the view while running turns the run at
	# once. Smoothed in the world, the velocity fell up to 60 degrees behind a quick swipe, the hero ran sideways
	# to his body and the clips flipped to strafing.
	# a thumb flicks the stick from ahead to back and expects the hero to turn about now (Free Fire): on touch the
	# hero turns about in under 0.2 s instead of 0.6 s; the speed itself is the same
	var grip := 3.5 if ui.has_touch else 1.0
	move_local = move_local.move_toward(input * speed, delta * grip * (24 if input.is_zero_approx() else 17))
	move_velocity = world.camera.right_on_ground() * move_local.x - world.camera.forward_on_ground() * move_local.y
	var grounded := hero_height <= 0.0 and jump_speed <= 0.0
	var previous_height := hero_altitude()
	var feet := previous_height
	if not grounded:
		jump_speed -= 14.8 * delta
		feet = maxf(0.0, feet + jump_speed * delta)
	var previous := hero_at
	var reachable := maxf(previous_height, feet) + (STEP_HEIGHT if grounded else 0.0)
	var movement := terrain_movement(hero_at + move_velocity * delta, PLAYER_RADIUS, feet, reachable, false)
	hero_at = planar(movement)
	hero_floor = movement.y
	hero_height = maxf(0.0, feet - hero_floor)
	if grounded and hero_height <= STEP_HEIGHT:
		hero_height = 0.0
	if hero_height == 0.0:
		jump_speed = 0.0
	update_camera(aim_delta)
	if move.length_squared() > 0.04:
		direction = move.normalized()
	if strafing():
		direction = world.camera.forward_on_ground()
	aim_hold = maxf(0.0, aim_hold - delta)
	if aim_hold > 0.0 and not build_mode:
		direction = aim_facing        # auto aim keeps facing the zombie between shots
	if pinned_by != null:
		direction = hero_at.direction_to(pinned_by.at) if hero_at.distance_squared_to(pinned_by.at) > 0.0001 else direction
	invincible = maxf(0, invincible - delta)
	fire_delay = maxf(0, fire_delay - delta)
	if reload_time > 0:
		reload_time = maxf(0, reload_time - delta)
		if reload_time == 0:
			ammo = magazine(weapon)
	if perks.has("medic") and hero_hp > 0:
		hero_hp = minf(hero_max_hp, hero_hp + perk_value("medic") * delta)
	for b in buildings:
		if b.kind == "medic" and b.at.distance_squared_to(hero_at) < pow(2.05 + b.level * 0.4, 2):
			hero_hp = minf(hero_max_hp, hero_hp + (1.3 + b.level * 0.95) * delta)
	if not build_mode and not controls_locked and pinned_by == null:
		aim_search = maxf(0.0, aim_search - delta)
		if auto_aim and fire_delay <= 0 and reload_time <= 0 and aim_search <= 0:
			var target := nearest_target(hero_at, float(Rules.WEAPONS[weapon].range), null, 0.15)
			if target == null:
				aim_search = SEARCH_AGAIN
			else:
				direction = hero_at.direction_to(target.at)
				aim_facing = direction
				aim_hold = 0.5
				shoot(0.0, World.to_3d(target.at, aim_height(target)))
		elif not auto_aim and (firing or ui.touch_fire or joy_fire):
			var target := reticle_target(float(Rules.WEAPONS[weapon].range))
			var horizontal := planar(target) - hero_at
			if horizontal.length_squared() > 0.01:
				direction = horizontal.normalized()
				shoot(0.0, target)
	var travelled := previous.distance_to(hero_at)
	stepping += travelled * 4.25
	var stride := minf(1.0, travelled / maxf(delta * 4.0, 0.001))
	hero_model.rotation.y = lerp_angle(hero_model.rotation.y, facing(direction), minf(1, aim_delta * (32 if strafing() else 17)))
	if hero_animator != null:
		# Clips carry their own bob and lean; the tree matches the stride to the real ground speed.
		hero_model.position = World.to_3d(hero_at, hero_altitude())
		hero_animator.aim(shoulder_aim)
		# Velocity in the hero's own frame: aiming keeps him facing the camera, so he backpedals and strafes.
		var velocity := (hero_at - previous) / maxf(delta, 0.0001)
		# strafing: measured against where he is turning to, so a body a few degrees behind a swipe keeps its clip
		var yaw := facing(direction) if strafing() else hero_model.rotation.y
		var local := Vector2(velocity.dot(Vector2(-cos(yaw), sin(yaw))), velocity.dot(Vector2(sin(yaw), cos(yaw))))
		hero_animator.move_local(local, hero_height == 0 and jump_speed <= 0, delta)
		return
	hero_model.position = World.to_3d(hero_at, hero_altitude() + absf(sin(stepping)) * 0.038 * stride)
	hero_model.rotation.x = stride * (0.15 if sprinting else 0.046)
	hero_pose.step(stepping, 0.55 * stride if hero_height == 0 else 0.13)

func step_stamina(delta: float, sprinting: bool, moving: bool) -> void:
	if sprinting:
		stamina = maxf(0.0, stamina - STAMINA_RUN * (1.0 - perk_value("lungs")) * delta)
		stamina_breath = STAMINA_BREATH
		if stamina == 0.0:
			winded = true
	else:
		stamina_breath = maxf(0.0, stamina_breath - delta)
		if stamina_breath == 0.0:
			stamina = minf(STAMINA_MAX, stamina + (STAMINA_WALK if moving else STAMINA_REST) * delta)
	if winded and stamina >= STAMINA_RECOVER:
		winded = false

func jump() -> void:
	if struggle():
		return
	if active and not paused and not controls_locked and hero_height == 0 and jump_speed <= 0 			and not winded and stamina >= STAMINA_JUMP:
		jump_speed = 4.7
		stamina -= STAMINA_JUMP
		stamina_breath = STAMINA_BREATH

func update_camera(delta: float, immediate := false) -> void:
	var at := World.to_3d(hero_at, hero_altitude())
	world.camera.track(at, shoulder_aim, delta, clip_camera, immediate)
	world.aim_headlamp(at)
	aiming_point = world.camera.reticle_ground(hero_at, BUILD_REACH)

## The hero faces the camera and moves in any direction under it (backs up, steps aside), as in mobile
## shooters: always on touch screens, and with the mouse while aiming or building. Otherwise
## (keyboard, behind the shoulder) he turns to where he runs.
func strafing() -> bool:
	return ui.has_touch or shoulder_aim or build_mode

## V: close, normal, far behind the shoulder (as in GTA).
func cycle_view() -> void:
	ui.notice(world.camera.cycle_view())
	save_options()

func clip_camera(start: Vector3, end: Vector3) -> float:
	return minf(1.0, obstacle_hit(start, end, null, 0.14))

## Height a shot is aimed at: chest height, lower for short enemies (a zombie dog) so bullets do not fly over.
static func aim_height(e: Enemy, chest := 1.02) -> float:
	return e.floor_height + minf(chest, e.height * 0.6)

func hero_altitude() -> float:
	return hero_floor + hero_height

func muzzle_height() -> float:
	return 1.22 + hero_altitude()

func set_weapon(id: String) -> void:
	weapon = id
	ammo = magazine(id)
	reload_time = 0
	update_weapon_model()

func update_weapon_model() -> void:
	if not is_instance_valid(hero_model):
		return
	if is_instance_valid(weapon_model):
		weapon_model.get_parent().remove_child(weapon_model)
		weapon_model.queue_free()
	var spec: Dictionary = Rules.WEAPONS[weapon]
	animate_hero(String(spec.get("animation", "pistol")))
	weapon_model = world.instance_model(weapon)
	world.hold_weapon(hero_model, weapon_model, bool(spec.get("two_handed", false)))

## Gives the hero the clip pack of his weapon (pistol pack, rifle pack ...); keeps the animator when it already
## plays that pack. Without the library the procedural pose stays.
func animate_hero(set_id: String) -> void:
	var pack: Array = ANIMATION_SETS.get(set_id, ANIMATION_SETS["pistol"])
	var library := library_at(pack[0])
	var profile := AnimationProfile.named(pack[1])
	if hero_animator != null and is_instance_valid(hero_animator) and hero_animator.library == library and hero_animator.profile == profile:
		return
	if hero_animator != null and is_instance_valid(hero_animator):
		hero_animator.detach()
	hero_animator = CharacterAnimator.attach(hero_model, library, profile)

func library_at(path: String) -> AnimationLibrary:
	if not animation_libraries.has(path):
		var library := load(path) as AnimationLibrary if ResourceLoader.exists(path) else null
		animation_libraries[path] = library
		if library != null:
			# These humanoid packs share the same retargeted skeleton. Reuse clip resources already in the queue.
			match path:
				ZOMBIE_LIBRARY:
					share_gaits(library, library_at(TANK_LIBRARY), [&"mutant_walking", &"mutant_run"])
				HUNTER_LIBRARY:
					share_gaits(library, library_at(ZOMBIE_LIBRARY), [&"zombie_run"])
	return animation_libraries[path]

func share_gaits(library: AnimationLibrary, source: AnimationLibrary, names: Array[StringName]) -> void:
	if source == null:
		return
	for clip in names:
		if source.has_animation(clip) and not library.has_animation(clip):
			library.add_animation(clip, source.get_animation(clip))

func equip(id: String) -> void:
	if not active or paused:
		return
	var spec: Dictionary = Rules.WEAPONS[id]
	if id == weapon:
		ui.notice("Уже выбрано · %s" % spec.title)
		return
	if weapons.has(id):
		magazines[weapon] = ammo
		set_weapon(id)
		ammo = int(magazines.get(id, ammo))
	else:
		if gold < int(spec.cost):
			ui.notice("Для покупки нужно %d золота" % spec.cost)
			return
		gold -= int(spec.cost)
		weapons[id] = true
		magazines[weapon] = ammo
		set_weapon(id)
	progress("weapon")
	ui.notice("Выбрано оружие · %s" % spec.title)

## Outside the build menu 1, 2 ... switch between weapons the hero already owns.
func switch_weapon(index: int) -> void:
	if index >= Rules.WEAPONS.size():
		return
	var id: String = Rules.WEAPONS.keys()[index]
	if weapons.has(id):
		equip(id)
	else:
		ui.notice("%s продаётся в меню стройки (B) · %d золота" % [Rules.WEAPONS[id].title, Rules.WEAPONS[id].cost])

func start_reload() -> void:
	var spec: Dictionary = Rules.WEAPONS[weapon]
	if reload_time <= 0 and ammo < magazine(weapon):
		reload_time = float(spec.reload) * (1.0 - perk_value("hands"))
		if hero_animator != null:
			hero_animator.play("reload", reload_time)
		if coop_players != null:
			coop_players.reloaded(reload_time)

## What the crosshair is on: the first wall, tree, building or enemy along the camera's centre ray (starting at
## the hero's depth, so nothing between the camera and the hero counts), else the point at the weapon's range.
func reticle_target(reach: float) -> Vector3:
	var cam := world.camera
	var ray := cam.reticle_ray()
	var from := cam.global_position + ray * cam.arm
	var to := from + ray * (reach + 1.5)
	var best := obstacle_hit(from, to, null, 0.0)
	for e in enemies:
		best = minf(best, cylinder_hit(from, to, e.at, e.radius, e.height, e.floor_height))
	return from.lerp(to, minf(best, 1.0))

## The tip of the barrel of the gun in the hero's hand, in the world. Weapon models have the barrel along +Z
## (tools/import_weapon.py): the tip is the middle of the front-most vertices, found once per weapon.
func muzzle_point() -> Vector3:
	var chest := World.to_3d(hero_at, muzzle_height())
	var estimate := chest + World.to_3d(direction) * float(Rules.WEAPONS[weapon].get("muzzle", 0.66))
	if not is_instance_valid(weapon_model) or not weapon_model.is_inside_tree():
		return estimate
	if not muzzle_tips.has(weapon):
		muzzle_tips[weapon] = barrel_tip(weapon_model)
	var tip: Vector3 = weapon_model.global_transform * (muzzle_tips[weapon] as Vector3)
	# the model lags a teleport by a frame (and does not follow at all in a frozen check): never fire from elsewhere
	return tip if tip.distance_to(chest) < 1.6 else estimate

static func barrel_tip(model: Node3D) -> Vector3:
	var points := PackedVector3Array()
	var to_model := model.global_transform.affine_inverse()
	for item in model.find_children("*", "MeshInstance3D", true, false):
		var into := to_model * (item as MeshInstance3D).global_transform
		var mesh: Mesh = (item as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			for v in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				points.append(into * v)
	if points.is_empty():
		return Vector3.ZERO
	var front := -INF
	for p in points:
		front = maxf(front, p.z)
	var sum := Vector3.ZERO
	var count := 0
	for p in points:
		if p.z > front - 0.025:
			sum += p
			count += 1
	return Vector3(sum.x / count, sum.y / count, front + 0.01)

## Fires the current weapon toward `aim` (a world point; without one, along `direction` tilted by `elevation`).
func shoot(elevation := 0.0, aim := Vector3.INF) -> void:
	if build_mode or fire_delay > 0 or reload_time > 0:
		return
	if ammo == 0:
		start_reload()
		return
	var spec: Dictionary = Rules.WEAPONS[weapon]
	var muzzle := muzzle_point()
	var chest := World.to_3d(hero_at, muzzle_height())
	if not aim.is_finite():
		aim = chest + World.to_3d(direction, elevation).normalized() * float(spec.range)
	var ray := (aim - muzzle).normalized()
	if ray.dot(World.to_3d(direction)) < 0.2:
		ray = (aim - chest).normalized()        # the gun is not pointing there yet (turning): fire from the chest line
	var fired := false
	for i in int(spec.pellets):
		if projectiles.size() >= Rules.MAX_PROJECTILES:
			break
		var spread := float(spec.spread)
		var angle := randf_range(-spread, spread)
		if int(spec.pellets) > 1:
			angle = lerpf(-spread, spread, float(i) / (int(spec.pellets) - 1)) + angle * 0.25
		var lift := randf_range(-spread, spread) * 0.35
		fire_bullet(chest, muzzle, ray.rotated(Vector3.UP, angle).rotated(ray.cross(Vector3.UP).normalized(), lift), spec.speed, spec.life, float(spec.damage) * (1.0 + perk_value("firepower")), null, tracer, int(spec.get("pierce", 0)), true)
		fired = true
	if fired:
		ammo -= 1
		fire_delay = float(spec.cooldown) / (1.0 + perk_value("trigger"))
		play_sound(weapon, -7.0)
		flash(muzzle, ray, 1.0 if int(spec.pellets) == 1 else 1.4)
		world.camera.kick(float(spec.get("kick", 0.012)))
		if hero_animator != null:
			hero_animator.play("fire")
		if coop_players != null:
			coop_players.fired()
		if ammo == 0:
			start_reload()

func buy_armor() -> void:
	if not active or paused:
		return
	if armor >= ARMOR_CAP or gold < 55:
		ui.notice("Броня уже полная" if armor >= ARMOR_CAP else "Для брони нужно 55 золота")
		return
	gold -= 55
	armor = minf(ARMOR_CAP, armor + 45)
	progress("armor")
	play_sound("build", -9.0)

func hurt_hero(amount: float, protection := 0.42) -> void:
	if amount <= 0.0 or hero_hp <= 0.0 or invincible > 0 or combat_paused():
		return
	if ability.id == "heavy" and ability.is_running():
		var before := minf(amount, armor + hero_hp)
		amount *= 1.0 - float(ability.effect.reduction)
		ability.award((before - minf(amount, armor + hero_hp)) / 5.0)
	var absorbed := minf(armor, amount)
	armor -= absorbed
	hero_hp = maxf(0, hero_hp - (amount - absorbed))
	invincible = protection
	play_sound("hit", -3.0)
	ui.hurt_flash(amount - absorbed)
	if hero_animator != null:
		if hero_hp <= 0:
			hero_animator.die()
		elif not hero_animator.is_playing("reload"):
			hero_animator.play("hit")

## Sound knowledge for an actual enemy hit, with unchanged damage/protection rules.
func enemy_hurt_hero(e: Enemy, amount: float, protection := 0.42) -> void:
	var audible := invincible <= 0 and not combat_paused()
	hurt_hero(amount, protection)
	if audible:
		detection.hear(e.detection_id, e.at, hero_at)

func hurt_camp(amount: float) -> void:
	if combat_paused():
		return
	if camp_hp <= 0:
		return
	var lost := minf(camp_hp, amount)
	camp_hp -= lost
	camp_enemy_damage += lost
	if camp_hp <= 0:
		detection.stop_target(&"camp")
	camp_shake = 0.18
	if camp_hp <= 0:
		ui.notice("Лагерь разрушен! Почини его у костра за золото")
		camp_warning = 3.2
	elif camp_warning <= 0:
		ui.notice("Лагерь под атакой")
		camp_warning = 3.2

func spawn_enemy(kind := "") -> void:
	var e := Enemy.new()
	var in_pack := kind == "" and pack_left > 0
	e.kind = kind if kind != "" else wave_kind()
	e.golden = kind == "" and float(night_mods.golden_share) > 0.0 and night_roll() < float(night_mods.golden_share)
	var p: Dictionary = Rules.ENEMIES[e.kind]
	var edge: int = group_edge if spawn_sides.has(group_edge) else spawn_sides[randi() % spawn_sides.size()]
	var bounds := Rules.WAVE_BOUNDS - Vector2(0.6, 0.6)
	var along := group_along + randf_range(-GROUP_SPREAD, GROUP_SPREAD)
	e.at = Vector2(bounds.x * (1 if edge == 0 else -1), clampf(along, -bounds.y, bounds.y)) if edge < 2 else Vector2(clampf(along, -bounds.x, bounds.x), bounds.y * (1 if edge == 2 else -1))
	if in_pack:
		e.at = bound(pack_from + Vector2(randf_range(-1.6, 1.6), randf_range(-1.6, 1.6)), 0.6)
	elif pack_left > 0:
		pack_from = e.at
	var index := night - 1
	e.hp = roundf((float(p.hp) + index * float(p.hp_step)) * (1.0 + index * 0.06 + maxi(0, night - 5) * 0.035))
	if e.kind == "mutant":
		e.hp = roundf(NightContext.mutant_hp(float(p.hp), night, base_level, weapons.size()))
	e.hp = roundf(e.hp * float(night_mods.enemy_hp) * (1.3 if e.golden else 1.0))
	e.speed = (float(p.speed) + index * float(p.speed_step)) * (1 + minf(0.28, index * 0.018)) / 40.0 * float(night_mods.enemy_speed)
	e.max_hp = e.hp
	e.max_armor = float(p.get("armor", 0))
	e.armor = e.max_armor
	e.damage = float(p.damage) * (1 + maxi(0, night - 3) * 0.045)
	e.radius = float(p.radius) / 40.0
	var terrain := world.terrain_near(e.at, e.at, 2.50)
	e.at = clip_ground_actor(e.at, e.radius, 0.0, 0.0, terrain, true)
	e.attack = randf_range(0, 0.45)
	e.step = randf_range(0, TAU)
	if randf() < FLANKERS:
		e.flank = randf_range(0.55, 1.0) * (1.0 if randf() < 0.5 else -1.0)
	e.strike_duration = float(p.get("strike", STRIKE_DURATION))
	e.strike_impact = float(p.get("impact", STRIKE_IMPACT))
	e.height = float(p.get("height", 1.73))
	e.node = place_model(p.get("model", e.kind), e.at)
	e.node.rotation.y = facing(e.at.direction_to(Vector2.ZERO))
	var size := float(p.get("scale", 1.0))
	e.node.scale = Vector3.ONE * size
	var clips: Array = ENEMY_ANIMATIONS[p.get("animation", "zombie")]
	e.anim = CrowdAnimator.attach(e.node, library_at(clips[0]), AnimationProfile.named(clips[1]),
		e.speed * ENEMY_MOVE_SCALE, e.step / TAU)
	# Zombies already stand on a blob shadow; skipping the sun's shadow pass halves their cost in a crowd.
	for mesh in e.node.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if e.anim == null:
		e.pose = ActorPose.new(e.node)
	if e.golden or p.has("glow"):
		glow(e.node, Color(1.0, 0.76, 0.22) if e.golden else p.glow)
	var shadow_size := e.radius * 2.65 / size
	world.add_shadow(e.node, Vector2(shadow_size, shadow_size * 0.76))
	e.bar = StatusBar.attach(e.node, float(p.get("bar", 2.0)) / size, float(p.get("bar_width", 0.62)) / size)
	if p.has("bar_bone"):
		e.bar.follow(e.node, p.bar_bone, float(p.get("bar_lift", 0.4)))
	show_enemy_bar(e)
	e.detection_id = detection.register(e)
	enemies.append(e)
	if p.get("boss", false):
		# A boss stops at the edge of the siege area and roars before it walks in.
		if e.anim != null and e.anim.has_role("scream"):
			e.hold = minf(BOSS_ROAR, e.anim.library.get_animation(e.anim.roles["scream"]).length)
			e.anim.play("scream", e.hold)
		e.jump_cooldown = e.hold + 2.0
		ui.notice("%s вышел на лагерь" % p.get("title", "Босс"))

func show_enemy_bar(e: Enemy) -> void:
	if e.bar != null:
		e.bar.set_displayed(e.hp < e.max_hp)
		e.bar.show_values(e.hp / maxf(e.max_hp, 1.0), e.armor / e.max_armor if e.max_armor > 0 else 0.0)

func step_enemies(delta: float) -> void:
	camp_warning = maxf(0, camp_warning - delta)
	detour_query_delay = maxf(0.0, detour_query_delay - delta)
	cache_targets()
	targets_cached = true
	for e in enemies:
		e.attack = maxf(0, e.attack - delta)
		e.jump_cooldown = maxf(0, e.jump_cooldown - delta)
		if e.pinning:
			advance_pin(e, delta)
			continue
		if e.strike_time >= 0:
			advance_enemy_strike(e, delta)
			continue
		if e.hold > 0:
			e.hold -= delta
			if e.anim != null:
				e.anim.move(0.0, delta)
				if e.windup:
					e.node.rotation.y = lerp_angle(e.node.rotation.y, facing(e.at.direction_to(hunt_target(e))), minf(1.0, delta * 8.0))
			continue
		var target := hunt_target(e)
		if try_enemy_jump(e, target):
			continue
		var goal := approach(e, target)
		if not e.detour_path.is_empty():
			if e.detour_goal.distance_squared_to(target) > 9.0:
				e.detour_path.clear()
			else:
				while e.detour_index < e.detour_path.size() and e.at.distance_squared_to(e.detour_path[e.detour_index]) < 0.16:
					e.detour_index += 1
					e.detour_distance = INF
				if e.detour_index == e.detour_path.size():
					e.detour_path.clear()
		var following_path := not e.detour_path.is_empty()
		var waypoint := e.detour_path[e.detour_index] if following_path else goal
		var heading := e.at.direction_to(waypoint)
		e.detour_time = maxf(-5.0, e.detour_time - delta)
		if e.detour_time > 0.0 and not following_path:
			heading = (heading + e.detour).normalized()
		var speed := e.speed * ENEMY_MOVE_SCALE * stalk(e, target)
		var previous := e.at
		var movement := terrain_movement(e.at + heading * speed * delta, e.radius, e.floor_height, e.floor_height + STEP_HEIGHT, true)
		e.at = planar(movement)
		e.floor_height = movement.y
		resolve_enemy_hits(e)
		var stride := previous.distance_to(e.at)
		# stuck is measured by ground gained on the target (jittering in a gap between two obstacles moves, but
		# gets nowhere); while stepping round something, by ground covered at all
		var gained := (e.at - previous).dot(heading) if e.detour_time > 0.0 else previous.distance_to(waypoint) - e.at.distance_to(waypoint)
		if following_path:
			var remaining := e.at.distance_to(waypoint)
			gained = minf(e.detour_distance, previous.distance_to(waypoint)) - remaining
			e.detour_distance = minf(e.detour_distance, remaining)
		watch_stuck(e, gained, speed * delta, target, heading, delta)
		e.step += stride * 4.05
		if e.anim != null:
			e.node.position = World.to_3d(e.at, e.floor_height)
			e.node.rotation.y = lerp_angle(e.node.rotation.y, facing(heading), minf(1.0, delta * 8.0))
			if e.strike_time < 0:
				e.anim.move(stride / maxf(delta, 0.0001), delta)
			continue
		e.node.position = World.to_3d(e.at, e.floor_height + absf(sin(e.step)) * 0.024)
		e.node.rotation = Vector3(0.086, facing(heading), 0.047 * cos(e.step))
		e.pose.step(e.step, minf(0.56, stride / maxf(delta * 3.8, 0.001)), -0.67 if e.at.distance_squared_to(target) < 2.7 else -0.14)
	targets_cached = false
	separate_enemies()
	for i in range(corpses.size() - 1, -1, -1):
		var body := corpses[i]
		body.life -= delta
		body.anim.move(0.0, delta)
		if body.life <= 0:
			body.node.queue_free()
			corpses.remove_at(i)

## Where a zombie heads for its target. Going for the hero, it aims where he is running to (up to
## LEAD_TIME ahead), and flankers swing out to one side while far off, so a crowd closes in from several
## directions instead of trailing behind him in one line.
const LEAD_TIME := 0.9
const FLANKERS := 0.4                   # share of a wave that comes round the side
const FLANK_REACH := 7.0
func approach(e: Enemy, target: Vector2) -> Vector2:
	if target != hero_at:
		return target
	var distance := e.at.distance_to(target)
	if distance < 2.2:
		return target
	var goal := target + move_velocity * minf(LEAD_TIME, distance / maxf(e.speed, 0.5)) * 0.7
	if e.flank != 0.0 and distance > 4.0:
		var side := e.at.direction_to(target).orthogonal()
		goal += side * e.flank * minf(FLANK_REACH, (distance - 4.0) * 0.6)
	return goal

## Pressed against something while walking (well under STUCK_SHARE of its step for STUCK_TIME): it steps
## sideways for DETOUR_TIME. Stuck again soon after a detour, it keeps going the same way (a long wall);
## blocked while stepping sideways, it turns to the other side (a corner).
const STUCK_SHARE := 0.3
const STUCK_TIME := 0.35
const DETOUR_TIME := 0.9
var detour_query_delay := 0.0

func watch_stuck(e: Enemy, moved: float, wanted: float, target: Vector2, heading: Vector2, delta: float) -> void:
	if e.strike_time >= 0.0 or wanted <= 0.0001 or e.at.distance_squared_to(target) < 4.0:
		e.stuck = 0.0
		return
	if moved >= wanted * STUCK_SHARE:
		e.stuck = maxf(0.0, e.stuck - delta)
		return
	e.stuck += delta
	if e.stuck < STUCK_TIME:
		return
	e.stuck = 0.0
	var following_path := not e.detour_path.is_empty()
	e.detour_path.clear()
	var side := heading.orthogonal()
	var detouring := e.detour_time > 0.0
	var recent_detour := e.detour_time > -1.5 and e.detour != Vector2.ZERO
	if detouring:
		side = -e.detour.normalized()
	elif recent_detour:
		side = e.detour.normalized()
	elif e.flank < 0.0 or (e.flank == 0.0 and randf() < 0.5):
		side = -side
	e.detour = side * 1.6
	e.detour_time = DETOUR_TIME
	# Follow the face of a building until the corner, including on wide cabin bodies.
	var clearance := e.radius + 0.10
	var wall_tangent := Vector2.ZERO
	var wall_alignment := INF
	for item in world.terrain_near(e.at, e.at, 2.1):
		if item is World.TerrainBox and not item.walkable and item.blocks_actor(e.at, e.floor_height, 0.0) and item.overlaps(e.at, clearance):
			var tangent: Vector2 = item.wall_tangent(e.at)
			var alignment := absf(tangent.dot(heading))
			if alignment < wall_alignment:
				wall_tangent = tangent
				wall_alignment = alignment
	if wall_tangent == Vector2.ZERO:
		return
	# Reuse the squad grid when a building blocks pursuit. The shared cooldown bounds the search cost.
	if (not following_path and target.distance_squared_to(e.at) < 256.0
			and detour_query_delay <= 0.0 and not squad.navigation_dirty):
		detour_query_delay = 0.15
		e.detour_path = squad.path_between(e.at, target, false)
		e.detour_goal = target
		e.detour_index = 0
		e.detour_distance = INF
		if e.detour_path.size() > 1:
			e.detour_time = 0.0
			return
		e.detour_path.clear()
	var forward := wall_tangent.dot(heading)
	var previous_side := wall_tangent.dot(side)
	var preference := previous_side if (recent_detour and absf(previous_side) >= 0.15) or absf(forward) < 0.15 else forward
	var follow := wall_tangent if preference >= 0.0 else -wall_tangent
	e.detour = follow * 2.6
	e.detour_time = 3.2

## Enemies keep apart: each overlapping pair is pushed out along the line between them, the lighter one
## (smaller radius) more. A grid of SEPARATION_CELL squares keeps it to near neighbours.
const SEPARATION_CELL := 1.6
var separation_grid := {}
func separate_enemies() -> void:
	separation_grid.clear()
	for i in enemies.size():
		var e := enemies[i]
		if e.strike_move == "jump_attack" and e.strike_time >= 0.0:
			continue                            # in the air
		var key := Vector2i(floori(e.at.x / SEPARATION_CELL), floori(e.at.y / SEPARATION_CELL))
		if separation_grid.has(key):
			separation_grid[key].append(i)
		else:
			separation_grid[key] = [i]
	for key: Vector2i in separation_grid:
		var here: Array = separation_grid[key]
		for dx in [0, 1]:
			for dy in [-1, 0, 1]:
				if dx == 0 and dy < 0:
					continue                    # each pair of cells once
				var other_key := key + Vector2i(dx, dy)
				if not separation_grid.has(other_key):
					continue
				var there: Array = separation_grid[other_key]
				var same: bool = dx == 0 and dy == 0
				for a in here.size():
					for b in (range(a + 1, there.size()) if same else range(there.size())):
						part(enemies[here[a]], enemies[there[b]])
	for e in enemies:
		if e.node != null and e.strike_time < 0.0 and not e.pinning:
			e.node.position = World.to_3d(e.at, e.node.position.y)

func part(a: Enemy, b: Enemy) -> void:
	var reach := (a.radius + b.radius) * 0.92
	var offset := b.at - a.at
	var distance := offset.length_squared()
	if distance >= reach * reach:
		return
	var length := sqrt(distance)
	var normal := offset / length if length > 0.0001 else Vector2.from_angle(randf() * TAU)
	var overlap := reach - length
	var weight_a := b.radius * b.radius
	var weight_b := a.radius * a.radius
	var share := weight_a / (weight_a + weight_b)
	# a zombie mid-blow, roaring or holding the hero down stands its ground: the other one gives way
	var fixed_a := a.pinning or a.hold > 0.0 or a.strike_time >= 0.0
	var fixed_b := b.pinning or b.hold > 0.0 or b.strike_time >= 0.0
	if fixed_a and fixed_b:
		return
	if fixed_a:
		share = 0.0
	elif fixed_b:
		share = 1.0
	a.at = bound(a.at - normal * overlap * share, a.radius)
	b.at = bound(b.at + normal * overlap * (1.0 - share), b.radius)

## What step_enemies looks up for every enemy, gathered once a tick: the night's focus, the fighters, and the
## buildings worth a zombie's attention (not gates) with their pull. Whatever falls during the tick (a building
## broken, a fighter down) is still checked where it is used, so the picks are the same as without the cache.
var targets_cached := false
var hunt_fighters: Array = []
var hunt_buildings: Array[Building] = []
var hunt_pull := PackedFloat32Array()
var hero_focus := 1.0
var camp_focus := 1.0
var camp_now: CampLevel

func cache_targets() -> void:
	hero_focus = float(night_mods.hero_focus)
	camp_focus = float(night_mods.camp_focus)
	camp_now = camp_level()
	hunt_fighters = squad.fighters.duplicate()
	hunt_buildings.clear()
	hunt_pull.clear()
	for b in buildings:
		if b.kind != "gate":
			hunt_buildings.append(b)
			hunt_pull.append((0.72 if b.kind == "wall" else 0.5) / camp_focus)

func enemy_target(at: Vector2) -> Vector2:
	if not targets_cached:
		cache_targets()
	var target := hero_at
	# blood night: the hero looks closer than he is; siege: the camp and its buildings do
	var best := at.distance_squared_to(hero_at) / hero_focus
	for unit in hunt_fighters:
		if unit.down <= 0 and at.distance_squared_to(unit.at) < best:
			best = at.distance_squared_to(unit.at)
			target = unit.at
	var camp_distance := at.length_squared() * 0.46 / camp_focus
	if camp_hp > 0 and camp_distance < minf(best, 324.0 * camp_focus):
		best = camp_distance
		target = Vector2.ZERO
	var building_cap := 110.25 * camp_focus
	for i in hunt_buildings.size():
		var b := hunt_buildings[i]
		if b.hp <= 0:
			continue
		var distance := at.distance_squared_to(b.at) * hunt_pull[i]
		if distance < minf(best, building_cap):
			best = distance
			target = b.at
	return target

func resolve_enemy_hits(e: Enemy) -> void:
	# The camp's plate is solid for enemies: touching it is attacking the camp.
	var camp := camp_now if targets_cached else camp_level()
	if camp_hp > 0 and camp.plate_distance(e.at) < e.radius:
		e.at = camp.push_off_plate(e.at, e.radius)
		start_enemy_strike(e, "camp")
	else:
		# a building further than its widest corner (a wall's, 0.89 m) plus the enemy cannot push it
		var near := pow(e.radius + 0.9, 2)
		for b in buildings:
			if e.at.distance_squared_to(b.at) > near:
				continue
			var safe := push_building(e.at, e.radius, b)
			if safe == e.at:
				continue
			e.at = safe
			start_enemy_strike(e, "building", b)
			break
	if absf(hero_altitude() - e.floor_height) < 0.66 and e.at.distance_squared_to(hero_at) < pow(e.radius + PLAYER_RADIUS, 2):
		e.at = push_circle(e.at, hero_at, e.radius + PLAYER_RADIUS)   # it stops at the hero, not inside him
		start_enemy_strike(e, "hero")
		return
	var touch := pow(e.radius + Squad.RADIUS, 2)
	for unit in squad.fighters:
		if unit.down <= 0 and absf(unit.floor_height - e.floor_height) < 0.66 and e.at.distance_squared_to(unit.at) < touch:
			e.at = push_circle(e.at, unit.at, e.radius + Squad.RADIUS)
			start_enemy_strike(e, "fighter")
			if e.strike_kind == "fighter":
				e.strike_fighter = unit
			break

func start_enemy_strike(e: Enemy, kind: String, building: Building = null) -> void:
	if e.attack > 0 or e.strike_time >= 0:
		return
	var p: Dictionary = Rules.ENEMIES[e.kind]
	e.attack = float(p.attack) / float(night_mods.attack_rate)
	e.strike_time = 0
	e.strike_kind = kind
	e.strike_building = building
	e.strike_move = "strike"
	var moves: Dictionary = p.get("moves", {})
	if moves.has("swipe") and randf() < float(p.get("swipe_chance", 0.0)) and e.anim != null and e.anim.has_role("swipe"):
		e.strike_move = "swipe"
	if moves.has(e.strike_move):
		e.strike_duration = float(moves[e.strike_move].duration)
		e.strike_impact = float(moves[e.strike_move].impact)
	if e.anim != null:
		# The clip may run longer than the game's strike window; it never changes when damage lands.
		var role := e.strike_move
		var length := e.anim.library.get_animation(e.anim.roles[role]).length if e.anim.has_role(role) else 0.0
		e.anim.play(role, maxf(e.strike_duration, length / e.anim.profile.max_time_scale) if role == "strike" else e.strike_duration)

## Boss leap: at a hero or fighter between the move's min and max range, when its cooldown is over.
func try_enemy_jump(e: Enemy, target: Vector2) -> bool:
	var moves := e.moves
	if not moves.has("jump_attack") or e.jump_cooldown > 0 or e.anim == null or not e.anim.has_role("jump_attack"):
		return false
	var jump: Dictionary = moves.jump_attack
	var is_living := target == hero_at
	for unit in squad.fighters:
		if squad.active(unit) and unit.at == target:
			is_living = true
	var distance := e.at.distance_to(target)
	if e.windup:
		# the scream is over: pounce if the prey is still about in range, else give up and hunt on
		e.windup = false
		if not is_living or distance > float(jump.max) + 1.5:
			e.jump_cooldown = 1.0
			return false
	elif not is_living or distance < float(jump.min) or distance > float(jump.max):
		return false
	elif jump.has("windup") and e.anim.has_role("scream"):
		# the hunter's screech before it leaps: it stops, faces the prey, and the shooter has a moment
		e.windup = true
		e.hold = float(jump.windup)
		e.anim.gait = ""
		e.anim.play("scream", e.hold)
		e.node.rotation.y = facing(e.at.direction_to(target))
		if e.at.distance_squared_to(hero_at) < 400:
			play_sound("phase", -14.0)
			detection.hear(e.detection_id, e.at, hero_at)
		return true
	e.jump_cooldown = float(jump.cooldown)
	e.strike_time = 0
	e.strike_kind = "jump"
	detection.airborne[e.detection_id] = true
	e.strike_move = "jump_attack"
	e.strike_duration = float(jump.duration)
	e.strike_impact = float(jump.impact)
	e.jump_from = e.at
	if e.anim.gait != "":
		e.anim.gait = ""
	# land just short of the target, so the blow lands around it and not inside it
	e.jump_to = bound(target - e.at.direction_to(target) * (e.radius * 0.6), e.radius)
	e.anim.play("jump_attack", e.strike_duration)
	return true

func advance_enemy_strike(e: Enemy, delta: float) -> void:
	if e.strike_kind == "jump":
		advance_enemy_jump(e, delta)
		return
	var target := Vector2.ZERO
	if e.strike_kind == "hero":
		target = hero_at
	elif e.strike_kind == "fighter" and e.strike_fighter != null:
		target = e.strike_fighter.at
	elif e.strike_building != null:
		target = e.strike_building.at
	var heading := e.at.direction_to(target)
	var before := e.strike_time
	e.strike_time += delta
	var phase_fraction := e.strike_time / e.strike_duration
	var drive := smoothstep(0.24, 0.48, phase_fraction) * (1.0 - smoothstep(0.52, 0.95, phase_fraction))
	if e.anim != null:
		e.node.position = World.to_3d(e.at + heading * (0.1 * drive), e.floor_height)
		e.node.rotation.y = lerp_angle(e.node.rotation.y, facing(heading), minf(1.0, delta * 10.0))
		e.anim.move(0.0, delta)
	else:
		e.node.position = World.to_3d(e.at + heading * (0.15 * drive), e.floor_height - 0.05 * drive)
		e.node.rotation = Vector3(0.06 + drive * 0.22, facing(heading), 0.0)
		e.pose.strike(phase_fraction)
	if before < e.strike_impact and e.strike_time >= e.strike_impact:
		land_enemy_strike(e, target)
	if e.strike_time >= e.strike_duration:
		detection.stop_attack(e.detection_id)
		e.strike_time = -1.0
		e.strike_building = null
		e.strike_fighter = null

func advance_enemy_jump(e: Enemy, delta: float) -> void:
	var jump: Dictionary = Rules.ENEMIES[e.kind].moves.jump_attack
	var before := e.strike_time
	e.strike_time += delta
	var flight := smoothstep(float(jump.takeoff), e.strike_impact, e.strike_time)
	e.at = e.jump_from.lerp(e.jump_to, flight)
	if e.anim != null:
		e.node.position = World.to_3d(e.at, e.floor_height)
		e.node.rotation.y = lerp_angle(e.node.rotation.y, facing(e.jump_from.direction_to(e.jump_to)), minf(1.0, delta * 10.0))
		e.anim.move(0.0, delta)
	if before < e.strike_impact and e.strike_time >= e.strike_impact:
		land_enemy_jump(e, jump)
	if e.strike_time >= e.strike_duration:
		detection.airborne.erase(e.detection_id)
		detection.stop_attack(e.detection_id)
		e.strike_time = -1.0
		e.attack = maxf(e.attack, 0.4)

## Landing: everything within reach takes the blow; a hero in the air dodges it.
func land_enemy_jump(e: Enemy, jump: Dictionary) -> void:
	var terrain := terrain_movement(e.at, e.radius, e.floor_height, e.floor_height + STEP_HEIGHT, true)
	e.at = planar(terrain)
	e.floor_height = terrain.y
	if jump.has("pin") and can_pin(e, float(jump.reach)):
		start_pin(e, jump)
		return
	if camp_level().plate_distance(e.at) < e.radius:
		e.at = camp_level().push_off_plate(e.at, e.radius)
	for b in buildings:
		e.at = push_building(e.at, e.radius, b)
	e.node.position = World.to_3d(e.at, e.floor_height)
	var reach := float(jump.reach)
	var damage := e.damage * float(jump.damage)
	hit_around(e, reach, damage, float(jump.push), false)
	var p: Dictionary = Rules.ENEMIES[e.kind]
	for b in buildings:
		if b.hp > 0 and push_building(e.at, reach, b) != e.at:
			hurt_building(b, damage * float(p.building) * 0.5)
			b.shake = 0.24
			if b.hp > 0:
				detection.attack(e.detection_id, StringName("building_%d" % b.get_instance_id()), b.at, e.at)
			else:
				detection.stop_target(StringName("building_%d" % b.get_instance_id()))
	if camp_hp > 0 and camp_level().plate_distance(e.at) < reach:
		hurt_camp(damage * float(p.building) * 0.4)
		if camp_hp > 0:
			detection.attack(e.detection_id, &"camp", Vector2.ZERO, e.at)
		else:
			detection.stop_target(&"camp")
	spark(e.at, 0.15, 0.5)
	if e.at.distance_squared_to(hero_at) < 196:
		play_sound("hit", -8.0)
		detection.hear(e.detection_id, e.at, hero_at)

## Hero and fighters within `reach` of a boss (in front of it only when `front_only`) take the blow.
func hit_around(e: Enemy, reach: float, damage: float, push: float, front_only: bool) -> void:
	var ahead := Vector2(sin(e.node.rotation.y), cos(e.node.rotation.y))
	var hero_close := e.at.distance_squared_to(hero_at) <= pow(reach + PLAYER_RADIUS, 2)
	if hero_close and absf(hero_altitude() - e.floor_height) < 0.66 and (not front_only or ahead.dot(e.at.direction_to(hero_at)) > -0.1):
		hero_at = resolve_hero(hero_at + e.at.direction_to(hero_at) * push)
		enemy_hurt_hero(e, damage)
	for unit in squad.fighters:
		if not squad.active(unit) or e.at.distance_squared_to(unit.at) > pow(reach + Squad.RADIUS, 2):
			continue
		if front_only and ahead.dot(e.at.direction_to(unit.at)) <= -0.1:
			continue
		squad.hurt(self, unit, damage)
		spark(e.at.lerp(unit.at, 0.5), 1.0, 0.1)

## Who a hunter goes after: the nearest living one (hero or fighter) within its "hunts" range, the camp and
## buildings only when nobody is near. Other enemies take the usual target.
func hunt_target(e: Enemy) -> Vector2:
	var reach := e.hunts
	if reach <= 0.0:
		return enemy_target(e.at)
	var target := enemy_target(e.at)
	var best := reach * reach
	if pinned_by == null and e.at.distance_squared_to(hero_at) < best:
		best = e.at.distance_squared_to(hero_at)
		target = hero_at
	for unit in squad.fighters:
		if squad.active(unit) and e.at.distance_squared_to(unit.at) < best:
			best = e.at.distance_squared_to(unit.at)
			target = unit.at
	return target

## Speed factor for this step, and the hunter's crawl: between the "stalk" range's min and max from its prey it
## creeps in on the running-crawl clip, beyond and right next to it runs on its feet.
func stalk(e: Enemy, target: Vector2) -> float:
	var moves := e.moves
	if not moves.has("stalk") or e.anim == null:
		return 1.0
	var band: Dictionary = moves.stalk
	var distance := e.at.distance_to(target)
	var creeping := distance >= float(band.min) and distance <= float(band.max) and target != Vector2.ZERO
	e.anim.gait = "crawl" if creeping and e.anim.has_role("crawl") else ""
	return float(band.speed) if creeping else 1.0

## A pounce pins the hero when it comes down within reach of him, on the ground, and nobody holds him already.
func can_pin(e: Enemy, reach: float) -> bool:
	return pinned_by == null and hero_hp > 0 and absf(hero_altitude() - e.floor_height) < 0.66 and not combat_paused() \
		and e.at.distance_squared_to(hero_at) <= pow(reach + e.radius + PLAYER_RADIUS, 2)

## The hunter knocks the hero down and gnaws at him: the hero lies on his death clip (kneels with the
## pistol pack, which has none), the hunter crouches over
## him on the ground stretch of "zombie biting". Damage ticks every "tick" s for up to "pin" s.
func start_pin(e: Enemy, jump: Dictionary) -> void:
	detection.airborne.erase(e.detection_id)
	pinned_by = e
	pin_left = float(jump.pin)
	pin_tick = 0.25
	e.pinning = true
	e.strike_time = -1.0
	e.windup = false
	var from := hero_at.direction_to(e.jump_from) if hero_at.distance_squared_to(e.jump_from) > 0.01 else Vector2.UP
	e.at = hero_at + from * (e.radius + 0.12)
	e.floor_height = hero_floor
	e.node.position = World.to_3d(e.at, e.floor_height)
	e.node.rotation.y = facing(e.at.direction_to(hero_at))
	if e.anim != null:
		e.anim.play("maul", pin_left + 0.4, MAUL_FROM, 1.0)
	firing = false
	shoulder_aim = false
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	jump_speed = 0.0
	set_build_mode(false)
	direction = hero_at.direction_to(e.at)
	hero_model.rotation.y = facing(direction)
	if hero_animator != null:
		hero_animator.knock_down()
	enemy_hurt_hero(e, e.damage * float(jump.damage), 0.0)
	spark(hero_at, 0.3, 0.35)
	ui.notice("Охотник повалил тебя! Жми «Прыжок», чтобы вырваться" if ui.has_touch else "Охотник повалил тебя! Жми F или пробел, чтобы вырваться")

func advance_pin(e: Enemy, delta: float) -> void:
	var jump: Dictionary = Rules.ENEMIES[e.kind].moves.jump_attack
	e.node.position = World.to_3d(e.at, e.floor_height)
	if e.anim != null:
		e.anim.move(0.0, delta)
	pin_left -= delta
	pin_tick -= delta
	if pin_tick <= 0.0:
		pin_tick = float(jump.tick)
		enemy_hurt_hero(e, e.damage * float(jump.pin_damage), 0.0)
		spark(hero_at.lerp(e.at, 0.4), 0.35, 0.12)
	if pin_left <= 0.0 or hero_hp <= 0:
		release_pin()

## Each press of the break-free keys while pinned takes "struggle" s off the pin. True when it was used up so.
func struggle() -> bool:
	if pinned_by == null or not active or paused:
		return false
	pin_left -= float(Rules.ENEMIES[pinned_by.kind].moves.jump_attack.struggle)
	hero_model.rotation.y += randf_range(-0.12, 0.12)
	if pin_left <= 0.0:
		release_pin()
	return true

## Ends a pin (the hunter died, the time ran out, the hero broke free, the camp upgrade started). A living
## hunter is thrown off and gets up on the end of its biting clip; the hero gets up, briefly untouchable.
func release_pin(alive := true) -> void:
	var e := pinned_by
	if e == null:
		return
	pinned_by = null
	pin_left = 0.0
	e.pinning = false
	if alive and e.hp > 0:
		var jump: Dictionary = Rules.ENEMIES[e.kind].moves.jump_attack
		var away := hero_at.direction_to(e.at) if hero_at.distance_squared_to(e.at) > 0.0001 else Vector2.UP
		e.at = bound(e.at + away * 1.1, e.radius)
		if camp_level().plate_distance(e.at) < e.radius:
			e.at = camp_level().push_off_plate(e.at, e.radius)
		for b in buildings:
			e.at = push_building(e.at, e.radius, b)
		e.node.position = World.to_3d(e.at, e.floor_height)
		e.jump_cooldown = float(jump.cooldown)
		e.attack = maxf(e.attack, 1.0)
		if e.anim != null and e.anim.has_role("maul"):
			var length := e.anim.library.get_animation(e.anim.roles["maul"]).length
			e.hold = maxf(0.0, length - MAUL_RISE)
			e.anim.play("maul", e.hold, MAUL_RISE)
	if hero_hp > 0:
		invincible = maxf(invincible, 0.9)
		if hero_animator != null:
			hero_animator.revive()

func land_enemy_strike(e: Enemy, target: Vector2) -> void:
	var p: Dictionary = Rules.ENEMIES[e.kind]
	var move: Dictionary = p.get("moves", {}).get(e.strike_move, {})
	var damage_scale := float(move.get("damage", 1.0))
	if e.strike_move == "swipe" and e.strike_kind in ["hero", "fighter"]:
		hit_around(e, float(move.reach), e.damage * damage_scale, float(move.push), true)
		return
	if e.strike_kind == "hero":
		if absf(hero_altitude() - e.floor_height) < 0.66 and e.at.distance_squared_to(hero_at) <= pow(e.radius + PLAYER_RADIUS + 0.22, 2):
			hero_at = resolve_hero(hero_at + e.at.direction_to(hero_at) * float(move.get("push", p.get("push", 0.16))))
			enemy_hurt_hero(e, e.damage * damage_scale)
		return
	if e.strike_kind == "fighter":
		var unit = e.strike_fighter
		if (unit != null and squad.active(unit) and absf(unit.floor_height - e.floor_height) < 0.66
				and e.at.distance_squared_to(unit.at) <= pow(e.radius + Squad.RADIUS + 0.22, 2)):
			squad.hurt(self, unit, e.damage * damage_scale)
			spark(e.at.lerp(unit.at, 0.5), 1.0, 0.1)
		return
	var damage := e.damage * damage_scale * float(p.building)
	if e.strike_kind == "camp" and camp_hp > 0 and camp_level().plate_distance(e.at) <= e.radius + 0.22:
		hurt_camp(damage * 0.82)
		if camp_hp > 0:
			detection.attack(e.detection_id, &"camp", Vector2.ZERO, e.at)
		else:
			detection.stop_target(&"camp")
	elif e.strike_building != null and push_building(e.at, e.radius + 0.22, e.strike_building) != e.at:
		hurt_building(e.strike_building, damage)
		e.strike_building.shake = 0.18
		if e.strike_building.hp > 0:
			detection.attack(e.detection_id, StringName("building_%d" % e.strike_building.get_instance_id()), e.strike_building.at, e.at)
		else:
			detection.stop_target(StringName("building_%d" % e.strike_building.get_instance_id()))
	else:
		return
	spark(e.at.lerp(target, 0.45), 0.68, 0.12)
	if e.at.distance_squared_to(hero_at) < 144:
		play_sound("hit", -18.0)
		detection.hear(e.detection_id, e.at, hero_at)

func damage_enemy(e: Enemy, amount: float, by_player := false) -> void:
	if e.hp <= 0:
		return
	var absorbed := minf(e.armor, amount)
	e.armor -= absorbed
	e.hp = maxf(0, e.hp - (amount - absorbed))
	if amount > 0:
		detection.damaged(e.detection_id, by_player)
	var bullet_time_hit := by_player and amount > 0.0 and ability.id == "ranger" and ability.is_running()
	show_enemy_bar(e)
	if e.hp == 0:
		var index := enemies.find(e)
		if index >= 0:
			if by_player and amount > 0.0:
				kill_streak += 1
				kill_streak_left = KILL_STREAK_WINDOW
			kill_enemy(index, e)
			if bullet_time_hit:
				ability.award(12.0)
			return
	if bullet_time_hit:
		ability.award(2.0)

func kill_enemy(index: int, e: Enemy) -> void:
	detection.remove(e.detection_id)
	if e == pinned_by:
		release_pin(false)
	var p: Dictionary = Rules.ENEMIES[e.kind]
	kills += 1
	var reward := nights.context.reward if nights.context != null else 1.0
	score += roundi(int(p.score) * float(night_mods.score) * reward * (3.0 if e.golden else 1.0))
	spark(e.at, 0.9, 0.27)
	var chance := minf(1.0, float(p.loot) * float(night_mods.loot_chance) * (2.0 if e.golden else 1.0))
	var pay := float(night_mods.loot_amount) * reward * (2.0 if e.golden else 1.0)
	# The loot goes straight to the hero (no coins to run after in the middle of a wave).
	pay *= 1.0 + perk_value("looter")
	var paid := 0
	for roll in int(p.get("loot_rolls", 1)) + (3 if e.golden else 0):
		if randf() <= chance:
			var coin := 1
			if night >= 7 and randf() < 0.22:
				coin += 1
			# night rewards: the fraction pays out as a chance of one more coin, so x1.3 is 30 % more on average
			var amount := coin * pay
			paid += maxi(1, floori(amount) + (1 if randf() < amount - floorf(amount) else 0))
			coins_paid += 1
	if paid > 0:
		gold += paid
		if gold_sound <= 0.0:
			gold_sound = 0.12
			play_sound("gold", -13.0)
	enemies.remove_at(index)
	if e.bar != null:
		e.bar.queue_free()
		e.bar = null
	if e.anim != null and e.anim.has_role("dead"):
		# The body plays its death clip and fades from the game logic at once: no hits, no collisions.
		var body := Corpse.new()
		body.node = e.node
		body.anim = e.anim
		body.life = maxf(CORPSE_TIME, e.anim.library.get_animation(e.anim.roles["dead"]).length - e.anim.profile.death_start + 0.5)
		e.anim.die(["dead", "dying"].pick_random() if e.anim.has_role("dying") else "dead")
		corpses.append(body)
	else:
		e.node.queue_free()

func make_building(kind: String, at: Vector2) -> void:
	var b := Building.new()
	b.kind = kind
	b.at = at
	b.max_hp = float(Rules.BUILDINGS[kind].hp)
	b.hp = b.max_hp
	b.node = Node3D.new()
	field.add_child(b.node)
	b.node.position = World.to_3d(at)
	world.add_shadow(b.node, Vector2(1.44, 0.98))
	update_building_model(b)
	buildings.append(b)
	squad.navigation_dirty = true

func update_building_model(b: Building) -> void:
	if is_instance_valid(b.model):
		b.model.queue_free()
	var id := b.kind
	if id in ["wall", "gate"]:
		id += "_%d" % b.level
	elif id == "medic":
		id = "medic_post"
	b.model = world.instance_model(id)
	b.node.add_child(b.model)
	if b.kind in ["medic", "turret"]:
		b.model.scale *= 1.0 + (b.level - 1) * 0.055

func step_buildings(delta: float) -> void:
	camp_shake = maxf(0, camp_shake - delta)
	if is_instance_valid(camp_model):
		camp_model.rotation.z = sin(camp_shake * 78.0) * camp_shake * 0.03
	for i in range(buildings.size() - 1, -1, -1):
		var b := buildings[i]
		if b.hp <= 0:
			spark(b.at, 0.5, 0.37)
			b.node.queue_free()
			buildings.remove_at(i)
			squad.navigation_dirty = true
			continue
		b.shake = maxf(0, b.shake - delta)
		b.model.rotation.z = sin(b.shake * 78.0) * b.shake * 0.38
		if b.kind != "turret":
			continue
		b.cooldown = maxf(0, b.cooldown - delta)
		if b.cooldown <= 0 and projectiles.size() < Rules.MAX_PROJECTILES:
			var target := nearest_target(b.at, (270 + b.level * 42) / 40.0, b, 0.22)
			if target == null:
				b.cooldown = SEARCH_AGAIN
				continue
			var heading := b.at.direction_to(target.at)
			b.model.rotation.y = facing(heading)
			b.cooldown = maxf(0.52, 1.18 - b.level * 0.13)
			# Turrets fire level from the barrel; at an enemy lower than that they tilt down onto it.
			var tilt := minf(0.0, (aim_height(target, TURRET_HEIGHT) - TURRET_HEIGHT) / maxf(0.4, b.at.distance_to(target.at)))
			make_projectile(b.at, heading, (520 + b.level * 45) / 40.0, 1.05, 10 + b.level * 8, b, tilt)
			if b.at.distance_squared_to(hero_at) < 225:
				play_sound("turret", -15.0)

func contextual_action() -> void:
	if struggle():
		return
	if not active or paused:
		return
	if build_mode:
		set_build_mode(false)
		return
	if can_repair_camp():
		repair_camp()
		return
	var b := nearby_building()
	if b != null:
		interact(b)
	else:
		set_build_mode(true)

func interact_nearby() -> void:
	if struggle():
		return
	if not active or paused:
		return
	if can_repair_camp():
		repair_camp()
		return
	var b := nearby_building()
	if b == null:
		ui.notice("Подойди ближе к постройке")
	else:
		interact(b)

## At the fire with the camp damaged (or broken): E, the gamepad's Y and the touch button mend it first.
func can_repair_camp() -> bool:
	return camp_hp < camp_max_hp and not controls_locked and camp_level() != null 		and hero_at.distance_to(camp_level().interact_point()) <= BASE_REACH

## HP one press mends and what it costs.
func camp_repair() -> Vector2i:
	var rate: float = ability.stats.repair if engineer_in_run() else 1.0
	var amount := minf(camp_max_hp - camp_hp, (CAMP_REPAIR_HP + CAMP_REPAIR_LEVEL_HP * (base_level - 1)) * rate)
	return Vector2i(ceili(amount), repair_cost(amount / CAMP_REPAIR_PER_GOLD))

func repair_cost(price: float) -> int:
	var discount: float = ability.stats.discount if engineer_in_run() else 0.0
	return maxi(1, ceili(price * (1.0 - discount)))

func repair_camp() -> void:
	if not active or paused or not can_repair_camp():
		return
	var repair := camp_repair()
	if gold < repair.y:
		ui.notice("Для ремонта лагеря нужно %d золота" % repair.y)
		return
	var was_broken := camp_hp <= 0
	gold -= repair.y
	var restored := minf(float(repair.x), camp_max_hp - camp_hp)
	camp_hp += restored
	repaired += 1
	progress("repair")
	ui.notice("Лагерь восстановлен" if was_broken else ("Лагерь отремонтирован" if camp_hp >= camp_max_hp else "Лагерь %d / %d" % [ceili(camp_hp), int(camp_max_hp)]))
	camp_enemy_damage -= credit_repair(restored, camp_enemy_damage)
	play_sound("build", -8.0)

func nearby_building() -> Building:
	return building_near(hero_at, 2.65)

func building_near(at: Vector2, radius: float) -> Building:
	var best := radius * radius
	var result: Building
	for b in buildings:
		var distance := at.distance_squared_to(b.at)
		if b.hp > 0 and distance < best:
			best = distance
			result = b
	return result

func interact(b: Building) -> void:
	if not active or paused or controls_locked or b.hp <= 0.0:
		return
	var spec: Dictionary = Rules.BUILDINGS[b.kind]
	var missing := b.max_hp - b.hp
	var repair := missing > 0
	if not repair and b.level >= int(spec.level_cap):
		ui.notice("У постройки максимальный уровень")
		return
	var cost := building_repair_cost(b) if repair else int(spec.upgrade) + b.level * int(spec.upgrade_step)
	if gold < cost:
		ui.notice("Нужно %d золота" % cost)
		return
	gold -= cost
	if repair:
		var restored := building_repair_hp(b)
		b.hp += restored
		repaired += 1
		progress("repair")
		ui.notice("Постройка отремонтирована")
		b.enemy_damage -= credit_repair(restored, b.enemy_damage)
	else:
		b.level += 1
		b.max_hp += float(spec.hp_step)
		b.hp = b.max_hp
		b.enemy_damage = 0.0
		upgraded += 1
		progress("upgrade")
		update_building_model(b)
		ui.notice("%s · уровень %d" % [spec.title, b.level])
		award_construction()
	play_sound("build", -8.0)

func hurt_building(b: Building, amount: float) -> void:
	if b.hp > 0.0:
		var lost := minf(b.hp, amount)
		b.hp -= lost
		b.enemy_damage += lost

func building_repair_hp(b: Building) -> float:
	var rate: float = ability.stats.repair if engineer_in_run() else 1.0
	return minf(b.max_hp - b.hp, (34.0 + b.level * 11.0) * rate)

func building_repair_cost(b: Building) -> int:
	return repair_cost((b.max_hp - b.hp) / 44.0)

func credit_repair(restored: float, enemy_damage: float) -> float:
	var eligible := minf(restored, enemy_damage)
	if engineer_in_run():
		ability.award(eligible / 10.0)
	return eligible

func set_build_mode(value: bool) -> void:
	build_mode = value
	firing = false
	update_preview()
	ui.refresh()

func choose_building(kind: String) -> void:
	build_kind = kind
	set_build_mode(true)

func update_preview() -> void:
	preview.visible = build_mode
	if preview.visible:
		var at := aiming_point.snapped(Vector2.ONE * Rules.GRID)
		preview.position = World.to_3d(at, 0.015)
		var valid := can_build(at) and gold >= int(Rules.BUILDINGS[build_kind].cost)
		preview_material.albedo_color = Color(0.61, 0.80, 0.44, 0.64) if valid else Color(0.95, 0.32, 0.25, 0.64)

func can_build(at: Vector2) -> bool:
	if buildings.size() >= Rules.MAX_BUILDINGS or at.abs() != at.abs().min(Rules.BOUNDS - Vector2.ONE * 1.5):
		return false
	if at.distance_squared_to(hero_at) > pow(BUILD_REACH + Rules.GRID * 0.75, 2):
		return false
	var compact := build_kind in ["wall", "gate"]
	if at.distance_squared_to(hero_at) < pow(0.875 if compact else 1.075, 2):
		return false
	if camp_level().footprint.grow(1.0 if compact else 1.2).has_point(at):
		return false
	if World.near_building(at, 0.0, World.SCENERY_BUILDINGS):
		return false
	for b in buildings:
		if b.hp > 0:
			var offset := (b.at - at).abs()
			if maxf(offset.x, offset.y) < Rules.GRID * 0.75:
				return false
	var clearance := 0.75 if compact else 0.95
	for item in world.terrain_near(at, at, 1.7):
		var occupied: bool = item.overlaps(at, clearance) if item is World.TerrainBox \
			else at.distance_squared_to(item.pos) < pow(float(item.radius) + clearance, 2)
		if occupied:
			return false
	return true

func try_build() -> void:
	if not active or paused or controls_locked or not build_mode:
		return
	var at := aiming_point.snapped(Vector2.ONE * Rules.GRID)
	var cost := int(Rules.BUILDINGS[build_kind].cost)
	if gold < cost:
		ui.notice("Для постройки нужно %d золота" % cost)
	elif not can_build(at):
		ui.notice("Эта клетка недоступна для строительства")
	else:
		gold -= cost
		make_building(build_kind, at)
		built += 1
		progress("build")
		if build_kind == "wall":
			progress("wall")
		play_sound("build", -9.0)
		award_construction()

## The nearest enemy within `radius` that a shot from `at` can reach. A sight line costs far more than a
## distance, so the ones in range are sorted nearest first (by distance, then list order) and tested in that
## order until one is clear: the same pick as testing all of them, with a horde in range a few tests, not 90.
func nearest_target(at: Vector2, radius: float, source: Building, clearance: float) -> Enemy:
	var near := in_range(at, radius)
	for item in near:
		var e := enemies[int(item.y)]
		var muzzle := muzzle_height() if source == null else TURRET_HEIGHT
		if obstacle_hit(World.to_3d(at, muzzle), World.to_3d(e.at, aim_height(e)), source, clearance) > 1.0:
			return e
	return null

## Enemies within `radius` of `at` as (squared distance, index) pairs, nearest first.
func in_range(at: Vector2, radius: float) -> Array[Vector2]:
	var limit := radius * radius
	var near: Array[Vector2] = []
	for i in enemies.size():
		var distance := at.distance_squared_to(enemies[i].at)
		if distance < limit:
			near.append(Vector2(distance, i))
	near.sort()
	return near

func make_projectile(at: Vector2, heading: Vector2, speed: float, life: float, damage: float, source: Building, elevation := 0.0, origin_height := -1.0) -> void:
	var ray := World.to_3d(heading, elevation).normalized()
	var height := origin_height if origin_height >= 0 else (muzzle_height() if source == null else TURRET_HEIGHT)
	var center := World.to_3d(at, height)
	var muzzle := center + ray * (0.38 if origin_height >= 0 else 0.64)
	fire_bullet(center, muzzle, ray, speed, life, damage, source, tracer if source == null and origin_height < 0 else turret_tracer)

## Bullets fly BULLET_SPEED times faster than the balance numbers in Rules (life is cut to match, so the reach
## is the same): a shot reads as a shot, a bright streak from the muzzle to where it lands in a few frames.
const BULLET_SPEED := 3.0

## One bullet from `muzzle` along `ray`. `from` is where the shooter stands (the chest): a muzzle poking through
## a wall must not shoot through it.
func fire_bullet(from: Vector3, muzzle: Vector3, ray: Vector3, speed: float, life: float, damage: float, source: Building, look: Mesh, pierce := 0, by_player := false) -> void:
	var obstruction := obstacle_hit(from, muzzle, source, 0.045)
	if obstruction <= 1.0:
		var hit := from.lerp(muzzle, obstruction)
		spark(planar(hit), hit.y, 0.085)
		return
	var p := Projectile.new()
	p.at = muzzle
	p.velocity = ray * speed * BULLET_SPEED
	p.life = life / BULLET_SPEED
	p.damage = damage
	p.source = source
	p.by_player = by_player
	p.pierce = pierce
	p.node = pooled(tracer_pool, look)
	place_tracer(p)
	projectiles.append(p)

## The streak trails behind the bullet's head, as long as the distance flown (up to a metre).
func place_tracer(p: Projectile) -> void:
	var direction3 := p.velocity.normalized()
	var length := minf(1.0, p.travelled + 0.15)
	p.node.scale = Vector3(1.0, 1.0, length)
	p.node.look_at_from_position(p.at - direction3 * length * 0.5, p.at + direction3 * 0.01, Vector3.UP if absf(direction3.y) < 0.99 else Vector3.RIGHT)
	p.node.scale = Vector3(1.0, 1.0, length)

## A node from the pool (or a new one) showing `mesh`; give it back with release().
func pooled(pool: Array[MeshInstance3D], mesh: Mesh) -> MeshInstance3D:
	var node: MeshInstance3D = pool.pop_back() if not pool.is_empty() else null
	if node == null or not is_instance_valid(node):
		node = MeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		field.add_child(node)
	node.mesh = mesh
	node.show()
	return node

func release(pool: Array[MeshInstance3D], node: MeshInstance3D) -> void:
	if is_instance_valid(node):
		node.hide()
		pool.append(node)

## Muzzle flash: a burst at the barrel tip for a few hundredths of a second, turned a little each shot.
func flash(at: Vector3, ray: Vector3, size: float) -> void:
	muzzle_flash.global_position = at + ray * 0.04
	muzzle_flash.scale = Vector3.ONE * size * randf_range(0.85, 1.15)
	muzzle_flash.set_instance_shader_parameter("spin", randf() * TAU)
	muzzle_flash.show()
	flash_time = 0.05

func step_projectiles(delta: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var p := projectiles[i]
		p.life -= delta
		var end := p.at + p.velocity * delta
		var best := obstacle_hit(p.at, end, p.source, 0.045)
		var target := -1
		for index in enemies.size():
			var e := enemies[index]
			if e == p.last_hit:
				continue
			var fraction := cylinder_hit(p.at, end, e.at, e.radius + 0.046, e.height, e.floor_height)
			if fraction < best:
				best = fraction
				target = index
		var passes := false
		if best <= 1.0:
			var hit := p.at.lerp(end, best)
			if target >= 0:
				var victim := enemies[target]
				damage_enemy(victim, p.damage, p.by_player)
				spark(planar(hit), hit.y, 0.11, blood_mesh)
				if p.pierce > 0:
					# through this one and on: the rest of this step is flown from the hit
					passes = true
					p.pierce -= 1
					p.damage *= 1.0 - Rules.PIERCE_FALLOFF
					p.last_hit = victim
					end = hit
			else:
				spark(planar(hit), hit.y, 0.085)
		if (best <= 1.0 and not passes) or p.life <= 0:
			release(tracer_pool, p.node)
			projectiles.remove_at(i)
		else:
			p.travelled += p.at.distance_to(end)
			p.at = end
			place_tracer(p)

func solid_hit(a: Vector2, b: Vector2, ignore: Building, pad: float) -> float:
	var height := muzzle_height() if ignore == null else TURRET_HEIGHT
	return obstacle_hit(World.to_3d(a, height), World.to_3d(b, 1.02), ignore, pad)

func obstacle_hit(a: Vector3, b: Vector3, ignore: Building, pad: float, for_walking := false) -> float:
	var best := a.y / (a.y - b.y) if a.y > 0 and b.y < 0 else NO_HIT
	if camp_level() != null:
		best = minf(best, camp_level().segment_hit(a, b, pad, NO_HIT))
	if best == 0:
		return best
	# what the segment's bounds do not reach cannot be hit: skipped with a few comparisons (with a hair of
	# slack), the rest get the exact test
	var low := Vector2(minf(a.x, b.x), minf(a.z, b.z)) - Vector2.ONE * 0.002
	var high := Vector2(maxf(a.x, b.x), maxf(a.z, b.z)) + Vector2.ONE * 0.002
	var low_y := minf(a.y, b.y)
	for item in buildings:
		if item == ignore or item.hp <= 0:
			continue
		var height := building_height(item)
		var reach := (0.66 if item.kind == "gate" else (0.625 if item.kind == "wall" else 0.65)) + pad
		if low_y > height or item.at.x + reach < low.x or item.at.x - reach > high.x \
				or item.at.y + reach < low.y or item.at.y - reach > high.y:
			continue
		if item.kind == "wall":
			best = minf(best, segment_box(a, b, item.at, reach, height))
		elif item.kind == "gate":
			for post in GATE_POSTS:
				best = minf(best, segment_building_rect(a, b, item.at, post.grow(pad), 0.0, height))
			best = minf(best, segment_building_rect(a, b, item.at, GATE_HEADER.grow(pad), 1.44, height))
		else:
			best = minf(best, cylinder_hit(a, b, item.at, reach, height))
	# the cells World.terrain_near would gather (2.3 m around the segment), walked in place
	var first := world.cell(planar(a).min(planar(b)) - Vector2.ONE * 2.30)
	var last := world.cell(planar(a).max(planar(b)) + Vector2.ONE * 2.30)
	var terrain_pad := pad * 1.42
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var items: Variant = world.terrain_cells.get(Vector2i(x, z))
			if items == null:
				continue
			for item in items:
				var reach := float(item.radius) + terrain_pad
				if low_y > item.height or item.pos.x + reach < low.x or item.pos.x - reach > high.x \
						or item.pos.y + reach < low.y or item.pos.y - reach > high.y:
					continue
				if item is World.TerrainBox:
					if for_walking and item.walkable:
						continue
					best = minf(best, item.segment_hit(a, b, pad, NO_HIT))
				else:
					best = minf(best, cylinder_hit(a, b, item.pos, float(item.radius) + pad, item.height))
	return best

static func planar(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

static func building_height(item: Building) -> float:
	if item.kind == "gate":
		return GATE_HEIGHT
	if item.kind == "wall":
		return 1.52 if item.level >= 3 else 1.35
	return (1.0 if item.kind == "turret" else 0.76) * (1.0 + (item.level - 1) * 0.055)

static func cylinder_hit(a: Vector3, b: Vector3, center: Vector2, radius: float, height: float, base := 0.0) -> float:
	var rise := b.y - a.y
	var first := 0.0
	var last := 1.0
	if absf(rise) < 0.00001:
		if a.y < base or a.y > base + height:
			return NO_HIT
	else:
		var bottom := (base - a.y) / rise
		var top := (base + height - a.y) / rise
		first = maxf(0, minf(bottom, top))
		last = minf(1, maxf(bottom, top))
		if last < first:
			return NO_HIT
	var hit := circle_hit(planar(a.lerp(b, first)), planar(a.lerp(b, last)), center, radius)
	return lerpf(first, last, hit) if hit <= 1 else NO_HIT

static func circle_hit(a: Vector2, b: Vector2, center: Vector2, radius: float) -> float:
	var offset := a - center
	var c := offset.length_squared() - radius * radius
	if c <= 0:
		return 0.0
	var line := b - a
	var length := line.length_squared()
	var along := offset.dot(line)
	var discriminant := along * along - length * c
	if length < 0.000001 or along >= 0 or discriminant < 0:
		return NO_HIT
	var t := (-along - sqrt(discriminant)) / length
	return t if t <= 1.0 else NO_HIT

static func segment_box(a: Vector3, b: Vector3, center: Vector2, half: float, height: float) -> float:
	return segment_building_rect(a, b, center, Rect2(Vector2.ONE * -half, Vector2.ONE * (2.0 * half)), 0.0, height)

static func segment_building_rect(a: Vector3, b: Vector3, center: Vector2, footprint: Rect2, bottom: float, top: float) -> float:
	var box := AABB(World.to_3d(center + footprint.position, bottom), Vector3(footprint.size.x, top - bottom, footprint.size.y))
	if box.has_point(a):
		return 0.0
	var hit: Variant = box.intersects_segment(a, b)
	var length := a.distance_to(b)
	return a.distance_to(hit) / length if hit is Vector3 and length > 0 else NO_HIT

func resolve_hero(at: Vector2) -> Vector2:
	return resolve_ground_actor(at, PLAYER_RADIUS, hero_altitude())

func resolve_ground_actor(at: Vector2, radius: float, feet: float) -> Vector2:
	return clip_ground_actor(at, radius, feet, feet, world.terrain_near(at, at, 2.50), false)

## A ground move and its support share one terrain-cell lookup. Enemy attacks still resolve buildings separately.
func terrain_movement(at: Vector2, radius: float, feet: float, reachable: float, enemy: bool) -> Vector3:
	var items := world.terrain_near(at, at, 2.50)
	var safe := clip_ground_actor(at, radius, feet, reachable, items, enemy)
	return World.to_3d(safe, World.walk_height(safe, reachable, items))

func clip_ground_actor(at: Vector2, radius: float, feet: float, reachable: float, items: Array, enemy: bool) -> Vector2:
	if not enemy:
		if camp_level() != null:
			at = camp_level().push_out(at, radius, feet)
		for b in buildings:
			if feet < building_height(b):
				at = push_building(at, radius, b)
	for item in items:
		if item is World.TerrainBox:
			if item.blocks_actor(at, feet, maxf(0.0, reachable - feet)):
				at = item.push_out(at, radius)
		elif feet < float(item.height) and (not enemy or float(item.height) > 0.3):
			at = push_circle(at, item.pos, float(item.radius) + radius)
	return bound(at, radius)

static func push_building(at: Vector2, radius: float, b: Building) -> Vector2:
	if b.hp <= 0:
		return at
	if b.kind == "gate":
		var local := at - b.at
		if absf(local.x) >= 0.66 + radius or absf(local.y) >= 0.17 + radius:
			return at
		var previous := local
		for post in GATE_POSTS:
			local = CampLevel.push_out_of_rect(local, radius, post)
		return at if local == previous else b.at + local
	if b.kind != "wall":
		return push_circle(at, b.at, radius + 0.65)
	var offset := at - b.at
	var extent := Vector2.ONE * 0.625
	var nearest := offset.clamp(-extent, extent)
	if offset != nearest:
		return push_circle(at, b.at + nearest, radius)
	if absf(offset.x) > absf(offset.y):
		return b.at + Vector2((0.625 + radius) * (1 if offset.x >= 0 else -1), offset.y)
	return b.at + Vector2(offset.x, (0.625 + radius) * (1 if offset.y >= 0 else -1))

static func push_circle(at: Vector2, center: Vector2, radius: float) -> Vector2:
	var offset := at - center
	var distance := offset.length_squared()
	if distance >= radius * radius:
		return at
	return center + (offset / sqrt(distance) if distance > 0.000001 else Vector2.DOWN) * (radius + 0.001)

static func bound(at: Vector2, radius: float) -> Vector2:
	var limit := Rules.BOUNDS - Vector2.ONE * (0.60 + radius)
	return at.clamp(-limit, limit)

func place_model(id: String, at: Vector2) -> Node3D:
	var node := world.instance_model(id)
	field.add_child(node)
	node.position = World.to_3d(at)
	return node

func spark(at: Vector2, height: float, size: float, mesh: Mesh = null) -> void:
	if effects.size() >= 90:
		return
	var fx := pooled(effect_pool, mesh if mesh != null else impact_mesh)
	fx.position = World.to_3d(at, height)
	fx.scale = Vector3.ONE * size
	fx.set_meta("seconds", 0.15)
	effects.append(fx)

func step_effects(delta: float) -> void:
	if flash_time > 0:
		flash_time -= delta
		if flash_time <= 0:
			muzzle_flash.hide()
	for i in range(effects.size() - 1, -1, -1):
		var fx := effects[i]
		var seconds := float(fx.get_meta("seconds")) - delta
		if seconds <= 0:
			release(effect_pool, fx)
			effects.remove_at(i)
		else:
			fx.scale *= maxf(0.0, 1.0 - delta * 2.0)
			fx.set_meta("seconds", seconds)

static func glowing(color: Color, additive := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	if additive:
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.no_depth_test = false
		material.disable_fog = true
	return material

static func facing(heading: Vector2) -> float:
	return atan2(heading.x, heading.y)
