## One kind of night (blood, fog, siege ...): what the player is told, how often it comes, and the modifiers it
## puts on the night. Pure data: the game reads the combined values from NightContext, so a new kind of night
## is a new entry in assets/nights/nights.tres, not new code. Docs: docs/DYNAMIC_NIGHT_SYSTEM.md.
##
## Multipliers are 1.0 for "no change". Combining nights multiplies them (see NightContext.combine).
class_name NightDefinition
extends Resource

@export_group("Identity")
@export var id := ""
@export var title := ""                     # banner title, "КРОВАВАЯ НОЧЬ"
@export var short := ""                     # HUD chip, "Кровавая"
@export var subtitle := ""                  # banner line under the title
@export var icon := "moon"                  # UiIcons kind
@export var color := Color(1, 0.6, 0.26)

@export_group("Selection")
@export var enabled := true
@export var weight := 10.0                  # relative chance among the nights available tonight
@export var min_night := 1                  # first night it can come on
@export var combinable := true              # may be paired with others (from night 11)
@export var conflicts: PackedStringArray = []   # ids it never comes together with
@export var difficulty := 0.0               # how much harder it makes the night (combination cap, rewards)

@export_group("Enemies")
@export var spawn_count := 1.0              # zombies in the night
@export var spawn_interval := 1.0           # time between spawns (< 1: they come faster)
@export var enemy_speed := 1.0
@export var enemy_hp := 1.0
@export var attack_rate := 1.0              # > 1: shorter pause between blows
@export var hero_focus := 1.0               # > 1: zombies go for people from further away (aggression, sight)
@export var camp_focus := 1.0               # > 1: zombies go for the camp and its walls first (siege)
@export var dog_share := 0.0                # share of the wave that is zombie dogs
@export var pack_size := 1                  # dogs come in packs of this many
@export var spawn_sides := 4                # map edges the wave comes from (siege: 2)
@export var mutants := 0                    # mutant bosses in the night
@export var golden_share := 0.0             # share of zombies that glow gold and drop extra gold

@export_group("Rewards")
@export var loot_chance := 1.0
@export var loot_amount := 1.0
@export var score := 1.0
@export var dawn_bonus := 1.0

@export_group("Atmosphere")
@export var tint := Color(1, 1, 1)          # ambient and fog colour the night leans to
@export var tint_strength := 0.0
@export var ambient := 1.0                  # ambient light energy
@export var sun := 1.0                      # moonlight
@export var fog_end := 0.0                  # metres where the fog is full (0: as usual)
@export var fire := 1.0                     # camp fire light (0: out)
@export var headlamp := 1.0                 # the hero's own lamp
@export var sound := "phase"                # cue played when the night falls
@export var sound_pitch := 1.0
