extends Node3D

signal returned_to_menu

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Hud = preload("res://scripts/hud.gd")
const ActorPose = preload("res://scripts/actor_pose.gd")
const Squad = preload("res://scripts/squad.gd")
const Survivors = preload("res://scripts/survivor_config.gd")
const HeroAbility = preload("res://scripts/hero_ability.gd")
const SupplyDrop = preload("res://scripts/supply_drop.gd")
const WaveDirector = preload("res://scripts/night/wave_director.gd")
const PLAYER_RADIUS := 0.425
const STEP_HEIGHT := 0.26
const BASE_REACH := 3.8
const STRIKE_DURATION := 0.58
const STRIKE_IMPACT := 0.27
const NO_HIT := 2.0
const SiegeBalance = preload("res://scripts/night/siege_balance.gd")
const SAVE_PATH := "user://camp_z.cfg"
const Profile = preload("res://scripts/player_profile.gd")
const Tutorial = preload("res://scripts/tutorial_run.gd")
var tutorial_requested := false
var tutorial: Tutorial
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
const TERRAIN_PROBE_RADIUS := 2.50
## The camp is an advantage, never a condition: its five structures (CampState) can all fall and the run goes on;
## only the hero's death ends it. Money, weapons, rounds, perks, structure levels and the wave are kept.

class Enemy:
	var detection_id := 0
	var net_id := 0                 # host-assigned co-op id (0: none); guests match proxies by it
	var proxy := false              # a guest's mirror of a host enemy: visual only, never simulated here
	var net_target := Vector2.ZERO  # guest proxy interpolation (see CoopWorld)
	var net_vel := Vector2.ZERO
	var net_age := 0.0
	var net_yaw := 0.0
	var retreating := false
	var exit_goal := Vector2.ZERO
	var exit_time := 0.0
	var strike_player := 0          # co-op int id of the remote hero this strike is aimed at (0: local hero)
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
	var strike_structure := ""          # "camp" strikes: the camp structure it hits (the fence while it stands)
	var assault_segment := ""          # the director's group objective, not the damage recipient until contact
	var strike_segment := ""            # fence strikes: the one segment the blow lands on ("" elsewhere)
	var strike_fighter
	var strike_duration := STRIKE_DURATION
	var strike_impact := STRIKE_IMPACT
	var strike_move := "strike"
	var jump_from := Vector2.ZERO
	var jump_to := Vector2.ZERO
	var jump_cooldown := 0.0
	var shell_open := 0.0
	var kamikaze_arming := false         # charge warning on the authoritative enemy and its visual proxy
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
	var detour_retry := 0.0
	var ai_target := Vector2.ZERO          # hunt choice from the last AI decision (refresh_enemy_ai)
	var ai_timer := 0.0                    # seconds until the next hunt decision; 0 = decide this tick
	var ai_stalk := 1.0                    # stalk speed factor taken at the last decision
	var ai_decisions := 0                  # hunt decisions taken (checks and profiling count these)
	var separation_origin: Vector2
	var terrain_sample := Vector2.INF
	var nearby_terrain: Array = []

class Corpse:
	var node: Node3D
	var anim: CrowdAnimator
	var kind := ""
	var life := CORPSE_TIME

class Projectile:
	var at: Vector3
	var velocity: Vector3
	var life: float
	var damage: float
	var node: MeshInstance3D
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
var camp_model: Camp
var camp_view_level := 1                    # the sole camp stage
var camp_status := preload("res://scripts/camp_status.gd").new()
## Per-structure and per-segment health shown in the world (StructureStatus), refreshed on CampState changes.
var structure_statuses := {}
var segment_statuses := {}
var camp_fire_shown := false                 # the fire light exists: the camp card may show (only while hurt)
var camp_config: CampConfig
## The run's camp: structures, upgrades, damage and repairs (plain data, kept whether its scene is loaded or not).
var camp := CampState.new()
var camp_guards := CampGuards.new()
## The sequential quests (assets/quests.tres): one active at a time, measured from the live camp state and the
## run counters below; a finished one's coins land once (quest_done), then the next takes its place. Every run
## starts the chain from the first quest (ADR-0042).
var quest_config: QuestConfig
var quest_index := 0
var quest_done := {}
var counters := {"kills": 0, "nights": 0, "repairs": 0, "hero": 0}
var economy := Economy.new().setup(EconomyConfig.get_shared())
## Built behind the start menu's card (scripts/start_menu.gd) once menu.pck is in: the live camp with the chosen
## hero is the menu's background, the HUD stays hidden, the run's models load behind the menu once content.pck is
## in (content_arrived), and the menu's loading screen covers "Начать игру" until loaded().
## false when main.tscn runs on its own (checks, the editor): the HUD start menu works as before.
var behind_menu := false
var live_menu_draw_pending := false  # web: wait for the first 3-D camp draws behind the static menu
## content.pck (zombies, rifles, the squad...) is mounted; the start menu sets it false while it is on its way.
var content_ready := true
var camp_holder := Node3D.new()

var hero_model: Node3D
## First person: the cached head socket and a camera-relative copy of the equipped model.
## The world model and animated hand socket remain authoritative for gameplay.
const FirstPersonArms = preload("res://scripts/first_person_arms.gd")
const FP_WEAPON_POSITION := Vector3(0.21, -0.21, -0.48)
const FP_LONG_WEAPON_POSITION := Vector3(0.24, -0.24, -0.37)
const FP_WEAPON_ROTATION := Vector3(-9.0, 191.0, 6.0)
var hero_rig: Skeleton3D
var hero_rig_head := -1
var hero_fp_hidden := false
var hero_fp_was_visible := true
var fp_weapon: Node3D
var fp_weapon_id := ""
var fp_weapon_aspect := 0.0
var fp_hit_offset := Vector3.ZERO
var fp_weapon_rest := Vector3.ZERO
const HeroHitReact = preload("res://scripts/perf/hero_hit_react.gd")
var hero_hit_react: HeroHitReact
var fp_arm_source: Array = []
var fp_arms: MeshInstance3D
var hero_pose: ActorPose
var hero_animator: CharacterAnimator
var animation_library: AnimationLibrary
var animation_libraries := {}       # library path -> AnimationLibrary (loaded once, shared)
var weapon_model: Node3D
var tracer := BoxMesh.new()
var guard_tracer := BoxMesh.new()
var muzzle_flash: MeshInstance3D
var flash_time := 0.0
var muzzle_tips := {}               # weapon id -> barrel tip in the weapon model's own space
var tracer_pool: Array[MeshInstance3D] = []
var effect_pool: Array[MeshInstance3D] = []
## Bodies of dead enemies by kind (pooled_enemy / release_enemy): the model with its animator and ground shadow,
## hidden in `field`, walk in again instead of a new GLB instance and AnimationPlayer per spawn.
var enemy_pool := {}
var enemy_reserve := {}
const ENEMY_POOL_CAP := 24              # bodies kept per kind; more are freed
var hero_id := "engineer"
var auto_aim := false
var sound_on := true
var active := false
var paused := false
var result_retired := false
var result_record := false
var result_solo := false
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
var repaired := 0
var upgraded := 0
## The hero's money (one currency): the Economy's wallet.
var gold: int:
	get:
		return economy.money
	set(value):
		economy.money = value
## The whole camp's health, for the HUD and the camp's card: the structures added up.
var camp_hp: float:
	get:
		return camp.total_hp()
var camp_max_hp: float:
	get:
		return camp.total_max_hp()
var camp_shake := 0.0
## The plate when the camp's scene is not loaded (Camp.footprint otherwise).
var camp_plate_rect := Rect2(Rules.CAMP_AT - Vector2(5.0, 5.0), Vector2(10.0, 10.0))
var camp_warning := 0.0
const GUARD_ASSIST_INTERVAL := 14.0
const GUARD_ASSIST_PANEL_HP := 0.55
const GUARD_FLANKS := ["Восток", "Запад", "Юг", "Север"]
var guard_assist_until := PackedFloat64Array([INF, INF, INF, INF])
## The tent menu (scripts/camp/camp_menu.gd) is open: the game goes on and the hero fires by himself meanwhile
## (auto-aim for as long as it is open; his own setting comes back when it closes).
var camp_menu_open := false
var camp_menu_spot := ""          # the counter it was opened at: its pages turn freely, walking off closes it
## Spare rounds by weapon (the pistol's are endless) and medkits carried.
var reserves := {}
var medkits := 0
var hero_at := Rules.CAMP_AT + Vector2(0, 2.85)
var move_velocity := Vector2.ZERO
var move_local := Vector2.ZERO          # the hero's velocity in the camera's frame (x right, y back)
var hero_height := 0.0
var hero_floor := 0.0
## The watchtower the hero stands on (Camp.towers entry, ADR-0025), {} on the ground.
var hero_tower := {}
var wall_ladder := {}
var wall_ladder_ik: Array[SkeletonIK3D] = []
var jump_speed := 0.0
const CAMP_CARE_INTERVAL := 0.25
const CAMP_CARE_RATE := 0.55
var camp_care_elapsed := 0.0
var remote_sos := {}
const FIELD_TASK_SECONDS := {"sos": 7.0, "supply": 3.0}
var field_tasks := {}
var remote_field_tasks := {}
var hero_hp := 100.0
var player_wound_left := 0.0
var player_wound_id := 0
var player_wound_perks := false
var hero_speed := 6.625
var hero_max_hp := 100.0
## How far ahead of the hero the aim point lies on the ground.
const AIM_REACH := 7.0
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
var enemies: Array[Enemy] = []
var kamikaze_detonations: Array[Enemy] = []   # removal is deferred until the current enemy tick ends
var corpses: Array[Corpse] = []
var retreats: Array[Enemy] = []
var dawn_perk_delay := 0.0 # Legacy HUD/wire compatibility; perks now open on the transition.
var remote_dawn_seen := 1
var projectiles: Array[Projectile] = []
var coins_paid := 0                     # loot rolls paid out this run: kills pay gold straight to the hero
var gold_sound := 0.0                   # the coin sound plays at most this often in a crowd of kills
var perks := {}                         # perk id -> times taken this run (Rules.PERKS)
var perk_choices: Array[String] = []    # offered at dawn, waiting for the pick (the game is paused meanwhile)
var impact_mesh := SphereMesh.new()
var blood_mesh := SphereMesh.new()
var effects: Array[MeshInstance3D] = []
var sounds: Dictionary = {}
const ZombieVoices = preload("res://scripts/audio/zombie_voices.gd")
var zombie_voices: ZombieVoices
var audio_players: Array[AudioStreamPlayer] = []
var next_audio := 0
var voice_levels := PackedFloat32Array()
var ability_duck_db := 0.0
var hud_delay := 0.0
## Graphics level (scripts/perf/quality.gd) and the F3 performance overlay.
var quality := Quality.new()
var web_renderer := OS.has_feature("web")
var perf_overlay: PerfOverlay
var qa_trace_enabled := false
var qa_trace: PerfOverlay.RunTrace
## Dynamic nights (scripts/night, docs/DYNAMIC_NIGHT_SYSTEM.md): the manager rolls tonight's kinds, the game
## reads only the combined modifiers in `night_mods` (neutral by day).
var nights := NightManager.new()
const Difficulty = preload("res://scripts/run_difficulty.gd")
var run_difficulty := Difficulty.DEFAULT
var night_mods := NightContext.neutral()
var supply_drop := SupplyDrop.new()
var last_supply_bonus := 0
var run_seed := 0                       # 0: a random run; tests and replays set it
var mutants_left := 0
var mutant_at := 0
var pack_left := 0                      # dogs still to come in the current pack
var pack_from := Vector2.ZERO
var spawn_sides: Array[int] = [0, 1, 2, 3]
var group_assault := ""
var group_number := -1
var group_alerted := false
var group_left := 0                     # zombies still to come in the current group
# Night ten's host-owned opening: [kamikaze side, kamikaze panel, opposite panel, issued].
const TACTICAL_SIEGE_NIGHT := 10
const SIEGE_ORDERS := [8.0, 10.0, 10.75, 11.50, 12.25]
var tactical_siege: Array = []
# Separate from the survivor record. Only player kills on an unbroken flank earn a team bonus.
const DEFENSE_MIN_KILLS := 3
const DEFENSE_RADIUS := 14.0
var defense_kills := PackedInt32Array([0, 0, 0, 0])
var defense_intact := 0
var dawn_defense_banner := 0
var dawn_defense_reason := ""
const DEFENSE_DIRECTIONS := ["Восток", "Запад", "Юг", "Север"]
const SpitterCast = preload("res://scripts/night/spitter_cast.gd")
const ShellBoss = preload("res://scripts/night/shell_boss.gd")
var shell_spawned := false
var spitter_spawned := false
var spitter_casts: Dictionary = {}
var group_edge := 0                     # its side of the siege (0 east, 1 west, 2 south, 3 north)
var group_along := 0.0                  # and where along that side it comes out
const GROUP_GAP := 3.6                  # seconds between two groups of a wave
const GROUP_SPREAD := 11.0              # metres along the edge a group comes out over
const LockedCursor = preload("res://scripts/locked_cursor.gd")
var locked_cursor := LockedCursor.new()
var browser_pointer_bridge: JavaScriptObject
var browser_pointer_callback: JavaScriptObject
var browser_pointer_managed := false
var browser_pointer_locked := false

static var glow_materials := {}

func _ready() -> void:
	DevMode.from_launch()
	settings.load(profile_path)
	hero_id = settings.get_value("options", "hero", "engineer")
	if not Rules.heroes().has(hero_id):
		hero_id = Rules.heroes().keys()[0]
	ability.select(Rules.hero_class(hero_id), settings)
	ability.level_changed.connect(func(level: int): ui.notice("Способность повышена до уровня %d" % level))
	auto_aim = settings.get_value("options", "auto_aim", DisplayServer.is_touchscreen_available())
	sound_on = settings.get_value("options", "sound", true)
	MusicManager.set_muted(not sound_on)
	add_child(world)
	world.set_season(World.WorldSeason.load_choice(settings))
	world.camera.set_view(int(settings.get_value("options", "view", 1)))
	quality.name = "Quality"
	add_child(quality)
	quality.setup(get_viewport(), world, str(settings.get_value("options", "quality", "auto")),
			str(settings.get_value("options", "quality_auto", "")))
	quality.settled.connect(func(level: String):    # the level auto found for this device: next session starts there
		settings.set_value("options", "quality_auto", level)
		save_profile())
	qa_trace_enabled = PerfOverlay.wants_run_trace()
	perf_overlay = PerfOverlay.new(self)
	add_child(perf_overlay)
	economy.changed.connect(top_up_dev_money)
	if DevMode.enabled and not behind_menu:      # main.tscn on its own: the start menu's mark is not there
		add_child(DevMode.make_mark())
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
	add_child(locked_cursor)
	_bind_browser_pointer_lock()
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
		MusicManager.play_menu()
	show_menu_hero()
	set_physics_process(true)       # the switch _process looks at (see there)

# The chosen hero stands beside the start menu in his idle pose with his pistol. He lives in `field`,
# so start_game clears him with the rest of the menu scene.
## The pistol idle is a bladed stance (back foot turned out): seen at three quarters it reads as a stance, not a twisted leg.
const MENU_HERO_TURN := 0.75
const MENU_HERO_SPOT := Rules.CAMP_AT + Vector2(2.1, 1.5)
var menu_hero: Node3D

func show_menu_hero() -> void:
	var model := place_model(hero_id, MENU_HERO_SPOT)
	menu_hero = model
	model.set_meta("menu_hero", true)
	var eye: Vector3 = world.camera.CAMP_EYE
	model.rotation.y = facing(Vector2(eye.x, eye.z) - MENU_HERO_SPOT) + MENU_HERO_TURN
	world.add_shadow(model, Vector2(0.93, 0.78))
	var animator := CharacterAnimator.attach(model, animation_library, AnimationProfile.mixamo_shooter())
	world.hold_weapon(model, world.instance_model("pistol"), false, animator)

## Loading: the start menu (scripts/start_menu.gd) builds this game behind its card once menu.pck is in; the camp
## and the hero are the menu's background. Once content.pck is in too, everything else a run can show (zombies,
## weapons, buildings, the squad and their clips) loads a slice of each frame and is drawn once under the ground
## (World.begin_warm_up), so no shader compiles mid-game. The slice is small behind the live menu (the hero idles
## there); "Начать игру" before the end shows the menu's loading screen and takes a bigger slice until loaded().
const STREAM_BEHIND_MENU_MS := 6
const STREAM_LOADING_MS := 50
var stream_queue: Array[String] = []     # "lib:<path>", "zombies" or a model id, in load order
var warmed_shadow_profiles := {}       # shadow configuration -> completed on this rendering context
var shader_profile_warm_pending := false
var stream_total := 0                    # queue length when streaming began: the menu shows how much is loaded
var start_waiting := false               # "Начать игру" was pressed before everything was in: start once it is
## Co-op room (scripts/net): the other players' heroes in this world; null in a solo run.
var coop_players: RemotePlayers
## Co-op world authority (scripts/net/coop_world.gd): the host simulates the world, guests mirror it.
var coop_world: CoopWorld
var coop_peer: CoopClient
var next_enemy_id := 1            # host enemy ids for replication (assigned at spawn, every mode)
var world_paused := false         # a legacy host can pause the world, never this guest's own controls
var pending_hits := 0.0           # host blows that landed while this client was paused (perk pick, menu)
var pending_push := Vector2.ZERO
var pending_hit_origin := Vector2.INF

func warm_up(graphics_only := false) -> void:
	if not graphics_only and ResourceLoader.exists(ANIMATION_LIBRARY):
		animation_library = load(ANIMATION_LIBRARY) as AnimationLibrary
	if not content_ready:
		return                      # content_arrived() queues the run's models
	stream_queue.clear()
	if not graphics_only:
		for pack in ENEMY_ANIMATIONS.values() + ANIMATION_SETS.values():
			var item: String = "lib:" + pack[0]
			if not stream_queue.has(item):
				stream_queue.append(item)
	var ids := []
	# Only the chosen hero is loaded (begin_warm_up below): every hero shares one textured skinned material, so
	# its warm-up compiles the others' shaders too, and eight 2048 px heroes kept in memory would cost ~100 MB of
	# video memory. Another hero loads when picked in the menu (or when a co-op friend plays it).
	for kind in Rules.ENEMIES:
		if not ids.has(Rules.ENEMIES[kind].model):
			ids.append(Rules.ENEMIES[kind].model)
	ids.append_array(Rules.WEAPONS.keys())
	ids.append_array(SupplyDrop.MODELS)
	ids.append_array(camp_config.guard_models)
	if is_instance_valid(camp_model):
		for place in camp_model.staff_places():
			if not ids.has(String(place.get_meta(&"model"))):
				ids.append(String(place.get_meta(&"model")))
	for fighter in Rules.FIGHTERS:
		ids.append(fighter.model)
	if Survivors.GUARD_ROLES:                    # the settlement's guards: only with the town (ADR-0019)
		for models: Array in Survivors.GUARD_MODELS.values():
			ids.append_array(models)
	stream_queue.append_array(ids)
	if not graphics_only:
		stream_queue.append("menus")         # tent widgets, before the first opening
		stream_queue.append("music")         # day and night tracks, before the phase changes
	stream_queue.append("glow")
	if not graphics_only:
		for kind in Rules.ENEMIES:
			for copy in enemy_reserve_limit(kind):
				stream_queue.append("body:" + kind)
	stream_total = stream_queue.size()
	var tag := Label3D.new()              # co-op names over the other players' heroes (RemotePlayers)
	tag.text = "Игрок 2"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	var camp_tag := camp_status.warm_up_sprite()
	var warm: Array = [tracer, guard_tracer, impact_mesh, blood_mesh, muzzle_flash.mesh, Camp.ruins(), StatusBar.quad(), tag, camp_tag]
	if is_instance_valid(camp_model):
		warm.append_array(camp_model.warm_items())       # the next camp levels' batches and models, drawn once now
	world.begin_warm_up([hero_id, "pistol"], warm)

## Loads from the queue for up to `budget_ms`; when it runs dry the warm-up stage is drawn and cleared.
func stream(budget_ms: int) -> void:
	var until := Time.get_ticks_msec() + budget_ms
	while not stream_queue.is_empty() and Time.get_ticks_msec() < until:
		var item: String = stream_queue.pop_front()
		if item.begins_with("lib:"):
			library_at(item.substr(4))
		elif item.begins_with("body:"):
			prepare_enemy_reserve(item.substr(5))
		elif item == "menus":
			ui.prepare_live_portrait()
			ui.camp_menu.build()
			ui.camp_menu.refresh()
			ui.camp_menu.show_all_pages(true)
			world.stage_canvas(ui.camp_menu)
			# the pause backdrop reads the screen with mipmaps: compiled here, not on the first pause
			var backdrop := ColorRect.new()
			backdrop.material = ui.pause_backdrop
			backdrop.size = Vector2(32, 32)
			world.stage_canvas_item(backdrop)
			world.stage_canvas_item(ui.health_feedback.warm_item())
		elif item.begins_with("hero:"):
			world.cache_model(item.substr(5))
		elif item == "music":
			MusicManager.track(MusicManager.State.DAY)
			MusicManager.track(MusicManager.State.NIGHT)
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
		finish_shader_warm_up()

func shadow_profile() -> int:
	return int(world.sun.directional_shadow_mode) if world.sun.shadow_enabled else -1

func finish_shader_warm_up() -> void:
	var profile := shadow_profile()
	await world.end_warm_up()
	if profile == shadow_profile():
		warmed_shadow_profiles[profile] = true

## The renderer links different night programs for each sun-shadow configuration. A preset picked
## after the boot warm-up gets a shader-only pass behind the existing match loader on the first run;
## do not reload music, rebuild the HUD, or enqueue enemy reserves again.
func prepare_run_shader_profile() -> void:
	if OS.has_feature("web") and content_ready and streamed() and not world.warming() and not shader_profile_warm_pending:
		if not warmed_shadow_profiles.has(shadow_profile()):
			shader_profile_warm_pending = true
			# Paint the existing loading overlay before constructing the draw stage.
			for frame in 2:
				await get_tree().process_frame
			warm_up(true)
			shader_profile_warm_pending = false

func streamed() -> bool:
	return stream_queue.is_empty()

## content.pck is mounted (start menu): queue the run's models.
func content_arrived() -> void:
	if content_ready:
		return
	content_ready = true
	warm_up()
	if is_instance_valid(camp_model):
		camp_guards.sync_staff(self, camp_model)   # staff the menu build skipped: their models ride in this pack

## Everything a run shows is there, loaded and drawn once.
## Everything a run needs is loaded and its shaders compiled: the warm-up stage is drawn under every light setup
## before "Начать игру" lets the run start, so not one compile falls into the first seconds of play.
func loaded() -> bool:
	return content_ready and streamed() and (zombie_voices == null or zombie_voices.warmed()) and not world.warming() and not live_menu_draw_pending and not shader_profile_warm_pending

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
	guard_tracer.size = tracer.size
	guard_tracer.material = glowing(Color(0.55, 0.9, 1.0), true)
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

func set_up_audio() -> void:
	zombie_voices = ZombieVoices.new()
	zombie_voices.name = "ZombieVoices"
	add_child(zombie_voices)
	for id in Rules.WEAPONS.keys() + ["hit", "gold", "phase", "build"]:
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

func player_display_name() -> String:
	return Profile.display_name()

func set_player_display_name(value: String) -> bool:
	if not Profile.save(value):
		return false
	if coop_players != null and coop_players.client.in_room():
		coop_players.client.set_display_name(Profile.display_name())
	return true

func save_options() -> void:
	settings.set_value("options", "hero", hero_id)
	settings.set_value("options", "auto_aim", auto_aim)
	settings.set_value("options", "sound", sound_on)
	settings.set_value("options", "music_volume", MusicManager.volume)
	settings.set_value("options", "view", world.camera.view)
	settings.set_value("options", "quality", quality.choice)
	# Room season is a match property and must not replace this device's choice.
	save_profile()

func cycle_season() -> int:
	world.set_season(World.WorldSeason.next(world.season))
	World.WorldSeason.save_choice(settings, world.season)
	save_options()
	return world.season

func save_profile(sync_web := false) -> void:
	if DevMode.enabled:             # the dev mode's state lives in memory only (scripts/dev_mode.gd)
		ability.save_due = 0
		return
	var error := settings.save(profile_path)
	if error == OK:
		if OS.has_feature("web") and (sync_web or ability.save_due != 0):
			JavaScriptBridge.force_fs_sync()
		ability.save_due = 0
	elif ability.save_due != 0:
		ability.save_due = Time.get_ticks_msec() + 1000

func abilities_enabled() -> bool:
	return tutorial == null and (coop_players == null or not coop_players.client.in_room())

func activate_ability() -> void:
	if not active or paused or ui.portrait or hero_hp <= 0 or not abilities_enabled():
		return
	var at := ability.now()
	if not ability.can_activate(at):
		return
	var healed := 0.0
	if ability.id == "doctor":
		var part: float = ability.stats.heal
		var self_heal := minf(hero_max_hp - hero_hp, hero_max_hp * part)
		hero_hp += self_heal
		healed = self_heal + squad.heal_near(hero_at, ability.stats.radius, part, camp_guards.alive())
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
		if zombie_voices != null:
			zombie_voices.duck(ability_duck_db)
		for i in audio_players.size():
			if audio_players[i].playing:
				audio_players[i].volume_db = voice_levels[i] + ability_duck_db

func engineer_in_run() -> bool:
	return active and ability.id == "engineer" and abilities_enabled()

func award_construction() -> void:
	if engineer_in_run():
		ability.award(50.0)

func choose_hero(id: String, save := true) -> void:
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
		if content_ready:
			ui.prepare_live_portrait()
	if save:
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
	MusicManager.set_muted(not sound_on)
	if not sound_on:
		for voice in audio_players:
			voice.stop()
		zombie_voices.silence()
	save_options()

## The start menu hands over its room connection before a co-op run starts.
func join_coop(client: CoopClient) -> void:
	tutorial_requested = false
	coop_peer = client
	ui.chat.bind_peer(client)
	if coop_players == null:
		coop_players = RemotePlayers.new()
		coop_players.name = "RemotePlayers"
		add_child(coop_players)
		coop_players.bind(self, client)
	if coop_world == null:
		coop_world = CoopWorld.new()
		coop_world.name = "CoopWorld"
		add_child(coop_world)
		coop_world.bind(self, client)
	prepare_coop_heroes(client)

## Co-op on the Universal Relay protocol (the legacy JSON servers keep the old each-own-world behaviour).
func coop_active() -> bool:
	return coop_peer != null and coop_peer.in_room() and not coop_peer.legacy

## The room host: its game is the authority for enemies, the camp, the phases and the shared wallet.
func coop_is_host() -> bool:
	return coop_active() and coop_peer.is_host()

## A guest: its world mirrors the host's; only its own hero (and its purchases, via the host) are local.
func coop_is_guest() -> bool:
	return coop_active() and not coop_peer.is_host()

## The remote heroes as the host's RemotePlayers sees them (id -> Remote), empty outside a co-op run.
func coop_remotes() -> Dictionary:
	if coop_players == null or not coop_active():
		return {}
	return coop_players.remotes

## Where a remote hero stands on the host (Vector2.INF: unknown or gone).
func remote_hero_at(player_id: int) -> Vector2:
	var remote = coop_remotes().get(player_id, null)
	return remote.at if remote != null else Vector2.INF

## Co-op: the other players' heroes are loaded behind the menu (and drawn on the warm-up stage while it runs), not
## when their first state comes in during the run: in the browser loading a GLB stops the game. Heroes share one
## material, so no shader is compiled for them; the name tag is warmed in warm_up. The start menu calls this on
## every room change (a friend joins or picks another hero).
func prepare_coop_heroes(client: CoopClient) -> void:
	if client == null:
		return
	for id in client.players:
		if id == client.me:
			continue
		var hero := str(client.players[id].hero)
		var item := "hero:" + hero
		if Rules.heroes().has(hero) and not world.model_cache.has(hero) and not stream_queue.has(item):
			stream_queue.append(item)

