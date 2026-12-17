extends RefCounted

const GRID := 1.4
## The town (its streets, houses, stations, vehicles, settlement guards) is on the map (ADR-0017) or not
## (ADR-0019: a compact forest arena round the camp, like 1.18.2). Off: nothing of the town is placed, loaded or
## packed for the web; its code, layouts and models stay in the project, so turning it on brings it back.
const TOWN_ENABLED := false
## The camp's centre: in the forest, about 300 m from the town's middle and 230 m past its last street.
const CAMP_AT := Vector2(30.0, 320.0)
## Half-size of the siege border round the camp the night's waves come from (centred on CAMP_AT).
const WAVE_BOUNDS := Vector2(49.0, 35.0)
## The town's own ground (its streets, houses, stations, survivors), unchanged.
const TOWN := Rect2(-120.0, -80.0, 240.0, 160.0)
## Without the town: the walkable arena round the camp, the siege border and a strip of forest past it.
const ARENA_HALF := Vector2(66.0, 52.0)
const ARENA := Rect2(CAMP_AT - ARENA_HALF, ARENA_HALF * 2.0)
## The walkable world (x, z). With the town: its 240 x 160 m ground and, south of it, the forest with the camp's
## clearing far from town (ADR-0017); without it, the arena round the camp (ADR-0019). Everything that clamps,
## maps or grids the world uses it.
const WORLD := Rect2(-120.0, -80.0, 240.0, 480.0) if TOWN_ENABLED else ARENA
## The radar's window round the hero: town-sized with the town, the whole arena without it.
const MAP_WINDOW := TOWN.size if TOWN_ENABLED else ARENA.size
## Long enough to run to town, hire and come back before dark (about 45 s each way at a run). Without the town the
## day stays as long: the camp's upgrade timers and the economy are balanced on it; "Начать ночь" ends it early.
const DAY_TIME := 120.0
## On the field at once (what the browser has to draw and animate) and in one night's wave in all. A wave larger
## than the field waits at the edge: spawning pauses while MAX_ENEMIES are alive.
const MAX_ENEMIES := 170
const MAX_WAVE := 260
const MAX_PROJECTILES := 240
const MAX_LOOT := 180

# The camp's five structures (levels, prices, upgrade times, health, benefits) and its guards live in
# assets/camp/camp.tres (CampConfig); money rewards and shop prices in assets/economy.tres (EconomyConfig).

# The hero's followers: at most SQUAD_MAX. Each role has its own model (follower_N.glb) and a
# rifle of its own ("weapon": the model, the sound and the clip pack of Rules.WEAPONS); the role's numbers
# below are its tactics and damage, not the rifle's.
# hp / armor: like the hero, armour soaks damage first. A downed fighter rejoins after RESPAWN seconds.
const SQUAD_MAX := 3
const RECRUIT_COST := 30
const FIGHTERS := [
	{"name": "Следопыт", "model": "follower_1", "weapon": "m4", "hp": 80, "armor": 25, "speed": 5.15, "sight": 13.2, "range": 6.1, "damage": 22.0, "interval": 0.74, "pellets": 1},
	{"name": "Штурмовик", "model": "follower_2", "weapon": "ak47", "hp": 95, "armor": 50, "speed": 4.65, "sight": 12.0, "range": 3.9, "damage": 15.0, "interval": 1.05, "pellets": 3},
	{"name": "Защитник", "model": "follower_3", "weapon": "m14", "hp": 120, "armor": 75, "speed": 5.05, "sight": 10.6, "range": 2.6, "damage": 40.0, "interval": 0.95, "pellets": 1},
]
const FIGHTER_RESPAWN := 15.0

# Playable heroes: each is a Mixamo character GLB of the same id in assets/models, retargeted to GeneralSkeleton,
# so every hero plays the same weapon packs. Others come back as their Mixamo models arrive.
const HEROES := {
	"engineer": {"title": "Инженер", "hp": 95, "speed": 6.25, "gold": 95},
	"ranger": {"title": "Лесник", "hp": 110, "speed": 6.0, "gold": 85},
	"doctor": {"title": "Доктор", "hp": 85, "speed": 6.4, "gold": 105},
	"heavy": {"title": "Тяжеловес", "hp": 140, "speed": 5.6, "gold": 75},
}
# The women's versions: the same class with its own model, the stats of the class (hero_class names it).
const HERO_WOMEN := ["engineer", "ranger", "doctor", "heavy"]
static var heroes_all := {}

