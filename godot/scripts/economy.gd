## The hero's money for a run: one wallet, what pays into it and what it can buy. The game asks it for prices and
## rewards and tells it what happened (kills, streaks, dawn); the HUD and the tent menu listen to `changed`.
class_name Economy
extends RefCounted

signal changed(money: int)
## Money earned and why ("kill", "streak", "bounty", "dawn", "defense"): the HUD's toasts and the checks.
signal earned(amount: int, reason: String)

var config: EconomyConfig
var money := 0:
	set(value):
		if money != value:
			money = value
			changed.emit(money)
## Run totals by reason, for the result screen and the checks.
var totals := {}

func setup(source: EconomyConfig) -> Economy:
	config = source
	return self

func reset(start: int) -> void:
	totals.clear()
	money = start

func earn(amount: int, reason: String) -> void:
	if amount <= 0:
		return
	money += amount
	totals[reason] = int(totals.get(reason, 0)) + amount
	earned.emit(amount, reason)

func can_afford(amount: int) -> bool:
	return money >= amount

func spend(amount: int) -> bool:
	if amount < 0 or money < amount:
		return false
	money -= amount
	return true

## Money at dawn for the night just survived.
func dawn_bonus(night: int, night_bonus: float, reward: float) -> int:
	return roundi((config.dawn_base + mini(config.dawn_night_cap, night * config.dawn_per_night)) * night_bonus * reward)

## The streak's payout as it reaches `streak` kills (0 between milestones).
func streak_bonus(streak: int) -> int:
	if config.streak_every <= 0 or streak <= 0 or streak % config.streak_every != 0:
		return 0
	var milestone := streak / config.streak_every - 1
	return mini(config.streak_cap, config.streak_reward + milestone * config.streak_step)

func bounty(kind: String) -> int:
	return int(config.bounties.get(kind, 0))

## Coins one loot roll of this kind pays on `night`: the kind's base value growing with the wave number.
func loot_value(kind: String, night: int) -> float:
	var base := float(config.loot_values.get(kind, config.loot_values.get("default", 1)))
	var grown := 1.0 + config.loot_night_step * float(maxi(0, night - 1))
	return base * minf(grown, config.loot_night_cap)

## A pack of rounds for a weapon of this price, after the supply point's discount.
func pack_price(weapon_cost: int, discount: float) -> int:
	return maxi(1, ceili(weapon_cost * config.pack_price_share * (1.0 - discount)))

func vest_price(discount: float) -> int:
	return maxi(1, ceili(config.vest_price * (1.0 - discount)))