func start_game() -> void:
	qa_finish(&"restart")
	if coop_peer != null and coop_peer.in_room():
		world.set_season(World.WorldSeason.valid(coop_peer.room_season))
	else:
		world.set_season(World.WorldSeason.load_choice(settings))
	tutorial = Tutorial.new() if tutorial_requested and (coop_peer == null or not coop_peer.in_room()) else null
	if tutorial != null or (coop_peer != null and coop_peer.in_room() and coop_peer.legacy):
		run_difficulty = Difficulty.DEFAULT
	elif not coop_is_guest():
		run_difficulty = Difficulty.from_settings(settings)
	stream(1 << 30)                 # a quick start does not wait a frame per model: load the rest now
	if coop_players != null:
		coop_players.clear(true)
	if coop_world != null:
		coop_world.clear_all()
	next_enemy_id = 1
	if behind_menu:
		ui.show()
	clear_run()
	ability.select(Rules.hero_class(hero_id), settings)
	var hero: Dictionary = Rules.heroes()[hero_id]
	remote_sos.clear()
	field_tasks.clear()
	remote_field_tasks.clear()
	hero_hp = hero.hp
	camp_care_elapsed = 0.0
	player_wound_left = 0.0
	player_wound_perks = false
	hero_max_hp = hero.hp
	hero_speed = hero.speed
	economy.reset(int(hero.gold))
	armor = 0
	medkits = 0
	reserves.clear()
	camp_shake = 0
	night = 1
	reset_nights()
	detour_query_delay = 0.0
	nights.new_run(run_seed)
	supply_drop.reset(nights.run_seed)
	score = 0
	kills = 0
	kill_streak = 0
	kill_streak_left = 0.0
	repaired = 0
	upgraded = 0
	counters = {"kills": 0, "nights": 0, "repairs": 0, "hero": 0}
	quest_index = 0
	quest_done.clear()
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
	if qa_trace_enabled and tutorial == null and (coop_peer == null or not coop_peer.in_room()):
		qa_trace = PerfOverlay.RunTrace.new()
	paused = false
	result_retired = false
	result_record = false
	result_solo = false
	world_paused = false
	set_camp_menu(false)
	firing = false
	shoulder_aim = false
	look_finger = -1
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	hero_height = 0
	hero_floor = 0.0
	hero_tower = {}
	jump_speed = 0
	weapons = {"pistol": true}
	magazines.clear()
	weapon_model = null
	hero_model = null
	set_weapon("pistol")
	make_starting_camp()
	if tutorial == null and dev_run():
		apply_dev_mode()
	var spots := camp_level().spawn_points()
	hero_at = spots[0] if not spots.is_empty() else Rules.CAMP_AT + Vector2(0, 2.85)
	if coop_players != null and not spots.is_empty():
		hero_at = spots[coop_players.client.spawn_slot() % spots.size()]     # players of a room start apart
	direction = Vector2.UP
	hero_model = place_model(hero_id, hero_at)
	hero_model.rotation.y = facing(direction)
	hero_pose = ActorPose.new(hero_model)
	if animation_library == null and ResourceLoader.exists(ANIMATION_LIBRARY):
		animation_library = load(ANIMATION_LIBRARY) as AnimationLibrary
	hero_animator = null
	world.add_shadow(hero_model, Vector2(0.93, 0.78))
	if not coop_is_guest():
		squad.hide_recruits(self, run_seed)   # a guest's squad is the host's, mirrored (CoopWorld)
	update_weapon_model()
	ui.prepare_live_portrait()
	_hero_head_eye()
	if is_instance_valid(hero_rig):
		hero_hit_react = HeroHitReact.new()
		hero_hit_react.body_model = hero_model
		hero_hit_react.chest = hero_rig.find_bone("Chest")
		hero_hit_react.active = false
		hero_rig.add_child(hero_hit_react)
	world.camera.reset()
	update_camera(0, true)
	world.light_for_night(false, 3)
	ui.hide_menu()
	if tutorial != null:
		tutorial.begin(self)
		ui.refresh()
	else:
		ui.announce("ДЕНЬ 1", "Убивай зомби, зарабатывай, улучшай лагерь")
	MusicManager.play_day()
	prime_sounds()
	_sync_browser_pointer_prompt()
	if not manages_browser_pointer():
		capture_mouse()
	if coop_players != null:
		coop_players.on_run_started()
	if coop_world != null:
		coop_world.on_run_started()   # the host sends the seed and the camp; a guest just resets its mirrors

## Everything a run left on the field: models, bullets, effects and their pools.
func clear_run() -> void:
	if zombie_voices != null:
		zombie_voices.reset()
	stop_ability()
	dev_run_on = false
	squad.reset()
	camp_guards.reset()
	hunt_fighters.clear()
	detection.reset()
	separation_grid.clear()
	reset_first_person_hero()
	supply_drop.reset(0)
	ui.reset_supply_hud()
	last_supply_bonus = 0
	dawn_perk_delay = 0.0
	remote_dawn_seen = 1
	retreats.clear()
	keep_finished_enemy_bodies()
	for child in field.get_children():
		field.remove_child(child)
		child.queue_free()
	enemies.clear()
	corpses.clear()
	projectiles.clear()
	coins_paid = 0
	perks.clear()
	perk_choices.clear()
	effects.clear()
	tracer_pool.clear()            # their nodes lived in `field`, freed above
	effect_pool.clear()
	enemy_pool.clear()

## Leaving directly from pause discards the run. Leaving the result screen keeps the saved result.
## In both cases release the room and return to the first camp with the chosen hero by the fire.
func exit_to_menu() -> void:
	if not active and (ui.menu_mode != "result" or not ui.overlay.visible):
		return
	qa_finish(&"menu_discard")
	tutorial_requested = false
	tutorial = null
	if pinned_by != null:
		release_pin(false)
	if coop_players != null:
		coop_players.client.leave()
		coop_players.clear()
	run_difficulty = Difficulty.DEFAULT
	active = false
	paused = false
	firing = false
	shoulder_aim = false
	set_camp_menu(false)
	reset_nights()
	clear_run()
	remaining = 0
	bosses_left = 0
	phase = "day"
	night = 1
	make_starting_camp()
	hero_at = Rules.CAMP_AT + Vector2(0, 2.85)
	hero_height = 0.0
	hero_floor = 0.0
	hero_tower = {}
	world.set_season(World.WorldSeason.load_choice(settings))
	world.frame_menu()
	ui.reset_touch()
	_sync_browser_pointer_prompt()
	release_mouse()
	show_menu_hero()
	MusicManager.play_menu()
	if behind_menu:
		ui.hide()
		returned_to_menu.emit()
	else:
		ui.show_menu("start")

## Every run — and the camp behind the start menu — begins from a fresh level 1 camp (ADR-0042): no structure
## carries an earlier run's level, damage, people, money, quests or night. (The hero's ability levels still save
## in their own profile sections via save_profile; an old "progress" section is simply never read again.)
func make_starting_camp() -> void:
	load_camp_view()
	camp.reset()
	camp_guards.reset()
	show_camp()

# --- dev mode (scripts/dev_mode.gd) -------------------------------------------------------------------------

## This run is a dev run: endless money, an unbreakable camp and an immortal hero; the run itself starts as any
## other (camp level 1, the pistol, the saved ability level). Never saved, never in a co-op room.
var dev_run_on := false

func dev_run() -> bool:
	return DevMode.enabled and (coop_players == null or not coop_players.client.in_room())

## The dev mode's instant building: a structure's upgrade or the camp's next level just started is done at once (its
## timer runs out now; a camp level still waits, as in any run, while someone stands where its buildings appear).
## The building times themselves (camp.tres) are not changed.
func complete_dev_builds() -> void:
	if not dev_run_on:
		return
	for id in camp.order:
		var item := camp.of(id)
		if item.upgrading():
			item.upgrade_left = CampState.WAIT_LEFT
	camp.step(CampState.WAIT_LEFT)

## The start of a dev run: only the money; the camp and the hero are spared in hurt_structure and hurt_hero.
func apply_dev_mode() -> void:
	dev_run_on = true
	economy.money = DevMode.MONEY

## Endless money: whatever is spent comes back at once (prices and checks stay as they are).
func top_up_dev_money(money: int) -> void:
	if dev_run_on and money < DevMode.MONEY:
		economy.money = DevMode.MONEY

## The start menu turns the dev mode on or off (only between runs). The settings are read again from the file:
## on, the dev mode's changes stay in memory; off, the game is back to the saved options.
func set_dev_mode(on: bool) -> void:
	if active or DevMode.enabled == on:
		return
	if ability.save_due != 0:
		save_profile()              # a real pending save goes out before the mode takes over
	DevMode.enabled = on
	settings = ConfigFile.new()
	settings.load(profile_path)
	var saved_hero := str(settings.get_value("options", "hero", hero_id))
	if Rules.heroes().has(saved_hero) and saved_hero != hero_id:
		choose_hero(saved_hero, false)
	auto_aim = bool(settings.get_value("options", "auto_aim", DisplayServer.is_touchscreen_available()))
	sound_on = bool(settings.get_value("options", "sound", true))
	MusicManager.load_settings(profile_path)
	world.set_season(World.WorldSeason.load_choice(settings))
	world.camera.set_view(int(settings.get_value("options", "view", 1)))
	var choice := str(settings.get_value("options", "quality", "auto"))
	if choice != quality.choice:
		quality.choose(choice)
	ability.select(Rules.hero_class(hero_id), settings)
	ui.refresh()

# --- camp ----------------------------------------------------------------------------------------------

func set_up_camp() -> void:
	camp_config = CampConfig.get_shared()
	quest_config = QuestConfig.get_shared()
	camp.setup(camp_config)
	camp_guards.setup(camp_config)
	# a hit only changes numbers (the status bar); the scene changes when a level, a ruin or a restoration does
	camp.changed.connect(func(_id: String):
		refresh_camp_status()
		refresh_structure_status())
	camp.upgraded.connect(structure_upgraded)
	camp.destroyed.connect(structure_destroyed)
	camp.fence_segment.connect(fence_segment_changed)
	camp.restored.connect(func(id: String):
		show_camp()
		ui.notice("%s восстановлен%s" % [camp_config.spec(id).title, structure_ending(id)]))
	load_camp_view()

func camp_level() -> Camp:
	return camp_model

## The camp's area loaded: its scene comes in and shows the state as it is now (levels, health, ruins).
func load_camp_view() -> void:
	if is_instance_valid(camp_model):
		return
	camp_model = CampSite.new().setup(camp_config, camp_holder)
	camp_view_level = camp.camp_level
	camp_plate_rect = camp_model.plate()
	show_camp()

## The camp's area unloaded: the scene goes, the state (CampState, guards' timers, upgrades) stays and keeps
## ticking. Rays, collision and zombies treat the camp as the plate alone meanwhile.
func unload_camp_view() -> void:
	if not is_instance_valid(camp_model):
		return
	camp_holder.remove_child(camp_model)
	camp_model.queue_free()
	camp_model = null
	world.set_fire(null)
	world.set_lantern(null)
	camp_status.hide()
	for status in structure_statuses.values():
		(status as StructureStatus).set_shown(false)
	for status in segment_statuses.values():
		(status as StructureStatus).set_shown(false)
	squad.navigation_dirty = true

## The scene shows the state: levels, the fence segments (a breach where one fell), darkened ruins; paths follow
## the boxes. The view also (re)registers the fence segments' definitions with the state.
func show_camp() -> void:
	if not is_instance_valid(camp_model):
		return
	if camp_model.show_structures(camp):
		squad.navigation_dirty = true
	camp.register_fence_segments(camp_model.fence_segment_defs())
	reconcile_siege_panels()
	camp_plate_rect = camp_model.plate()
	keep_on_tower()
	squad.extra_followers = camp_squad_bonus()
	camp_guards.sync_staff(self, camp_model)
	update_camp_model()
	refresh_camp_status()
	refresh_structure_status()

func update_camp_model() -> void:
	camp_model.rotation.z = 0.0
	sync_camp_fire()

func sync_camp_fire() -> void:
	var fire_light := camp_level().fire_light()
	world.set_fire(fire_light)
	world.set_lantern(camp_level().lantern_light())
	world.set_electric(camp_level().electric_lights())
	camp_fire_shown = fire_light != null
	refresh_camp_status()
	if fire_light != null and fire_light.is_inside_tree() and camp_status.is_inside_tree():
		camp_status.global_position = fire_light.global_position + Vector3.UP * 1.05

func refresh_camp_status() -> void:
	# The fire card carries the whole camp's health; at full health nothing is shown (each hurt building and
	# fence segment has its own status).
	# The world-space card can fill the screen when the camera is close to the fire.
	# Keep it out of the store/journal and pause UI; structure labels are independent.
	camp_status.visible = active and not camp_menu_open and not paused and camp_fire_shown and camp_hp < camp_max_hp
	if camp_status.visible:
		camp_status.set_values(camp_hp, camp_max_hp, squad.fighters.size(), squad.role_limit("follower"))

## Structures and damaged fence segments show their health in the world (bar + numbers over the object).
## Refreshed from CampState events and camp rebuilds only; the fence aggregate stands over the gate, and a
## segment's own status appears where it was hurt (a breach the player can find and repair). At full health a
## structure shows nothing, like the segments always did.
func refresh_structure_status() -> void:
	if not is_instance_valid(camp_model):
		for status in structure_statuses.values():
			(status as StructureStatus).set_shown(false)
		for status in segment_statuses.values():
			(status as StructureStatus).set_shown(false)
		return
	for id in camp.order:
		var item: CampStructure = camp.of(id)
		var status := _structure_status(id)
		status.set_values(item.hp, item.max_hp, camp_config.spec(id).title)
		status.global_position = _structure_status_at(id)
		status.set_shown(item.hp < item.max_hp)
	# A hit refreshes these often. Keep unchanged billboards visible instead of
	# hiding and showing every damaged panel in the same frame.
	for sid in segment_statuses:
		if not camp.fence_segments.has(sid):
			(segment_statuses[sid] as StructureStatus).set_shown(false)
	for sid in camp.fence_segments:
		var seg: Dictionary = camp.fence_segments[sid]
		var center: Vector2 = seg.get("center", Vector2.INF)
		if float(seg.hp) >= float(seg.max_hp) or not center.is_finite():
			if segment_statuses.has(sid):
				(segment_statuses[sid] as StructureStatus).set_shown(false)
			continue
		var status := _segment_status(sid)
		status.set_values(float(seg.hp), float(seg.max_hp))
		var height := 2.2
		match String(seg.get("kind", "panel")):
			"post":
				height = 4.0
			"gate":
				height = 2.45			# under the fence aggregate over the same gate (3.3)
		status.global_position = Vector3(center.x, height, center.y)
		status.set_shown(true)

func _structure_status(id: String) -> StructureStatus:
	if not structure_statuses.has(id):
		var status := StructureStatus.new()
		status.setup(1.5 if id == CampState.FENCE else 1.3)
		add_child(status)
		structure_statuses[id] = status
	return structure_statuses[id]

func _segment_status(sid: String) -> StructureStatus:
	if not segment_statuses.has(sid):
		var status := StructureStatus.new()
		status.setup(0.95)
		add_child(status)
		segment_statuses[sid] = status
	return segment_statuses[sid]

## Over the gate for the fence aggregate; over the measured top of the building for the rest.
func _structure_status_at(id: String) -> Vector3:
	if id == CampState.FENCE:
		var gate: Dictionary = camp.fence_segments.get("gate", {})
		var center: Vector2 = gate.get("center", Vector2.INF)
		if center.is_finite():
			return Vector3(center.x, 3.3, center.y)
		return Vector3(Rules.CAMP_AT.x, 3.3, Rules.CAMP_AT.y)
	var rect: Rect2 = camp_model.structure_rects.get(id, Rect2())
	var center := rect.get_center()
	var item: CampStructure = camp.of(id)
	var top := 2.7
	for module in camp_model.modules_of(id, item.level):
		if not module.visible:
			continue
		for item_mesh in Camp.drawn(module):
			if item_mesh is MeshInstance3D:
				var mesh := item_mesh as MeshInstance3D
				top = maxf(top, (mesh.global_transform * mesh.get_aabb()).end.y)
	return Vector3(center.x, top + 0.55, center.y)

func structure_ending(id: String) -> String:
	return "а" if id in ["hq", "fence"] else ""

func structure_upgraded(id: String, level: int) -> void:
	var started := qa_timer()
	show_camp()
	qa_cost(&"upgrade_applied", started, "%s:%d" % [id, level], 0)
	upgraded += 1
	award_construction()
	check_quests()
	var spec := camp_config.spec(id)
	ui.notice("%s · уровень %d · %s" % [spec.title, level, spec.level(level).benefit])
	if active:
		play_sound("build", -8.0)

## Followers the camp level's barracks add to Rules.SQUAD_MAX: its `squad` effect while the tent (the barracks'
## structure) stands.
func camp_squad_bonus() -> int:
	return int(camp.camp_effect("squad", 0)) if camp_operational() else 0

## Someone stands where camp level `level`'s buildings will appear (the hero, a follower, a guard, the staff or a
## zombie): the finished level waits (CampState.camp_site_waits) rather than build over them.
func camp_site_busy(level: int) -> bool:
	if not is_instance_valid(camp_model):
		return false
	var rects := camp_model.level_rects(level)
	if rects.is_empty():
		return false
	var spots: Array[Vector2] = [hero_at]
	for unit in squad.fighters + squad.guards + camp_guards.alive():
		spots.append(unit.at)
	for person in camp_guards.staff.values():
		spots.append(person.at)
	for e in enemies:
		spots.append(e.at)
	for rect in rects:
		var near := rect.grow(0.45)
		for at in spots:
			if near.has_point(at):
				return true
	return false

func structure_destroyed(id: String) -> void:
	show_camp()
	detection.stop_target(camp_target(id))
	camp_warning = 3.2
	var spec := camp_config.spec(id)
	match id:
		CampState.HQ: ui.notice("Палатка разрушена: найм и замена охраны на паузе")
		CampState.FENCE: ui.notice("Ограждение разрушено полностью: лагерь открыт")
		_: ui.notice("%s разрушен" % spec.title)

## Detection target id of a structure's attack (ADR-0008: stable ids). The fence keeps the camp's old id.
static func camp_target(id: String) -> StringName:
	return &"camp" if id == CampState.FENCE else StringName("camp_" + id)

## The tent stands: it shelters the squad, runs the recruitment and the camp's development.
func camp_operational() -> bool:
	return camp.operational(CampState.HQ)

## The fence stands whole: the plate keeps zombies out and whoever is inside it is out of their reach. One
## fallen segment is a breach: the camp is open exactly there, and only there.
func camp_closed() -> bool:
	return camp.operational(CampState.FENCE) and camp.fence_breaches().is_empty()

## One fence segment fell (or was repaired): its piece, boxes and gates follow at once; the rest of the fence
## never notices. A fresh breach draws the hero's eye (throttled like the attack warning).
func fence_segment_changed(sid: String, destroyed_now: bool) -> void:
	if qa_trace != null and destroyed_now:
		qa_trace.record(&"breach", night, sid)
	if destroyed_now and phase == "night" and not coop_is_guest():
		var center: Vector2 = camp.fence_segments.get(sid, {}).get("center", Vector2.INF)
		if center.is_finite():
			defense_intact &= ~(1 << perimeter_side(center))
	show_camp()
	if destroyed_now and camp_warning <= 0.0:
		ui.notice("Пролом в ограждении!")
		camp_warning = 3.2

func camp_shelters(at: Vector2) -> bool:
	return camp_closed() and is_instance_valid(camp_model) and camp_plate().has_point(at)

# --- gates (ADR-0025) -----------------------------------------------------------------------------------

## Metres from a gate's face within which E takes the hero through it, and how far from its far face he comes out.
const GATE_REACH := 1.9
const GATE_CLEARANCE := 1.1

## A gate depends on its own visible segment, not on whether the entire perimeter is intact.
## A breach elsewhere disables camp shelter but does not disable a standing gate.
func camp_gated() -> bool:
	return is_instance_valid(camp_model) and not camp_model.gates.is_empty()

## Inside the closed perimeter: the camp's plate (the fence line runs along its edge).
func inside_gates(at: Vector2) -> bool:
	return camp_plate().has_point(at)

## The shut gate between `from` and `to` when they lie on its two sides, {} otherwise.
func gate_between(from: Vector2, to: Vector2) -> Dictionary:
	if not camp_gated() or inside_gates(from) == inside_gates(to):
		return {}
	return camp_model.nearest_gate(from)

## The gate the hero stands at and may pass now ({} when none): on the ground, not in the tent menu, not held.
func gate_at_hero() -> Dictionary:
	if not active or paused or hero_hp <= 0 or camp_menu_open or pinned_by != null or not camp_gated() or hero_altitude() > 0.4:
		return {}
	return camp_model.gate_near(hero_at, GATE_REACH)

## E (or the touch button) at a gate: the hero comes out in front of it on the other side, and the followers who
## were with him on this side come through with him (Squad.cross_with_hero). True when the gate was used.
func use_gate() -> bool:
	var gate := gate_at_hero()
	if gate.is_empty():
		return false
	var was_inside := inside_gates(hero_at)
	var target := resolve_hero(Camp.gate_spot(gate, hero_at, GATE_CLEARANCE, true))
	if inside_gates(target) == was_inside:
		ui.notice("Проход у ворот перекрыт")
		return true
	var from := hero_at
	place_hero(target)
	squad.cross_with_hero(self, gate, from, was_inside)
	play_sound("build", -14.0, 0.8)
	ui.refresh()
	return true

# --- watchtowers (ADR-0025) ------------------------------------------------------------------------------

## Metres from a watchtower's stairs' foot within which E takes the hero up.
const TOWER_REACH := 1.6

## The watchtower the hero may climb or leave now ({} when none): the one he stands on, or one whose stairs' foot
## he stands by on the ground; not in the tent menu, not held, not dead.
func tower_at_hero() -> Dictionary:
	if not active or paused or hero_hp <= 0 or camp_menu_open or pinned_by != null or not is_instance_valid(camp_model):
		return {}
	if not wall_ladder.is_empty():
		return {}
	if not hero_tower.is_empty():
		# Bridges can have a fallback ground anchor, but only a real access permits descent.
		if hero_tower.has("bridge") or (hero_tower.has("catwalk") and not hero_tower.get("has_access", false)):
			return {}
		if not (hero_tower.foot as Vector2).is_finite():
			return {}
		var deck := (hero_tower.deck as Rect2).grow(-PLAYER_RADIUS)
		var top: Vector2 = (hero_tower.arrive as Vector2).clamp(deck.position, deck.end)
		return hero_tower if deck.grow(0.006).has_point(hero_at) and hero_at.distance_squared_to(top) <= 0.85 * 0.85 else {}
	if hero_altitude() > 0.4:
		return {}
	var tower := camp_model.tower_near(hero_at, TOWER_REACH)
	if tower.is_empty() and inside_gates(hero_at):
		return camp_model.catwalk_near(hero_at)
	if tower.has("watch_slot") and not inside_gates(hero_at):
		return {}
	return tower

## E (or the touch button) at a watchtower: up its stairs onto the deck beside the sentry, or back down to their
## foot. There are no climbing clips, so the way up is a step, as through a gate. True when a tower was used.
func use_tower() -> bool:
	var tower := tower_at_hero()
	if tower.is_empty():
		return false
	if tower.has("ladder_at"):
		begin_wall_ladder(tower, hero_tower.is_empty())
		return true
	if hero_tower.is_empty():
		place_hero(tower.arrive)
		hero_tower = camp_model.connected_post(tower) if tower.has("watch_slot") else tower
		hero_floor = camp_model.walkway_floor(hero_tower, hero_at)
		hero_at = deck_position(hero_at, hero_at)
		hero_model.position = World.to_3d(hero_at, hero_floor)
		if tower.has("watch_slot") or tower.has("catwalk"):
			direction = -(tower.out as Vector2)
			if not is_zero_approx(direction.y):
				direction = Vector2(0.0, signf(direction.y))
			hero_model.rotation.y = facing(direction)
			world.camera.yaw = atan2(direction.x, -direction.y)
			world.camera.pitch = clampf(world.camera.pitch, 0.0, deg_to_rad(12))
		update_camera(0.0, true)
	else:
		leave_tower()
	play_sound("build", -16.0, 1.1)
	ui.refresh()
	return true

## A short real traversal, not a teleport. The stair path at the other posts is unchanged.
func begin_wall_ladder(route: Dictionary, up: bool) -> void:
	var level := float(route.floor)
	wall_ladder = {"route": route, "up": up, "clock": 0.0, "duration": level / 2.2, "start": hero_at}
	hero_tower = {}
	hero_height = 0.0
	jump_speed = 0.0
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	firing = false
	shoulder_aim = false
	aim_hold = 0.0
	ui.reset_touch()
	direction = -(route.out as Vector2)
	hero_model.rotation.y = facing(direction)
	if hero_animator != null:
		hero_animator.aim(false)
		hero_animator.move_local(Vector2.ZERO, true, 1.0)
	if is_instance_valid(weapon_model):
		weapon_model.hide()
	prepare_wall_ladder_hands()
	ui.refresh()

func prepare_wall_ladder_hands() -> void:
	# Reuse the imported skeleton, without a new rig or animation pack. The two IK
	# chains are active only during ladder travel.
	_hero_head_eye()
	if not is_instance_valid(hero_rig):
		return
	if not wall_ladder_ik.is_empty() and (not is_instance_valid(wall_ladder_ik[0]) or wall_ladder_ik[0].get_parent() != hero_rig):
		wall_ladder_ik.clear()
	if not wall_ladder_ik.is_empty():
		return
	for side in ["Left", "Right"]:
		var root_bone: String = side + "UpperArm"
		var tip_bone: String = side + "Hand"
		if hero_rig.find_bone(root_bone) < 0 or hero_rig.find_bone(tip_bone) < 0:
			continue
		var ik := SkeletonIK3D.new()
		ik.root_bone = root_bone
		ik.tip_bone = tip_bone
		ik.override_tip_basis = false
		hero_rig.add_child(ik)
		wall_ladder_ik.append(ik)

func clear_wall_ladder() -> void:
	if wall_ladder.is_empty():
		return
	wall_ladder.clear()
	for ik in wall_ladder_ik:
		if is_instance_valid(ik):
			ik.stop()
	if is_instance_valid(weapon_model):
		weapon_model.show()

func step_wall_ladder(delta: float) -> void:
	var route: Dictionary = wall_ladder.route
	if not is_instance_valid(camp_model) or int(route.generation) != camp_model.catwalk_revision or pinned_by != null:
		var safe := hero_at
		if is_instance_valid(camp_model) and not camp_model.blocked(route.foot, PLAYER_RADIUS):
			safe = route.foot
		place_hero(resolve_ground_actor(safe, PLAYER_RADIUS, 0.0))
		return
	wall_ladder.clock = float(wall_ladder.clock) + delta
	var clock := float(wall_ladder.clock)
	var duration := float(wall_ladder.duration)
	var up := bool(wall_ladder.up)
	var travel := clampf((clock - 0.18) / duration, 0.0, 1.0)
	var floor_y := float(route.floor)
	var at: Vector2 = route.ladder_at
	var finish_at: Vector2 = route.arrive if up else route.foot
	hero_floor = floor_y * (travel if up else 1.0 - travel)
	if clock < 0.18:
		hero_at = (wall_ladder.start as Vector2).lerp(at, clock / 0.18)
	elif clock >= duration + 0.18:
		hero_at = at.lerp(finish_at, clampf((clock - duration - 0.18) / 0.18, 0.0, 1.0))
	else:
		hero_at = at
	hero_model.position = World.to_3d(hero_at, hero_floor)
	var rungs: Vector2 = route.rungs
	var axis: Vector2 = route.along
	for index in wall_ladder_ik.size():
		var ik := wall_ladder_ik[index]
		if not is_instance_valid(ik):
			continue
		var side := -1.0 if index == 0 else 1.0
		var grip := hero_floor + 1.40 + 0.12 * sin((hero_floor / 0.60) * TAU + PI * float(index))
		grip = minf(grip, floor_y + 0.53)
		if grip < floor_y - 0.02:
			grip = 0.28 + roundf((grip - 0.28) / 0.30) * 0.30
		ik.target = Transform3D(Basis.IDENTITY, World.to_3d(rungs + axis * side * 0.26, grip))
		if not ik.is_running():
			ik.start()
	update_camera(delta)
	if clock < duration + 0.36:
		return
	place_hero(finish_at if up else resolve_ground_actor(finish_at, PLAYER_RADIUS, 0.0))
	if up:
		hero_tower = camp_model.connected_post(route) if route.has("watch_slot") else route
		hero_floor = floor_y
		hero_at = deck_position(hero_at, hero_at)
		hero_model.position = World.to_3d(hero_at, hero_floor)
		update_camera(0.0, true)
	ui.refresh()

## Back down to the foot of the stairs (E on the deck, or the tower is gone from under him).
func leave_tower() -> void:
	var tower := hero_tower
	if tower.is_empty():
		return
	var foot: Vector2 = tower.foot
	if tower.has("catwalk") and (not foot.is_finite() or (is_instance_valid(camp_model) and camp_model.blocked(foot, PLAYER_RADIUS))):
		foot = camp_plate().get_center()
	place_hero(resolve_ground_actor(foot, PLAYER_RADIUS, 0.0))

## A place on the hero's deck for `at`: inside its railing and clear of the sentry standing there.
func deck_position(at: Vector2, previous: Vector2) -> Vector2:
	var old := hero_tower
	if hero_tower.has("route_idx"):
		hero_tower = camp_model.next_walkway(hero_tower, at, PLAYER_RADIUS)
	var deck: Rect2 = (hero_tower.deck as Rect2).grow(-PLAYER_RADIUS)
	at = at.clamp(deck.position, deck.end)
	if hero_tower.has("catwalk") and not hero_tower.has("bridge"):
		return at
	for sentry in camp_guards.sentries:
		if sentry != null and deck.grow(1.0).has_point(sentry.at):
			var clearance := PLAYER_RADIUS + Squad.RADIUS
			at = push_circle(at, sentry.at, clearance).clamp(deck.position, deck.end)
			if (hero_tower.has("watch_slot") or hero_tower.has("bridge")) and at.distance_squared_to(sentry.at) < clearance * clearance:
				hero_tower = old
				deck = (old.deck as Rect2).grow(-PLAYER_RADIUS)
				return previous.clamp(deck.position, deck.end)
	return at.clamp(deck.position, deck.end)

