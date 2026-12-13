## Money: what the hero earns besides the coins of each kill, and what the camp sells. One currency. Data in
## assets/economy.tres; kill loot itself stays in Rules.ENEMIES ("loot", "loot_rolls") and the night kinds.
class_name EconomyConfig
extends Resource

static var PATH := "res://assets/economy.tres"

@export_group("Rewards")
## Money at dawn: base + per_night x night, the per-night part capped (x the night kinds' dawn bonus and reward).
@export var dawn_base := 40
@export var dawn_per_night := 12
@export var dawn_night_cap := 120
## A kill streak pays at every `streak_every` kills: reward, then `streak_step` more each time, up to the cap.
@export var streak_every := 10
@export var streak_reward := 15
@export var streak_step := 8
@export var streak_cap := 90
## Bounty on top of the loot for special enemies and bosses (Rules.ENEMIES ids).
@export var bounties := {"zombie_hunter": 35, "gromila": 30, "tank": 150, "mutant": 300}
## Coins one successful loot roll of a kind pays (before the night's wave scaling in Economy.loot_value):
## the common zombies pay a few coins, crawlers and dogs less, hunters and brutes more, bosses much more.
## "default" covers every kind not listed.
@export var loot_values := {
	"default": 3, "zombie_crawler": 2, "zombie_dog": 2, "zombie_dog_1": 2, "zombie_dog_2": 2, "zombie_dog_3": 2,
	"zombie_hunter": 8, "gromila": 10, "tank": 15, "mutant": 20,
}
## Per extra night the loot coin grows by this share, capped at loot_night_cap (x): night 10 pays about x1.54.
@export var loot_night_step := 0.06
@export var loot_night_cap := 2.2

@export_group("Ammunition")
## Spare rounds a bought weapon comes with, the most it carries and one pack, all in magazines. The pistol's are
## endless.
@export var reserve_start := 3
@export var reserve_cap := 6
@export var pack_magazines := 2
## A pack costs this share of the weapon's price.
@export var pack_price_share := 0.12

@export_group("Vests")
@export var vest_price := 55
@export var vest_armor := 45.0
@export var armor_cap := 100.0

@export_group("Medkits")
@export var medkit_price := 40
@export var medkit_heal := 45.0
@export var medkit_max := 3
## A medkit is used by itself when health falls below this share.
@export var medkit_trigger := 0.3

static var shared: EconomyConfig

static func get_shared() -> EconomyConfig:
	if shared == null:
		shared = load(PATH) as EconomyConfig
	return shared