## The hero table with the women's versions: "woman_<class>" has the stats and title of its class.
static func heroes() -> Dictionary:
	if heroes_all.is_empty():
		for id in HEROES:
			heroes_all[id] = HEROES[id]
		for id in HERO_WOMEN:
			var entry: Dictionary = HEROES[id].duplicate()
			entry["woman"] = true
			heroes_all["woman_" + id] = entry
	return heroes_all

## The class of a hero id: "woman_ranger" -> "ranger".
static func hero_class(id: String) -> String:
	return id.trim_prefix("woman_")

# Weapons of the player. "animation" picks the clip pack the hero plays while holding it (game.gd ANIMATION_SETS):
# "pistol" = Pistol/Handgun Locomotion Pack, "rifle" = Pro Rifle Pack. "two_handed" aims the weapon from the
# firing hand toward the support hand; "muzzle" = metres from the hero to the barrel tip when the gun model is missing (shots leave the real barrel otherwise),
# "kick" = recoil, radians the view jumps up per shot. Recruits keep the pistol.
const WEAPONS := {
	"pistol": {"title": "Пистолет", "cost": 0, "damage": 22, "cooldown": 0.18, "spread": 0.045, "pellets": 1, "speed": 19.0, "life": 0.78, "range": 13.5, "size": 14, "reload": 1.25, "animation": "pistol", "two_handed": false, "muzzle": 0.66, "kick": 0.014},
	"shotgun": {"title": "Дробовик", "cost": 130, "damage": 13, "cooldown": 0.78, "spread": 0.16, "pellets": 6, "speed": 17.0, "life": 0.46, "range": 7.5, "size": 6, "reload": 2.2, "animation": "rifle", "two_handed": true, "muzzle": 0.98, "kick": 0.04},
	# Rifles on the Shooter Pack ("assault"): heroes buy them, followers carry one each (FIGHTERS "weapon").
	"m4": {"title": "Автомат M4", "cost": 170, "damage": 17, "cooldown": 0.11, "spread": 0.035, "pellets": 1, "speed": 24.0, "life": 0.75, "range": 16.0, "size": 30, "reload": 2.1, "animation": "assault", "two_handed": true, "muzzle": 1.0, "kick": 0.008},
	"ak47": {"title": "АК-47", "cost": 200, "damage": 22, "cooldown": 0.13, "spread": 0.055, "pellets": 1, "speed": 23.0, "life": 0.75, "range": 16.0, "size": 30, "reload": 2.3, "animation": "assault", "two_handed": true, "muzzle": 1.02, "kick": 0.011},
	# The top rifle: hits hardest per second and its bullet goes through "pierce" more zombies in a line
	# (each one after the first takes PIERCE_FALLOFF less), so a crowd in a column melts.
	"m14": {"title": "Винтовка M14", "cost": 240, "damage": 62, "cooldown": 0.26, "spread": 0.012, "pellets": 1, "speed": 30.0, "life": 0.8, "range": 22.0, "size": 20, "reload": 2.4, "animation": "assault", "two_handed": true, "muzzle": 1.2, "kick": 0.026, "pierce": 2},
}

const PIERCE_FALLOFF := 0.25

## Per-weapon grip correction squared against the animation packs (World.hold_weapon): "grip_pitch" /
## "grip_roll" in degrees and "grip_offset" in metres, all in the weapon's own space (muzzle +Z).
## Absent fields mean the pack fit stands as sampled.
static func weapon_grip(spec: Dictionary) -> Dictionary:
	var grip := {}
	for key in ["pitch", "roll"]:
		if spec.has("grip_" + key):
			grip[key] = spec["grip_" + key]
	if spec.has("grip_offset"):
		grip["offset"] = spec["grip_offset"]
	return grip

