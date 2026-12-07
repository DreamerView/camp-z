## Which clips of a shared AnimationLibrary play which role, and how they are blended.
##
## Reusable: a profile knows nothing about the game. Make a new one (or a .tres) for another project or rig.
## Clip names are matched ignoring case and separators ("Zombie_Walk" == "zombie walk"): first an exact
## name, then the first clip that contains the word.
##
## Built-in profiles: AnimationProfile.named("shooter") for the pistol (Pistol/Handgun Locomotion Pack),
## named("rifle") for two-handed long guns (Pro Rifle Pack), named("zombie") for the Scary Zombie Pack.
## Each built-in profile is one shared instance.
class_name AnimationProfile
extends Resource

## Looping ground states, from slowest to fastest. Every profile needs "idle".
const LOCOMOTION := ["idle", "walk", "run"]
## Directional gaits (CharacterAnimator): role = tier + direction suffix, e.g. "run_fl" = run forward-left.
## Forward has no suffix ("walk", "run", "sprint"). A profile defines only the clips its pack has; missing
## directions fall back to the nearest one that exists.
const GAIT_TIERS := ["walk", "run", "sprint"]
const GAIT_DIRECTIONS := {"": 0.0, "_fr": 45.0, "_right": 90.0, "_br": 135.0, "_back": 180.0, "_bl": -135.0, "_left": -90.0, "_fl": -45.0}

## role -> candidate clip names, most specific first.
@export var clips: Dictionary = {}
## One-shot roles played over the upper body only (legs keep their locomotion). CharacterAnimator only.
@export var upper_actions: PackedStringArray = []
## One-shot roles that take over the whole body.
@export var full_actions: PackedStringArray = []
## Roles whose clips loop (locomotion is always looped).
@export var looping: PackedStringArray = []
## Moving roles for crowds with individual gaits, slowest first. Other actors use the default walk/run.
@export var crowd_gaits: PackedStringArray = []
## Ground speed (m/s) of a clip when its file carries no root motion to measure ("in place" downloads).
@export var default_speed := {"idle": 0.0, "walk": 1.45, "run": 3.9}
## Time-scale limits for matching the stride to the actual movement speed.
@export var min_time_scale := 0.6
@export var max_time_scale := 1.85
## A profile can hold a ground pose at rest when the pack has no matching idle.
@export var idle_playback_rate := 1.0
## Where to start the death clip if its opening pose is higher than the character's locomotion pose.
@export var death_start := 0.0
## Seconds of cross-fade between ground, air and death, and for one-shot fade in/out.
@export var state_blend := 0.18
@export var action_fade := 0.1
## Seconds to blend the aim pose in or out.
@export var aim_blend := 0.12
## Bones (SkeletonProfileHumanoid names) affected by upper-body actions and the aim pose.
@export var upper_body: PackedStringArray = [
	"Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"LeftIndexProximal", "LeftIndexIntermediate", "LeftIndexDistal",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
	"RightIndexProximal", "RightIndexIntermediate", "RightIndexDistal",
]
## Library builder drops finger tracks (Thumb/Index/Middle/Ring/Little): fingers stay at rest, and crowds
## evaluate ~30 fewer tracks per character every frame.
@export var drop_finger_tracks := false
## Bone whose horizontal motion is root motion (stripped by the library builder, measured as clip speed).
@export var root_bone := "Hips"

static var built_in: Dictionary = {}

## Shared built-in profile by name ("shooter", "zombie"); null for an unknown name.
static func named(id: String) -> AnimationProfile:
	if built_in.has(id):
		return built_in[id]
	var profile: AnimationProfile
	match id:
		"shooter":
			profile = make_shooter()
		"rifle":
			profile = make_rifle()
		"assault":
			profile = make_assault()
		"zombie":
			profile = make_zombie()
		"crawler":
			profile = make_crawler("zombie crawl", 0.4)
		"crawler_fast":
			profile = make_crawler("running crawl", 2.0)
		"tank":
			profile = make_tank()
		"dog":
			profile = make_dog()
		"hunter":
			profile = make_hunter()
		_:
			return null
	built_in[id] = profile
	return profile

static func mixamo_shooter() -> AnimationProfile:
	return named("shooter")

static func mixamo_zombie() -> AnimationProfile:
	return named("zombie")

