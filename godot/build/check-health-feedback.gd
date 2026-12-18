extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	create_timer(45.0).timeout.connect(func(): quit(2))
	verify.call_deferred()

func verify() -> void:
	var Feedback = load("res://scripts/health_feedback.gd")
	assert(Feedback.level(0.30001) == 0 and Feedback.level(0.30) == 1)
	assert(Feedback.level(0.15001) == 1 and Feedback.level(0.15) == 2 and Feedback.level(0.0) == 0)
	assert(Feedback.hint_for(0.15, true, true) == "Аптечка: авто")
	var peer := CoopClient.new()
	peer.me = 2
	peer.host = 1
	peer.room_started = true
	peer.players = {1: {"name": "Host", "hero": "engineer", "hp": 5.0},
		2: {"name": "Guest", "hero": "heavy"}}
	root.add_child(peer)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.join_coop(peer)
	game.hero_id = "heavy"
	game.start_game()
	game.set_process(false)
	game.set_physics_process(false)
	var ui = game.ui
	ui.set_process(false)
	game.sound_on = false
	ui._process(0.50)
	assert(game.coop_is_guest() and not ui.health_feedback.visible, "host health must not darken guest HUD")
	assert(game.hero_max_hp > 100.0, "threshold test uses this hero's max, not a fixed 100")
	game.hero_hp = game.hero_max_hp * 0.29
	ui.refresh()
	ui._process(0.50)
	assert(ui.health_feedback.visible and ui.health_feedback.strength.y == 0.0)
	assert(ui.health_tint == Feedback.AMBER and ui.health_hint.text == "")
	assert(ui.health_feedback.get_index() < ui.reticle.get_index(), "screen sample must be drawn before reticle")
	game.place_hero(Rules.CAMP_AT + Vector2(0.0, 15.0))
	game.hero_hp = game.hero_max_hp * 0.12
	ui.refresh()
	ui._process(0.50)
	assert(ui.health_feedback.strength.y > 0.6 and ui.health_hint.text.begins_with("Медпункт · "))
	var centers: Array = game.camp_model.structure_centers("medpost")
	game.place_hero(centers[0])
	ui._process(0.20)
	ui._process(0.01)
	assert(ui.health_hint.text == "Идёт лечение")
	game.camp.damage("medpost", 10000.0)
	ui._process(0.05)
	assert(ui.health_hint.text == "Медпункт разрушен")
	game.medkits = 1
	ui._process(0.05)
	assert(ui.health_hint.text == "Аптечка: авто" and game.medkits == 1)
	ui.health_feedback.update_local(0.12, true, true, 0.30)
	assert(ui.health_feedback.pulse.playing and ui.health_feedback.duck == -8.0)
	game.hero_hp = game.hero_max_hp * 0.8
	ui.refresh()
	var initial: Vector2 = ui.health_feedback.strength
	ui._process(0.04)
	assert(ui.health_feedback.visible and ui.health_feedback.strength.y < initial.y)
	ui._process(0.50)
	assert(not ui.health_feedback.visible and ui.health_hint.text == "" and not ui.health_feedback.pulse.playing)
	assert(ui.health_feedback.duck == 0.0 and root.get_node("MusicManager").radio.player.volume_db == 0.0)
	peer.me = 0
	game.medkits = 0
	game.hero_hp = game.hero_max_hp * 0.1
	ui._process(0.5)
	assert(not game.coop_active() and ui.health_feedback.visible)
	game.paused = true
	ui._process(0.01)
	assert(not ui.health_feedback.visible and not ui.health_hint.visible, "pause must not be tinted")
	game.queue_free()
	peer.queue_free()
	await process_frame
	print("PASS health feedback: guest locality, hero max HP, HUD color, critical hints, audio ducking and gradual recovery")
	quit()