## True while the hero's watchtower still stands; a tower that went away (a new run, the camp level gone) drops him
## at its foot.
func keep_on_tower() -> void:
	if hero_tower.is_empty():
		return
	if hero_tower.has("route_idx") and is_instance_valid(camp_model):
		if int(hero_tower.generation) == camp_model.catwalk_revision:
			return
		var supported := camp_model.catwalk_at(hero_at, hero_floor, PLAYER_RADIUS)
		if not supported.is_empty():
			# Losing a different panel does not move a player still on solid footing.
			if not (supported.foot as Vector2).is_finite():
				supported = supported.duplicate()
				supported.foot = hero_tower.foot
			hero_tower = supported
			return
		leave_tower()
	elif not is_instance_valid(camp_model) or not camp_model.tower_stands(hero_tower):
		leave_tower()

## Where the squad gathers: round the hero, or round the stairs' foot while he is up a watchtower (they wait below).
func squad_anchor() -> Vector2:
	return hero_at if hero_tower.is_empty() else (hero_tower.foot as Vector2)

## The way the squad's formation faces: the hero's, or off the tower while he is up one.
func squad_facing() -> Vector2:
	return direction if hero_tower.is_empty() else (hero_tower.out as Vector2)

## A structure's benefit, nothing while it lies in ruins.
func camp_effect(id: String, key: String, fallback: Variant = null) -> Variant:
	return camp.of(id).effect(key, fallback)

## The command menu is available at the active command post's interaction point.
func near_tent(at := Vector2.INF) -> bool:
	return menu_spot(at) == "camp"

func menu_spot(at := Vector2.INF) -> String:
	if not is_instance_valid(camp_model):
		return ""
	if not at.is_finite() and (not hero_tower.is_empty() or hero_altitude() > 0.4):
		return ""
	return camp_model.menu_point_near(at if at.is_finite() else hero_at, camp_menu_spot if camp_menu_open and not at.is_finite() else "")

## Guidance while on foot inside the camp, never a second way to open a menu.
func camp_menu_approach() -> Dictionary:
	if not active or paused or hero_hp <= 0 or camp_menu_open or tutorial != null or pinned_by != null:
		return {}
	if not is_instance_valid(camp_model) or not wall_ladder.is_empty() or not hero_tower.is_empty():
		return {}
	if hero_altitude() > 0.4 or not inside_gates(hero_at):
		return {}
	return camp_model.menu_approach_near(hero_at)

func set_camp_menu(open: bool) -> void:
	if camp_menu_open == open:
		return
	camp_menu_open = open
	if open:
		world.unstage_canvas()   # still drawn on the warm-up stage: back home before it shows
	firing = false
	shoulder_aim = false
	if open:
		ui.reset_touch()
	_sync_locked_cursor()
	_sync_browser_pointer_prompt()
	ui.refresh()

func toggle_camp_menu() -> void:
	if not active or paused or hero_hp <= 0:
		return
	if camp_menu_open:
		set_camp_menu(false)
		return
	var spot := menu_spot()
	if spot != "":
		camp_menu_spot = spot
		ui.camp_menu.show_tab(spot)
		set_camp_menu(true)

func watch_tent() -> void:
	if camp_menu_open and menu_spot() != camp_menu_spot:
		set_camp_menu(false)

func structure_upgrade_price(id: String) -> int:
	return camp.upgrade_cost(id)

## The tent menu's "Улучшить": paid now, done when its timer runs out (day or night, wherever the hero is).
func upgrade_structure(id: String) -> bool:
	if not active:
		return false
	var blocked := camp.upgrade_block(id)
	var price := camp.upgrade_cost(id)
	if blocked == "" and not economy.can_afford(price):
		blocked = "Нужно $%d" % price
	if blocked != "":
		ui.notice(blocked)
		return false
	if coop_is_guest():
		coop_world.request_action("upgrade", id)
		return false
	economy.spend(price)
	camp.start_upgrade(id)
	if qa_trace != null:
		qa_trace.record(&"upgrade_order", night, id)
	if staff_alive("engineer"):
		var building := camp.of(id)
		building.upgrade_left *= 0.85
		building.upgrade_total *= 0.85
	complete_dev_builds()
	var item := camp.of(id)
	if item.upgrading():
		ui.notice("%s: улучшение до уровня %d · %d с" % [camp_config.spec(id).title, item.level + 1, ceili(item.upgrade_left)])
	play_sound("build", -9.0)
	ui.refresh()
	return true

## What a full repair of `id` costs (the engineer's discount included).
func structure_repair_price(id: String) -> int:
	var price := camp.repair_price(id)
	var cost := 0 if price <= 0.0 else repair_cost(price)
	if cost > 0 and staff_alive("engineer"):
		cost = maxi(1, roundi(cost * 0.75))
	return cost

## "Восстановить": the whole health back for money; the level stays. A destroyed tent is always restorable.
func repair_structure(id: String) -> bool:
	if not active:
		return false
	var blocked := camp.repair_block(id)
	# The room owner checks and pays for repairs to the shared perimeter.
	if id == CampState.FENCE and blocked == "" and coop_is_guest():
		coop_world.request_action("repair", id)
		return false
	var price := structure_repair_price(id)
	if blocked == "" and not economy.can_afford(price):
		blocked = "Для ремонта нужно $%d" % price
	if blocked != "":
		ui.notice(blocked)
		return false
	if coop_is_guest():
		coop_world.request_action("repair", id)
		return false
	var enemy_damage := camp.of(id).enemy_damage
	economy.spend(price)
	var restored := camp.repair(id)
	if qa_trace != null and restored > 0.0:
		qa_trace.record(&"repair", night, id)
	credit_repair(restored, enemy_damage)
	repaired += 1
	counters["repairs"] = int(counters.get("repairs", 0)) + 1
	check_quests()
	play_sound("build", -8.0)
	ui.refresh()
	return true

# --- fence repair in place: the hero walks up to the hurt segment and repairs it with E ----------------------

## Metres from a damaged segment's centre within which E repairs it (a standing panel stops the hero about a
## metre short of its centre; a breach lets him stand on it).
const FENCE_REPAIR_REACH := 2.2

## The damaged fence segment the hero may repair now ("" when none): on the ground, not in the tent menu, not held.
func fence_segment_at_hero() -> String:
	if not active or paused or hero_hp <= 0 or camp_menu_open or pinned_by != null or not is_instance_valid(camp_model):
		return ""
	if not hero_tower.is_empty() or hero_altitude() > 0.4:
		return ""
	return camp.fence_segment_damaged_near(hero_at, FENCE_REPAIR_REACH)

## What repairing the segment `sid` costs (the engineer's discount included, as structure_repair_price).
func fence_segment_price(sid: String) -> int:
	var price := camp.fence_segment_repair_price(sid)
	var cost := 0 if price <= 0.0 else repair_cost(price)
	if cost > 0 and staff_alive("engineer"):
		cost = maxi(1, roundi(cost * 0.75))
	return cost

## E at a damaged segment: that segment whole again for money, in the place it stands (no menu trip to the tent).
func repair_fence_segment(sid: String) -> bool:
	if not active or sid == "":
		return false
	var blocked := camp.fence_segment_block(sid)
	var price := fence_segment_price(sid)
	if blocked == "" and not economy.can_afford(price):
		blocked = "Для ремонта нужно $%d" % price
	if blocked != "":
		ui.notice(blocked)
		return false
	if coop_is_guest():
		coop_world.request_action("repair_fence", sid)
		return false
	var enemy_damage := camp.of(CampState.FENCE).enemy_damage
	economy.spend(price)
	var restored := camp.repair_fence_segment(sid)
	if qa_trace != null and restored > 0.0:
		qa_trace.record(&"repair_segment", night, sid)
	credit_repair(restored, enemy_damage)
	repaired += 1
	counters["repairs"] = int(counters.get("repairs", 0)) + 1
	check_quests()
	play_sound("build", -8.0)
	ui.refresh()
	return true

## E (or the touch button) at the damaged segment under the hero. True when a segment was repaired.
func use_fence_repair() -> bool:
	var sid := fence_segment_at_hero()
	if sid == "":
		return false
	repair_fence_segment(sid)
	return true

# --- camp staff: hired, never automatic ---------------------------------------------------------------------
# Roles, prices and requirements live in CampConfig.staff_roles; the roster (hired/alive/dead per post) lives in
# CampState.staff and is saved with the camp. A fallen guard or sentry is rehired here for the same price.

func staff_def(role: String) -> Dictionary:
	return camp_config.staff_roles.get(role, {})

func staff_price(role: String) -> int:
	return int(staff_def(role).get("price", 0))

func staff_alive(role: String) -> bool:
	if role == "guard" or role == "sentry":
		return staff_any_alive(role)
	return camp.staff_single(role) == "alive"

func staff_any_alive(role: String) -> bool:
	if role == "guard":
		for slot in camp.patrol_slots():
			if camp.staff_patrol_at(slot) == "alive":
				return true
	elif role == "sentry":
		for slot in camp.staff.get("sentries", []).size():
			if camp.staff_sentry_at(slot) == "alive":
				return true
	return false

## Sentry posts there are to hire for: the watchtowers of the shown camp (7 in the shelter).
func sentry_post_count() -> int:
	return camp_model.watch_markers.size() if is_instance_valid(camp_model) else 7

## Compass direction of the actual hired post, updated with the camp layout.
func sentry_flank(slot: int) -> String:
	if not is_instance_valid(camp_model) or slot < 0 or slot >= camp_model.watch_markers.size():
		return ""
	var at := camp_model.relative(camp_model.watch_markers[slot]).origin
	return GUARD_FLANKS[perimeter_side(Vector2(at.x, at.z))]

## Why `role` (in `slot`, -1: the first free post) cannot be hired now ("" when it can). Money is the caller's.
func staff_block(role: String, slot := -1) -> String:
	var def := staff_def(role)
	if def.is_empty():
		return "Нет такой должности"
	var structure := String(def.get("structure", "hq"))
	var item := camp.of(structure)
	if item == null:
		return "Нет такой постройки"
	if item.destroyed():
		return "%s разрушен" % camp_config.spec(structure).title
	var min_level := int(def.get("min_level", 1))
	if item.level < min_level:
		return "Нужен %s ур. %d" % [camp_config.spec(structure).title, min_level]
	match role:
		"guard":
			if slot >= 0 and slot >= camp.patrol_slots():
				return "Нет такого поста"
			if slot >= 0 and camp.staff_patrol_at(slot) == "alive":
				return "Уже на посту"
			if slot < 0 and not camp.patrol_slots() > 0:
				return "Палатка не держит постов"
		"sentry":
			if slot >= 0 and slot >= sentry_post_count():
				return "Нет такой вышки"
			if slot >= 0 and camp.staff_sentry_at(slot) == "alive":
				return "Уже на вышке"
		_:
			if camp.staff_single(role) == "alive":
				return "Уже работает"
	return ""

## The tent menu's "Нанять": paid now, the person reports at once (the guards' step spawns them, the staff
## places sync with the view) and stays in the roster between sessions. Returns the filled slot (-1: none).
func hire_staff(role: String, slot := -1) -> bool:
	if not active:
		return false
	var blocked := staff_block(role, slot)
	var price := staff_price(role)
	if blocked == "" and not economy.can_afford(price):
		blocked = "Для найма нужно $%d" % price
	if blocked != "":
		ui.notice(blocked)
		return false
	if coop_is_guest():
		coop_world.request_action("hire", role, slot)
		return false
	var filled := slot
	match role:
		"guard":
			if filled < 0:
				for i in camp.patrol_slots():
					if camp.staff_patrol_at(i) != "alive":
						filled = i
						break
			camp.staff_set_patrol(filled, "alive")
		"sentry":
			if filled < 0:
				for i in sentry_post_count():
					if camp.staff_sentry_at(i) != "alive":
						filled = i
						break
			camp.staff_set_sentry(filled, "alive")
		_:
			camp.staff_set(role, "alive")
	economy.spend(price)
	if qa_trace != null:
		qa_trace.record(&"hire", night, role)
	if is_instance_valid(camp_model):
		camp_guards.sync_staff(self, camp_model)
	var flank := sentry_flank(filled) if role == "sentry" else ""
	var assignment := (" · %s, вышка %d" % [flank, filled + 1]) if flank != "" else (" · пост %d" % (filled + 1) if filled >= 0 else "")
	ui.notice("%s нанят%s" % [String(staff_def(role).get("title", role)), assignment])
	play_sound("build", -8.0)
	check_quests()
	ui.refresh()
	return true

## A weapon's price after the gunsmith's discount (he works the armory counter).
func weapon_price(id: String) -> int:
	var cost := int(Rules.WEAPONS[id].cost)
	return maxi(1, ceili(cost * 0.85)) if staff_alive("gunsmith") and cost > 0 else cost

# --- quests: one at a time, measured from the live state, paid once -------------------------------------------
# The chain (QuestConfig) only ever asks for things the camp already does; progress is read from the counters
# and the camp at the moment something relevant happens (a kill, a dawn, an upgrade, a hire, a repair, a perk)
# — never polled. A requirement already met when its turn comes is paid at once, so nothing ever blocks.

func quest_def() -> QuestDef:
	if quest_config == null or quest_index < 0 or quest_index >= quest_config.quests.size():
		return null
	return quest_config.quests[quest_index]

## [current, target] of a quest against the live camp and counters.
func quest_progress(def: QuestDef) -> Array:
	match def.kind:
		"nights":
			return [int(counters.get("nights", 0)), def.level]
		"kills":
			return [int(counters.get("kills", 0)), def.level]
		"repairs":
			return [int(counters.get("repairs", 0)), def.level]
		"hero":
			return [int(counters.get("hero", 0)), def.level]
		"level":
			var item := camp.of(def.structure)
			return [0 if item == null else item.level, def.level]
		"hire":
			return [1 if staff_alive(def.role) else 0, 1]
	return [0, def.level]

## The HUD chip's line for the active quest ("" when the chain is finished).
func quest_text() -> String:
	var def := quest_def()
	if def == null:
		return ""
	var progress := quest_progress(def)
	return "%s · %d/%d · +%d$" % [def.title, mini(int(progress[0]), int(progress[1])), int(progress[1]), def.reward]

## Pays every quest whose requirement is already met (in chain order), then refreshes the chip. Called after
## each event that can move a counter or a level; the payout itself is the quest's reward, once per quest id.
func check_quests() -> void:
	if tutorial != null or quest_config == null:
		return
	var guard := 0
	while guard < quest_config.quests.size():
		guard += 1
		var def := quest_def()
		if def == null:
			break
		var progress := quest_progress(def)
		if int(progress[0]) < int(progress[1]):
			break
		if quest_done.has(def.id):
			quest_index += 1
			continue
		quest_done[def.id] = true
		quest_index += 1
		economy.earn(def.reward, "quest")
		ui.notice("Задание выполнено: %s  +%d$" % [def.title, def.reward])
		play_sound("gold", -8.0)
	ui.refresh_quest()

## The medic can reach living allies anywhere in camp; players must visit the clinic.
## Co-op guests heal only their own local hero from the host's replicated clinic state.
func step_medpost(delta: float) -> void:
	var heal := float(camp_effect("medpost", "heal", 0.0))
	if heal <= 0.0 or not is_instance_valid(camp_model):
		camp_care_elapsed = 0.0
		return
	if staff_alive("medic"):
		heal *= 1.6
	if hero_hp > 0.0 and hero_hp < hero_max_hp and hero_in_medpost_zone():
		hero_hp = minf(hero_max_hp, hero_hp + heal * delta)
	if coop_is_guest():
		return
	camp_care_elapsed += delta
	if camp_care_elapsed < CAMP_CARE_INTERVAL:
		return
	var fraction := heal * camp_care_elapsed * CAMP_CARE_RATE / 100.0
	camp_care_elapsed = 0.0
	var grounds := camp_plate()
	for group: Array in [camp_guards.units, squad.fighters, squad.guards]:
		for unit: Squad.Fighter in group:
			if unit != null and unit.hp > 0.0 and unit.hp < unit.max_hp and grounds.has_point(unit.at):
				squad.heal_unit(unit, fraction)
	# Tower decks can run just beyond the edge of the camp plate. They are part of the
	# camp, but an empty, destroyed or unavailable post does not get treated.
	for slot in camp_guards.sentries.size():
		var unit: Squad.Fighter = camp_guards.sentries[slot]
		if unit != null and unit.hp > 0.0 and unit.hp < unit.max_hp \
				and is_instance_valid(unit.model) and unit.model.visible and camp_model.post_standing(slot):
			squad.heal_unit(unit, fraction)

func medpost_distance_squared(at: Vector2) -> float:
	var nearest := INF
	if is_instance_valid(camp_model):
		for center: Vector2 in camp_model.structure_centers("medpost"):
			nearest = minf(nearest, at.distance_squared_to(center))
	return nearest

func hero_in_medpost_zone() -> bool:
	var radius := float(camp_effect("medpost", "radius", 0.0))
	return radius > 0.0 and hero_altitude() <= 0.55 and medpost_distance_squared(hero_at) < radius * radius

func recruit_nearby() -> void:
	if squad.uses_sos(self):
		if not try_rescue_signal():
			ui.notice("Ищи зелёную метку SOS на компасе")
		return
	if not active or paused or ui.portrait or hero_hp <= 0 or pinned_by != null:
		return
	if phase != "day":
		ui.notice("Найм доступен днём")
		return
	if coop_is_guest():
		coop_world.request_action("recruit", "", -1, hero_at)   # the host signs its waiting survivor over
		return
	var person = squad.nearby_recruit(self)
	if person == null:
		ui.notice("Подойди к выжившему")
		return
	var blocked := squad.recruit_block(self, person)
	if not blocked.is_empty():
		ui.notice(blocked)
		return
	var price: int = Survivors.ROLES[person.role].cost
	if gold < price:
		ui.notice("Для найма нужно $%d" % price)
		return
	if coop_is_guest():
		coop_world.request_action("recruit", "", -1, hero_at)   # the host signs its waiting survivor over
		return
	if squad.sign_recruit(self, person):
		gold -= price
		ui.notice("%s вступает в отряд" % person.spec.name if person.role == "follower" else "%s идёт на пост" % person.spec.name)
		play_sound("build", -7.0)
		ui.refresh()