## Armed third-person hero on Mixamo clips (Pistol/Handgun Locomotion Pack and similar). With backward and
## strafe clips the character backpedals and side-steps while aiming.
static func make_shooter() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["pistol idle", "rifle idle", "idle"],
		"walk": ["pistol walk", "rifle walk", "walking", "walk"],
		"run": ["pistol run", "rifle run", "running", "run"],
		"walk_back": ["pistol walk backward"],
		"run_back": ["pistol run backward"],
		"walk_left": ["pistol strafe"],
		"walk_right": ["pistol strafe 2"],
		"aim": ["pistol aim", "rifle aim", "aiming", "aim"],
		"fire": ["pistol shoot", "shooting", "shoot", "firing", "fire"],
		"reload": ["reloading", "reload"],
		"hit": ["hit reaction", "taking hit", "hit"],
		"interact": ["picking up", "pick up", "interact", "button pushing"],
		"strike": ["punch", "melee", "strike", "attack"],
		"air": ["pistol jump 2", "pistol jump", "falling idle", "falling", "jump"],
		"kneel": ["pistol kneeling idle", "kneeling idle"],
		"dead": ["dying", "death", "dead"],
	}
	profile.upper_actions = ["fire", "reload", "hit", "interact"]
	profile.full_actions = ["strike"]
	profile.looping = ["aim", "kneel"]
	# The pistol pack is "in place": these are Mixamo's walking speeds for its clips.
	profile.default_speed = {"idle": 0.0, "walk": 1.4, "run": 3.9, "walk_back": 1.2, "run_back": 3.3,
		"walk_left": 2.6, "walk_right": 2.6}
	return profile

## Two-handed long gun (shotgun, rifle) on the Mixamo Pro Rifle Pack: walk / run / sprint in eight
## directions, aiming stance, jump loop, deaths, crouch.
static func make_rifle() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["idle"],
		"aim": ["idle aiming"],
		"air": ["jump loop"],
		"kneel": ["idle crouching"],
		"dead": ["death from the front", "death from front headshot", "death from the back"],
		"fire": ["rifle fire", "shoot", "firing"],
		"reload": ["rifle reload", "reload"],
		"hit": ["rifle hit", "hit reaction"],
	}
	var names := {"": "forward", "_fr": "forward right", "_right": "right", "_br": "backward right",
		"_back": "backward", "_bl": "backward left", "_left": "left", "_fl": "forward left"}
	for tier in GAIT_TIERS:
		for suffix in names:
			profile.clips[tier + suffix] = ["%s %s" % [tier, names[suffix]]]
	profile.upper_actions = ["fire", "reload", "hit"]
	profile.looping = ["aim", "kneel"]
	profile.default_speed = {"idle": 0.0, "walk": 1.5, "run": 3.6, "sprint": 5.6}
	return profile

## Assault rifles (M4, AK-47, M14) on the Mixamo Shooter Pack: aiming idle, walk forward / back, strafes,
## rifle run, run back, firing, jumps and a death. The pack has a single idle, the aiming one: it is the stance.
static func make_assault() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["rifle aiming idle"],
		"aim": ["rifle aiming idle"],
		"walk": ["walking"],
		"run": ["rifle run"],
		"walk_back": ["walking backwards"],
		"run_back": ["run backwards"],
		# Measured root motion (build/probe-strafe.gd): "strafe" steps to the character's right, "strafe (2)" left.
		"walk_left": ["strafe 2"],
		"walk_right": ["strafe"],
		"fire": ["firing rifle"],
		"air": ["jump forward"],
		"dead": ["walking to dying"],
	}
	profile.upper_actions = ["fire"]
	profile.looping = ["aim"]
	profile.default_speed = {"idle": 0.0, "walk": 1.4, "run": 3.9, "walk_back": 1.2, "run_back": 3.3,
		"walk_left": 1.6, "walk_right": 1.6}
	return profile

## Four-legged dog on the Labrador asset's clips (its own 47-bone rig, not the humanoid skeleton): idle,
## trot and gallop as the ground states, bites and the lunge as attacks, bark, two deaths. Speeds are the
## clips' in-place ground speeds at the zombie dog's size (tools/import_quadruped.py prints them).
static func make_dog() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["Idle"],
		"walk_slow": ["Walk"],
		"walk": ["Trot"],
		"run": ["Gallop"],
		"strike": ["Bite"],
		"bite": ["Bite_Up"],
		"lunge": ["Attack"],
		"scream": ["Bark"],
		"sniff": ["Sniff"],
		"air": ["Jump_Running"],
		"dead": ["Death_Fast"],
		"dying": ["Death_Slow"],
	}
	profile.full_actions = ["strike", "bite", "lunge", "scream"]
	profile.looping = ["sniff"]
	profile.crowd_gaits = ["walk_slow", "walk", "run"]
	profile.default_speed = {"idle": 0.0, "walk_slow": 0.52, "walk": 1.85, "run": 2.2}
	profile.min_time_scale = 0.5
	profile.max_time_scale = 2.25
	profile.state_blend = 0.2
	profile.root_bone = "root"
	return profile