# Hero perks: at every dawn the hero picks one of PERK_OFFER random ones (game.gd offer_perks); "max" = how
# many times one can be taken, "step" = what each pick adds. Perks last for the run.
const PERK_OFFER := 3
const PERKS := {
	"vitality": {"title": "Живучесть", "text": "+20 к здоровью", "max": 5, "step": 20.0},
	"firepower": {"title": "Огневая мощь", "text": "+12% урона", "max": 5, "step": 0.12},
	"trigger": {"title": "Быстрый спуск", "text": "+10% скорострельности", "max": 4, "step": 0.10},
	"hands": {"title": "Ловкие руки", "text": "перезарядка на 15% быстрее", "max": 3, "step": 0.15},
	"mags": {"title": "Большие магазины", "text": "+25% патронов в магазине", "max": 3, "step": 0.25},
	"legs": {"title": "Быстрые ноги", "text": "+6% скорости бега", "max": 3, "step": 0.06},
	"medic": {"title": "Полевая медицина", "text": "+0,8 здоровья в секунду", "max": 3, "step": 0.8},
	"looter": {"title": "Мародёр", "text": "+20% денег за убийства", "max": 3, "step": 0.20},
}

# Enemy kinds: "model" GLB + "animation" set (game.gd ENEMY_ANIMATIONS: clip library and profile).
# "armor" soaks damage before health (blue bar over the head); 0 = an empty armour bar.
# Optional: "height" (hit cylinder, m), "bar" / "bar_width" (status bar; "bar_bone" + "bar_lift" make it ride
# that many metres above a bone instead), "strike" / "impact" (seconds of the
# blow and the moment it lands), "push" (m the hero is knocked back), "loot_rolls", "boss" (spawned by bosses()).
const ENEMIES := {
	"zombie": {"model": "zombie", "animation": "zombie", "hp": 42, "armor": 0, "hp_step": 7, "speed": 68, "speed_step": 1.8, "damage": 7, "radius": 18, "score": 10, "loot": 0.6, "building": 0.68, "attack": 1.02},
	# Common zombie too, same Scary Zombie Pack: a little lighter and quicker.
	"zombie_woman": {"model": "zombie_woman", "animation": "zombie", "hp": 36, "armor": 0, "hp_step": 6, "speed": 74, "speed_step": 1.8, "damage": 6, "radius": 17, "score": 10, "loot": 0.6, "building": 0.6, "attack": 0.95},
	# More common zombies on the same pack: men with the zombie's stats, women with the zombie woman's.
	"zombie_kas": {"model": "zombie_kas", "animation": "zombie", "hp": 42, "armor": 0, "hp_step": 7, "speed": 68, "speed_step": 1.8, "damage": 7, "radius": 18, "score": 10, "loot": 0.6, "building": 0.68, "attack": 1.02},
	"zombie_afr": {"model": "zombie_afr", "animation": "zombie", "hp": 42, "armor": 0, "hp_step": 7, "speed": 68, "speed_step": 1.8, "damage": 7, "radius": 18, "score": 10, "loot": 0.6, "building": 0.68, "attack": 1.02},
	"zombie_afr_woman": {"model": "zombie_afr_woman", "animation": "zombie", "hp": 36, "armor": 0, "hp_step": 6, "speed": 74, "speed_step": 1.8, "damage": 6, "radius": 17, "score": 10, "loot": 0.6, "building": 0.6, "attack": 0.95},
	"zombie_chiness": {"model": "zombie_chiness", "animation": "zombie", "hp": 42, "armor": 0, "hp_step": 7, "speed": 68, "speed_step": 1.8, "damage": 7, "radius": 18, "score": 10, "loot": 0.6, "building": 0.68, "attack": 1.02},
	"zombie_chiness_woman": {"model": "zombie_chiness_woman", "animation": "zombie", "hp": 36, "armor": 0, "hp_step": 6, "speed": 74, "speed_step": 1.8, "damage": 6, "radius": 17, "score": 10, "loot": 0.6, "building": 0.6, "attack": 0.95},
	"zombie_dal": {"model": "zombie_dal", "animation": "zombie", "hp": 42, "armor": 0, "hp_step": 7, "speed": 68, "speed_step": 1.8, "damage": 7, "radius": 18, "score": 10, "loot": 0.6, "building": 0.68, "attack": 1.02},
	# Both crawlers rush on the low running clip and use the ground bite and a short hit cylinder.
	"zombie_crawler": {
		"model": "zombie", "animation": "crawler", "title": "Ползун",
		"hp": 30, "hp_step": 5, "speed": 150, "speed_step": 0.65, "damage": 5, "radius": 17,
		"height": 0.70, "bar": 0.88, "bar_width": 0.5, "score": 8, "loot": 0.55,
		"building": 0.5, "attack": 1.65, "strike": 1.35, "impact": 0.66, "push": 0.12,
	},
	"zombie_crawler_fast": {
		"model": "zombie_woman", "animation": "crawler_fast", "title": "Быстрый ползун",
		"hp": 34, "hp_step": 5, "speed": 190, "speed_step": 0.95, "damage": 6, "radius": 17,
		"height": 0.65, "bar": 0.83, "bar_width": 0.5, "score": 13, "loot": 0.6,
		"building": 0.55, "attack": 1.4, "strike": 1.15, "impact": 0.56, "push": 0.17,
	},
	# Zombie dog: the Labrador asset's rig and clips on the zombie dog model (tools/import_quadruped.py). Low,
	# fast and fragile; bites (Bite clip, its snap lands 40 % in). Shots aim lower at it (game.aim_height).
	"zombie_dog": {"model": "zombie_dog", "animation": "dog", "title": "Зомби-собака", "hp": 24, "armor": 0, "hp_step": 4, "speed": 118, "speed_step": 2.0, "damage": 5, "radius": 15, "height": 0.78, "bar": 1.05, "bar_width": 0.5, "score": 12, "loot": 0.5, "building": 0.45, "attack": 0.9, "strike": 1.1, "impact": 0.44, "push": 0.2},
	# Three more breeds on the same rig and clips, each with its own library (the rig is fitted to every model,
	# so position keys are in that dog's scale): retriever, bull terrier, dalmatian.
	"zombie_dog_1": {"model": "zombie_dog_1", "animation": "dog_1", "title": "Зомби-ретривер", "hp": 24, "armor": 0, "hp_step": 4, "speed": 118, "speed_step": 2.0, "damage": 5, "radius": 15, "height": 0.74, "bar": 1.0, "bar_width": 0.5, "score": 12, "loot": 0.5, "building": 0.45, "attack": 0.9, "strike": 1.1, "impact": 0.44, "push": 0.2},
	"zombie_dog_2": {"model": "zombie_dog_2", "animation": "dog_2", "title": "Зомби-бультерьер", "hp": 28, "armor": 0, "hp_step": 4, "speed": 110, "speed_step": 2.0, "damage": 6, "radius": 14, "height": 0.66, "bar": 0.92, "bar_width": 0.5, "score": 12, "loot": 0.5, "building": 0.45, "attack": 0.9, "strike": 1.1, "impact": 0.44, "push": 0.2},
	"zombie_dog_3": {"model": "zombie_dog_3", "animation": "dog_3", "title": "Зомби-далматинец", "hp": 22, "armor": 0, "hp_step": 4, "speed": 124, "speed_step": 2.0, "damage": 5, "radius": 15, "height": 0.74, "bar": 1.0, "bar_width": 0.5, "score": 12, "loot": 0.5, "building": 0.45, "attack": 0.9, "strike": 1.1, "impact": 0.44, "push": 0.2},
	# Hunter: Mixamo zombie (zombie-hunter.fbx) on the Scary Zombie and Creature Pack clips. Hunts the living
	# (hero, fighters) and ignores the camp while one is near. In "stalk" range it creeps in a running crawl,
	# then screams ("windup" s, the shooter's warning) and pounces. A pounce that lands on the hero pins him
	# down: he cannot move or shoot, takes damage every "tick" s for up to "pin" s, until the hunter dies or
	# he breaks free (F / space / pad Y or A, each press takes "struggle" s off). On a fighter the landing hits.
	# jump_attack times are the Creature Pack leap played in "duration" s: takeoff 0.55 s and landing 1.7 s of
	# the clip's 3.23 s (build/probe-hunter-clips.gd).
	"zombie_hunter": {"model": "zombie_hunter", "animation": "hunter", "title": "Охотник", "hp": 95, "armor": 0, "hp_step": 9, "speed": 86, "speed_step": 1.6, "damage": 9, "radius": 17, "height": 1.72, "bar": 1.95, "bar_width": 0.6, "score": 40, "loot": 1.0, "loot_rolls": 2, "building": 0.6, "attack": 1.1, "strike": 1.25, "impact": 0.47, "push": 0.25,
		"hunts": 20.0,
		"moves": {
			"stalk": {"min": 2.6, "max": 13.0, "speed": 0.9},
			"jump_attack": {"duration": 2.2, "takeoff": 0.37, "impact": 1.16, "damage": 1.2, "push": 0.6, "reach": 1.2, "min": 3.2, "max": 8.5, "cooldown": 6.5, "windup": 1.5,
				"pin": 3.6, "tick": 0.5, "pin_damage": 0.75, "struggle": 0.42},
		}},
	# Brute: a tougher common enemy on the tank's Creature Pack clips (punch and swipe, no leap, no roar).
	"gromila": {"model": "gromila", "animation": "tank", "title": "Громила", "hp": 170, "armor": 40, "hp_step": 18, "speed": 56, "speed_step": 1.2, "damage": 15, "radius": 24, "height": 2.05, "bar": 2.3, "bar_width": 0.8, "score": 35, "loot": 1.0, "loot_rolls": 3, "building": 1.5, "attack": 1.8, "push": 0.45,
		"swipe_chance": 0.3,
		"moves": {
			"strike": {"duration": 0.9, "impact": 0.33, "damage": 1.0, "push": 0.45},
			"swipe": {"duration": 2.0, "impact": 1.06, "damage": 1.3, "push": 0.8, "reach": 1.6},
		}},
	# Boss: Mixamo mutant (tank.fbx) on the Creature Pack. Slow, armoured, hits hard and knocks the hero back.
	"tank": {"model": "tank", "animation": "tank", "boss": true, "title": "Танк", "hp": 760, "armor": 160, "hp_step": 70, "speed": 46, "speed_step": 0.9, "damage": 30, "radius": 30, "height": 2.45, "bar": 2.65, "bar_width": 1.0, "bar_bone": "Head", "bar_lift": 0.5, "score": 150, "loot": 1.0, "loot_rolls": 12, "building": 2.6, "attack": 2.4, "strike": 1.05, "impact": 0.38, "push": 0.75,
		# Attacks on Creature Pack clips; impact times are where the blow lands in each clip (build/probe-tank-clips.gd).
		# strike = punch at one target. swipe = two-armed sweep: everyone within "reach" in front of the tank.
		# jump_attack = leap at a hero or fighter "min".."max" m away (over walls too), lands at "impact" and hits
		# everything within "reach"; a hero in the air dodges it.
		"swipe_chance": 0.4,
		"moves": {
			"strike": {"duration": 1.05, "impact": 0.38, "damage": 1.0, "push": 0.75},
			"swipe": {"duration": 2.2, "impact": 1.17, "damage": 1.35, "push": 1.2, "reach": 2.0},
			"jump_attack": {"duration": 2.9, "takeoff": 0.55, "impact": 1.7, "damage": 1.6, "push": 1.5, "reach": 2.3, "min": 4.0, "max": 9.0, "cooldown": 8.0},
		}},
	# Mutant night's boss: the tank's model and clips, larger ("scale") and glowing green, faster and harder hitting.
	# Its health is set per night and camp (NightContext.mutant_hp), "hp" is the base.
	"mutant": {"model": "tank", "animation": "tank", "boss": true, "title": "Мутант", "scale": 1.25, "glow": Color(0.45, 1.0, 0.3), "hp": 900, "armor": 120, "hp_step": 0, "speed": 58, "speed_step": 0.6, "damage": 36, "radius": 36, "height": 3.05, "bar": 3.3, "bar_width": 1.2, "bar_bone": "Head", "bar_lift": 0.6, "score": 400, "loot": 1.0, "loot_rolls": 16, "building": 3.2, "attack": 1.9, "strike": 1.05, "impact": 0.38, "push": 0.95,
		"swipe_chance": 0.5,
		"moves": {
			"strike": {"duration": 1.05, "impact": 0.38, "damage": 1.0, "push": 0.95},
			"swipe": {"duration": 2.2, "impact": 1.17, "damage": 1.35, "push": 1.4, "reach": 2.5},
			"jump_attack": {"duration": 2.9, "takeoff": 0.55, "impact": 1.7, "damage": 1.6, "push": 1.7, "reach": 2.8, "min": 4.0, "max": 11.0, "cooldown": 6.5},
		}},
	# Add new entries only at the end: world snapshots encode the kind by dictionary order.
	"zombie_kamikaze": {"model": "zombie_dal", "animation": "zombie", "title": "Камикадзе",
		"hp": 48, "armor": 0, "hp_step": 5, "speed": 78, "speed_step": 1.3, "damage": 27, "radius": 18,
		"score": 22, "loot": 0.65, "building": 2.15, "attack": 1.0, "glow": Color("#bc681e")},
	"zombie_spitter": {"model": "zombie_hunter", "animation": "zombie", "title": "Плевун",
		"hp": 46, "armor": 0, "hp_step": 4, "speed": 68, "speed_step": 1.0, "damage": 15, "radius": 17,
		"score": 22, "loot": 0.55, "building": 0.65, "attack": 1.25, "glow": Color("#80ff32")},
	"zombie_shell": {"model": "gromila", "animation": "tank", "boss": true, "title": "Панцирник",
		"hp": 214, "armor": 0, "hp_step": 12, "speed": 56, "speed_step": 1.1, "damage": 24, "radius": 28,
		"height": 2.1, "bar": 2.65, "bar_width": 0.9, "score": 110, "loot": 1.0, "loot_rolls": 8,
		"building": 1.7, "attack": 2.8, "strike": 1.08, "impact": 0.52},
}
const BOSS_FIRST_NIGHT := 3