func place_hero(at: Vector2) -> void:
	clear_wall_ladder()
	hero_at = at
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	jump_speed = 0.0
	hero_height = 0.0
	hero_floor = 0.0
	hero_tower = {}
	firing = false
	hero_model.position = World.to_3d(hero_at)
	update_camera(0.0, true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# On web, a lost lock can accompany blur. Don't convert it into a room-wide pause.
		if active and not paused and not manages_browser_pointer():
			set_pause(true)
		if ability.save_due != 0:
			save_profile()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and ability.save_due != 0:
		save_profile()

func _exit_tree() -> void:
	if browser_pointer_bridge != null:
		browser_pointer_bridge.setGameplay(false)
		browser_pointer_bridge.unobserve(browser_pointer_callback)
		browser_pointer_callback = null
		browser_pointer_bridge = null
	stop_ability()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device == LockedCursor.DEVICE:
		return
	if ui.portrait:
		return
	if ui.chat.key_event(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		perf_overlay.toggle()
		get_viewport().set_input_as_handled()
		return
	if qa_trace_enabled and active and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F8:
		ui.toggle_qa_portrait()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and not perk_choices.is_empty():
		var pick: int = event.physical_keycode - KEY_1
		if pick >= 0 and pick < perk_choices.size():
			pick_perk(perk_choices[pick])
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if not active:
			return
		if player_wound_left > 0.0 and event.physical_keycode not in [KEY_ESCAPE, KEY_P]:
			return
		if camp_menu_open and not paused:
			if event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
				return
			if event.physical_keycode == KEY_B:
				set_camp_menu(false)
				get_viewport().set_input_as_handled()
				return
			if ui.camp_menu.press_shortcut(event.physical_keycode):
				get_viewport().set_input_as_handled()
				return
		if event.physical_keycode in [KEY_ESCAPE, KEY_P]:
			if camp_menu_open and event.physical_keycode == KEY_ESCAPE:
				set_camp_menu(false)
			elif paused and ui.menu_mode == "player_name":
				if event.physical_keycode == KEY_ESCAPE:
					ui.show_menu("settings")
			elif paused:
				resume_run()
			elif event.physical_keycode == KEY_P or not manages_browser_pointer():
				set_pause(true)
			# In web gameplay Escape is reserved for the browser release gesture; P opens the pause menu.
			get_viewport().set_input_as_handled()
		elif not paused and (not pointer_input_blocked() or event.physical_keycode == KEY_TAB):
			match event.physical_keycode:
				KEY_E: interact_nearby()
				KEY_F: struggle()
				KEY_J:
					recruit_nearby()
					get_viewport().set_input_as_handled()
				KEY_B: toggle_camp_menu()
				KEY_SPACE: jump()
				KEY_TAB:
					if event.shift_pressed or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
						return
					if mouse_has_capture():
						release_mouse()
					else:
						capture_mouse()
					get_viewport().set_input_as_handled()
				KEY_Q: toggle_aim()
				KEY_K:
					if not camp_menu_open and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
						MusicManager.radio.toggle()
						get_viewport().set_input_as_handled()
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
				KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
					switch_weapon(event.physical_keycode - KEY_1)
	elif event is InputEventJoypadButton and event.pressed and active and not pointer_input_blocked():
		match event.button_index:
			JOY_BUTTON_START: set_pause(not paused)
			JOY_BUTTON_X:
				if not paused: start_reload()
			JOY_BUTTON_Y:
				if not paused: contextual_action()
			JOY_BUTTON_DPAD_UP:
				if not paused: recruit_nearby()
			JOY_BUTTON_BACK:
				if not paused: cycle_view()
			JOY_BUTTON_DPAD_RIGHT: activate_ability()
			JOY_BUTTON_A:
				if not paused: jump()
			JOY_BUTTON_B:
				if not paused and camp_menu_open: set_camp_menu(false)
	elif active and not paused and not pointer_input_blocked():
		if event is InputEventMouseMotion:
			if mouse_has_capture() or shoulder_aim:
				if not camp_menu_open:
					world.camera.orbit(event.screen_relative)
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if camp_menu_open:
					pass                    # the menu's own buttons take the clicks; the world does not
				elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not shoulder_aim and not ui.has_touch:
					capture_mouse()
				else:
					firing = true
			elif event.button_index == MOUSE_BUTTON_RIGHT and not camp_menu_open:
				shoulder_aim = true
		elif event is InputEventScreenTouch and event.pressed and not camp_menu_open:
			if look_finger < 0:
				look_finger = event.index
		elif event is InputEventScreenDrag and event.index == look_finger and not camp_menu_open:
			world.camera.swipe(event.relative)       # viewport pixels: same feel on any screen density

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		if event.device == LockedCursor.DEVICE:
			return # viewport GUI handles the virtual pointer event
		_sync_locked_cursor()
		if locked_cursor.enabled:
			get_viewport().set_input_as_handled()
			locked_cursor.translate(event)
			return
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

func _bind_browser_pointer_lock() -> void:
	if not OS.has_feature("web") or ui.has_touch:
		return
	var host := JavaScriptBridge.get_interface("window")
	if host == null:
		return
	var bridge = host.campZPointerLock
	if bridge == null or not bridge.available():
		return
	browser_pointer_bridge = bridge
	browser_pointer_managed = true
	browser_pointer_callback = JavaScriptBridge.create_callback(_on_browser_pointer_lock)
	browser_pointer_bridge.observe(browser_pointer_callback)

func _on_browser_pointer_lock(args: Array) -> void:
	if args.size() < 2:
		return
	browser_pointer_managed = bool(args[1])
	apply_browser_pointer_state(bool(args[0]))
	_sync_browser_pointer_prompt()

func apply_browser_pointer_state(locked: bool) -> void:
	browser_pointer_locked = locked
	if not locked and active:
		firing = false
		shoulder_aim = false
		look_finger = -1
		move_local = Vector2.ZERO
		move_velocity = Vector2.ZERO
		world.camera.look_pending = Vector2.ZERO
	_sync_locked_cursor()

func manages_browser_pointer() -> bool:
	return browser_pointer_managed and not ui.has_touch

func pointer_input_blocked() -> bool:
	return ui.chat.is_open() or (coop_world != null and coop_world.lan_sync_pending) \
		or (active and manages_browser_pointer() and not browser_pointer_locked)

func solo_pointer_hold() -> bool:
	# Like the explicit solo pause, without modifying pause/menu state or network authority.
	return active and manages_browser_pointer() and not browser_pointer_locked \
		and not camp_menu_open and not ui.chat.is_open() \
		and (coop_peer == null or not coop_peer.in_room())

func mouse_has_capture() -> bool:
	return browser_pointer_locked if manages_browser_pointer() else Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _sync_browser_pointer_prompt() -> void:
	if browser_pointer_bridge != null:
		browser_pointer_bridge.setGameplay(manages_browser_pointer() and active and not paused and not camp_menu_open and not ui.portrait and not ui.chat.is_open())

func _sync_locked_cursor() -> void:
	locked_cursor.show_cursor(active and not ui.has_touch and not ui.portrait \
		and (paused or camp_menu_open) and mouse_has_capture())

func capture_mouse() -> void:
	if ui.has_touch:
		return
	if manages_browser_pointer():
		if browser_pointer_bridge != null:
			browser_pointer_bridge.request()
	elif DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func release_mouse() -> void:
	if browser_pointer_bridge != null:
		browser_pointer_bridge.release()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func resume_run() -> void:
	if not active or not paused or not perk_choices.is_empty() or (tutorial != null and tutorial.finished):
		return
	set_pause(false)
	# The browser may consume Escape or deny capture. The real change event is the only unlock for input.
	if not manages_browser_pointer() and not camp_menu_open and not mouse_has_capture():
		capture_mouse()

## Longest frame the game catches up on (longer ones slow the game down instead of freezing it) and the
## longest single step it is cut into. A frame is cut into equal steps (sim_steps): from 20 FPS up one step a
## frame, so a slow device does not pay for a second whole step exactly when its frame is already slow (with the
## old 1/30 limit a 34 ms frame cost two steps, the second one 1 ms long). 50 ms keeps every move inside one
## collision radius: the sprinting hero (6.6 m/s) goes 0.33 m of his 0.425, the fastest zombie (the dog) under
## half its radius; shots are swept along their whole segment; rules are per second, so the outcome does not
## depend on the frame rate.
const MUZZLE_FLASH := preload("res://shaders/muzzle_flash.gdshader")
const MAX_FRAME := 0.1
const MAX_STEP := 0.05

## The game steps once per rendered frame, so the camera, the hero and everything around move at the screen's
## own rate (60, 90 or 120 Hz on phones) instead of a fixed 60 Hz tick that judders against it. A long frame
## is cut into short steps. set_physics_process(false) still freezes the game: captures and checks rely on it.
func _process(delta: float) -> void:
	if zombie_voices != null:
		if not active:
			zombie_voices.warm_one()
		elif paused or ui.portrait or solo_pointer_hold():
			zombie_voices.silence()
	if paused or camp_menu_open or locked_cursor.enabled:
		_sync_locked_cursor()
	frame_time_scale = Engine.time_scale
	var real_delta := delta / frame_time_scale
	var pointer_hold := solo_pointer_hold()
	var prev_shadow := shadow_profile() if qa_trace != null else -2
	var prev_pending := quality.shadows_pending
	if web_renderer:
		quality.hold_live_shadows = active
	else:
		quality.set_fight(active and phase == "night")
	quality.observe(real_delta, active and not paused and not pointer_hold and is_physics_processing())
	if qa_trace != null:
		if prev_shadow != shadow_profile():
			qa_trace.record(&"shadow_switch", night, phase)
		if prev_pending != quality.shadows_pending and quality.shadows_pending:
			qa_trace.record(&"shadow_deferred", night, phase + ":" + quality.level)
	if not stream_queue.is_empty() and (start_waiting or behind_menu):
		stream(STREAM_LOADING_MS if start_waiting else STREAM_BEHIND_MENU_MS)
	if start_waiting and loaded() and not ui.portrait:
		request_start()
	if ability.save_due != 0 and Time.get_ticks_msec() >= ability.save_due:
		save_profile()
	if not is_physics_processing():
		return
	if ability.is_running() or ability.time_scale < 1.0:
		ability.step(ability.now(), real_delta, active and not paused and not pointer_hold and not ui.portrait)
		# The frame's scaled delta has already been calculated by Godot.
		apply_ability_presentation()
	# The perk menu pauses solo simulation, but dawn's corpses and lighting are presentation only.
	if active and paused and not coop_active() and not perk_choices.is_empty():
		var visual_delta := minf(real_delta, MAX_FRAME)
		if not corpses.is_empty():
			step_corpses(visual_delta)
		world.light_for_night(false, visual_delta)
	if pointer_hold:
		return
	var left := minf(delta, MAX_FRAME)
	if left > 0.00001:
		var steps := sim_steps(left)
		for i in steps:
			tick(left / steps)
	if active and not paused and not ui.portrait:
		detection.step(self, minf(delta, MAX_FRAME))

## Equal steps a frame of this length (s) is simulated in: 1 up to MAX_STEP, 2 up to MAX_FRAME.
static func sim_steps(frame: float) -> int:
	return maxi(1, ceili(minf(frame, MAX_FRAME) / MAX_STEP - 0.0001))

func tick(delta: float) -> void:
	var local_menu := paused or ui.portrait
	if not active or solo_pointer_hold() or (local_menu and not coop_active()):
		return
	if hero_hp > 0.0:
		step_player(delta)
	elif player_wound_left > 0.0:
		player_wound_left = maxf(0.0, player_wound_left - delta / maxf(0.05, frame_time_scale))
	if hero_hp <= 0.0 and player_wound_left <= 0.0:
		finish()
		return
	# A pre-3.14.1 host may still pause its world; this guest can look and move.
	if world_paused:
		return

	if kill_streak_left > 0.0:
		kill_streak_left = maxf(0.0, kill_streak_left - delta / frame_time_scale)
		if kill_streak_left == 0.0:
			kill_streak = 0
	if tutorial != null:
		tutorial.step(self, delta)
		if tutorial.finished:
			return
	else:
		var phase_started := qa_timer()
		step_phase(delta)
		qa_cost(&"phase_cpu", phase_started)
		if paused and not coop_active():
			return
		var field_delta := delta / maxf(0.05, frame_time_scale)
		# If both timers cross zero this frame, resolve the earlier deadline first.
		step_field_tasks(field_delta)
		supply_drop.step(self, delta, not coop_is_guest())
		squad.step_sos(self, field_delta)
	var camp_started := qa_timer()
	step_camp(delta)
	qa_cost(&"camp_cpu", camp_started)
	var combat_started := qa_timer()
	step_projectiles(delta)
	step_retreats(delta)
	qa_cost(&"projectiles_cpu", combat_started)
	var enemies_started := qa_timer()
	step_enemies(delta)
	qa_cost(&"enemies_cpu", enemies_started)
	if sound_on and not local_menu and not enemies.is_empty():
		zombie_voices.nearby(enemies, hero_at, ability_duck_db)
	if not spitter_casts.is_empty():
		step_spitter_casts(delta)
	if not coop_is_guest():
		squad.step(self, delta)                  # a guest's fighters are host mirrors (CoopWorld)
		camp_guards.step(self, camp, delta)
	gold_sound = maxf(0.0, gold_sound - delta)
	var visual_started := qa_timer()
	step_effects(delta)
	world.light_for_night(phase == "night", delta)
	qa_cost(&"effects_lighting_cpu", visual_started)
	if hero_hp <= 0.0 and player_wound_left <= 0.0:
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
		move_local = Vector2.ZERO
		move_velocity = Vector2.ZERO
		world.camera.look_pending = Vector2.ZERO
		ui.show_menu("pause")
		if ability.save_due != 0:
			save_profile()
	else:
		ui.hide_menu()
		flush_pending_hits()
	refresh_camp_status()
	_sync_locked_cursor()
	_sync_browser_pointer_prompt()

## Host blows that landed while this client was paused (perk pick or menu) apply now, as one hit.
func flush_pending_hits() -> void:
	if pending_hits <= 0.0:
		return
	var amount := pending_hits
	var push := pending_push
	var origin := pending_hit_origin
	pending_hits = 0.0
	pending_push = Vector2.ZERO
	pending_hit_origin = Vector2.INF
	if push != Vector2.ZERO:
		hero_at = resolve_hero(hero_at + push)
	hurt_hero(amount, 0.42, origin)

func step_phase(delta: float) -> void:
	if coop_is_guest():
		return   # phases, the night roll and spawning are the host's; CoopWorld mirrors them here
	phase_time = maxf(0, phase_time - delta)
	if phase == "day":
		if phase_time <= 0:
			start_night()
			return
		return
	if phase_time <= 0.0:
		start_day()
		return
	if phase_time <= WaveDirector.SPAWN_STOP:
		return
	if step_tactical_siege():
		return
	var beat := WaveDirector.stage(night, phase_time)
	var limit := WaveDirector.field_limit(night, beat, float(night_mods.spawn_count), Rules.MAX_ENEMIES)
	var displayed := enemies.size() + retreats.size()
	spawn_delay = maxf(0.0, spawn_delay - delta)
	if spawn_delay <= 0.0 and enemies.size() < limit and displayed < Rules.MAX_ENEMIES:
		if remaining <= 0 and phase_time > WaveDirector.REINFORCE_STOP:
			# No time debt: a fast clear can get one extra squad, never a queued catch-up burst.
			remaining = maxi(1, group_left)
		if remaining > 0:
			spawn_enemy()
			remaining -= 1
			group_left -= 1
			if pack_left > 0:
				spawn_delay = 0.14
			elif group_left <= 0 or remaining <= 0:
				start_group()
				spawn_delay = GROUP_GAP * WaveDirector.rest_factor(beat) * randf_range(0.8, 1.25)
			else:
				spawn_delay = spawn_interval * WaveDirector.rest_factor(beat) * randf_range(0.4, 0.8)
	var progress := WaveDirector.progress(night, phase_time)
	if enemies.size() + retreats.size() >= Rules.MAX_ENEMIES:
		return
	if night == ShellBoss.NIGHT and not shell_spawned and progress >= ShellBoss.ARRIVAL:
		shell_spawned = true
		spawn_enemy(ShellBoss.KIND)
	elif mutants_left > 0 and WaveDirector.mutant_due(progress) and (night != ShellBoss.NIGHT or progress >= 0.61):
		spawn_enemy("mutant")
		mutants_left -= 1
	elif WaveDirector.boss_due(progress, Rules.bosses(night), bosses_left):
		spawn_enemy("tank")
		bosses_left -= 1

func start_night() -> void:
	if tutorial != null or not active or paused or dawn_perk_delay > 0.0 or phase != "day" or coop_is_guest():
		return
	set_camp_menu(false)
	phase = "night"
	if qa_trace != null:
		qa_trace.record(&"night_start", night)
	guard_assist_until.fill(INF)
	defense_kills.fill(0)
	defense_intact = defense_standing_flanks()
	dawn_defense_banner = 0
	squad.hide_waiting()
	# rolled once here; a second press can not reroll it (the manager keeps tonight until dawn)
	var tonight := nights.begin(night)
	night_mods = Difficulty.apply(tonight.values, run_difficulty)
	phase_time = WaveDirector.duration(night)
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
	group_number = -1
	tactical_siege = plan_tactical_siege(tonight.seed_value) if night == TACTICAL_SIEGE_NIGHT else []
	if not tactical_siege.is_empty():
		spawn_sides.assign([int(tactical_siege[0]) ^ 1])
	elif int(night_mods.spawn_sides) < 4:
		# siege: the wave comes from fewer sides, the same ones all night (seeded)
		spawn_sides.clear()
		var sides := [0, 1, 2, 3]
		while spawn_sides.size() < maxi(1, int(night_mods.spawn_sides)):
			spawn_sides.append(sides.pop_at(tonight.rng.randi() % sides.size()))
	start_group()
	var wave := "Переживи до рассвета"
	if night == ShellBoss.NIGHT:
		wave += " и Панцирник"
	if bosses_left > 0:
		wave += " · Танк" if bosses_left == 1 else " · Танков: %d" % bosses_left
	if mutants_left > 0:
		wave += " · Мутант"
	world.set_night_mood(night_mods)
	ui.show_night(tonight, wave)
	MusicManager.play_night()
	play_sound("phase", -5.0, night_pitch(tonight))
	ui.refresh()
	if coop_is_host():
		coop_world.send_night_begin(tonight, wave)

## A guest takes the host's night as rolled (seed, kinds, modifiers): no local roll, no local spawning.
func apply_remote_night(data: Dictionary) -> void:
	nights.apply_state(data.get("state", {}))
	if nights.context == null:
		return
	run_difficulty = Difficulty.valid_id(data.get("difficulty", run_difficulty))
	night_mods = Difficulty.apply(nights.context.values, run_difficulty)
	night = nights.context.night
	phase = "night"
	phase_time = float(data.get("phase_time", phase_time))
	remaining = int(data.get("remaining", remaining))
	set_tactical_siege(data.get("siege", []))
	world.set_night_mood(night_mods)
	ui.show_night(nights.context, str(data.get("wave", "")))
	MusicManager.play_night()
	ui.refresh()

## Keep two real routes even if previous waves breached the perimeter. Choose intact first and put
## the charge on the intact side when only one remains. If there is nothing left to defend, skip the tactic.
func plan_tactical_siege(seed_value: int) -> Array:
	var has_defense := camp.operational(CampState.FENCE)
	if not has_defense:
		for id in camp.order:
			if id != CampState.FENCE and camp.operational(id):
				has_defense = true
				break
	if not has_defense:
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var first := rng.randi_range(0, 3)
	var result: Array = []
	var best := -1
	for offset in 4:
		var side := (first + offset) % 4
		var a := siege_panel(side)
		var b := siege_panel(side ^ 1)
		if a.is_empty() or b.is_empty():
			continue
		var rank := 2 * (int(camp.fence_segment_standing(a)) + int(camp.fence_segment_standing(b))) \
			+ int(camp.fence_segment_standing(a))
		if rank > best:
			best = rank
			result = [side, a, b, 0]
	return result

func siege_countdown() -> float:
	return maxf(0.0, phase_time - (WaveDirector.duration(night) - SIEGE_ORDERS[0]))

func siege_panel(side: int) -> String:
	var edge := wave_edge_point(side, 0.0)
	var standing := perimeter_panel(side, edge)
	if not standing.is_empty():
		return standing
	var nearest := INF
	var fallback := ""
	for sid in camp.fence_def_order:
		var part: Dictionary = camp.fence_segments[sid]
		var center: Vector2 = part.center
		if float(part.hp) <= 0.0 and part.kind != "post" and center.is_finite() and perimeter_side(center) == side:
			var distance := edge.distance_squared_to(center)
			if distance < nearest:
				nearest = distance
				fallback = sid
	return fallback

func set_tactical_siege(data: Variant) -> void:
	tactical_siege = []
	if night != TACTICAL_SIEGE_NIGHT or not data is Array or data.size() != 4:
		return
	if not data[0] is int or int(data[0]) not in [0, 1, 2, 3] or not data[3] is int:
		return
	if not data[1] is String or not data[2] is String or data[1].is_empty() or data[2].is_empty() or data[1] == data[2]:
		return
	tactical_siege = [int(data[0]), data[1], data[2], clampi(int(data[3]), 0, SIEGE_ORDERS.size())]

func reconcile_siege_panels() -> void:
	if tactical_siege.is_empty() or phase != "night" or night != TACTICAL_SIEGE_NIGHT or coop_is_guest():
		return
	# Upgrading the perimeter changes its IDs, not the promised fronts. A broken panel with the
	# same ID stays the intended breach; only a replaced panel gets a new order on its own side.
	for front in 2:
		var old := String(tactical_siege[front + 1])
		if camp.fence_segments.has(old):
			continue
		var replacement := siege_panel(int(tactical_siege[0]) ^ front)
		if replacement.is_empty():
			continue
		tactical_siege[front + 1] = replacement
		for e in enemies:
			if e.assault_segment == old:
				e.assault_segment = replacement

func reconcile_siege_takeover() -> void:
	# Without the departing host's dump, do not send a charge that may already be on the field.
	if tactical_siege.is_empty() or phase != "night" or night != TACTICAL_SIEGE_NIGHT:
		return
	var elapsed := WaveDirector.duration(night) - phase_time
	for i in SIEGE_ORDERS.size():
		if elapsed >= SIEGE_ORDERS[i]:
			tactical_siege[3] = maxi(int(tactical_siege[3]), i + 1)
	spawn_sides.assign([int(tactical_siege[0]) ^ 1])

func restore_siege_charge(e: Enemy) -> void:
	# On night ten every live kamikaze belongs to the single scheduled order. The terse mirror
	# cannot identify ordinary squad members, so leave those to the ordinary reconstructed AI.
	if phase != "night" or night != TACTICAL_SIEGE_NIGHT or tactical_siege.is_empty() or e.retreating or e.kind != SiegeBalance.KAMIKAZE:
		return
	var sid := String(tactical_siege[1])
	if not camp.fence_segments.has(sid):
		sid = siege_panel(int(tactical_siege[0]))
	e.assault_segment = sid
	if e.kamikaze_arming and is_instance_valid(camp_model) and camp.fence_segment_standing(sid) \
			and camp_model.fence_segment_distance(sid, e.at) <= SiegeBalance.REACH:
		e.strike_segment = sid

func step_tactical_siege() -> bool:
	if tactical_siege.is_empty() or coop_is_guest() or phase != "night" or night != TACTICAL_SIEGE_NIGHT:
		return false
	var order := int(tactical_siege[3])
	if order >= SIEGE_ORDERS.size():
		return false
	if WaveDirector.duration(night) - phase_time < SIEGE_ORDERS[order]:
		return true
	if enemies.size() + retreats.size() >= Rules.MAX_ENEMIES or remaining <= 0:
		return true
	var side := int(tactical_siege[0]) ^ int(order > 0)
	var sid := String(tactical_siege[1 if order == 0 else 2])
	var center: Vector2 = camp.fence_segments.get(sid, {}).get("center", Vector2.INF)
	if not center.is_finite():
		sid = siege_panel(side)
		center = camp.fence_segments.get(sid, {}).get("center", Vector2.INF)
	var outward: Vector2 = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP][side]
	var deployment := wave_edge_point(side, 0.0)
	if center.is_finite():
		deployment = center + outward * (17.0 if order == 0 else 15.0) + outward.orthogonal() * float(order - 2)
	spawn_enemy(SiegeBalance.KAMIKAZE if order == 0 else Rules.COMMON_ZOMBIES[(order - 1) % Rules.COMMON_ZOMBIES.size()], deployment, sid)
	remaining -= 1
	tactical_siege[3] = order + 1
	return true

## The next group of the wave: its size grows with the night, its side and spot are rolled.
func start_group() -> void:
	group_left = mini(18, 5 + night)
	var previous := group_edge
	group_number += 1
	group_alerted = false
	group_assault = ""
	var available := spawn_sides.duplicate()
	var gate: Dictionary = camp.fence_segments.get("gate", {})
	var gate_center: Vector2 = gate.get("center", Vector2.INF)
	var gate_side := perimeter_side(gate_center) if gate_center.is_finite() else -1
	if night >= 2 and not camp.fence_segments.is_empty():
		if group_number % 2 == 0 and gate_side >= 0 and available.has(gate_side) and float(gate.hp) > 0.0:
			available = [gate_side]
			group_assault = "gate"
		elif available.size() > 1:
			available.erase(previous)
	var best := -INF
	var camera: Camera3D = world.camera
	var remotes := coop_remotes()
	for side in available:
		var half := Rules.WAVE_BOUNDS.y if side < 2 else Rules.WAVE_BOUNDS.x
		for slot in 3:
			var along := (float(slot) - 1.0) * half * 0.64 + (night_roll() - 0.5) * half * 0.24
			if group_assault == "gate":
				var offset := gate_center - Rules.CAMP_AT
				along = (offset.y if side < 2 else offset.x) + (slot - 1) * 5.0 + (night_roll() - 0.5) * 5.0
			var at := wave_edge_point(side, along)
			var nearest := at.distance_to(hero_at)
			for remote in remotes.values():
				nearest = minf(nearest, at.distance_to(remote.at))
			var rank := nearest * 0.12 + night_roll() * 4.0
			if side == previous:
				rank -= 8.0
			if nearest < 14.0:
				rank -= (14.0 - nearest) * 12.0
			var sample := World.to_3d(at, 1.15)
			if is_instance_valid(camera) and camera.is_position_in_frustum(sample) \
				and obstacle_hit(camera.global_position, sample, null, 0.20) > 1.0:
				rank -= 22.0
			if rank > best:
				best = rank
				group_edge = side
				group_along = along
	if night >= 2 and group_assault.is_empty():
		group_assault = perimeter_panel(group_edge, wave_edge_point(group_edge, group_along))

## Sides follow WaveDirector's edge order: east, west, south, north.
func perimeter_side(at: Vector2) -> int:
	var plate := camp_plate()
	var local := (at - plate.get_center()) / (plate.size * 0.5).max(Vector2.ONE)
	return (0 if local.x >= 0.0 else 1) if absf(local.x) >= absf(local.y) else (2 if local.y >= 0.0 else 3)

## One physical panel for the whole group. Avoid tiny watch posts, broken panels and the gate on flank passes.
func perimeter_panel(side: int, from: Vector2) -> String:
	var pick := ""
	var best := INF
	for sid in camp.fence_def_order:
		var seg: Dictionary = camp.fence_segments[sid]
		var center: Vector2 = seg.center
		if seg.kind != "panel" or float(seg.hp) <= 0.0 or not center.is_finite() or perimeter_side(center) != side:
			continue
		var distance := from.distance_squared_to(center)
		if distance < best:
			best = distance
			pick = sid
	return pick

func show_perimeter_alert(side: int, gate: bool) -> void:
	if phase != "night" or night < 2 or side < 0 or side > 3:
		return
	var sides := ["восток", "запад", "юг", "север"]
	ui.notice("Группа идёт к воротам" if gate else "Атака на ограду: %s" % sides[side])

static func wave_edge_point(edge: int, along: float) -> Vector2:
	var bounds := Rules.WAVE_BOUNDS - Vector2(0.6, 0.6)
	var point := Vector2(bounds.x * (1 if edge == 0 else -1), clampf(along, -bounds.y, bounds.y)) \
		if edge < 2 else Vector2(clampf(along, -bounds.x, bounds.x), bounds.y * (1 if edge == 2 else -1))
	return Rules.CAMP_AT + point

## Intact sides are tracked across repair/rebuild. A breach cannot be erased by rebuilding before dawn.
func defense_standing_flanks() -> int:
	var present := 0
	var broken := 0
	for sid in camp.fence_def_order:
		var seg: Dictionary = camp.fence_segments[sid]
		var center: Vector2 = seg.center
		if not center.is_finite():
			continue
		var mask := 1 << perimeter_side(center)
		present |= mask
		if float(seg.hp) <= 0.0:
			broken |= mask
	return present & ~broken

func record_defense_kill(at: Vector2) -> void:
	if phase != "night" or defense_intact == 0 or dev_run_on:
		return
	var plate := camp_plate()
	if not plate.grow(DEFENSE_RADIUS).has_point(at) or plate.grow(-2.0).has_point(at):
		return
	if camp_plate_distance(at) > DEFENSE_RADIUS:
		return
	var side := perimeter_side(at)
	if (defense_intact & (1 << side)) != 0:
		defense_kills[side] = mini(DEFENSE_MIN_KILLS, defense_kills[side] + 1)

## Show the best eligible flank. With equal credit, favor the one nearest the hero.
func defense_best_side(eligible: int, preferred := -1) -> int:
	var best := -1
	for side in defense_kills.size():
		if (eligible & (1 << side)) == 0:
			continue
		if best < 0 or defense_kills[side] > defense_kills[best] \
				or (defense_kills[side] == defense_kills[best] and side == preferred):
			best = side
	return best

func defense_progress_text() -> String:
	if not active or phase != "night" or dev_run_on:
		return ""
	# Guests do not have the host's running tally. Show the rule, not a fabricated 0/3.
	if coop_is_guest():
		return "Оборона · 3 убийства игроков\nу непрорванного фланга"
	var side := defense_best_side(defense_intact, perimeter_side(hero_at))
	if side < 0:
		return "Оборона · фланги потеряны"
	var hint := "Не дай прорвать стену"
	if defense_kills[side] < DEFENSE_MIN_KILLS:
		hint = "Убийства игроков у целой стены" if coop_is_host() else "Личные убийства у целой стены"
	return "Оборона · %s %d/%d\n%s" % [DEFENSE_DIRECTIONS[side], defense_kills[side], DEFENSE_MIN_KILLS, hint]

## Read before reset_nights clears the counts. Report the lost qualified flank first, then the best eligible flank.
func defense_failure_reason() -> String:
	var standing := defense_intact & defense_standing_flanks()
	var lost := defense_best_side(~standing)
	if lost >= 0 and defense_kills[lost] >= DEFENSE_MIN_KILLS:
		return "%s: фланг был прорван" % DEFENSE_DIRECTIONS[lost]
	var side := defense_best_side(standing, perimeter_side(hero_at))
	if side < 0:
		return "Ни один фланг не остался целым"
	var credit := "убийств игроков" if coop_is_host() else "личных убийств"
	return "%s: %d/%d %s у стены" % [DEFENSE_DIRECTIONS[side], defense_kills[side], DEFENSE_MIN_KILLS, credit]

func defense_bonus(dawn: int) -> int:
	var standing := defense_intact & defense_standing_flanks()
	for side in defense_kills.size():
		if (standing & (1 << side)) != 0 and defense_kills[side] >= DEFENSE_MIN_KILLS:
			return clampi(roundi(dawn * 0.30), 0, 45)
	return 0

func dawn_announcement(bonus: int, defense: int) -> void:
	var subtitle := "Награда за ночь   +$%d" % bonus
	if defense > 0:
		subtitle += "  ·  Фланг удержан +$%d" % defense
	elif not dawn_defense_reason.is_empty():
		subtitle += "\nОборона не засчитана · " + dawn_defense_reason
	ui.announce("РАССВЕТ", subtitle)

func start_day() -> void:
	if phase != "night" or not active or coop_is_guest() or (hero_hp <= 0.0 and player_wound_left <= 0.0):
		return
	collapse_at_dawn()
	remaining = 0
	bosses_left = 0
	var reward := nights.context.reward if nights.context != null else 1.0
	var bonus := economy.dawn_bonus(night, float(night_mods.dawn_bonus), reward)
	var defense := defense_bonus(bonus)
	var defense_reason := defense_failure_reason() if defense == 0 and not dev_run_on else ""
	reset_nights()
	dawn_defense_reason = defense_reason
	economy.earn(bonus, "dawn")
	economy.earn(defense, "defense")
	dawn_defense_banner = defense
	if defense > 0 and can_finish_solo_run():
		counters["defended_nights"] = int(counters.get("defended_nights", 0)) + 1
	counters["nights"] = int(counters.get("nights", 0)) + 1
	if qa_trace != null:
		qa_trace.record(&"dawn", night)
		if defense > 0:
			qa_trace.record(&"flank_held", night)
	check_quests()
	night += 1
	phase = "day"
	squad.dawn(self)
	squad.recover_watch(self)
	phase_time = Rules.DAY_TIME
	top_up(weapon)
	reload_time = 0
	dawn_announcement(bonus, defense)
	MusicManager.play_day()
	play_sound("phase", -8.0)
	offer_perks()
	if coop_is_host():
		coop_world.send_day_begin(bonus, defense)

## A guest's dawn, on the host's word: the same ammunition top-up as solo; the dawn money is already in the
## shared wallet the host reports (see the snapshot header), so nothing is earned twice.
func apply_remote_day(data: Dictionary) -> void:
	var incoming := int(data.get("night", night))
	if not active or (hero_hp <= 0.0 and player_wound_left <= 0.0) or incoming <= remote_dawn_seen or incoming < night:
		return
	remote_dawn_seen = incoming
	release_pin()
	reset_nights()
	remaining = 0
	bosses_left = 0
	night = incoming
	phase = "day"
	phase_time = float(data.get("phase_time", Rules.DAY_TIME))
	top_up(weapon)
	reload_time = 0
	dawn_defense_banner = clampi(int(data.get("defense", 0)), 0, 45)
	dawn_announcement(int(data.get("bonus", 0)), dawn_defense_banner)
	MusicManager.play_day()
	play_sound("phase", -8.0)
	# Older hosts may still include a cinematic delay; local selection is immediate.
	offer_perks()

# ---------------------------------------------------------------- perks

func perk_value(id: String) -> float:
	return int(perks.get(id, 0)) * float(Rules.PERKS[id].step)

## Dawn: PERK_OFFER perks not maxed out; the game waits for the pick (pick_perk), like the pause menu.
func offer_perks() -> void:
	if player_wound_left > 0.0:
		player_wound_perks = true
		return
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
	ui.show_menu("perk")
	_sync_locked_cursor()
	_sync_browser_pointer_prompt()

func pick_perk(id: String) -> void:
	if not perk_choices.has(id):
		return
	perk_choices.clear()
	perks[id] = int(perks.get(id, 0)) + 1
	if qa_trace != null:
		qa_trace.record(&"perk", night - 1, id)
	match id:
		"vitality":
			hero_max_hp += float(Rules.PERKS.vitality.step)
			hero_hp += float(Rules.PERKS.vitality.step)
		"legs":
			hero_speed = float(Rules.heroes()[hero_id].speed) * (1.0 + perk_value("legs"))
		"mags":
			ammo = magazine(weapon)
	counters["hero"] = int(counters.get("hero", 0)) + 1
	check_quests()
	ui.notice("%s  ·  %s" % [Rules.PERKS[id].title, Rules.PERKS[id].text])
	play_sound("build", -6.0)
	paused = false
	ui.hide_menu()
	_sync_locked_cursor()
	_sync_browser_pointer_prompt()
	flush_pending_hits()   # blows that landed during the pick apply now
	if active:
		if dawn_defense_banner > 0:
			ui.announce("ФЛАНГ УДЕРЖАН", "Премия за оборону  +$%d" % dawn_defense_banner)
		elif not dawn_defense_reason.is_empty():
			ui.announce("ОБОРОНА НЕ ЗАСЧИТАНА", dawn_defense_reason)
	dawn_defense_banner = 0
	dawn_defense_reason = ""

## Rounds in a full magazine of this weapon, with the hero's perks.
func magazine(id: String) -> int:
	return roundi(int(Rules.WEAPONS[id].size) * (1.0 + perk_value("mags")))

# ---------------------------------------------------------------- dynamic nights

## Day, death or a new run: tonight's modifiers stop, the light eases back, the banner and chips go.
func reset_nights() -> void:
	defense_kills.fill(0)
	defense_intact = 0
	dawn_defense_banner = 0
	dawn_defense_reason = ""
	shell_spawned = false
	clear_spitter_casts()
	spitter_spawned = false
	nights.end()
	night_mods = NightContext.neutral()
	mutants_left = 0
	pack_left = 0
	spawn_sides = [0, 1, 2, 3]
	world.set_night_mood(night_mods)
	ui.clear_night()

## Every enemy, body and coin off the field at once (tests and the developer tools).
func clear_field() -> void:
	clear_spitter_casts()
	if pinned_by != null:
		release_pin(false)
	for e in enemies:
		if e.bar != null:
			e.bar.queue_free()
		e.node.queue_free()
	for body in corpses:
		body.node.queue_free()
	for e in retreats:
		e.node.queue_free()
	enemies.clear()
	corpses.clear()
	retreats.clear()

## Seeded per night when a night is on, so the same seed gives the same packs and golden zombies.
func night_roll() -> float:
	return nights.context.rng.randf() if nights.context != null else randf()

## The next of the wave: the rest of a dog pack, a new pack (wild night), or the usual mix.
func wave_kind() -> String:
	if pack_left > 0 or (float(night_mods.dog_share) > 0.0 and night_roll() < float(night_mods.dog_share)):
		pack_left = maxi(0, (pack_left if pack_left > 0 else int(night_mods.pack_size)) - 1)
		return Rules.DOGS[randi() % Rules.DOGS.size()]
	if night >= SpitterCast.FIRST_NIGHT and phase == "night" and not spitter_spawned and nights.context != null:
		var appearance := 13.0 + float(posmod(nights.context.seed_value, 9))
		if phase_time < WaveDirector.duration(night) - appearance:
			spitter_spawned = true
			return SpitterCast.KIND
	if not (night == TACTICAL_SIEGE_NIGHT and not tactical_siege.is_empty()) \
			and night >= SiegeBalance.FIRST_NIGHT and night_roll() < SiegeBalance.kamikaze_chance(night):
		var active_count := 0
		for e in enemies:
			if e.kind == SiegeBalance.KAMIKAZE:
				active_count += 1
				if active_count >= SiegeBalance.kamikaze_limit(night):
					break
		if active_count < SiegeBalance.kamikaze_limit(night):
			return SiegeBalance.KAMIKAZE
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
## Color.TRANSPARENT takes it off again (a pooled body that was golden).
func glow(node: Node3D, color: Color) -> void:
	if color == Color.TRANSPARENT:
		node.remove_meta(&"glow")
		for mesh in node.find_children("*", "MeshInstance3D", true, false):
			mesh.material_overlay = null
		return
	node.set_meta(&"glow", true)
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

func play_tutorial_night() -> void:
	MusicManager.play_night()

func end_tutorial(success: bool) -> void:
	if tutorial == null or tutorial.finished:
		return
	tutorial.finished = true
	tutorial.succeeded = success
	if success:
		Profile.mark_tutorial_answered()
		collapse_at_dawn()
		phase = "day"
		world.light_for_night(false, 3.0)
		MusicManager.play_day()
	else:
		MusicManager.stop_music()
	paused = true
	firing = false
	shoulder_aim = false
	ui.reset_touch()
	_sync_browser_pointer_prompt()
	release_mouse()
	ui.show_menu("tutorial_result")

## The pause menu can end a solo run deliberately, without changing death or leaving a room.
func can_finish_solo_run() -> bool:
	return active and tutorial == null and (coop_peer == null or
		(not coop_peer.in_room() and coop_peer.resume_target.is_empty()))

func finish_solo_run() -> void:
	if paused and can_finish_solo_run():
		finish(hero_hp > 0)

func finish(retired := false) -> void:
	if not active:
		return
	if tutorial != null:
		end_tutorial(false)
		return
	var show_death := not retired and hero_hp <= 0 and can_finish_solo_run() and is_instance_valid(hero_model)
	qa_finish(&"retired" if retired else &"defeat")
	result_retired = retired
	player_wound_left = 0.0
	player_wound_perks = false
	result_solo = can_finish_solo_run()
	stop_ability()
	active = false
	sync_first_person_hero()
	if zombie_voices != null:
		zombie_voices.silence()
	MusicManager.stop_music()
	camp_status.hide()
	nights.end()
	firing = false
	_sync_browser_pointer_prompt()
	release_mouse()
	ui.reset_touch()
	var survived := night - 1
	var best := int(settings.get_value("records", "nights", 0))
	var best_score := int(settings.get_value("records", "score", 0))
	result_record = survived > best or (survived == best and score > best_score)
	if result_record:
		settings.set_value("records", "nights", survived)
		settings.set_value("records", "score", score)
		save_profile(true)   # make the new result durable before the player closes the browser
	if show_death:
		preload("res://scripts/perf/death_presentation.gd").play(self)
	else:
		ui.show_menu("result")

## CPU samples accompany the browser frame trace only in opted-in QA runs.
func qa_timer() -> int:
	return Time.get_ticks_usec() if qa_trace != null else -1

func qa_cost(kind: StringName, started: int, detail := "", threshold_usec := 8000) -> void:
	if started < 0 or qa_trace == null:
		return
	var elapsed := Time.get_ticks_usec() - started
	if elapsed >= threshold_usec:
		qa_trace.record(kind, night, "%s %.2fms" % [detail, elapsed / 1000.0])

## Export exactly once per recorded run; no data crosses the network or enters the profile.
func qa_finish(reason: StringName) -> void:
	if qa_trace == null:
		return
	var message := "CAMPZ_QA " + JSON.stringify(qa_trace.report(reason, night, phase))
	qa_trace = null
	if OS.has_feature("web"):
		JavaScriptBridge.eval("console.info(%s)" % JSON.stringify(message), true)
	else:
		print(message)

func step_player(delta: float) -> void:
	if not wall_ladder.is_empty():
		if not paused and not ui.portrait:
			step_wall_ladder(delta)
		return
	var aim_delta := delta / frame_time_scale
	var input_blocked := paused or ui.portrait or pointer_input_blocked()
	if input_blocked:
		world.camera.look_pending = Vector2.ZERO
	else:
		world.camera.apply_swipe()  # this frame's swipe turns this frame's run
	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
	)
	var joy_fire := false
	var running := Input.is_physical_key_pressed(KEY_SHIFT) or ui.touch_move.length_squared() > 0.98
	var pads := Input.get_connected_joypads()
	if not input_blocked and not pads.is_empty():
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
	if input_blocked or pinned_by != null:
		input = Vector2.ZERO
		joy_fire = false
		if input_blocked:
			running = false
	var move := world.camera.right_on_ground() * input.x - world.camera.forward_on_ground() * input.y
	var moving := input.length_squared() > 0.04
	var sprinting := running and moving
	var speed := hero_speed * (1.03 if sprinting else 0.62)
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
	keep_on_tower()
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
	var clear := squad.clip_body(self, hero_at, maxf(feet, movement.y), PLAYER_RADIUS)
	if clear != hero_at:
		movement = terrain_movement(clear, PLAYER_RADIUS, feet, reachable, false)
		hero_at = planar(movement)
	if not hero_tower.is_empty():
		# on a watchtower's deck: its floor holds him, its railing keeps him on it (ADR-0025)
		hero_at = deck_position(previous + move_velocity * delta, previous)
		movement = Vector3(hero_at.x, camp_model.walkway_floor(hero_tower, hero_at), hero_at.y)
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
	if world.camera.is_first_person():
		aim_hold = 0.0  # a previous third-person lock cannot move the first-person shot
	elif aim_hold > 0.0 and not camp_menu_open:
		direction = aim_facing        # auto aim keeps facing the zombie between shots
	if pinned_by != null:
		direction = hero_at.direction_to(pinned_by.at) if hero_at.distance_squared_to(pinned_by.at) > 0.0001 else direction
	invincible = maxf(0, invincible - delta)
	fire_delay = maxf(0, fire_delay - delta)
	if reload_time > 0:
		reload_time = maxf(0, reload_time - delta)
		if reload_time == 0:
			top_up(weapon)
	if perks.has("medic") and hero_hp > 0:
		hero_hp = minf(hero_max_hp, hero_hp + perk_value("medic") * delta)
	if pinned_by == null and not input_blocked:
		aim_search = maxf(0.0, aim_search - delta)
		var manual_trigger := firing or ui.touch_fire or joy_fire
		# A deliberate shot always follows the first-person reticle. The raised third-person rule is unchanged.
		var first_person := world.camera.is_first_person()
		var automatic := firing_by_itself() and not ((first_person or hero_floor > 0.40) and manual_trigger and not camp_menu_open)
		if first_person:
			if manual_trigger and not camp_menu_open:
				shoot(0.0, reticle_target(float(Rules.WEAPONS[weapon].range)))
			elif automatic and fire_delay <= 0.0 and reload_time <= 0.0 and aim_search <= 0.0:
				var aimed := first_person_auto_target(float(Rules.WEAPONS[weapon].range))
				if aimed.is_finite():
					shoot(0.0, aimed)
				else:
					aim_search = SEARCH_AGAIN
		elif automatic and fire_delay <= 0 and reload_time <= 0 and aim_search <= 0:
			var target := nearest_target(hero_at, float(Rules.WEAPONS[weapon].range), null, 0.15)
			if target == null:
				aim_search = SEARCH_AGAIN
			else:
				direction = hero_at.direction_to(target.at)
				aim_facing = direction
				aim_hold = 0.5
				shoot(0.0, World.to_3d(target.at, aim_height(target)))
		elif not automatic and manual_trigger:
			var target := reticle_target(float(Rules.WEAPONS[weapon].range))
			var horizontal := planar(target) - hero_at
			if horizontal.length_squared() > 0.01:
				direction = horizontal.normalized()
			if horizontal.length_squared() > 0.01 or (hero_floor > 0.40 and target.y < muzzle_height() - 0.2):
				shoot(0.0, target)
	var travelled := previous.distance_to(hero_at)
	stepping += travelled * 4.25
	var stride := minf(1.0, travelled / maxf(delta * 4.0, 0.001))
	hero_model.rotation.y = lerp_angle(hero_model.rotation.y, facing(direction), minf(1, aim_delta * (32 if strafing() else 17)))
	if hero_animator != null:
		# Clips carry their own bob and lean; the tree matches the stride to the real ground speed.
		hero_model.position = World.to_3d(hero_at, hero_altitude())
		hero_animator.aim(shoulder_aim or world.camera.is_first_person())
		# Velocity in the hero's own frame: aiming keeps him facing the camera, so he backpedals and strafes.
		var velocity := (hero_at - previous) / maxf(delta, 0.0001)
		# strafing: measured against where he is turning to, so a body a few degrees behind a swipe keeps its clip
		var yaw := facing(direction) if strafing() else hero_model.rotation.y
		var local := Vector2(velocity.dot(Vector2(-cos(yaw), sin(yaw))), velocity.dot(Vector2(sin(yaw), cos(yaw))))
		hero_animator.move_local(local, hero_height == 0 and jump_speed <= 0, delta)
		# Positive camera pitch looks down; the back of this rig faces -Z. The modest camera
		# baseline is neutral at rest, but aimed shots follow the full vertical view angle.
		var aim_pitch := 0.0
		if not world.camera.is_first_person() and not camp_menu_open:
			var vertical := asin(clampf(-world.camera.reticle_ray().y, -1.0, 1.0))
			var aiming := shoulder_aim or firing or ui.touch_fire or joy_fire
			aim_pitch = clampf(vertical if aiming else (vertical - deg_to_rad(12.0)) * 0.72,
				deg_to_rad(-38.0), deg_to_rad(49.0))
		if hero_rig == null and absf(aim_pitch) > 0.002:
			_hero_head_eye()  # initializes this hero's cached rig even before entering first person
		hero_animator.set_local_aim_pitch(hero_rig, aim_pitch, aim_delta)
		world.refresh_weapon_grip(weapon_model, hero_animator.aiming)
		return
	hero_model.position = World.to_3d(hero_at, hero_altitude() + absf(sin(stepping)) * 0.038 * stride)
	hero_model.rotation.x = stride * (0.15 if sprinting else 0.046)
	hero_pose.step(stepping, 0.55 * stride if hero_height == 0 else 0.13)

