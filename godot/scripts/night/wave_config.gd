## Waves outside the night kinds: the zombies that wander in by day, so there is always something to hunt for money.
## Nights keep their own numbers (game.gd start_night, assets/nights/nights.tres). Data in assets/nights/waves.tres.
class_name WaveConfig
extends Resource

static var PATH := "res://assets/nights/waves.tres"

## Seconds into the day before the first wanderer, and between two of them.
@export var day_first := 6.0
@export var day_interval := 4.5
## Wanderers alive at once by day: base, plus per night survived, up to the cap.
@export var day_alive := 4
@export var day_alive_per_night := 1
@export var day_alive_cap := 12

static var shared: WaveConfig

static func get_shared() -> WaveConfig:
	if shared == null:
		shared = load(PATH) as WaveConfig
	return shared

func day_cap(night: int) -> int:
	return mini(day_alive_cap, day_alive + (night - 1) * day_alive_per_night)