## Common zombies: each comes out equally often.
## Zombie dogs: each breed comes out equally often.
const DOGS := ["zombie_dog", "zombie_dog_1", "zombie_dog_2", "zombie_dog_3"]
const COMMON_ZOMBIES := ["zombie", "zombie_woman", "zombie_kas", "zombie_afr", "zombie_afr_woman", "zombie_chiness", "zombie_chiness_woman", "zombie_dal"]
const NIGHT_ONE_ZOMBIES := COMMON_ZOMBIES + ["zombie_crawler"]
const LATER_ZOMBIES := NIGHT_ONE_ZOMBIES + ["zombie_crawler_fast"]

## Common wave mix: a brute now and then from night 2 (4 % growing to 18 %), zombie dogs from night 2,
## hunters from night 3. Crawlers are in the first wave and their faster variant joins from night 2.
static func enemy_type(night: int) -> String:
	if night >= 2 and randf() < brute_chance(night):
		return "gromila"
	if night >= 2 and randf() < dog_chance(night):
		return DOGS[randi() % DOGS.size()]
	if night >= HUNTER_FIRST_NIGHT and randf() < hunter_chance(night):
		return "zombie_hunter"
	var pool := NIGHT_ONE_ZOMBIES if night < 2 else LATER_ZOMBIES
	return pool[randi() % pool.size()]