func jump() -> void:
	if not wall_ladder.is_empty():
		return
	if struggle():
		return
	if hero_tower.has("watch_slot") or hero_tower.has("catwalk"):
		return
	if active and not paused and hero_height == 0 and jump_speed <= 0:
		jump_speed = 4.7

func update_camera(delta: float, immediate := false) -> void:
	var at := World.to_3d(hero_at, hero_altitude())
	if is_instance_valid(hero_hit_react):
		hero_hit_react.step(delta, world.camera.is_first_person(), active and not paused and pinned_by == null and wall_ladder.is_empty())
	var shoulder_limit := 0.20 if hero_tower.has("watch_slot") else 0.65
	world.camera.elevated = hero_floor > 0.40
	world.camera.head_eye = _hero_head_eye() if active and world.camera.is_first_person() else Vector3.INF
	world.camera.track(at, shoulder_aim, delta, clip_camera, immediate, shoulder_limit)
	sync_first_person_hero()
	world.aim_headlamp(at)
	aiming_point = world.camera.reticle_ground(hero_at, AIM_REACH)

## Where the first-person eye sits: the hero's Head bone, a touch above the joint.
func _hero_head_eye() -> Vector3:
	if not is_instance_valid(hero_model):
		return Vector3.INF
	if hero_rig == null or not is_instance_valid(hero_rig):
		var rigs := hero_model.find_children("*", "Skeleton3D", true, false)
		hero_rig = rigs[0] as Skeleton3D if not rigs.is_empty() else null
		hero_rig_head = hero_rig.find_bone("Head") if hero_rig != null else -1
	if hero_rig == null or hero_rig_head < 0:
		return Vector3.INF
	return hero_rig.global_transform * hero_rig.get_bone_global_pose(hero_rig_head).origin + Vector3.UP * 0.04

