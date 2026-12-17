extends SceneTree

const Difficulty = preload("res://scripts/run_difficulty.gd")
const Base := {"enemy_hp": 1.0, "enemy_speed": 1.0, "attack_rate": 1.0, "spawn_count": 1.0,
	"spawn_interval": 1.0, "dog_share": 0.27, "ambient": 0.66}

func _initialize() -> void:
	var easy := Difficulty.apply(Base, "easy")
	var normal := Difficulty.apply(Base, Difficulty.DEFAULT)
	var hard := Difficulty.apply(Base, "hard")
	var hardcore := Difficulty.apply(Base, "hardcore")
	if normal != Base or Difficulty.apply(Base, "bogus") != Base or Difficulty.valid_id([]) != Difficulty.DEFAULT:
		fail("Medium and invalid values must leave the old balance untouched")
		return
	for key in ["enemy_hp", "enemy_speed", "spawn_count", "attack_rate"]:
		if not (easy[key] < normal[key] and normal[key] < hard[key] and hard[key] < hardcore[key]):
			fail("Preset ordering not respected for " + str(key))
			return
	if not (easy.spawn_interval > normal.spawn_interval and normal.spawn_interval > hard.spawn_interval
		and hard.spawn_interval > hardcore.spawn_interval):
		fail("Spawn cadence is not ordered")
		return
	for scaled in [easy, normal, hard, hardcore]:
		if scaled.dog_share != Base.dog_share or scaled.ambient != Base.ambient:
			fail("Night event attributes changed")
			return
	var cfg := ConfigFile.new()
	if Difficulty.from_settings(cfg) != Difficulty.DEFAULT:
		fail("Old profile not defaulting to medium")
		return
	cfg.set_value("options", "difficulty", "hard")
	if Difficulty.from_settings(cfg) != "hard":
		fail("Saved selection not loaded")
		return
	var wave := Base.duplicate()
	wave.spawn_count = 1.6
	wave.enemy_hp = 1.5
	var adjusted := Difficulty.apply(wave, "hardcore")
	if wave.spawn_count != 1.6 or wave.enemy_hp != 1.5 or adjusted.spawn_count > 1.8 or adjusted.enemy_hp > 1.85:
		fail("Source modifiers mutated or combined cap exceeded")
		return
	print("PASS difficulty: four presets, unchanged Medium, old/new profiles, immutable night rules and limits")
	quit()

func fail(message: String) -> void:
	push_error(message)
	quit(1)