## Zombie dogs from night 2: 8 % of the rest of the wave, growing to 22 %.
static func dog_chance(night: int) -> float:
	return 0.0 if night < 2 else minf(0.22, 0.08 + (night - 2) * 0.02)

## Hunters from night 3: 3 % of the rest of the wave, growing to 10 %.
const HUNTER_FIRST_NIGHT := 3
static func hunter_chance(night: int) -> float:
	return 0.0 if night < HUNTER_FIRST_NIGHT else minf(0.10, 0.03 + (night - HUNTER_FIRST_NIGHT) * 0.01)

static func brute_chance(night: int) -> float:
	return 0.0 if night < 2 else minf(0.18, 0.04 + (night - 2) * 0.02)

## Tanks in a night's wave: one every third night from BOSS_FIRST_NIGHT, two from night 9, three from 18.
static func bosses(night: int) -> int:
	if night < BOSS_FIRST_NIGHT or night % BOSS_FIRST_NIGHT != 0:
		return 0
	return 1 + night / 9

## A point kept inside the world with `margin` metres to spare.
static func clamp_world(at: Vector2, margin := 0.0) -> Vector2:
	return at.clamp(WORLD.position + Vector2.ONE * margin, WORLD.end - Vector2.ONE * margin)

static func in_world(at: Vector2) -> bool:
	return WORLD.has_point(at)

static func camp_3d(local: Vector3) -> Vector3:
	return local + Vector3(CAMP_AT.x, 0.0, CAMP_AT.y)