## The fused hero skin cannot hide just the torso and legs. Hide the local world model without changing
## its bones. Display a separate, camera-relative view of the same weapon and the hero's arms.
func sync_first_person_hero() -> void:
	var want := active and player_wound_left <= 0.0 and world.camera.is_first_person() and world.camera.head_eye.is_finite() and is_instance_valid(hero_model)
	if want != hero_fp_hidden:
		hero_fp_hidden = want
		if is_instance_valid(hero_model):
			if want:
				hero_fp_was_visible = hero_model.visible
				hero_model.hide()
			else:
				hero_model.visible = hero_fp_was_visible
		if not want and is_instance_valid(fp_weapon):
			fp_weapon.hide()
	if not want:
		return
	if not wall_ladder.is_empty():
		if is_instance_valid(fp_weapon):
			fp_weapon.hide()
		return
	if not is_instance_valid(fp_weapon) or fp_weapon_id != weapon:
		free_first_person_weapon()
		fp_weapon = world.instance_model(weapon) # shares the mesh and materials already in World.model_cache
		fp_weapon_id = weapon
		world.camera.add_child(fp_weapon)
		fp_weapon.rotation_degrees = FP_WEAPON_ROTATION
		if fp_weapon is GeometryInstance3D:
			fp_weapon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for node in fp_weapon.find_children("*", "GeometryInstance3D", true, false):
			(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mount_view_arms()
		fp_weapon_aspect = 0.0
	var aspect := get_viewport().get_visible_rect().size.aspect()
	if not is_equal_approx(aspect, fp_weapon_aspect):
		fp_weapon_aspect = aspect
		var frame := FP_LONG_WEAPON_POSITION if bool(Rules.WEAPONS[weapon].two_handed) else FP_WEAPON_POSITION
		fp_weapon_rest = Vector3(minf(frame.x, aspect * 0.17), frame.y, frame.z)
	if is_instance_valid(hero_hit_react) and hero_hit_react.left > 0.0 and not paused and pinned_by == null:
		var weight := hero_hit_react.intensity()
		var side := hero_hit_react.incoming.dot(world.camera.right_on_ground())
		fp_hit_offset = Vector3(-0.073 * side, -0.073, 0.031) * weight
	elif not fp_hit_offset.is_zero_approx():
		fp_hit_offset = Vector3.ZERO
	var shown := fp_weapon_rest + fp_hit_offset
	if fp_weapon.position != shown:
		fp_weapon.position = shown
	if not fp_weapon.visible:
		fp_weapon.show()

func _mount_view_arms() -> void:
	if not is_instance_valid(hero_rig) or not is_instance_valid(weapon_model):
		return
	if fp_arm_source.is_empty():
		fp_arm_source = FirstPersonArms.extract(hero_model, hero_rig)
	var clip := world._role_clip(hero_animator, "aim")
	var at := float(weapon_model.get_meta("aim_sample_time", 0.0))
	var poses: Dictionary[int, Transform3D] = {}
	var pose := world.grip_pose.bind(hero_rig, clip, at, poses)
	var grip: Transform3D = weapon_model.get_meta("grip_aim", weapon_model.transform)
	fp_arms = FirstPersonArms.mount(fp_arm_source, hero_rig, pose, grip, fp_weapon)

func free_first_person_weapon() -> void:
	if is_instance_valid(fp_weapon):
		fp_weapon.hide()
		fp_weapon.queue_free()
	fp_weapon = null
	fp_arms = null
	fp_weapon_id = ""
	fp_hit_offset = Vector3.ZERO

func reset_first_person_hero() -> void:
	free_first_person_weapon()
	hero_hit_react = null
	fp_arm_source.clear()
	hero_rig = null
	hero_rig_head = -1
	hero_fp_hidden = false
	hero_fp_was_visible = true

## The hero faces the camera and moves in any direction under it (backs up, steps aside), as in mobile
## shooters: always on touch screens, and with the mouse while aiming or building. Otherwise
## (keyboard, behind the shoulder) he turns to where he runs.
func strafing() -> bool:
	return ui.has_touch or shoulder_aim or world.camera.is_first_person()

## V: close, normal, far behind the shoulder (as in GTA).
func cycle_view() -> void:
	ui.notice(world.camera.cycle_view())
	save_options()

func clip_camera(start: Vector3, end: Vector3) -> float:
	var hit := minf(1.0, obstacle_hit(start, end, null, 0.14))
	var camp := camp_level()
	if hit > 0.0 and camp != null:
		hit = minf(hit, camp.camera_roof_hit(start, end))
	if hero_tower.has("roof"):
		hit = minf(hit, roof_hit(start, end))
	return hit

## Where the camera's arm from `start` to `end` meets the roof over the hero's watchtower deck (1 when it does not):
## the view stays under the roof instead of sinking into it or looking at the hero through it.
func roof_hit(start: Vector3, end: Vector3) -> float:
	var under := float(hero_tower.ceiling) - 0.12
	if end.y <= under or start.y >= under:
		return 1.0
	var t := (under - start.y) / (end.y - start.y)
	var at := start.lerp(end, t)
	return t if (hero_tower.roof as Rect2).has_point(Vector2(at.x, at.z)) else 1.0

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
	world.hold_weapon(hero_model, weapon_model, bool(spec.get("two_handed", false)), hero_animator, Rules.weapon_grip(spec))
	if hero_fp_hidden:
		sync_first_person_hero()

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
		var blocked := weapon_block(id)
		if blocked != "":
			ui.notice(blocked)
			return
		if coop_is_guest():
			coop_world.request_action("weapon", id)   # the host charges the shared wallet, then confirms
			return
		economy.spend(weapon_price(id))
		weapons[id] = true
		reserves[id] = magazine(id) * economy.config.reserve_start
		magazines[weapon] = ammo
		set_weapon(id)
		ui.camp_menu.remember_purchase("weapon:" + id)
		if qa_trace != null:
			qa_trace.record(&"purchase", night, "weapon:" + id)
	ui.notice("Выбрано оружие · %s" % spec.title)

## Weapons and rounds are bought at the armory's counter, where its seller stands — not at the tent (ADR-0031).
func at_shop_counter() -> bool:
	return menu_spot() == "shop" and camp.operational("armory")

## Why a weapon cannot be bought now ("" when it can): the armory must stand and its level have it on sale.
func weapon_block(id: String) -> String:
	if weapons.has(id):
		return ""
	var spec: Dictionary = Rules.WEAPONS[id]
	if camp.of("armory").destroyed():
		return "Оружейный пост разрушен"
	if not (camp_effect("armory", "weapons", []) as Array).has(id):
		return "%s: нужен оружейный пост выше" % spec.title
	if not at_shop_counter():
		return "Оружие продаётся у оружейного павильона"
	if not economy.can_afford(weapon_price(id)):
		return "Для покупки нужно $%d" % weapon_price(id)
	return ""

## 1, 2 ... switch between weapons the hero already owns.
func switch_weapon(index: int) -> void:
	if index >= Rules.WEAPONS.size():
		return
	var id: String = Rules.WEAPONS.keys()[index]
	if weapons.has(id):
		equip(id)
	else:
		ui.notice("%s продаётся у оружейного павильона · $%d" % [Rules.WEAPONS[id].title, weapon_price(id)])

## Spare rounds of a weapon (-1: endless, the pistol).
func reserve(id: String) -> int:
	return -1 if id == "pistol" else int(reserves.get(id, 0))

## The most spare rounds a weapon carries, with the supply point's level.
func reserve_cap(id: String) -> int:
	var scale := maxf(1.0, float(camp_effect("supply", "reserve", 1.0)))
	return roundi(magazine(id) * economy.config.reserve_cap * scale)

## The magazine filled from the spare rounds (the reload's end, dawn).
func top_up(id: String) -> void:
	var need := magazine(id) - ammo
	var spare := reserve(id)
	if need <= 0:
		return
	if spare < 0:
		ammo += need
		return
	var taken := mini(need, spare)
	ammo += taken
	reserves[id] = spare - taken
	if taken > 0 and coop_is_guest():
		coop_world.report_ammo_spent(id, taken)

func start_reload() -> void:
	var spec: Dictionary = Rules.WEAPONS[weapon]
	if reload_time <= 0 and ammo < magazine(weapon):
		if reserve(weapon) == 0:
			if ammo == 0:
				ui.notice("Нет патронов к %s — патроны продаёт оружейник" % spec.title)
				equip("pistol")
			return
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
	var best := obstacle_hit(from, to, null, 0.0, false, true)
	for e in enemies:
		best = minf(best, cylinder_hit(from, to, e.at, e.radius, e.height, e.floor_height))
	return from.lerp(to, minf(best, 1.0))

## First-person auto-fire follows the camera, not the nearest zombie in 360 degrees. Rank by aim
## alignment before range and only the best visible candidate can fire. Checking on the fire cadence
## (or SEARCH_AGAIN after a miss) avoids making these traces part of every frame.
const FP_AUTO_CONE_DOT := 0.993  # about 6.8 degrees from the reticle

func first_person_auto_target(reach: float) -> Vector3:
	var cam := world.camera
	var eye := cam.global_position
	var forward := cam.reticle_ray()
	var horizontal := planar(forward)
	var horizontal_sq := maxf(horizontal.length_squared(), 0.0001)
	var eye_on_ground := planar(eye)
	var selected := Vector3.INF
	var best_cone := FP_AUTO_CONE_DOT
	var best_distance := INF
	for e in enemies:
		if e.hp <= 0.0 or e.retreating:
			continue
		# If the reticle is already on a visible head/body, do not miss it merely because the
		# center of the same tall target is outside the cone.
		var along := (e.at - eye_on_ground).dot(horizontal) / horizontal_sq
		var height := clampf(eye.y + forward.y * along, e.floor_height + e.height * 0.12,
				e.floor_height + e.height * 0.92)
		var center := World.to_3d(e.at, height)
		var offset := center - eye
		var length := offset.length()
		if length <= 0.01 or length > reach:
			continue
		var cone := forward.dot(offset / length)
		if cone < best_cone or (is_equal_approx(cone, best_cone) and length >= best_distance):
			continue
		if obstacle_hit(eye, center, null, 0.045, false, true) <= 1.0:
			continue
		selected = center
		best_cone = cone
		best_distance = length
	return selected

## The tip of the barrel of the gun in the hero's hand, in the world. Weapon models have the barrel along +Z
## (tools/import_weapon.py): the tip is the middle of the front-most vertices, found once per weapon.
## Camera-relative weapon art gives the visible barrel position in first person. Constrain it to the
## hero and still sweep chest -> muzzle; the visual model is never permission to fire past a wall.
func first_person_muzzle(chest: Vector3, aim: Vector3) -> Vector3:
	var cam := world.camera
	var eye := cam.global_position
	var ray := cam.reticle_ray()
	var barrel := eye
	if is_instance_valid(fp_weapon) and fp_weapon.visible and muzzle_tips.has(weapon):
		# Use the unflinched weapon anchor for the shot; this motion is only visual.
		var tip: Vector3 = fp_weapon.global_transform * (muzzle_tips[weapon] as Vector3) - cam.global_basis * fp_hit_offset
		if tip.distance_squared_to(chest) < 2.56:
			barrel = tip
	# The reticle can hit inside the view model at point-blank range. Never aim back at that point:
	# trace outward from the eye and let the unchanged chest sweep enforce the near obstruction.
	if (aim - barrel).dot(ray) <= 0.025:
		barrel = eye
	return barrel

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
## Auto-aim: the player's setting, or for as long as the tent menu is open (hands on the menu, the hero still fights).
func firing_by_itself() -> bool:
	return tutorial == null and (auto_aim or camp_menu_open)

func shoot(elevation := 0.0, aim := Vector3.INF) -> void:
	if fire_delay > 0 or reload_time > 0:
		return
	if ammo == 0:
		start_reload()
		return
	var spec: Dictionary = Rules.WEAPONS[weapon]
	var muzzle := muzzle_point()
	var chest := World.to_3d(hero_at, muzzle_height())
	# An explicit 3-D aim is provided by first-person input. Programmatic shots without one keep their old path.
	var first_person := world.camera.is_first_person() and aim.is_finite()
	if first_person:
		muzzle = first_person_muzzle(chest, aim)
	elif not aim.is_finite():
		aim = chest + World.to_3d(direction, elevation).normalized() * float(spec.range)
	var ray := (aim - muzzle).normalized()
	if first_person:
		var view_ray := world.camera.reticle_ray()
		if ray.dot(view_ray) <= 0.0:
			ray = view_ray
	# A near-vertical shot has a small horizontal dot even if it correctly meets the reticle.
	elif ray.dot(World.to_3d(direction)) < 0.2 and not (hero_floor > 0.40 and ray.y < -0.60):
		ray = (aim - chest).normalized()        # the gun is not pointing there yet (turning): fire along the chest line
	var fired := false
	for i in int(spec.pellets):
		if projectiles.size() >= Rules.MAX_PROJECTILES:
			break
		var spread := float(spec.spread)
		var angle := randf_range(-spread, spread)
		if int(spec.pellets) > 1:
			angle = lerpf(-spread, spread, float(i) / (int(spec.pellets) - 1)) + angle * 0.25
		var lift := randf_range(-spread, spread) * 0.35
		var spread_axis := ray.cross(Vector3.UP).normalized() if absf(ray.y) < 0.999 else Vector3.RIGHT
		fire_bullet(chest, muzzle, ray.rotated(Vector3.UP, angle).rotated(spread_axis, lift), spec.speed, spec.life, float(spec.damage) * (1.0 + perk_value("firepower")), null, tracer, int(spec.get("pierce", 0)), true)
		fired = true
	if fired:
		if tutorial != null:
			tutorial.note_shot()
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

## Supply point, level 3: a vest.
func armor_block() -> String:
	if not camp_effect("supply", "armor", false):
		return "Пункт снабжения разрушен" if camp.of("supply").destroyed() else "Бронежилеты — пункт снабжения ур. 3"
	if armor >= economy.config.armor_cap:
		return "Броня уже полная"
	var price := economy.vest_price(float(camp_effect("supply", "discount", 0.0)))
	if not economy.can_afford(price):
		return "Для брони нужно $%d" % price
	return ""

func buy_armor() -> void:
	if not active or paused:
		return
	var blocked := armor_block()
	if blocked != "":
		ui.notice(blocked)
		return
	if coop_is_guest():
		coop_world.request_action("armor")
		return
	economy.spend(economy.vest_price(float(camp_effect("supply", "discount", 0.0))))
	armor = minf(economy.config.armor_cap, armor + economy.config.vest_armor)
	ui.camp_menu.remember_purchase("vest")
	if qa_trace != null:
		qa_trace.record(&"purchase", night, "vest")
	play_sound("build", -9.0)
	ui.refresh()

## A pack of rounds for `id`, or 0 when there is nothing to buy.
func ammo_price(id: String) -> int:
	return economy.pack_price(int(Rules.WEAPONS[id].cost), float(camp_effect("supply", "discount", 0.0)))

## Supply point: rounds for the weapon in hand (level 1) or for any owned weapon (level 2).
func ammo_block(id: String) -> String:
	if id == "pistol" or not weapons.has(id):
		return "Патроны к пистолету бесконечны" if id == "pistol" else "Нет такого оружия"
	if not camp_effect("supply", "ammo", false):
		return "Пункт снабжения разрушен"
	# If an empty weapon auto-switched to the pistol, supply can still refill that weapon.
	var exhausted := reserve(id) == 0 and int(magazines.get(id, magazine(id))) == 0
	if id != weapon and not exhausted and not camp_effect("supply", "ammo_all", false):
		return "Патроны к оружию не в руках — пункт снабжения ур. 2"
	if reserve(id) >= reserve_cap(id):
		return "Запас полный"
	if not at_shop_counter():
		return "Патроны продаются у оружейного павильона"
	if not economy.can_afford(ammo_price(id)):
		return "Нужно $%d" % ammo_price(id)
	return ""

func buy_ammo(id: String) -> void:
	if not active or paused:
		return
	var blocked := ammo_block(id)
	if blocked != "":
		ui.notice(blocked)
		return
	if coop_is_guest():
		coop_world.request_action("ammo", id)
		return
	economy.spend(ammo_price(id))
	reserves[id] = mini(reserve_cap(id), reserve(id) + magazine(id) * economy.config.pack_magazines)
	ui.camp_menu.remember_purchase("ammo:" + id)
	if qa_trace != null:
		qa_trace.record(&"purchase", night, "ammo:" + id)
	if id == weapon and ammo == 0 and reload_time <= 0:
		start_reload()
	play_sound("build", -10.0)
	ui.refresh()

## Medical post, level 3: medkits, used by themselves when health runs low (use_medkit).
func medkit_block() -> String:
	if not camp_effect("medpost", "medkits", false):
		return "Медпункт разрушен" if camp.of("medpost").destroyed() else "Аптечки — медпункт ур. 3"
	if medkits >= economy.config.medkit_max:
		return "Больше не унести"
	if not economy.can_afford(economy.config.medkit_price):
		return "Нужно $%d" % economy.config.medkit_price
	return ""

func buy_medkit() -> void:
	if not active or paused:
		return
	var blocked := medkit_block()
	if blocked != "":
		ui.notice(blocked)
		return
	if coop_is_guest():
		coop_world.request_action("medkit")
		return
	economy.spend(economy.config.medkit_price)
	medkits += 1
	ui.camp_menu.remember_purchase("medkit")
	if qa_trace != null:
		qa_trace.record(&"purchase", night, "medkit")
	play_sound("build", -10.0)
	ui.refresh()

func use_medkit() -> void:
	if medkits <= 0 or hero_hp <= 0.0 or hero_hp >= hero_max_hp * economy.config.medkit_trigger:
		return
	medkits -= 1
	if coop_is_guest():
		coop_world.report_medkit_used()   # the host's purchase ledger counts this one spent
	hero_hp = minf(hero_max_hp, hero_hp + economy.config.medkit_heal)
	ui.notice("Аптечка  +%d HP  ·  осталось %d" % [roundi(economy.config.medkit_heal), medkits])

func hurt_hero(amount: float, protection := 0.42, origin := Vector2.INF) -> void:
	if amount <= 0.0 or hero_hp <= 0.0 or invincible > 0:
		return
	if dev_run_on:                  # the dev mode's endless health: no loss, no death (scripts/dev_mode.gd)
		return
	if ability.id == "heavy" and ability.is_running():
		var before := minf(amount, armor + hero_hp)
		amount *= 1.0 - float(ability.effect.reduction)
		ability.award((before - minf(amount, armor + hero_hp)) / 5.0)
	var health_before := Hud.HealthFeedback.level(hero_hp / maxf(hero_max_hp, 1.0)) if qa_trace != null else -1
	var absorbed := minf(armor, amount)
	var health_loss := minf(hero_hp, maxf(0.0, amount - absorbed))
	armor -= absorbed
	hero_hp = maxf(0, hero_hp - (amount - absorbed))
	invincible = protection
	if origin.is_finite():
		ui.note_compass_attack(origin, true)
	if is_instance_valid(hero_hit_react):
		if hero_hp <= 0.0:
			hero_hit_react.clear()
		elif health_loss + absorbed > 0.0:
			var from := (origin - hero_at).normalized() if origin.is_finite() else Vector2.ZERO
			hero_hit_react.strike(from, health_loss / maxf(hero_max_hp, 1.0), health_loss <= 0.0)
	if ui.hero_hit_feedback(health_loss, origin, hero_hp <= 0.0):
		var heavy_hit := hero_hp <= 0.0 or health_loss >= hero_max_hp * 0.2
		play_sound("hit", -2.0 if heavy_hit else -5.0, 0.76 if heavy_hit else 0.88)
	elif health_loss <= 0.0 and absorbed > 0.0:
		# Armor absorbed the hit: do not tell the player that health was lost.
		play_sound("hit", -15.0, 1.15)
	use_medkit()
	if qa_trace != null:
		var health_after := Hud.HealthFeedback.level(hero_hp / maxf(hero_max_hp, 1.0))
		if health_before != health_after or hero_hp <= 0.0:
			qa_trace.record(&"health_band", night, "%d→%d (%d HP)" % [health_before, health_after, ceili(hero_hp)])
	var wounded := hero_hp <= 0.0 and begin_player_wound()
	if hero_animator != null and not wounded:
		if hero_hp <= 0.0:
			hero_animator.die()
		elif not is_instance_valid(hero_hit_react) and not hero_animator.is_playing("reload"):
			hero_animator.play("hit")

func begin_player_wound() -> bool:
	if not coop_active() or not active or hero_hp > 0.0 or player_wound_left > 0.0:
		return false
	var teammate := false
	for remote in coop_remotes().values():
		if not remote.dead:
			teammate = true
			break
	if not teammate:
		return false
	player_wound_id = player_wound_id % 65535 + 1
	player_wound_left = CampGuards.RESCUE_WINDOW
	player_wound_perks = false
	firing = false
	shoulder_aim = false
	move_velocity = Vector2.ZERO
	move_local = Vector2.ZERO
	clear_wall_ladder()
	jump_speed = 0.0
	hero_height = 0.0
	release_pin()
	if is_instance_valid(hero_model):
		var authored := hero_animator != null and (hero_animator.has_role("dead") or hero_animator.has_role("kneel"))
		hero_model.position.y = hero_floor if authored else hero_floor + 0.14
		hero_model.rotation.x = 0.0 if authored else -PI * 0.46
		if authored:
			hero_animator.knock_down()
	stop_ability()
	ui.reset_touch()
	ui.notice("Вы ранены · напарник может помочь")
	sync_first_person_hero()
	coop_players.send_now()
	return true

func apply_player_rescue(token: int) -> bool:
	if not active or not coop_active() or hero_hp > 0.0 or player_wound_left <= 0.0 or token != player_wound_id:
		return false
	player_wound_left = 0.0
	hero_hp = hero_max_hp * 0.5
	invincible = 0.85
	pending_hits = 0.0
	pending_push = Vector2.ZERO
	if is_instance_valid(hero_model):
		hero_model.rotation.x = 0.0
		hero_model.position.y = hero_floor
	if hero_animator != null:
		hero_animator.revive()
	ui.notice("Вас подняли · 50% здоровья")
	if player_wound_perks:
		player_wound_perks = false
		offer_perks()
	sync_first_person_hero()
	coop_players.send_now()
	ui.refresh()
	return true

## Sound knowledge for an actual enemy hit, with unchanged damage/protection rules.
func enemy_hurt_hero(e: Enemy, amount: float, protection := 0.42) -> void:
	if camp_shelters(hero_at):
		return
	var audible := invincible <= 0
	hurt_hero(amount, protection, e.at)
	if audible:
		zombie_cue(e, "attack")
		detection.hear(e.detection_id, e.at, hero_at)

## A guest takes the host's enemy blow (the host aimed it at this hero): the same protection and armor rules.
## While this client is paused (perk pick, menu) the blow queues instead of landing unseen.
func apply_remote_hit(amount: float, push: Vector2, source := Vector2.INF) -> void:
	if not active or hero_hp <= 0.0:
		return
	# Old hosts only send their knockback vector; it still identifies the incoming direction.
	var origin := source if source.is_finite() or push == Vector2.ZERO else hero_at - push.normalized() * 2.0
	if paused or world_paused:
		pending_hits += amount
		pending_push += push
		if origin.is_finite():
			pending_hit_origin = origin
		return
	if push != Vector2.ZERO:
		hero_at = resolve_hero(hero_at + push)
	hurt_hero(amount, 0.42, origin)

## A purchase the host charged to the shared wallet and confirmed: apply its personal effect here (the camp
## and shared actions the host already executed itself; these four only touch this hero's own gear).
func apply_coop_purchase(action: String, id: String) -> void:
	match action:
		"weapon":
			weapons[id] = true
			reserves[id] = magazine(id) * economy.config.reserve_start
			magazines[weapon] = ammo
			set_weapon(id)
			ui.notice("Выбрано оружие · %s" % Rules.WEAPONS[id].title)
		"ammo":
			reserves[id] = mini(reserve_cap(id), reserve(id) + magazine(id) * economy.config.pack_magazines)
			if id == weapon and ammo == 0 and reload_time <= 0:
				start_reload()
		"armor":
			armor = minf(economy.config.armor_cap, armor + economy.config.vest_armor)
		"medkit":
			medkits += 1
	var purchase_id: String = {"armor": "vest", "medkit": "medkit", "ammo": "ammo:" + id, "weapon": "weapon:" + id}.get(action, "")
	if purchase_id != "":
		ui.camp_menu.remember_purchase(purchase_id)
	play_sound("build", -9.0)
	ui.refresh()

## A reconnecting player gets their kit back from the host (weapons, rounds, vest, medkits, perks, health):
## perks first so the derived maxima are right when the health lands.
func apply_kit_restore(kit: Dictionary) -> void:
	perks = (kit.get("perks", {}) as Dictionary).duplicate()
	perks.erase("lungs")   # retired perk from older co-op reconnect kits; wire format is unchanged
	hero_max_hp = float(Rules.heroes()[hero_id].hp) + perk_value("vitality")
	hero_speed = float(Rules.heroes()[hero_id].speed) * (1.0 + perk_value("legs"))
	weapons = {"pistol": true}
	for id in kit.get("weapons", []):
		if Rules.WEAPONS.has(str(id)):
			weapons[str(id)] = true
	reserves = (kit.get("reserves", {}) as Dictionary).duplicate()
	magazines = (kit.get("mags", {}) as Dictionary).duplicate()
	armor = float(kit.get("armor", 0.0))
	medkits = int(kit.get("medkits", 0))
	var wanted := str(kit.get("weapon", "pistol"))
	set_weapon(wanted if weapons.has(wanted) else "pistol")
	ammo = int(kit.get("ammo", ammo))
	hero_hp = clampf(float(kit.get("hp", hero_hp)), 0.0, hero_max_hp)
	ui.refresh()

## Enemy damage to a camp structure (the fence segment it strikes, else the structure it reaches). Losing a
## structure costs its benefit only (structure_destroyed); the run goes on. `at` is the blow's place: for the
## fence it picks the one segment that takes the hit.
func hurt_structure(id: String, amount: float, at := Vector2.INF) -> void:
	if dev_run_on:                  # the dev mode's endless camp: no structure is hurt or falls
		return
	var hit_point := at if at.is_finite() else camp_structure_point(id)
	if camp.damage(id, amount, at) <= 0.0:
		return
	note_camp_attack(hit_point)
	camp_shake = 0.18
	if camp.operational(id) and camp_warning <= 0:
		ui.notice("%s под атакой" % camp_config.spec(id).title)
		camp_warning = 3.2

## The structure a zombie at `at` goes for: the fence while it stands, else the nearest standing one ("" if none).
func camp_target_structure(at: Vector2) -> String:
	if camp_closed():
		return CampState.FENCE
	var best := INF
	var result := ""
	for id in camp.order:
		if id == CampState.FENCE or not camp.operational(id):
			continue
		var distance := camp_structure_distance(id, at)
		if distance < best:
			best = distance
			result = id
	return result

## Distance from `at` to a structure: the plate for the fence, its modules' rectangle for the rest.
func camp_structure_distance(id: String, at: Vector2) -> float:
	if id == CampState.FENCE:
		return camp_plate_distance(at)
	if not is_instance_valid(camp_model):
		return camp_plate_distance(at)       # the area unloaded: the plate stands for every structure
	return camp_model.structure_distance(id, at)

func camp_plate() -> Rect2:
	if is_instance_valid(camp_model):
		return camp_model.plate()
	var ground := camp.territory()          # the area unloaded: the camp level's plate all the same
	return Rect2(ground.position + Rules.CAMP_AT, ground.size)

func camp_plate_distance(at: Vector2) -> float:
	var plate := camp_plate()
	return at.clamp(plate.position, plate.end).distance_to(at)

## Where a zombie aims for a structure.
func camp_structure_point(id: String) -> Vector2:
	if id == CampState.FENCE or not is_instance_valid(camp_model) or not camp_model.structure_rects.has(id):
		return Rules.CAMP_AT
	return camp_model.structure_rect(id).get_center()

## Event-driven compass hints: solo/host knows about actual damage, guests get the host's hints.
func note_camp_attack(at: Vector2) -> void:
	if active and not coop_is_guest() and ui.note_compass_attack(at) and coop_is_host():
		coop_world.queue_compass_attack(at)

## Only call for help when a manned flank is actually losing a section.
## The event ride-along contains no NPC/snapshot state and guests don't run the AI.
func show_guard_assist(side: int, at: Vector2) -> void:
	if not active or phase != "night" or side < 0 or side >= GUARD_FLANKS.size() \
			or not at.is_finite() or not Rules.WORLD.has_point(at) or perimeter_side(at) != side:
		return
	ui.note_compass_guard_help(side, at)
	ui.notice("%s: караул зовёт на помощь" % GUARD_FLANKS[side])

func guard_assist_side(at: Vector2) -> int:
	if phase != "night" or not active or coop_is_guest() or not at.is_finite() or not Rules.WORLD.has_point(at):
		return -1
	var side := perimeter_side(at)
	if phase_time > guard_assist_until[side]:
		return -1
	for unit in camp_guards.sentries:
		if unit != null and unit.down <= 0.0 and is_instance_valid(unit.model) and unit.model.visible \
				and perimeter_side(unit.post) == side and unit.post.distance_squared_to(at) <= pow(float(unit.spec.range), 2):
			return side
	return -1

## Damage and the detection event of a blow on a camp structure. A fence blow hurts only the segment under it.
func strike_structure(e: Enemy, id: String, amount: float) -> void:
	if id == CampState.FENCE:
		if dev_run_on:
			return
		var sid := e.strike_segment if e.strike_segment != "" else camp.fence_segment_at(e.at)
		if sid == "" or not camp.fence_segments.has(sid):
			return
		# Perimeter material absorbs part of each enemy blow. Max HP, repair costs and stored segment HP stay the same.
		var section: Dictionary = camp.fence_segments[sid]
		var hit_point: Vector2 = section.get("center", e.at)
		var critical_hp := float(section.max_hp) * GUARD_ASSIST_PANEL_HP
		# Avoid checking the roster for routine taps on healthy sections. Check
		# before applying damage so a hit that destroys a tower can still warn.
		var side := guard_assist_side(hit_point) if float(section.hp) - amount <= critical_hp else -1
		if camp.strike_fence_segment(sid, amount, float(night) * 1000.0 - phase_time) <= 0.0:
			return
		zombie_cue(e, "attack", -5.0)
		note_camp_attack(hit_point if hit_point.is_finite() else e.at)
		camp_shake = 0.18
		if side >= 0 and float(camp.fence_segments.get(sid, section).get("hp", 0.0)) <= critical_hp:
			guard_assist_until[side] = phase_time - GUARD_ASSIST_INTERVAL
			camp_warning = maxf(camp_warning, 3.8)
			show_guard_assist(side, hit_point)
			if coop_is_host():
				coop_world.send_guard_assist(side, hit_point)
		elif camp_warning <= 0.0 and camp.operational(id):
			ui.notice("Ограждение под атакой")
			camp_warning = 3.2
		if camp.operational(id):
			detection.attack(e.detection_id, camp_target(id), e.at, e.at)
		else:
			detection.stop_target(camp_target(id))
		return
	hurt_structure(id, amount)
	if camp.operational(id):
		detection.attack(e.detection_id, camp_target(id), camp_structure_point(id), e.at)
	else:
		detection.stop_target(camp_target(id))

func spawn_enemy(kind := "", position := Vector2.INF, objective := "") -> Enemy:
	var e := Enemy.new()
	e.net_id = next_enemy_id
	next_enemy_id += 1
	var in_pack := kind == "" and pack_left > 0
	e.kind = kind if kind != "" else wave_kind()
	e.golden = e.kind != SiegeBalance.KAMIKAZE and e.kind != SpitterCast.KIND and kind == "" and float(night_mods.golden_share) > 0.0 and night_roll() < float(night_mods.golden_share)
	var p: Dictionary = Rules.ENEMIES[e.kind]
	var edge: int = group_edge if spawn_sides.has(group_edge) else spawn_sides[randi() % spawn_sides.size()]
	e.assault_segment = objective if not objective.is_empty() else (group_assault if kind == "" and night >= 2 and phase == "night" else "")
	var spread := GROUP_SPREAD if e.assault_segment.is_empty() else minf(GROUP_SPREAD, 5.0)
	var along := group_along + randf_range(-spread, spread)
	e.at = wave_edge_point(edge, along)
	if objective.is_empty() and not group_alerted and not e.assault_segment.is_empty() and tactical_siege.is_empty():
		group_alerted = true
		show_perimeter_alert(edge, e.assault_segment == "gate")
		if coop_is_host():
			coop_world.send_perimeter_alert(edge, e.assault_segment == "gate")
	if in_pack:
		e.at = bound(pack_from + Vector2(randf_range(-1.6, 1.6), randf_range(-1.6, 1.6)), 0.6)
	elif pack_left > 0:
		pack_from = e.at
	if position.is_finite():
		e.at = position.clamp(Rules.WORLD.position + Vector2.ONE, Rules.WORLD.end - Vector2.ONE)
	var index := night - 1
	e.hp = roundf((float(p.hp) + index * float(p.hp_step)) * (1.0 + index * 0.06 + maxi(0, night - 5) * 0.035))
	if e.kind == "mutant":
		e.hp = roundf(NightContext.mutant_hp(float(p.hp), night, camp.of(CampState.HQ).level, weapons.size()))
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
	var size := float(p.get("scale", 1.0))
	e.node = take_enemy_body(e.kind, e.at, 0.0, facing(e.at.direction_to(Vector2.ZERO)), e.speed, e.step)
	e.anim = e.node.get_node_or_null(^"CrowdAnimator") as CrowdAnimator
	if e.anim == null:
		e.pose = ActorPose.new(e.node)
	if e.golden or p.has("glow"):
		glow(e.node, Color(1.0, 0.76, 0.22) if e.golden else p.glow)
	elif e.node.has_meta(&"glow"):
		glow(e.node, Color.TRANSPARENT)
	if e.kind == ShellBoss.KIND:
		show_shell_state(e, false, false)
	e.bar = StatusBar.attach(e.node, float(p.get("bar", 2.0)) / size, float(p.get("bar_width", 0.62)) / size)
	if p.has("bar_bone"):
		e.bar.follow(e.node, p.bar_bone, float(p.get("bar_lift", 0.4)))
	show_enemy_bar(e)
	e.detection_id = detection.register(e)
	enemies.append(e)
	if p.get("boss", false):
		if qa_trace != null:
			qa_trace.record(&"boss_spawn", night, e.kind)
		# A boss stops at the edge of the siege area and roars before it walks in.
		if e.anim != null and e.anim.has_role("scream"):
			e.hold = minf(BOSS_ROAR, e.anim.library.get_animation(e.anim.roles["scream"]).length)
			e.anim.play("scream", e.hold)
		e.jump_cooldown = e.hold + 2.0
		ui.notice("%s вышел на лагерь" % p.get("title", "Босс"))
	return e

func show_enemy_bar(e: Enemy) -> void:
	if e.bar != null:
		e.bar.set_displayed(e.hp < e.max_hp)
		e.bar.show_values(e.hp / maxf(e.max_hp, 1.0), e.armor / e.max_armor if e.max_armor > 0 else 0.0)

## Enemy AI decisions (ADR-0028): choosing who to hunt (hunt_target: fighters, camp points) is the expensive
## part of an enemy tick, and most of a wave is still walking in from the edge. The choice is re-decided at a
## rate that falls with distance — every tick in combat reach, then 10 and 4 times a second — while moving,
## terrain, separation, strikes, pins and damage advance every tick, so smoothness, collision sweeping,
## strike timing and balance are unchanged. In combat reach of the hero or of the current target, after a
## fresh hit, and while a pounce is pending (windup) an enemy decides every tick; hunters with living prey
## inside jump reach do too. The rates are logic, not graphics: they never depend on the quality level.
const AI_NEAR_DIST := 20.0
const AI_MID_DIST := 45.0
const AI_MID_REFRESH := 0.10             # the SEARCH_AGAIN precedent: a target noticed 0.1 s late
const AI_FAR_REFRESH := 0.25

## Seconds until this enemy decides again: 0 in combat reach (of the hero or of its current target), the mid
## rate within AI_MID_DIST, the far rate beyond it.
func ai_interval(e: Enemy) -> float:
	var reach := e.at.distance_squared_to(hero_at)
	if e.ai_decisions > 0:
		reach = minf(reach, e.at.distance_squared_to(e.ai_target))
	if reach <= AI_NEAR_DIST * AI_NEAR_DIST:
		return 0.0
	if reach <= AI_MID_DIST * AI_MID_DIST:
		return AI_MID_REFRESH
	return AI_FAR_REFRESH

## One hunt decision: pick the target and the stalk speed, then sleep until the next one is due. A jump-capable
## enemy with prey inside jump reach stays on the every-tick rate, so its scream and pounce keep their timing
## (the jump check itself runs on decision ticks only, from step_enemies).
func refresh_enemy_ai(e: Enemy) -> void:
	e.ai_target = hunt_target(e)
	e.ai_stalk = stalk(e, e.ai_target)
	e.ai_decisions += 1
	e.ai_timer = ai_interval(e)
	if e.ai_timer > 0.0 and e.moves.has("jump_attack"):
		var jump: Dictionary = e.moves.jump_attack
		if e.at.distance_squared_to(e.ai_target) <= pow(float(jump.max) + 2.0, 2.0):
			e.ai_timer = 0.0

## Dawn kills the remaining enemies visually, not as player kills: no XP, loot or quest credit.
func collapse_at_dawn() -> void:
	if pinned_by != null:
		release_pin(false)
	while not enemies.is_empty():
		var e: Enemy = enemies.pop_back()
		detection.remove(e.detection_id)
		e.hp = 0.0
		retire_enemy_body(e)

## Old co-op handovers can still contain a retreating enemy.
func begin_enemy_retreat(e: Enemy) -> void:
	if retreats.has(e):
		return
	enemies.erase(e)
	detection.remove(e.detection_id)
	e.detection_id = 0
	e.retreating = true
	if e.kind == ShellBoss.KIND:
		e.shell_open = 0.0
		show_shell_state(e, false, false)
	e.strike_time = -1.0
	e.pinning = false
	e.windup = false
	if e.anim != null:
		e.anim.reuse(maxf(3.2, e.speed * ENEMY_MOVE_SCALE), fposmod(e.step / TAU, 1.0))
	e.stuck = 0.0
	e.detour_time = -5.0
	e.detour = Vector2.ZERO
	e.detour_path.clear()
	e.exit_time = WaveDirector.RETREAT_LIFE
	var offset := e.at - Rules.CAMP_AT
	var edge := Vector2(offset.x / Rules.ARENA_HALF.x, offset.y / Rules.ARENA_HALF.y)
	var bounds := Rules.ARENA_HALF - Vector2.ONE * 0.85
	if absf(edge.x) >= absf(edge.y):
		e.exit_goal = Rules.CAMP_AT + Vector2(bounds.x * (1.0 if edge.x >= 0.0 else -1.0), clampf(offset.y, -bounds.y, bounds.y))
	else:
		e.exit_goal = Rules.CAMP_AT + Vector2(clampf(offset.x, -bounds.x, bounds.x), bounds.y * (1.0 if edge.y >= 0.0 else -1.0))
	if is_instance_valid(e.bar):
		e.bar.queue_free()
	e.bar = null
	retreats.append(e)

func step_retreats(delta: float) -> void:
	if retreats.is_empty() or coop_is_guest():
		return
	for i in range(retreats.size() - 1, -1, -1):
		var e := retreats[i]
		e.exit_time -= delta
		var heading := e.at.direction_to(e.exit_goal)
		e.detour_time = maxf(-5.0, e.detour_time - delta)
		if e.detour_time > 0.0:
			heading = (heading + e.detour).normalized()
		var stride := minf(e.at.distance_to(e.exit_goal), maxf(3.2, e.speed * ENEMY_MOVE_SCALE * 1.3) * delta)
		var previous := e.at
		var wish := previous + heading * stride
		world.terrain_near_into(e.nearby_terrain, wish, wish, TERRAIN_PROBE_RADIUS)
		var floor_limit := e.floor_height + STEP_HEIGHT
		e.at = clip_ground_actor(wish, e.radius, e.floor_height, floor_limit, e.nearby_terrain, true)
		e.floor_height = World.walk_height(e.at, floor_limit, e.nearby_terrain)
		var moved := previous.distance_to(e.at)
		if moved < stride * 0.2:
			e.stuck += delta
			if e.stuck >= 0.45:
				e.stuck = 0.0
				var side := heading.orthogonal()
				if e.detour.dot(side) > 0.0 or (e.detour == Vector2.ZERO and e.net_id % 2 == 0):
					side = -side
				e.detour = side * 1.6
				e.detour_time = 1.3
		else:
			e.stuck = 0.0
		e.step += moved * 4.05
		e.node.position = World.to_3d(e.at, e.floor_height)
		e.node.rotation.y = lerp_angle(e.node.rotation.y, facing(heading), minf(1.0, delta * 8.0))
		if e.anim != null:
			e.anim.move(moved / maxf(delta, 0.0001), delta)
		elif e.pose != null:
			e.pose.step(e.step, minf(0.56, moved / maxf(delta * 3.8, 0.001)), -0.14)
		var arrived := e.at.distance_squared_to(e.exit_goal) < 1.0
		if arrived or e.exit_time <= 0.0:
			retreats.remove_at(i)
			# An enemy still visible at the edge or stuck at sunrise falls without paying kill loot.
			var visible: bool = is_instance_valid(world.camera) and world.camera.is_position_in_frustum(e.node.position)
			if (visible or not arrived) and e.anim != null and e.anim.has_role("dead"):
				var body := Corpse.new()
				body.node = e.node
				body.anim = e.anim
				body.kind = e.kind
				body.life = maxf(CORPSE_TIME, e.anim.library.get_animation(e.anim.roles["dead"]).length)
				e.anim.die("dead")
				corpses.append(body)
				if coop_is_host():
					coop_world.broadcast_enemy_dead(e.net_id, e.kind)
			else:
				release_enemy(e.kind, e.node)

## Acquire once, including a wall deck. A grounded hero inside closed cover is not a target.
func try_spitter_attack(e: Enemy, delta: float) -> bool:
	var live: SpitterCast = spitter_casts.get(e.net_id)
	if is_instance_valid(live) and live.age < SpitterCast.WINDUP:
		if e.anim != null:
			e.anim.move(0.0, delta)
		return true
	if e.attack > 0.0 or phase != "night" or phase_time <= SpitterCast.WINDUP + SpitterCast.FLIGHT:
		return false
	var aim := Vector2.INF
	var height := 0.0
	var closest := SpitterCast.RANGE * SpitterCast.RANGE
	var dist := e.at.distance_squared_to(hero_at)
	if hero_hp > 0.0 and dist >= SpitterCast.MIN_RANGE * SpitterCast.MIN_RANGE and dist <= closest \
			and (hero_floor > 0.65 or not camp_shelters(hero_at)):
		aim = hero_at
		height = hero_floor
		closest = dist
	for remote in coop_remotes().values():
		dist = e.at.distance_squared_to(remote.at)
		if remote.dead or dist < SpitterCast.MIN_RANGE * SpitterCast.MIN_RANGE or dist >= closest:
			continue
		if remote.height <= 0.65 and camp_shelters(remote.at):
			continue
		aim = remote.at
		height = spitter_target_floor(aim, remote.height)
		closest = dist
	if not aim.is_finite():
		return false
	return start_spitter_cast(e, aim, height)

## Relay foot samples are interpolated; recover the actual walk surface, including Camp-managed decks.
func spitter_target_floor(at: Vector2, sample: float) -> float:
	var feet := clampf(sample, 0.0, 12.0)
	if is_instance_valid(camp_model) and feet > 0.65:
		var deck: Dictionary = camp_model.catwalk_at(at, feet, 0.0)
		if not deck.is_empty():
			return camp_model.walkway_floor(deck, at)
		for tower in camp_model.towers:
			var floor_y: float = tower.floor
			if absf(feet - floor_y) <= 0.48 and (tower.deck as Rect2).has_point(at):
				return floor_y
	var terrain := world.terrain_near(at, at, 1.4)
	return World.walk_height(at, feet + 0.20, terrain)

func start_spitter_cast(e: Enemy, aim: Vector2, height: float) -> bool:
	if e.kind != SpitterCast.KIND or coop_is_guest() or e.proxy or e.hp <= 0.0 or not aim.is_finite():
		return false
	var from := World.to_3d(e.at + e.at.direction_to(aim) * 0.25, e.floor_height + e.height * 0.89)
	var to := World.to_3d(aim, height)
	if not show_spitter_cast(e.net_id, from, to, e.damage):
		return false
	e.attack = 6.5
	e.node.rotation.y = facing(e.at.direction_to(aim))
	if e.anim != null and e.anim.has_role("strike"):
		e.anim.play("strike", SpitterCast.WINDUP)
	if coop_is_host():
		coop_world.send_spitter_cast(e.net_id, from, to)
	return true

func show_spitter_cast(id: int, from: Vector3, to: Vector3, damage := 0.0) -> bool:
	if id <= 0 or not from.is_finite() or not to.is_finite() or spitter_casts.has(id):
		return false
	if not Rules.WORLD.has_point(Vector2(from.x, from.z)) or not Rules.WORLD.has_point(Vector2(to.x, to.z)) \
			or absf(from.y) > 16.0 or absf(to.y) > 14.0 or from.distance_squared_to(to) > 180.0:
		return false
	var cast := SpitterCast.new()
	world.add_child(cast)
	cast.configure(from, to, damage)
	spitter_casts[id] = cast
	return true

func cancel_spitter_windup(id: int) -> void:
	var cast: SpitterCast = spitter_casts.get(id)
	if is_instance_valid(cast) and cast.age < SpitterCast.WINDUP:
		cast.queue_free()
		spitter_casts.erase(id)

func clear_spitter_casts() -> void:
	for cast in spitter_casts.values():
		cast.queue_free()
	spitter_casts.clear()

func step_spitter_casts(delta: float) -> void:
	for id in spitter_casts.keys():
		var cast: SpitterCast = spitter_casts[id]
		cast.age += delta
		if cast.expired():
			cast.queue_free()
			spitter_casts.erase(id)
			continue
		cast.update_visual()
		if cast.damage <= 0.0 or coop_is_guest() or phase != "night" or cast.age < SpitterCast.WINDUP + SpitterCast.FLIGHT:
			continue
		if hero_hp > 0.0 and invincible <= 0.0 and not cast.hit_players.has(0) and cast.covers(hero_at, hero_altitude()):
			cast.hit_players[0] = true
			hurt_hero(cast.damage, 0.42, planar(cast.origin))
		for player in coop_remotes():
			var remote = coop_remotes()[player]
			if not remote.dead and not cast.hit_players.has(player) and cast.covers(remote.at, remote.height):
				cast.hit_players[player] = true
				coop_world.send_hero_hit(player, cast.damage, Vector2.ZERO, planar(cast.origin))

func show_shell_state(e: Enemy, winding: bool, open: bool) -> void:
	if not is_instance_valid(e.node):
		return
	var kit := e.node.get_node_or_null(^"ShellBossKit") as ShellBoss
	if kit == null:
		kit = ShellBoss.new()
		kit.name = "ShellBossKit"
		e.node.add_child(kit)
		kit.build()
	kit.show_state(winding, open)

func shell_target_visible(e: Enemy, at: Vector2, feet: float) -> bool:
	if not at.is_finite() or absf(feet - e.floor_height) > ShellBoss.FLOOR or camp_shelters(at):
		return false
	return obstacle_hit(World.to_3d(e.at, e.floor_height + 0.86), World.to_3d(at, feet + 0.80), null, 0.05) > 1.0

func try_shell_windup(e: Enemy) -> bool:
	if coop_is_guest() or e.retreating or e.attack > 0.0 or e.strike_time >= 0.0:
		return false
	var target := Vector2.INF
	var limit := ShellBoss.REACH * ShellBoss.REACH
	var dist := e.at.distance_squared_to(hero_at)
	if hero_hp > 0.0 and dist <= limit and shell_target_visible(e, hero_at, hero_altitude()):
		target = hero_at
		limit = dist
	for remote in coop_remotes().values():
		dist = e.at.distance_squared_to(remote.at)
		if not remote.dead and dist < limit and shell_target_visible(e, remote.at, remote.height):
			target = remote.at
			limit = dist
	for unit in hunt_fighters:
		dist = e.at.distance_squared_to(unit.at)
		if squad.active(unit) and dist < limit and shell_target_visible(e, unit.at, unit.floor_height):
			target = unit.at
			limit = dist
	if not target.is_finite():
		return false
	var ahead := e.at.direction_to(target)
	if ahead.is_zero_approx():
		ahead = ShellBoss.planar_facing(e.node.rotation.y)
	e.node.rotation.y = facing(ahead)
	e.strike_time = 0.0
	e.strike_kind = "shell"
	e.strike_move = "strike"
	e.attack = 5.0 / maxf(0.60, float(night_mods.attack_rate))
	e.node.position = World.to_3d(e.at, e.floor_height)
	if e.anim != null and e.anim.has_role("strike"):
		e.anim.play("strike", ShellBoss.WINDUP + ShellBoss.RECOVER)
	show_shell_state(e, true, false)
	if e.at.distance_squared_to(hero_at) < 169.0:
		play_sound("phase", -14.0, 0.63)
	return true

func shell_impact(e: Enemy) -> bool:
	var ahead := ShellBoss.planar_facing(e.node.rotation.y)
	var hit := false
	if hero_hp > 0.0 and ShellBoss.lane(hero_at - e.at, ahead, PLAYER_RADIUS) and shell_target_visible(e, hero_at, hero_altitude()):
		enemy_hurt_hero(e, e.damage)
		hit = true
	for id in coop_remotes():
		var remote = coop_remotes()[id]
		if not remote.dead and ShellBoss.lane(remote.at - e.at, ahead, PLAYER_RADIUS) \
				and shell_target_visible(e, remote.at, remote.height):
			coop_world.send_hero_hit(id, e.damage, ahead * 0.40, e.at)
			hit = true
	for unit in hunt_fighters:
		if squad.active(unit) and ShellBoss.lane(unit.at - e.at, ahead, Squad.RADIUS) \
				and shell_target_visible(e, unit.at, unit.floor_height):
			squad.hurt(self, unit, e.damage)
			hit = true
	spark(e.at + ahead * 2.0, e.floor_height + 0.23, 0.40)
	return hit

func advance_shell_strike(e: Enemy, delta: float) -> void:
	var before := e.strike_time
	e.strike_time += delta
	if e.anim != null:
		e.anim.move(0.0, delta)
	if before < ShellBoss.WINDUP and e.strike_time >= ShellBoss.WINDUP:
		var hit := shell_impact(e)
		e.shell_open = 0.0 if hit else ShellBoss.OPEN
		show_shell_state(e, false, not hit)
	if e.strike_time >= ShellBoss.WINDUP + ShellBoss.RECOVER:
		e.strike_time = -1.0
		e.strike_kind = ""
		detection.stop_attack(e.detection_id)

func step_enemies(delta: float) -> void:
	camp_warning = maxf(0, camp_warning - delta)
	detour_query_delay = maxf(0.0, detour_query_delay - delta)
	cache_targets()
	targets_cached = true
	if coop_is_guest():
		step_corpses(delta)   # proxies are positioned by CoopWorld; only their corpses tick here
		targets_cached = false
		return
	for e in enemies:
		e.attack = maxf(0, e.attack - delta)
		e.jump_cooldown = maxf(0, e.jump_cooldown - delta)
		if e.kind == ShellBoss.KIND and e.shell_open > 0.0:
			e.shell_open = maxf(0.0, e.shell_open - delta)
			if e.shell_open <= 0.0:
				show_shell_state(e, false, false)
			elif e.strike_time < 0.0:
				if e.anim != null:
					e.anim.move(0.0, delta)
				continue
		if e.pinning:
			advance_pin(e, delta)
			continue
		if e.strike_time >= 0:
			advance_enemy_strike(e, delta)
			continue
		if e.kind == ShellBoss.KIND and e.hold <= 0.0 and try_shell_windup(e):
			continue
		if e.kind == SpitterCast.KIND and try_spitter_attack(e, delta):
			continue
		if e.hold > 0:
			e.hold -= delta
			if e.anim != null:
				e.anim.move(0.0, delta)
				if e.windup:
					var face := e.ai_target if e.ai_decisions > 0 else hunt_target(e)
					e.node.rotation.y = lerp_angle(e.node.rotation.y, facing(e.at.direction_to(face)), minf(1.0, delta * 8.0))
			continue
		e.ai_timer -= delta
		var due := e.ai_timer <= 0.0 or e.windup \
			or e.at.distance_squared_to(hero_at) <= AI_NEAR_DIST * AI_NEAR_DIST \
			or (e.ai_decisions > 0 and e.at.distance_squared_to(e.ai_target) <= AI_NEAR_DIST * AI_NEAR_DIST)
		if due:
			refresh_enemy_ai(e)
			if try_enemy_jump(e, e.ai_target):
				continue
		var target := e.ai_target
		var goal := approach(e, target)
		if not e.detour_path.is_empty():
			if e.detour_goal.distance_squared_to(target) > 36.0:
				e.detour_path.clear()
			else:
				while e.detour_index < e.detour_path.size() and e.at.distance_squared_to(e.detour_path[e.detour_index]) < 0.0484:
					e.detour_index += 1
					e.detour_distance = INF
				if e.detour_index == e.detour_path.size():
					e.detour_path.clear()
		var following_path := not e.detour_path.is_empty()
		var waypoint := e.detour_path[e.detour_index] if following_path else goal
		var heading := e.at.direction_to(waypoint)
		e.detour_time = maxf(-5.0, e.detour_time - delta)
		e.detour_retry = maxf(0.0, e.detour_retry - delta)
		if e.detour_time > 0.0 and not following_path:
			heading = (heading + e.detour).normalized()
		var assault_pace := 1.0 if e.assault_segment.is_empty() or camp_plate_distance(e.at) < 3.0 else 1.22
		var speed := e.speed * ENEMY_MOVE_SCALE * e.ai_stalk * assault_pace
		var previous := e.at
		var step := minf(speed * delta, previous.distance_to(waypoint))
		e.terrain_sample = e.at + heading * step
		world.terrain_near_into(e.nearby_terrain, e.terrain_sample, e.terrain_sample, TERRAIN_PROBE_RADIUS + SEPARATION_MAX_SHIFT)
		var reachable := e.floor_height + STEP_HEIGHT
		e.at = clip_ground_actor(e.terrain_sample, e.radius, e.floor_height, reachable, e.nearby_terrain, true)
		e.floor_height = World.walk_height(e.at, reachable, e.nearby_terrain)
		resolve_enemy_hits(e)
		var stride := previous.distance_to(e.at)
		# stuck is measured by ground gained on the target (jittering in a gap between two obstacles moves, but
		# gets nowhere); while stepping round something, by ground covered at all
		var gained := (e.at - previous).dot(heading) if e.detour_time > 0.0 else previous.distance_to(waypoint) - e.at.distance_to(waypoint)
		if following_path:
			var remaining := e.at.distance_to(waypoint)
			gained = minf(e.detour_distance, previous.distance_to(waypoint)) - remaining
			e.detour_distance = minf(e.detour_distance, remaining)
		watch_stuck(e, gained, step, target, heading, delta)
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
	flush_kamikaze_detonations()
	targets_cached = false
	separate_enemies()
	step_corpses(delta)

## Corpses play out their death clip and return to the pool (the guest runs only this: its enemies are mirrors).
func step_corpses(delta: float) -> void:
	for i in range(corpses.size() - 1, -1, -1):
		var body := corpses[i]
		body.life -= delta
		body.anim.move(0.0, delta)
		if body.life <= 0:
			release_enemy(body.kind, body.node)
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
const DETOUR_QUERY_GAP := 0.18
const DETOUR_RETRY := 1.1
const DETOUR_RANGE := 34.0
var detour_query_delay := 0.0

func watch_stuck(e: Enemy, moved: float, wanted: float, target: Vector2, heading: Vector2, delta: float) -> void:
	if e.strike_time >= 0.0 or wanted <= 0.0001:
		e.stuck = 0.0
		return
	if moved >= wanted * STUCK_SHARE:
		e.stuck = maxf(0.0, e.stuck - delta)
		return
	e.stuck += delta
	if e.stuck < STUCK_TIME:
		return
	e.stuck = 0.0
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
	var blocked := false
	for item in world.terrain_near(e.at, e.at, 2.1):
		if item is World.TerrainBox:
			if not item.blocks_actor(e.at, e.floor_height, 0.0) or not item.overlaps(e.at, clearance):
				continue
			blocked = true
			var tangent: Vector2 = item.wall_tangent(e.at)
			var alignment := absf(tangent.dot(heading))
			if alignment < wall_alignment:
				wall_tangent = tangent
				wall_alignment = alignment
		elif item.height > e.floor_height and e.at.distance_squared_to(item.pos) < pow(item.radius + clearance, 2):
			blocked = true
	# Only stalled enemies beside real terrain use A*. The squad grid is shared, including house thresholds.
	if (blocked and e.at.distance_squared_to(target) < DETOUR_RANGE * DETOUR_RANGE
			and detour_query_delay <= 0.0 and e.detour_retry <= 0.0 and not squad.navigation_dirty):
		detour_query_delay = DETOUR_QUERY_GAP
		e.detour_retry = DETOUR_RETRY
		e.detour_path = squad.path_through_residences(e.at, target)
		e.detour_goal = target
		e.detour_index = 0
		e.detour_distance = INF
		if not e.detour_path.is_empty():
			e.detour_time = 0.0
			return
	if wall_tangent == Vector2.ZERO:
		return
	var forward := wall_tangent.dot(heading)
	var previous_side := wall_tangent.dot(side)
	var preference := previous_side if (recent_detour and absf(previous_side) >= 0.15) or absf(forward) < 0.15 else forward
	var follow := wall_tangent if preference >= 0.0 else -wall_tangent
	e.detour = follow * 2.6
	e.detour_time = 3.2

## Enemies keep apart: each overlapping pair is pushed out along the line between them, the lighter one
## (smaller radius) more. A grid of SEPARATION_CELL squares keeps it to near neighbours.
const SEPARATION_CELL := 1.6
# The same forward-cell order as the nested scan; never revisit a neighbouring pair.
const SEPARATION_NEIGHBOURS := [Vector2i.ZERO, Vector2i.DOWN, Vector2i(1, -1), Vector2i.RIGHT, Vector2i(1, 1)]
const SEPARATION_MAX_SHIFT := 0.24
var separation_grid := {}
func separate_enemies() -> void:
	separation_grid.clear()
	for i in enemies.size():
		var e := enemies[i]
		e.separation_origin = e.at
		if e.strike_move == "jump_attack" and e.strike_time >= 0.0:
			continue                            # in the air
		var key := Vector2i(floori(e.at.x / SEPARATION_CELL), floori(e.at.y / SEPARATION_CELL))
		var bucket: Variant = separation_grid.get(key)
		if bucket == null:
			separation_grid[key] = [i]
		else:
			bucket.append(i)
	for key: Vector2i in separation_grid:
		var here: Array = separation_grid[key]
		for offset: Vector2i in SEPARATION_NEIGHBOURS:
			var there: Variant = separation_grid.get(key + offset)
			if there == null:
				continue
			var same := offset == Vector2i.ZERO
			var there_count: int = there.size()
			for a in here.size():
				var first := enemies[here[a]]
				for b in range(a + 1 if same else 0, there_count):
					part(first, enemies[there[b]])
	for e in enemies:
		if e.at != e.separation_origin:
			var proposed := e.separation_origin.move_toward(e.at, SEPARATION_MAX_SHIFT)
			# The pursuit step already queried terrain with this extra margin. Use another lookup only
			# if a collision or a group push moved the enemy beyond the cached area.
			var terrain: Array = e.nearby_terrain
			if e.terrain_sample.distance_squared_to(proposed) > SEPARATION_MAX_SHIFT * SEPARATION_MAX_SHIFT:
				terrain = world.terrain_near(proposed, proposed, TERRAIN_PROBE_RADIUS)
			var reachable := e.floor_height + STEP_HEIGHT
			e.at = clip_ground_actor(proposed, e.radius, e.floor_height, reachable, terrain, true)
			if not terrain.is_empty():
				e.floor_height = World.walk_height(e.at, reachable, terrain)
		if e.node != null and e.strike_time < 0.0 and not e.pinning:
			e.node.position = World.to_3d(e.at, e.floor_height if e.anim != null else e.node.position.y)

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

## What step_enemies looks up for every enemy, gathered once a tick: the night's focus, the fighters (the squad, the
## settlement's guards and the camp's guards) and the camp structures worth a zombie's attention. Whatever falls
## during the tick (a structure broken, a fighter down) is still checked where it is used.
var targets_cached := false
var hunt_fighters: Array = []
## Standing camp structures other than the fence -> where zombies aim for them (once the fence is down).
var camp_points := {}
var breach_points := {}
var camp_closed_now := true
var hero_focus := 1.0
var camp_focus := 1.0

func cache_targets() -> void:
	hero_focus = float(night_mods.hero_focus)
	camp_focus = float(night_mods.camp_focus)
	hunt_fighters.clear()
	hunt_fighters.append_array(squad.fighters)
	hunt_fighters.append_array(squad.guards)
	hunt_fighters.append_array(camp_guards.alive())
	camp_closed_now = camp_closed()
	camp_points.clear()
	breach_points.clear()
	if not camp_closed_now:
		for id in camp.order:
			if id != CampState.FENCE and camp.operational(id):
				camp_points[id] = camp_structure_point(id)
		# the breaches are open doors: the horde streams for the nearest one first
		for sid in camp.fence_breaches():
			var seg: Dictionary = camp.fence_segments.get(sid, {})
			var center: Vector2 = seg.get("center", Vector2.INF)
			if center.is_finite():
				breach_points[sid] = center

func enemy_target(at: Vector2, camp_first := false) -> Vector2:
	if not targets_cached:
		cache_targets()
	var target := hero_at if hero_hp > 0.0 else Rules.CAMP_AT
	# blood night: the hero looks closer than he is; siege: the camp does
	var best := at.distance_squared_to(hero_at) / hero_focus if hero_hp > 0.0 else INF
	for unit in hunt_fighters:
		var distance := at.distance_squared_to(unit.at)
		if unit.down <= 0.0 and distance < best and (unit.role == "follower" or distance < Survivors.GUARD_THREAT_RADIUS * Survivors.GUARD_THREAT_RADIUS):
			best = distance
			target = unit.at
	# the host's zombies also hunt the guests' heroes (their damage comes back as hero_hit events)
	for remote in coop_remotes().values():
		if remote.dead:
			continue
		var distance := at.distance_squared_to(remote.at) / hero_focus
		if distance < best:
			best = distance
			target = remote.at
	# the camp: its plate while the fence stands whole, else the nearest breach (in) and the standing
	# structures inside; a camp in ruins draws no one
	var point := Rules.CAMP_AT
	var camp_distance := INF
	if camp_closed_now:
		camp_distance = at.distance_squared_to(Rules.CAMP_AT)
	else:
		for id in camp_points:
			var distance := at.distance_squared_to(camp_points[id])
			if distance < camp_distance:
				camp_distance = distance
				point = camp_points[id]
		for sid in breach_points:
			# a breach is the way in: it draws the horde from farther than the buildings do
			var distance := at.distance_squared_to(breach_points[sid]) * 0.25
			if distance < camp_distance:
				camp_distance = distance
				point = breach_points[sid]
	camp_distance *= 0.46 / camp_focus
	if is_finite(camp_distance) and (camp_first or camp_distance < minf(best, 324.0 * camp_focus)):
		target = point
	return target

func resolve_enemy_hits(e: Enemy) -> void:
	if not targets_cached:
		cache_targets()
	if not e.assault_segment.is_empty() and is_instance_valid(camp_model) and camp.operational(CampState.FENCE):
		var sid := e.assault_segment
		if camp.fence_segments.has(sid) and camp.fence_segment_standing(sid) \
				and camp_model.fence_segment_distance(sid, e.at) <= e.radius + 0.18:
			if camp_closed_now and camp_plate_distance(e.at) < e.radius:
				e.at = Camp.push_out_of_rect(e.at, e.radius, camp_plate())
			elif not camp_closed_now:
				e.at = camp_model.push_out_of_fence(e.at, e.radius).at
			start_enemy_strike(e, "camp", CampState.FENCE, sid)
			return
	if camp_closed_now:
		# the camp's plate is solid for enemies while the fence stands whole: touching it is hitting the
		# one segment under the blow
		if camp_plate_distance(e.at) < e.radius:
			e.at = Camp.push_out_of_rect(e.at, e.radius, camp_plate())
			start_enemy_strike(e, "camp", CampState.FENCE, camp.fence_segment_at(e.at))
	elif not camp_points.is_empty() or not breach_points.is_empty() or camp.operational(CampState.FENCE):
		# through the breach: the camp's standing segments and objects are solid, touching one is hitting
		# that segment (or structure); the gap itself lets them pass
		if is_instance_valid(camp_model):
			if camp_plate_distance(e.at) < e.radius + 1.0:
				e.at = camp_model.push_out(e.at, e.radius, e.floor_height)
				var hit: Dictionary = camp_model.push_out_of_fence(e.at, e.radius)
				e.at = hit.at
				if String(hit.id) != "":
					start_enemy_strike(e, "camp", CampState.FENCE, String(hit.id))
				else:
					for id in camp_points:
						if camp_model.structure_distance(id, e.at) < e.radius + 0.12:
							start_enemy_strike(e, "camp", id)
							break
		elif camp_plate_distance(e.at) < e.radius:
			e.at = Camp.push_out_of_rect(e.at, e.radius, camp_plate())
			start_enemy_strike(e, "camp", camp_target_structure(e.at), camp.fence_segment_at(e.at))
	if hero_hp > 0.0 and e.at.distance_squared_to(hero_at) < pow(e.radius + PLAYER_RADIUS, 2) and absf(hero_altitude() - e.floor_height) < 0.66 and not camp_shelters(hero_at):
		e.at = push_circle(e.at, hero_at, e.radius + PLAYER_RADIUS)   # it stops at the hero, not inside him
		start_enemy_strike(e, "hero")
		return
	for id in coop_remotes():
		var remote = coop_remotes()[id]
		if remote.dead:
			continue
		if e.at.distance_squared_to(remote.at) < pow(e.radius + PLAYER_RADIUS, 2) and absf(remote.height - e.floor_height) < 0.66 and not camp_shelters(remote.at):
			e.at = push_circle(e.at, remote.at, e.radius + PLAYER_RADIUS)
			start_enemy_strike(e, "hero")
			if e.strike_time >= 0:
				e.strike_player = id
			return
	var touch := pow(e.radius + Squad.RADIUS, 2)
	for unit in hunt_fighters:
		if unit.down <= 0 and e.at.distance_squared_to(unit.at) < touch and absf(unit.floor_height - e.floor_height) < 0.66 and not camp_shelters(unit.at):
			e.at = push_circle(e.at, unit.at, e.radius + Squad.RADIUS)
			start_enemy_strike(e, "fighter")
			if e.strike_kind == "fighter":
				e.strike_fighter = unit
			break

func start_enemy_strike(e: Enemy, kind: String, structure := "", segment := "") -> void:
	if e.attack > 0 or e.strike_time >= 0:
		return
	var p: Dictionary = Rules.ENEMIES[e.kind]
	e.attack = float(p.attack) / float(night_mods.attack_rate)
	e.strike_time = 0
	e.strike_kind = kind
	e.strike_player = 0
	e.strike_structure = structure
	e.strike_segment = segment
	e.strike_move = "strike"
	if e.kind == SiegeBalance.KAMIKAZE:
		e.strike_kind = "kamikaze"
		set_kamikaze_arming(e, true)
		return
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
	if not targets_cached:
		cache_targets()
	for unit in hunt_fighters:
		if squad.active(unit) and unit.at == target:
			is_living = true
	for remote in coop_remotes().values():
		if not remote.dead and remote.at == target:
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

## Use the pooled body's existing overlay; one update at fuse entry, no per-frame material writes.
func set_kamikaze_arming(e: Enemy, value: bool) -> void:
	if e.kind != SiegeBalance.KAMIKAZE or e.kamikaze_arming == value:
		return
	e.kamikaze_arming = value
	if is_instance_valid(e.node):
		glow(e.node, SiegeBalance.FUSE_COLOR if value else SiegeBalance.READY_COLOR)
	if value:
		if e.anim != null and e.anim.has_role("strike"):
			e.anim.play("strike", SiegeBalance.FUSE)
		if e.at.distance_squared_to(hero_at) <= 64.0:
			play_sound("phase", -18.0, 1.65)
			if e.at.distance_squared_to(hero_at) <= 16.0 and not camp_shelters(hero_at):
				ui.notice("Камикадзе! Отойди!")

## Only the authoritative simulation calls this. A shot that kills the zombie during the fuse cancels it.
func detonate_kamikaze(e: Enemy) -> void:
	if e.hp <= 0.0 or coop_is_guest():
		return
	e.hp = 0.0
	hit_around(e, SiegeBalance.REACH, e.damage, SiegeBalance.PUSH, false, true)
	# Hurt one real segment, not the aggregate or the panels beside it. Check shelter before opening a breach.
	var sid := e.strike_segment
	if sid == "" or not camp.fence_segments.has(sid) or not camp.fence_segment_standing(sid):
		sid = camp.fence_segment_at(e.at)
	var fence_reach: float = camp_model.fence_segment_distance(sid, e.at) if sid != "" and is_instance_valid(camp_model) else INF
	var p: Dictionary = Rules.ENEMIES[e.kind]
	if fence_reach <= SiegeBalance.REACH:
		e.strike_segment = sid
		strike_structure(e, CampState.FENCE, e.damage * float(p.building))
	else:
		var struck := camp_target_structure(e.at)
		if struck != "" and struck != CampState.FENCE and camp_structure_distance(struck, e.at) <= SiegeBalance.REACH:
			strike_structure(e, struck, e.damage * float(p.building) * 0.68)
	show_kamikaze_burst(e.at, e.floor_height)
	if coop_is_host():
		coop_world.broadcast_enemy_dead(e.net_id, e.kind, World.to_3d(e.at, e.floor_height))
	kamikaze_detonations.append(e)

## Pure presentation, also used by guest clients for the host's confirmed event.
func show_kamikaze_burst(at: Vector2, height: float) -> void:
	spark(at, height + 0.62, 1.50)
	if at.distance_squared_to(hero_at) <= 225.0:
		play_sound("hit", -5.0, 0.54)

func flush_kamikaze_detonations() -> void:
	for e in kamikaze_detonations:
		detection.remove(e.detection_id)
		enemies.erase(e)
		if is_instance_valid(e.bar):
			e.bar.queue_free()
		e.bar = null
		if is_instance_valid(e.node):
			release_enemy(e.kind, e.node)
	kamikaze_detonations.clear()

func advance_enemy_strike(e: Enemy, delta: float) -> void:
	if e.strike_kind == "shell":
		advance_shell_strike(e, delta)
		return
	if e.strike_kind == "kamikaze":
		e.strike_time += delta
		if e.strike_time >= SiegeBalance.FUSE:
			detonate_kamikaze(e)
		elif e.anim != null:
			e.anim.move(0.0, delta)
		return
	if e.strike_kind == "jump":
		advance_enemy_jump(e, delta)
		return
	var target := Vector2.ZERO
	if e.strike_kind == "hero":
		target = remote_hero_at(e.strike_player) if e.strike_player != 0 else hero_at
		if target == Vector2.INF:
			target = e.at
	elif e.strike_kind == "fighter" and e.strike_fighter != null:
		target = e.strike_fighter.at
	elif e.strike_kind == "camp":
		target = camp_structure_point(e.strike_structure)
		if not e.assault_segment.is_empty() and e.strike_segment == e.assault_segment:
			target = camp.fence_segments.get(e.strike_segment, {}).get("center", target)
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
		e.strike_structure = ""
		e.strike_segment = ""
		e.strike_player = 0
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
	if camp_closed() and camp_plate_distance(e.at) < e.radius:
		e.at = Camp.push_out_of_rect(e.at, e.radius, camp_plate())
	elif is_instance_valid(camp_model):
		e.at = camp_model.push_out(e.at, e.radius, e.floor_height)
	e.node.position = World.to_3d(e.at, e.floor_height)
	var reach := float(jump.reach)
	var damage := e.damage * float(jump.damage)
	hit_around(e, reach, damage, float(jump.push), false)
	var p: Dictionary = Rules.ENEMIES[e.kind]
	var struck := camp_target_structure(e.at)
	if struck != "" and camp_structure_distance(struck, e.at) < reach:
		strike_structure(e, struck, damage * float(p.building) * 0.4)
	elif camp.operational(CampState.FENCE) and camp.fence_segment_at(e.at) != "" \
			and camp_plate_distance(e.at) < reach:
		strike_structure(e, CampState.FENCE, damage * float(p.building) * 0.4)
	spark(e.at, 0.15, 0.5)
	if e.at.distance_squared_to(hero_at) < 196:
		play_sound("hit", -8.0)
		detection.hear(e.detection_id, e.at, hero_at)

## Hero and fighters within `reach` of a boss (in front of it only when `front_only`) take the blow.
func hit_around(e: Enemy, reach: float, damage: float, push: float, front_only: bool, same_floor := false) -> void:
	var ahead := Vector2(sin(e.node.rotation.y), cos(e.node.rotation.y))
	var hero_close := e.at.distance_squared_to(hero_at) <= pow(reach + PLAYER_RADIUS, 2)
	if hero_close and not camp_shelters(hero_at) and absf(hero_altitude() - e.floor_height) < 0.66 and (not front_only or ahead.dot(e.at.direction_to(hero_at)) > -0.1):
		hero_at = resolve_hero(hero_at + e.at.direction_to(hero_at) * push)
		enemy_hurt_hero(e, damage)
	for id in coop_remotes():
		var remote = coop_remotes()[id]
		if remote.dead or e.at.distance_squared_to(remote.at) > pow(reach + PLAYER_RADIUS, 2) or camp_shelters(remote.at) \
				or absf(remote.height - e.floor_height) >= 0.66:
			continue
		if front_only and ahead.dot(e.at.direction_to(remote.at)) <= -0.1:
			continue
		coop_world.send_hero_hit(id, damage, e.at.direction_to(remote.at) * push, e.at)
	if not targets_cached:
		cache_targets()
	for unit in hunt_fighters:
		if not squad.active(unit) or e.at.distance_squared_to(unit.at) > pow(reach + Squad.RADIUS, 2) or camp_shelters(unit.at):
			continue
		if (front_only and ahead.dot(e.at.direction_to(unit.at)) <= -0.1) \
				or (same_floor and absf(unit.floor_height - e.floor_height) >= 0.66):
			continue
		squad.hurt(self, unit, damage)
		spark(e.at.lerp(unit.at, 0.5), 1.0, 0.1)

## Who a hunter goes after: the nearest living one (hero or fighter) within its "hunts" range, the camp and
## structures only when nobody is near. Other enemies take the usual target.
## Ordinary enemies chase a nearby reachable hero before committing to a wall or building.
## This is separate from the attack priorities and floor checks of specials.
const ORDINARY_AGGRO_RANGE := 14.0

func ordinary_hero_target(e: Enemy) -> Vector2:
	if not targets_cached:
		cache_targets()
	var best := ORDINARY_AGGRO_RANGE * ORDINARY_AGGRO_RANGE
	var target := Vector2.INF
	var plate := camp_plate() if is_instance_valid(camp_model) else Rect2()
	var distance := e.at.distance_squared_to(hero_at)
	if hero_hp > 0.0 and distance <= best and absf(hero_altitude() - e.floor_height) < 0.66 \
			and ordinary_target_on_same_side(e.at, hero_at, plate):
		best = distance
		target = hero_at
	var remotes := coop_remotes()
	for id in remotes:
		var remote = remotes[id]
		distance = e.at.distance_squared_to(remote.at)
		if not remote.dead and distance < best and absf(remote.height - e.floor_height) < 0.66 \
				and ordinary_target_on_same_side(e.at, remote.at, plate):
			best = distance
			target = remote.at
	return target

# Preserve the breach/assault route until enemies actually get inside, instead of
# pulling them through a standing section toward a hero on the other side.
func ordinary_target_on_same_side(from: Vector2, target: Vector2, plate: Rect2) -> bool:
	var inside := plate.has_point(target)
	return (not inside or not camp_closed_now) and inside == plate.has_point(from)
func hunt_target(e: Enemy) -> Vector2:
	var ordinary := e.kind in Rules.COMMON_ZOMBIES or e.kind in ["zombie_crawler", "zombie_crawler_fast", "gromila"]
	if ordinary:
		var hero_target := ordinary_hero_target(e)
		if hero_target.is_finite():
			return hero_target
	if not e.assault_segment.is_empty():
		var seg: Dictionary = camp.fence_segments.get(e.assault_segment, {})
		var center: Vector2 = seg.get("center", Vector2.INF)
		if center.is_finite() and not camp_plate().grow(-0.8).has_point(e.at):
			var inward := center.direction_to(Rules.CAMP_AT)
			if float(seg.hp) > 0.0:
				var flanking := float(e.net_id % 3 - 1) * 0.24
				return center + inward * 0.30 + inward.orthogonal() * flanking
			# Cross the actual breach before switching to buildings or the hero inside.
			return center if e.at.distance_squared_to(center) > 1.3 and not camp_plate().has_point(e.at) else center + inward * 3.0
		e.assault_segment = ""
	var reach := e.hunts
	if reach <= 0.0:
		return enemy_target(e.at, ordinary)
	var target := enemy_target(e.at)
	var best := reach * reach
	if pinned_by == null and e.at.distance_squared_to(hero_at) < best:
		best = e.at.distance_squared_to(hero_at)
		target = hero_at
	for unit in hunt_fighters:
		if squad.active(unit) and e.at.distance_squared_to(unit.at) < best:
			best = e.at.distance_squared_to(unit.at)
			target = unit.at
	for remote in coop_remotes().values():
		if not remote.dead and e.at.distance_squared_to(remote.at) < best:
			best = e.at.distance_squared_to(remote.at)
			target = remote.at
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
	if camp_shelters(hero_at):
		return false
	return pinned_by == null and hero_hp > 0 and absf(hero_altitude() - e.floor_height) < 0.66 \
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
	set_camp_menu(false)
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

## Ends a pin (the hunter died, the time ran out, the hero broke free). A living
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
		if camp_closed() and camp_plate_distance(e.at) < e.radius:
			e.at = Camp.push_out_of_rect(e.at, e.radius, camp_plate())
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
		if e.strike_player != 0:
			var remote = coop_remotes().get(e.strike_player, null)
			if remote != null and not remote.dead and not camp_shelters(remote.at) and absf(remote.height - e.floor_height) < 0.66 \
					and e.at.distance_squared_to(remote.at) <= pow(e.radius + PLAYER_RADIUS + 0.22, 2):
				var push := e.at.direction_to(remote.at) * float(move.get("push", p.get("push", 0.16)))
				coop_world.send_hero_hit(e.strike_player, e.damage * damage_scale, push, e.at)
			return
		if not camp_shelters(hero_at) and absf(hero_altitude() - e.floor_height) < 0.66 and e.at.distance_squared_to(hero_at) <= pow(e.radius + PLAYER_RADIUS + 0.22, 2):
			hero_at = resolve_hero(hero_at + e.at.direction_to(hero_at) * float(move.get("push", p.get("push", 0.16))))
			enemy_hurt_hero(e, e.damage * damage_scale)
		return
	if e.strike_kind == "fighter":
		var unit = e.strike_fighter
		if (unit != null and squad.active(unit) and not camp_shelters(unit.at) and absf(unit.floor_height - e.floor_height) < 0.66
				and e.at.distance_squared_to(unit.at) <= pow(e.radius + Squad.RADIUS + 0.22, 2)):
			squad.hurt(self, unit, e.damage * damage_scale)
			spark(e.at.lerp(unit.at, 0.5), 1.0, 0.1)
		return
	var damage := e.damage * damage_scale * float(p.building)
	var id := e.strike_structure
	if e.strike_kind != "camp" or not camp.operational(id):
		return
	var aimed := id == CampState.FENCE and not e.assault_segment.is_empty() and e.strike_segment == e.assault_segment \
		and is_instance_valid(camp_model) and camp_model.fence_segment_distance(e.strike_segment, e.at) <= e.radius + 0.24
	if not aimed and camp_structure_distance(id, e.at) > e.radius + 0.22:
		return
	# Coordinated blows cost real segment HP, but do not buff general enemy damage or the first night.
	strike_structure(e, id, damage * (1.18 if aimed else 0.82))
	spark(e.at.lerp(target, 0.45), 0.68, 0.12)
	if e.at.distance_squared_to(hero_at) < 144:
		play_sound("hit", -18.0)
		detection.hear(e.detection_id, e.at, hero_at)

func damage_enemy(e: Enemy, amount: float, by_player := false, hit_source := Vector2.ZERO) -> void:
	if e.retreating:
		return
	if e.proxy:
		if coop_is_guest():
			coop_world.request_damage(e.net_id, amount, e.at)   # the host's copy takes the blow, its death comes back as an event
		return
	if e.hp <= 0:
		return
	if e.kind == ShellBoss.KIND:
		amount *= ShellBoss.damage_scale(ShellBoss.planar_facing(e.node.rotation.y), hit_source, e.shell_open > 0.0)
	var absorbed := minf(e.armor, amount)
	e.armor -= absorbed
	e.hp = maxf(0, e.hp - (amount - absorbed))
	if amount > 0:
		detection.damaged(e.detection_id, by_player)
		e.ai_timer = 0.0      # a fresh hit makes it re-decide at once, far or near (ADR-0028)
	var bullet_time_hit := by_player and amount > 0.0 and ability.id == "ranger" and ability.is_running()
	show_enemy_bar(e)
	if e.hp == 0:
		var index := enemies.find(e)
		if index >= 0:
			if by_player and amount > 0.0:
				record_defense_kill(e.at)
				kill_streak += 1
				kill_streak_left = KILL_STREAK_WINDOW
				var streak_pay := economy.streak_bonus(kill_streak)
				if streak_pay > 0:
					economy.earn(streak_pay, "streak")
					ui.notice("Серия %d убийств  +$%d" % [kill_streak, streak_pay])
			kill_enemy(index, e)
			if bullet_time_hit:
				ability.award(12.0)
			return
	if bullet_time_hit:
		ability.award(2.0)

func zombie_cue(e: Enemy, cue: String, gain := 0.0) -> void:
	if not sound_on or not active or paused or zombie_voices == null:
		return
	var elevation := e.node.position.y if is_instance_valid(e.node) else 0.0
	var height := 0.55 if e.kind.begins_with("zombie_crawler") else 1.25
	zombie_voices.event(e.kind, cue, e.at, hero_at, elevation + height, ability_duck_db, gain)

func kill_enemy(index: int, e: Enemy) -> void:
	zombie_cue(e, "death")
	if e.kind == ShellBoss.KIND:
		show_shell_state(e, false, false)
	if e.kind == SpitterCast.KIND:
		cancel_spitter_windup(e.net_id)
	detection.remove(e.detection_id)
	if coop_is_host():
		coop_world.broadcast_enemy_dead(e.net_id, e.kind)
	if e == pinned_by:
		release_pin(false)
	var p: Dictionary = Rules.ENEMIES[e.kind]
	if qa_trace != null and p.get("boss", false):
		qa_trace.record(&"boss_defeat", night, e.kind)
	kills += 1
	counters["kills"] = int(counters.get("kills", 0)) + 1
	check_quests()
	var reward := nights.context.reward if nights.context != null else 1.0
	score += roundi(int(p.score) * float(night_mods.score) * reward * (3.0 if e.golden else 1.0))
	spark(e.at, 0.9, 0.27)
	var chance := minf(1.0, float(p.loot) * float(night_mods.loot_chance) * (2.0 if e.golden else 1.0))
	# one roll pays the kind's coin value scaled by the wave, the night kind and the looter perk (golden x2)
	var coin_value := economy.loot_value(e.kind, night) * float(night_mods.loot_amount) * reward * (2.0 if e.golden else 1.0)
	coin_value *= 1.0 + perk_value("looter")
	# The loot goes straight to the hero (no coins to run after in the middle of a wave).
	var paid := 0
	for roll in int(p.get("loot_rolls", 1)) + (3 if e.golden else 0):
		if randf() <= chance:
			var amount := coin_value
			paid += maxi(1, floori(amount) + (1 if randf() < amount - floorf(amount) else 0))
			coins_paid += 1
	var bounty := economy.bounty(e.kind)
	if bounty > 0:
		economy.earn(bounty, "bounty")
		ui.notice("%s уничтожен  +$%d" % [p.get("title", "Особый враг"), bounty])
	if paid > 0:
		economy.earn(paid, "kill")
		if gold_sound <= 0.0:
			gold_sound = 0.12
			play_sound("gold", -13.0)
	enemies.remove_at(index)
	retire_enemy_body(e)

func retire_enemy_body(e: Enemy) -> void:
	if is_instance_valid(e.bar):
		e.bar.queue_free()
	e.bar = null
	if e.anim != null and e.anim.has_role("dead"):
		# The body plays its death clip and fades from the game logic at once: no hits, no collisions.
		var body := Corpse.new()
		body.node = e.node
		body.anim = e.anim
		body.kind = e.kind
		body.life = maxf(CORPSE_TIME, e.anim.library.get_animation(e.anim.roles["dead"]).length - e.anim.profile.death_start + 0.5)
		e.anim.die(["dead", "dying"].pick_random() if e.anim.has_role("dying") else "dead")
		corpses.append(body)
	else:
		release_enemy(e.kind, e.node)

## The camp's tick: upgrade timers (game time, unscaled by Bullet Time), the medical post, the shake of a blow and
## the tent menu closing as the hero walks away. The state ticks wherever the hero is.
func step_camp(delta: float) -> void:
	if not coop_is_guest():
		camp.step(delta / frame_time_scale * build_speed())   # a guest's timers ride in the host's camp snapshot
	step_medpost(delta)
	watch_tent()
	camp_shake = maxf(0, camp_shake - delta)
	if is_instance_valid(camp_model):
		camp_model.rotation.z = sin(camp_shake * 78.0) * camp_shake * 0.03

## The gamepad's Y and the touch button: break free, else at the tent its menu (or, in ruins, its restoration).
func contextual_action() -> void:
	if struggle():
		return
	interact_nearby()

## E: break free, else the tent: restore it when it lies in ruins, open its menu otherwise; at a shut gate:
## through it (before repairing a hurt gate segment: a tank working on the gate must not lock the hero in);
## at a hurt fence segment: repair it in place.
## Same floor and unobstructed reach, for a desktop tap, the touch context, and host validation alike.
func can_reach_wounded(unit: Squad.Fighter, at: Vector2, height: float) -> bool:
	if unit == null or unit.down <= 0.0 or not is_finite(unit.down) or not at.is_finite() \
			or not is_finite(height) or not is_instance_valid(unit.model) or not unit.model.visible:
		return false
	return can_reach_rescue_point(at, height, unit.at, unit.floor_height)

func can_reach_rescue_point(at: Vector2, height: float, target: Vector2, floor_y: float) -> bool:
	if not at.is_finite() or not target.is_finite() or not is_finite(height) or not is_finite(floor_y):
		return false
	if absf(height - floor_y) > 0.55 or at.distance_squared_to(target) > 1.85 * 1.85:
		return false
	return obstacle_hit(World.to_3d(at, height + 0.65), World.to_3d(target, floor_y + 0.65), null, 0.0) > 1.0

func rescue_player_nearby() -> int:
	if not active or not coop_active() or paused or world_paused or hero_hp <= 0.0 or camp_menu_open or pinned_by != null or not wall_ladder.is_empty():
		return 0
	var best := INF
	var target := 0
	for id in coop_remotes():
		var remote = coop_remotes()[id]
		if not remote.dead or remote.wound_token <= 0 or remote.age > 1.0:
			continue
		var d := hero_at.distance_squared_to(remote.at)
		if d < best and can_reach_rescue_point(hero_at, hero_altitude(), remote.at, remote.height):
			target = int(id)
			best = d
	return target

func try_rescue_nearby() -> bool:
	var target := rescue_player_nearby()
	if target > 0:
		var remote = coop_remotes()[target]
		if coop_is_guest():
			coop_world.request_action("revive_player", str(target), remote.wound_token)
			return true
		return coop_world.approve_player_rescue(coop_peer.me, target, remote.wound_token)
	return revive_guard(wounded_nearby())

func wounded_nearby() -> Squad.Fighter:
	if not active or paused or world_paused or hero_hp <= 0.0 or camp_menu_open or pinned_by != null or not wall_ladder.is_empty():
		return null
	var result: Squad.Fighter = null
	var best := INF
	var groups: Array = [coop_world.fighter_proxies.values()] if coop_is_guest() else [camp_guards.units, camp_guards.sentries]
	for group in groups:
		for unit: Squad.Fighter in group:
			if unit == null or unit.role != CampGuards.ROLE or unit.down <= 0.0:
				continue
			var d := hero_at.distance_squared_to(unit.at)
			if d < best and can_reach_wounded(unit, hero_at, hero_altitude()):
				result = unit
				best = d
	return result

func revive_guard(unit: Squad.Fighter) -> bool:
	if unit == null:
		return false
	if coop_is_guest():
		if unit.net_id <= 0:
			return false
		coop_world.request_action("revive_guard", str(unit.net_id))
		return true
	if camp_guards.rescue(self, unit):
		ui.notice("Союзник поднялся · 50% здоровья")
		return true
	return false

func revive_guard_for_guest(player: int, unit_id: int) -> bool:
	if not active or world_paused or not coop_is_host():
		return false
	var remote = coop_remotes().get(player, null)
	if remote == null or remote.dead or not remote.grounded or remote.state_at < 0 or remote.age > 1.0:
		return false
	for group in [camp_guards.units, camp_guards.sentries]:
		for unit: Squad.Fighter in group:
			if unit != null and unit.net_id == unit_id and can_reach_wounded(unit, remote.target, remote.height):
				return camp_guards.rescue(self, unit)
	return false

func interact_nearby() -> void:
	if not wall_ladder.is_empty():
		return
	if struggle():
		return
	if not active or paused:
		return
	if not own_field_task().is_empty() or try_rescue_nearby():
		return
	if sos_in_reach() and not field_task_has_time("sos"):
		ui.notice("Не успеть")
		return
	if try_rescue_signal():
		return
	if hero_hp <= 0.0:
		return
	if not hero_tower.is_empty():
		if not use_tower():
			ui.notice("Чтобы спуститься, подойди к лестнице")
		return
	if not camp_menu_open and supply_in_reach() and not field_task_has_time("supply"):
		ui.notice("Не успеть")
		return
	if not camp_menu_open and claim_supply_nearby():
		return
	var raised: Dictionary = tower_at_hero()
	if (raised.has("watch_slot") or raised.has("catwalk")) and use_tower():
		return
	if near_tent() and camp.of(CampState.HQ).destroyed() and not camp_menu_open:
		repair_structure(CampState.HQ)
		return
	if camp_menu_open or menu_spot() != "":
		toggle_camp_menu()
	elif use_gate():
		pass
	elif use_fence_repair():
		pass
	elif not use_tower():
		var supply_hint := ui.supply_approach_text()
		ui.notice(supply_hint if not supply_hint.is_empty() else "Подойди к точке взаимодействия у постройки")

func sos_state() -> Dictionary:
	if coop_is_guest():
		return remote_sos
	var unit := squad.sos_unit()
	return {} if unit == null else {"at": unit.at, "left": unit.sos_left, "id": unit.net_id, "number": squad.sos_sent}

func sos_in_reach() -> bool:
	if not active or paused or world_paused or hero_hp <= 0.0 or pinned_by != null or camp_menu_open or not wall_ladder.is_empty():
		return false
	if coop_is_guest():
		return not remote_sos.is_empty() and can_reach_rescue_point(hero_at, hero_altitude(), remote_sos.at, 0.0)
	return squad.can_rescue_sos(self, squad.sos_unit(), hero_at, hero_altitude())

func try_rescue_signal() -> bool:
	if not sos_in_reach() or not field_task_has_time("sos"):
		return false
	if coop_is_guest():
		coop_world.request_action("rescue_sos", str(remote_sos.id))
		return true
	return begin_field_task("sos", int(sos_state().id))

func supply_in_reach() -> bool:
	return hero_altitude() < 1.25 and supply_drop.ready_at(hero_at)

func claim_supply_nearby() -> bool:
	if not supply_in_reach() or not field_task_has_time("supply"):
		return false
	if coop_is_guest():
		coop_world.request_action("supply_drop", str(supply_drop.serial))
		return true
	return begin_field_task("supply", supply_drop.serial)

func field_task_has_time(kind: String, remaining := -1.0) -> bool:
	var required := remaining if remaining >= 0.0 else float(FIELD_TASK_SECONDS.get(kind, INF))
	var left := 0.0
	if kind == "sos":
		left = float(sos_state().get("left", 0.0))
	elif kind == "supply":
		# Use normal speed: slow motion can end before the action completes.
		left = supply_drop.loot_left() / maxf(1.0, frame_time_scale)
	# Expiry wins when the deadlines are equal.
	return left > required + 0.001

# Keep the countdown on the authority. A request never carries a time or position.
func field_actor_point(who: int) -> Vector3:
	if who == 0:
		if not paused and not ui.portrait and not camp_menu_open and hero_hp > 0.0 and pinned_by == null and wall_ladder.is_empty() and hero_height <= 0.08:
			return World.to_3d(hero_at, hero_altitude())
		return Vector3.INF
	var remote = coop_remotes().get(who)
	if remote == null or remote.dead or not remote.grounded or remote.age > 1.0 or remote.state_at < 0:
		return Vector3.INF
	return World.to_3d(remote.target, remote.height)

func field_target_valid(kind: String, target: int, point: Vector3) -> bool:
	if not point.is_finite():
		return false
	if kind == "sos":
		var survivor := squad.sos_unit()
		return survivor != null and survivor.net_id == target and squad.can_rescue_sos(self, survivor, planar(point), point.y)
	return kind == "supply" and target == supply_drop.serial and point.y < 1.25 and supply_drop.ready_at(planar(point))

func begin_field_task(kind: String, target: int, who := 0) -> bool:
	if not active or world_paused or coop_is_guest() or not FIELD_TASK_SECONDS.has(kind):
		return false
	if field_tasks.has(kind):
		return int(field_tasks[kind].who) == who and int(field_tasks[kind].target) == target
	for task in field_tasks.values():
		if int(task.who) == who:
			return false
	if not field_task_has_time(kind) or not field_target_valid(kind, target, field_actor_point(who)):
		return false
	field_tasks[kind] = {"who": who, "target": target, "left": FIELD_TASK_SECONDS[kind]}
	return true

func own_field_task() -> Dictionary:
	if coop_is_guest():
		var own_id: int = coop_players.client.me
		for kind in remote_field_tasks:
			var task: Dictionary = remote_field_tasks[kind]
			if int(task.who) == own_id:
				return {"kind": kind, "left": task.left}
	else:
		for kind in field_tasks:
			var task: Dictionary = field_tasks[kind]
			if int(task.who) == 0:
				return {"kind": kind, "left": task.left}
	return {}

func step_field_tasks(delta: float) -> void:
	if not active or world_paused or coop_is_guest() or field_tasks.is_empty():
		return
	for kind in field_tasks.keys():
		var task: Dictionary = field_tasks[kind]
		var who := int(task.who)
		var point := field_actor_point(who)
		if not field_target_valid(kind, int(task.target), point):
			field_tasks.erase(kind)
			continue
		if not field_task_has_time(kind, float(task.left)):
			field_tasks.erase(kind)
			continue
		task.left = maxf(0.0, float(task.left) - delta)
		if task.left > 0.001:
			continue
		field_tasks.erase(kind)
		if kind == "supply":
			collect_supply_drop(planar(point), who)
		elif squad.rescue_sos(self, squad.sos_unit(), planar(point), point.y, who) and who != 0 and coop_is_host():
			coop_world.client.send_direct(who, CoopClient.EVENT, var_to_bytes({"e": "sos_rescued"}))

func collect_supply_drop(point: Vector2, player_id := 0) -> bool:
	if not active or world_paused or coop_is_guest():
		return false
	var coins := supply_drop.claim(self, point)
	if coins <= 0:
		return false
	economy.earn(coins, "supplies")
	var wid := weapon
	if player_id != 0:
		var remote = coop_remotes().get(player_id)
		wid = str(remote.weapon) if remote != null else "pistol"
	var ammo_bonus := wid != "pistol" and Rules.WEAPONS.has(wid) and supply_drop.rng.randf() < 0.6
	if player_id != 0 and coop_is_host():
		coop_world.send_supply_bonus(player_id, supply_drop.serial, coins, wid if ammo_bonus else "")
	else:
		apply_supply_bonus(supply_drop.serial, coins, wid if ammo_bonus else "")
	return true

func apply_supply_bonus(id: int, coins: int, ammo_weapon: String) -> void:
	if not active or id <= last_supply_bonus or coins < 45 or coins > 75:
		return
	last_supply_bonus = id
	var bonus := ""
	if ammo_weapon != "pistol" and weapons.has(ammo_weapon) and Rules.WEAPONS.has(ammo_weapon):
		var before := reserve(ammo_weapon)
		reserves[ammo_weapon] = mini(reserve_cap(ammo_weapon), before + magazine(ammo_weapon) * 2)
		if reserve(ammo_weapon) > before:
			bonus = " · патроны +%d" % (reserve(ammo_weapon) - before)
	if bonus.is_empty() and medkits < economy.config.medkit_max:
		medkits += 1
		bonus = " · аптечка +1"
	ui.notice("Припасы: +$%d%s" % [coins, bonus])
	ui.refresh()

## The engineer's "repair" stat (ADR-0009): upgrades run this many times faster while he is in the run.
func build_speed() -> float:
	return float(ability.stats.repair) if engineer_in_run() else 1.0

func repair_cost(price: float) -> int:
	var discount: float = ability.stats.discount if engineer_in_run() else 0.0
	return maxi(1, ceili(price * (1.0 - discount) * (1.0 - workshop_discount())))

## The camp level's workshop: its `repair_discount` while the supply point (the workshop's structure) stands.
func workshop_discount() -> float:
	return float(camp.camp_effect("repair_discount", 0.0)) if camp.operational("supply") else 0.0

func credit_repair(restored: float, enemy_damage: float) -> float:
	var eligible := minf(restored, enemy_damage)
	if tutorial == null and engineer_in_run():
		ability.award(eligible / 10.0)
	return eligible

## The nearest enemy within `radius` that a shot from `at` can reach. A sight line costs far more than a
## distance, so the ones in range are sorted nearest first (by distance, then list order) and tested in that
## order until one is clear: the same pick as testing all of them, with a horde in range a few tests, not 90.
func nearest_target(at: Vector2, radius: float, _source: Object, clearance: float) -> Enemy:
	var near := in_range(at, radius)
	for item in near:
		var e := enemies[int(item.y)]
		if obstacle_hit(World.to_3d(at, muzzle_height()), World.to_3d(e.at, aim_height(e)), null, clearance) > 1.0:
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

## A fighter's or guard's shot (origin_height: its muzzle) or, without one, a shot from the hero's chest.
func make_projectile(at: Vector2, heading: Vector2, speed: float, life: float, damage: float, _source: Object, elevation := 0.0, origin_height := -1.0, npc_muzzle_advance := 0.38) -> void:
	var ray := World.to_3d(heading, elevation).normalized()
	var height := origin_height if origin_height >= 0 else muzzle_height()
	var center := World.to_3d(at, height)
	var muzzle := center + ray * (npc_muzzle_advance if origin_height >= 0 else 0.64)
	fire_bullet(center, muzzle, ray, speed, life, damage, null, tracer if origin_height < 0 else guard_tracer)

## Bullets fly BULLET_SPEED times faster than the balance numbers in Rules (life is cut to match, so the reach
## is the same): a shot reads as a shot, a bright streak from the muzzle to where it lands in a few frames.
const BULLET_SPEED := 3.0

## One bullet from `muzzle` along `ray`. `from` is where the shooter stands (the chest): a muzzle poking through
## a wall must not shoot through it.
func fire_bullet(from: Vector3, muzzle: Vector3, ray: Vector3, speed: float, life: float, damage: float, _source: Object, look: Mesh, pierce := 0, by_player := false) -> void:
	var obstruction := obstacle_hit(from, muzzle, null, 0.045, false, true)
	if obstruction <= 1.0:
		var hit := from.lerp(muzzle, obstruction)
		spark(planar(hit), hit.y, 0.085)
		return
	var p := Projectile.new()
	p.at = muzzle
	p.velocity = ray * speed * BULLET_SPEED
	p.life = life / BULLET_SPEED
	p.damage = damage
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

## The same for enemy bodies (see enemy_pool): a hidden body of `kind`, shown again, or null.
func create_enemy_body(kind: String, parent: Node3D, speed: float, step: float) -> Node3D:
	var spec: Dictionary = Rules.ENEMIES[kind]
	var size := float(spec.get("scale", 1.0))
	var body := world.instance_model(spec.model)
	body.scale = Vector3.ONE * size
	parent.add_child(body)
	var clips: Array = ENEMY_ANIMATIONS[spec.get("animation", "zombie")]
	CrowdAnimator.attach(body, library_at(clips[0]), AnimationProfile.named(clips[1]), speed * ENEMY_MOVE_SCALE, step / TAU)
	for mesh in body.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var radius := float(spec.radius) / 40.0
	var shadow := radius * 2.65 / size
	world.add_shadow(body, Vector2(shadow, shadow * 0.76))
	return body

# These live outside field so clear_run() does not discard the loading reserve.
func prepare_enemy_reserve(kind: String) -> void:
	var slots: Array = enemy_reserve.get_or_add(kind, [])
	if slots.size() >= enemy_reserve_limit(kind):
		return
	var body := create_enemy_body(kind, self, float(Rules.ENEMIES[kind].speed) / 40.0, 0.0)
	body.hide()
	body.process_mode = Node.PROCESS_MODE_DISABLED
	slots.append(body)

func take_enemy_body(kind: String, at: Vector2, height: float, yaw: float, speed: float, step: float) -> Node3D:
	var body := pooled_enemy(kind)
	var fresh := false
	if body == null:
		var slots: Array = enemy_reserve.get(kind, [])
		if not slots.is_empty():
			body = slots.pop_back()
			body.reparent(field, false)
			body.process_mode = Node.PROCESS_MODE_INHERIT
		else:
			body = create_enemy_body(kind, field, speed, step)
			fresh = true
	var animator := body.get_node_or_null(^"CrowdAnimator") as CrowdAnimator
	if animator != null and not fresh:
		animator.reuse(speed * ENEMY_MOVE_SCALE, step / TAU)
	body.position = World.to_3d(at, height)
	body.rotation = Vector3(0.0, yaw, 0.0)
	body.show()
	return body

static func enemy_reserve_limit(kind: String) -> int:
	return 3 if kind in Rules.COMMON_ZOMBIES else 1

## Keep finished, hidden bodies only. Live enemies and corpses still belong to the run being cleared.
func keep_finished_enemy_bodies() -> void:
	for kind in enemy_pool:
		var slots: Array = enemy_reserve.get_or_add(kind, [])
		var limit := enemy_reserve_limit(kind)
		for candidate in enemy_pool[kind]:
			if slots.size() >= limit:
				break
			var body := candidate as Node3D
			if not is_instance_valid(body) or body.is_queued_for_deletion() or body.visible or body.get_parent() != field:
				continue
			body.reparent(self, false)
			body.process_mode = Node.PROCESS_MODE_DISABLED
			slots.append(body)

func pooled_enemy(kind: String) -> Node3D:
	var pool: Array = enemy_pool.get(kind, [])
	while not pool.is_empty():
		var node: Node3D = pool.pop_back()
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.show()
			return node
	return null

func release_enemy(kind: String, node: Node3D) -> void:
	if not is_instance_valid(node) or node.is_queued_for_deletion():
		return
	var pool: Array = enemy_pool.get_or_add(kind, [])
	if pool.size() >= ENEMY_POOL_CAP or node.get_parent() != field:
		node.queue_free()
		return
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
		var flight_step := minf(delta, p.life)
		p.life -= delta
		var end := p.at + p.velocity * flight_step
		var best := obstacle_hit(p.at, end, null, 0.045, false, true)
		var target := -1
		for index in enemies.size():
			var e := enemies[index]
			if e == p.last_hit or e.retreating:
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
				damage_enemy(victim, p.damage, p.by_player, -planar(p.velocity))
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

func solid_hit(a: Vector2, b: Vector2, _ignore: Object, pad: float) -> float:
	return obstacle_hit(World.to_3d(a, muzzle_height()), World.to_3d(b, 1.02), null, pad)

## `_ignore` is kept for the callers' signature (it named the turret that fired); nothing is skipped now.
func obstacle_hit(a: Vector3, b: Vector3, _ignore: Object, pad: float, for_walking := false, shots := false) -> float:
	var best := a.y / (a.y - b.y) if a.y > 0 and b.y < 0 else NO_HIT
	if camp_level() != null:
		best = minf(best, camp_level().segment_hit(a, b, pad, NO_HIT, shots))
	if best == 0:
		return best
	# what the segment's bounds do not reach cannot be hit: skipped with a few comparisons (with a hair of
	# slack), the rest get the exact test
	var low := Vector2(minf(a.x, b.x), minf(a.z, b.z)) - Vector2.ONE * 0.002
	var high := Vector2(maxf(a.x, b.x), maxf(a.z, b.z)) + Vector2.ONE * 0.002
	var low_y := minf(a.y, b.y)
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

func resolve_hero(at: Vector2) -> Vector2:
	return resolve_ground_actor(at, PLAYER_RADIUS, hero_altitude())

func resolve_ground_actor(at: Vector2, radius: float, feet: float) -> Vector2:
	return clip_ground_actor(at, radius, feet, feet, world.terrain_near(at, at, 2.50), false)

## A ground move and its support share one terrain-cell lookup. Enemy attacks resolve the camp separately.
func terrain_movement(at: Vector2, radius: float, feet: float, reachable: float, enemy: bool) -> Vector3:
	var items := world.terrain_near(at, at, TERRAIN_PROBE_RADIUS)
	var safe := clip_ground_actor(at, radius, feet, reachable, items, enemy)
	return World.to_3d(safe, World.walk_height(safe, reachable, items))

func clip_ground_actor(at: Vector2, radius: float, feet: float, reachable: float, items: Array, enemy: bool) -> Vector2:
	if not enemy:
		if camp_level() != null:
			at = camp_level().push_out(at, radius, feet)
	for item in items:
		if item is World.TerrainBox:
			if item.blocks_actor(at, feet, maxf(0.0, reachable - feet)):
				at = item.push_out(at, radius)
		elif feet < float(item.height) and (not enemy or float(item.height) > 0.3):
			at = push_circle(at, item.pos, float(item.radius) + radius)
	return bound(at, radius)

static func push_circle(at: Vector2, center: Vector2, radius: float) -> Vector2:
	var offset := at - center
	var distance := offset.length_squared()
	if distance >= radius * radius:
		return at
	return center + (offset / sqrt(distance) if distance > 0.000001 else Vector2.DOWN) * (radius + 0.001)

static func bound(at: Vector2, radius: float) -> Vector2:
	return Rules.clamp_world(at, 0.60 + radius)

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
