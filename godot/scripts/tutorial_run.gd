extends RefCounted

const Rules = preload("res://scripts/rules.gd")
## A solo training run: check real game state, never simulate prompts or attach listeners to a normal match.
enum Lesson { LOOK, WALK, JUMP, SHOOT, RELOAD, WAVE }
const LESSONS := 6
const WALK_METRES := 5.0
const WAVE_SECONDS := 30.0
const SPAWN_AT := [0.0, 4.0, 8.0, 13.0, 19.0]
const ANGLES := [0.0, -0.55, 0.55, -0.85, 0.85]

var lesson := Lesson.LOOK
var finished := false
var succeeded := false
var starting_yaw := 0.0
var starting_pitch := 0.0
var distance := 0.0
var previous := Vector2.ZERO
var target_id := -1
var target_marker: Label3D
var ammo_on_reload_entry := 999
var shot_at_entry := 0
var shots := 0
var elapsed := 0.0
var spawned := 0

func begin(game) -> void:
	# The regular camp remains visible; practise in the clearing just beyond the gate.
	game.place_hero(game.resolve_ground_actor(Rules.CAMP_AT + Vector2(0, 16), game.PLAYER_RADIUS, 0.0))
	starting_yaw = game.world.camera.yaw
	starting_pitch = game.world.camera.pitch
	previous = game.hero_at
	game.phase_time = 0.0

func note_shot() -> void:
	shots += 1

func step(game, delta: float) -> void:
	if finished:
		return
	match lesson:
		Lesson.LOOK:
			if absf(angle_difference(starting_yaw, game.world.camera.yaw)) > 0.27 or absf(game.world.camera.pitch - starting_pitch) > 0.2:
				previous = game.hero_at
				lesson = Lesson.WALK
		Lesson.WALK:
			distance += minf(1.0, previous.distance_to(game.hero_at))
			previous = game.hero_at
			if distance >= WALK_METRES:
				lesson = Lesson.JUMP
		Lesson.JUMP:
			if game.hero_height > 0.2:
				lesson = Lesson.SHOOT
				var target = spawn(game, 0.0, true)
				target_id = int(target.net_id)
				target_marker = Label3D.new()
				target_marker.text = "МИШЕНЬ"
				target_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				target_marker.font_size = 38
				target_marker.modulate = Color("#ffd087")
				target_marker.position = Vector3(0, target.height + 0.6, 0)
				target.node.add_child(target_marker)
		Lesson.SHOOT:
			if not game.enemies.any(func(enemy): return enemy.net_id == target_id):
				if is_instance_valid(target_marker):
					target_marker.queue_free()
				lesson = Lesson.RELOAD
				shot_at_entry = shots
		Lesson.RELOAD:
			if game.reload_time <= 0.0 and game.ammo == game.magazine(game.weapon):
				if shots > shot_at_entry or game.ammo > ammo_on_reload_entry:
					open_wave(game)
		Lesson.WAVE:
			elapsed = minf(WAVE_SECONDS, elapsed + delta)
			game.phase_time = WAVE_SECONDS - elapsed
			if elapsed >= WAVE_SECONDS:
				game.end_tutorial(true)
				return
			if spawned < SPAWN_AT.size() and elapsed >= SPAWN_AT[spawned]:
				spawn(game, ANGLES[spawned], false)
				spawned += 1
	# Reload completion must be earned by gaining rounds, even if a player had already reloaded in the previous step.
	if lesson == Lesson.RELOAD:
		ammo_on_reload_entry = mini(ammo_on_reload_entry, game.ammo)

func open_wave(game) -> void:
	lesson = Lesson.WAVE
	game.phase = "night"
	game.phase_time = WAVE_SECONDS
	game.ui.announce("УЧЕБНАЯ ВОЛНА", "Переживи 30 секунд до рассвета")
	game.play_tutorial_night()

func spawn(game, angle: float, target: bool):
	var forward: Vector2 = game.world.camera.forward_on_ground().rotated(angle)
	var pos: Vector2 = game.hero_at + forward * (7.5 if target else 11.0)
	# If a wall or tree blocks straight ahead, place the enemy to the side where the player can see it.
	for turn in [0.0, 0.5, -0.5, 0.95, -0.95]:
		var candidate: Vector2 = game.hero_at + forward.rotated(turn) * (7.5 if target else 11.0)
		var clear: bool = game.obstacle_hit(game.World.to_3d(game.hero_at, game.muzzle_height()),
			game.World.to_3d(candidate, 1.0), null, 0.16) > 1.0
		if Rules.WORLD.grow(-2.0).has_point(candidate) and clear:
			pos = candidate
			break
	var enemy = game.spawn_enemy("zombie", pos)
	enemy.hp = 18.0 if target else 26.0
	enemy.max_hp = enemy.hp
	enemy.speed *= 0.0 if target else 0.72
	enemy.damage = 0.0 if target else 6.0
	game.show_enemy_bar(enemy)
	return enemy

func instruction(touch: bool) -> String:
	match lesson:
		Lesson.LOOK: return "Поверни камеру правым пальцем" if touch else "Оглянись вокруг, двигая мышью"
		Lesson.WALK: return "Пройди несколько шагов: сдвинь левый палец" if touch else "Пройди несколько шагов: W A S D"
		Lesson.JUMP: return "Нажми кнопку прыжка" if touch else "Прыгни: Пробел"
		Lesson.SHOOT: return "Наведи прицел на зомби и нажми «Огонь»" if touch else "Наведи прицел на зомби и нажми ЛКМ"
		Lesson.RELOAD: return "Перезаряди. Полный магазин? Выстрели." if touch else "Перезарядка: R. Полный магазин? Выстрели."
		_: return "Переживи учебную волну до рассвета"

func progress() -> float:
	if lesson == Lesson.WALK:
		return clampf(distance / WALK_METRES, 0.0, 1.0)
	if lesson == Lesson.WAVE:
		return elapsed / WAVE_SECONDS
	return float(lesson) / LESSONS