## Scary Zombie Pack (Mixamo): zombie idle/walk/run, attack and bites, scream, death, crawls.
static func make_zombie() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["zombie idle"],
		"walk": ["zombie walk"],
		"walk_hunched": ["mutant walking"],
		"run_hunched": ["mutant run"],
		"run": ["zombie run"],
		"strike": ["zombie attack", "zombie biting", "zombie neck bite"],
		"bite": ["zombie neck bite", "zombie biting"],
		"scream": ["zombie scream"],
		"dead": ["zombie death", "zombie dying"],
		"dying": ["zombie dying", "zombie death"],
		"crawl": ["zombie crawl"],
		"crawl_run": ["running crawl"],
	}
	profile.full_actions = ["strike", "bite", "scream"]
	profile.looping = ["crawl", "crawl_run"]
	profile.crowd_gaits = ["walk", "walk_hunched", "run_hunched", "run"]
	profile.default_speed = {"idle": 0.0, "walk": 0.9, "walk_hunched": 1.27, "run_hunched": 2.27, "run": 3.2}
	profile.min_time_scale = 0.5
	profile.max_time_scale = 2.2
	profile.state_blend = 0.25
	profile.drop_finger_tracks = true
	return profile

## The Scary Zombie Pack has two low approaches and a bite that stays on the ground.
static func make_crawler(crawl: String, speed: float) -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": [crawl],
		"walk": [crawl],
		"strike": ["zombie biting 2"],
		"dead": ["zombie dying"],
	}
	profile.full_actions = ["strike"]
	profile.default_speed = {"idle": 0.0, "walk": speed}
	profile.min_time_scale = 0.5
	profile.max_time_scale = 2.2
	profile.idle_playback_rate = 0.0
	profile.death_start = 2.1
	profile.drop_finger_tracks = true
	return profile

## Creature Pack (Mixamo "mutant" clips) for the tank boss: heavy walk/run, punch and swipe, jump attack,
## roar on arrival, death. Turn-in-place clips are not used: the game turns the body while it walks.
static func make_tank() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["mutant breathing idle", "mutant idle"],
		"walk": ["mutant walking"],
		"run": ["mutant run"],
		"strike": ["mutant punch", "mutant swiping"],
		"swipe": ["mutant swiping"],
		"jump_attack": ["mutant jump attack", "jump attack"],
		"scream": ["mutant roaring"],
		"flex": ["mutant flexing muscles"],
		"dead": ["mutant dying"],
	}
	profile.full_actions = ["strike", "swipe", "jump_attack", "scream", "flex"]
	profile.crowd_gaits = ["walk", "run"]
	profile.default_speed = {"idle": 0.0, "walk": 1.1, "run": 3.4}
	profile.min_time_scale = 0.42
	profile.max_time_scale = 1.8
	profile.state_blend = 0.3
	profile.drop_finger_tracks = true
	return profile

## The hunter: a fast leaping infected built from two packs already in the game, both on the humanoid
## skeleton (tools/merge_animation_libraries.gd): Creature Pack for the hunched run, the leap and the death,
## Scary Zombie Pack for the low running crawl it stalks in, its screech and the bites on a pinned victim.
static func make_hunter() -> AnimationProfile:
	var profile := AnimationProfile.new()
	profile.clips = {
		"idle": ["mutant idle", "mutant breathing idle"],
		"walk": ["mutant walking"],
		"run": ["mutant run"],
		"run_reaching": ["zombie run"],
		"crawl": ["running crawl"],
		"scream": ["zombie scream"],
		"jump_attack": ["mutant jump attack", "jump attack"],
		"pin": ["zombie neck bite"],
		"maul": ["zombie biting"],
		"strike": ["zombie attack"],
		"dead": ["mutant dying"],
	}
	profile.full_actions = ["scream", "jump_attack", "pin", "maul", "strike"]
	profile.looping = ["crawl"]
	profile.crowd_gaits = ["walk", "run", "run_reaching"]
	profile.default_speed = {"idle": 0.0, "walk": 1.1, "run": 3.4, "run_reaching": 2.8, "crawl": 2.2}
	profile.min_time_scale = 0.5
	profile.max_time_scale = 1.9
	profile.state_blend = 0.2
	profile.drop_finger_tracks = true
	return profile

## Names of the clips the library has for every role this profile defines (missing roles are left out).
func resolve(library: AnimationLibrary) -> Dictionary:
	var names := library.get_animation_list()
	var found := {}
	for role in clips:
		var pick := pick_clip(names, clips[role])
		if pick != &"":
			found[role] = pick
	return found

func loops(role: String) -> bool:
	return role in LOCOMOTION or role in crowd_gaits or role in looping or is_gait(role)

static func is_gait(role: String) -> bool:
	for tier in GAIT_TIERS:
		if role.begins_with(tier):
			return GAIT_DIRECTIONS.has(role.substr(tier.length()))
	return false

static func pick_clip(names: Array[StringName], candidates: Array) -> StringName:
	for wanted in candidates:
		for clip in names:
			if plain(clip) == plain(wanted):
				return clip
	for wanted in candidates:
		for clip in names:
			if plain(clip).contains(plain(wanted)):
				return clip
	return &""

## "Pistol_Walk", "pistol-walk" and "pistol walk" all compare as "pistol walk".
static func plain(name: Variant) -> String:
	return String(name).to_lower().replace("_", " ").replace("-", " ").strip_edges()
