## The other players of a co-op room in this player's world (first version: everyone sees everyone's hero; each
## game still runs its own zombies). This player's hero goes out STATE_RATE times a second as a small binary
## state; the others come in the same way and are drawn as their heroes with their weapon's clip pack, moving
## smoothly between updates (a little behind, extrapolated over short gaps). Shots and deaths come as events.
class_name RemotePlayers
extends Node

const STATE_RATE := 15.0
## A remote hero is drawn towards its newest state at this rate (1/s) and keeps going this long without one.
const FOLLOW := 12.0
const EXTRAPOLATE := 0.25
const SNAP := 6.0              # metres: further than this from the state, the hero is put there at once

class Remote:
	var id := 0
	var hero := ""
	var model: Node3D
	var animator: CharacterAnimator
	var tag: Label3D
	var weapon := ""
	var at := Vector2.ZERO
	var target := Vector2.ZERO
	var velocity := Vector2.ZERO
	var height := 0.0
	var yaw := 0.0
	var target_yaw := 0.0
	var aim := false
	var grounded := true
	var dead := false
	var armor := 0.0               # vest points, from the state tail byte (the host validates purchases against it)
	var age := 0.0

var game: Node
var client: CoopClient
var remotes := {}              # player id -> Remote
var send_in := 0.0

func bind(owner_game: Node, coop: CoopClient) -> void:
	game = owner_game
	client = coop
	client.state_received.connect(on_state)
	client.event_received.connect(on_event)
	client.player_joined.connect(on_joined)
	client.player_left.connect(on_left)
	client.room_changed.connect(on_room_changed)
	client.failed.connect(on_failed)

## A new run: the field was cleared, the heroes come back with the next state.
func clear() -> void:
	for remote in remotes.values():
		if is_instance_valid(remote.model):
			remote.model.queue_free()
	remotes.clear()

func _process(delta: float) -> void:
	if game == null or not game.active:
		return
	send_in -= delta
	if send_in <= 0.0:
		send_in = 1.0 / STATE_RATE
		client.send_state(own_state())
	for remote in remotes.values():
		step(remote, delta)

# ---------------------------------------------------------------- this player

## x, z, height, yaw, velocity x, velocity z (f32), flags (aim, grounded, dead), weapon index, hp share (u8), armor (u8).
func own_state() -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_float(game.hero_at.x)
	out.put_float(game.hero_at.y)
	out.put_float(game.hero_altitude())
	out.put_float(game.hero_model.rotation.y if is_instance_valid(game.hero_model) else 0.0)
	out.put_float(game.move_velocity.x)
	out.put_float(game.move_velocity.y)
	var flags := int(game.shoulder_aim) | int(game.hero_height <= 0.0 and game.jump_speed <= 0.0) << 1 | int(game.hero_hp <= 0.0) << 2
	out.put_u8(flags)
	out.put_u8(maxi(0, Rules.WEAPONS.keys().find(game.weapon)))
	out.put_u8(int(clampf(game.hero_hp / maxf(game.hero_max_hp, 1.0), 0.0, 1.0) * 255.0))
	out.put_u8(int(clampf(game.armor, 0.0, 255.0)))   # tail byte: the host caps vest purchases against it
	return out.data_array

func fired() -> void:
	client.send_event({"e": "fire"})

func reloaded(duration: float) -> void:
	client.send_event({"e": "reload", "d": duration})

# ---------------------------------------------------------------- the others

func on_state(from: int, data: PackedByteArray) -> void:
	if game == null or not game.active or data.size() < 27 or from == client.me:
		return
	var reader := StreamPeerBuffer.new()
	reader.data_array = data
	var x := reader.get_float()
	var z := reader.get_float()
	var height := reader.get_float()
	var yaw := reader.get_float()
	var vx := reader.get_float()
	var vz := reader.get_float()
	var flags := reader.get_u8()
	var weapon_index := reader.get_u8()
	reader.get_u8()   # hp share (drawn nowhere yet; death comes from the flag bit)
	var armor_value := -1.0
	if data.size() > 27:
		armor_value = float(reader.get_u8())
	var values := [x, z, height, yaw, vx, vz]
	for v in values:
		if not is_finite(v):
			return
	var remote: Remote = remotes.get(from)
	var at := Rules.clamp_world(Vector2(x, z))
	if remote == null:
		remote = spawn(from, at, yaw)
		if remote == null:
			return
	var weapons: Array = Rules.WEAPONS.keys()
	var weapon: String = weapons[weapon_index] if weapon_index < weapons.size() else "pistol"
	if weapon != remote.weapon:
		arm(remote, weapon)
	remote.target = at
	remote.velocity = Vector2(clampf(vx, -20, 20), clampf(vz, -20, 20))
	remote.height = clampf(height, 0.0, 4.0)
	remote.target_yaw = yaw
	remote.aim = flags & 1 != 0
	remote.grounded = flags & 2 != 0
	var dead := flags & 4 != 0
	if dead != remote.dead and remote.animator != null:
		if dead:
			remote.animator.die()
		else:
			remote.animator.revive()
	remote.dead = dead
	remote.age = 0.0
	if armor_value >= 0.0:
		remote.armor = armor_value
	if remote.at.distance_to(at) > SNAP:
		remote.at = at

func on_event(from: int, event: Dictionary) -> void:
	var remote: Remote = remotes.get(from)
	if remote == null or remote.animator == null or remote.dead:
		return
	match str(event.get("e", "")):
		"fire":
			remote.animator.play("fire")
			var distance: float = remote.at.distance_to(game.hero_at)
			game.play_sound(remote.weapon, -10.0 - minf(18.0, distance * 0.9))
		"reload":
			remote.animator.play("reload", clampf(float(event.get("d", 1.2)), 0.2, 4.0))

func spawn(id: int, at: Vector2, yaw: float) -> Remote:
	if not client.players.has(id):
		return null
	var remote := Remote.new()
	remote.id = id
	remote.hero = str(client.players[id].hero)
	if not Rules.heroes().has(remote.hero):
		remote.hero = str(Rules.heroes().keys()[0])
	remote.at = at
	remote.target = at
	remote.yaw = yaw
	remote.target_yaw = yaw
	remote.model = game.place_model(remote.hero, at)
	remote.model.rotation.y = yaw
	remote.model.set_meta("coop_player", id)
	game.world.add_shadow(remote.model, Vector2(0.93, 0.78))
	remote.tag = Label3D.new()
	remote.tag.text = client.player_name(id)
	remote.tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	remote.tag.no_depth_test = true
	remote.tag.fixed_size = true
	remote.tag.pixel_size = 0.0011
	remote.tag.font_size = 30
	remote.tag.outline_size = 8
	remote.tag.modulate = Color("#ffcf8a")
	remote.tag.outline_modulate = Color(0.08, 0.05, 0.02, 0.9)
	remote.tag.position.y = 2.15
	remote.model.add_child(remote.tag)
	arm(remote, "pistol")
	remotes[id] = remote
	return remote

## The weapon in hand and its clip pack (the same packs as this player's hero: game.gd ANIMATION_SETS).
func arm(remote: Remote, weapon: String) -> void:
	remote.weapon = weapon
	var spec: Dictionary = Rules.WEAPONS[weapon]
	var pack: Array = game.ANIMATION_SETS.get(String(spec.get("animation", "pistol")), game.ANIMATION_SETS["pistol"])
	var library: AnimationLibrary = game.library_at(pack[0])
	var profile := AnimationProfile.named(pack[1])
	if remote.animator != null and is_instance_valid(remote.animator):
		remote.animator.detach()
	remote.animator = CharacterAnimator.attach(remote.model, library, profile) if library != null else null
	for child in remote.model.find_children("*", "", true, false):
		if child.has_meta("held_weapon"):
			child.get_parent().remove_child(child)
			child.queue_free()
	var model: Node3D = game.world.instance_model(weapon)
	if model != null:
		model.set_meta("held_weapon", true)
		game.world.hold_weapon(remote.model, model, bool(spec.get("two_handed", false)), remote.animator, Rules.weapon_grip(spec))
	if remote.dead and remote.animator != null:
		remote.animator.die()

func step(remote: Remote, delta: float) -> void:
	if not is_instance_valid(remote.model):
		return
	remote.age += delta
	if remote.age < EXTRAPOLATE and not remote.dead:
		remote.target += remote.velocity * delta
	var previous := remote.at
	remote.at = remote.at.lerp(remote.target, 1.0 - exp(-delta * FOLLOW))
	remote.yaw = lerp_angle(remote.yaw, remote.target_yaw, 1.0 - exp(-delta * FOLLOW * 1.4))
	remote.model.position = World.to_3d(remote.at, remote.height)
	remote.model.rotation.y = remote.yaw
	if remote.animator == null or remote.dead:
		return
	remote.animator.aim(remote.aim)
	var velocity := (remote.at - previous) / maxf(delta, 0.0001)
	var local := Vector2(velocity.dot(Vector2(-cos(remote.yaw), sin(remote.yaw))), velocity.dot(Vector2(sin(remote.yaw), cos(remote.yaw))))
	remote.animator.move_local(local, remote.grounded, delta)

func on_joined(id: int) -> void:
	if game != null and game.active:
		game.ui.notice("%s в лагере" % client.player_name(id))

func on_left(id: int) -> void:
	var remote: Remote = remotes.get(id)
	if remote != null:
		if is_instance_valid(remote.model):
			remote.model.queue_free()
		remotes.erase(id)
	if game != null and game.active:
		game.ui.notice("%s вышел из комнаты" % client.player_name(id))

func on_room_changed() -> void:
	for id in remotes:
		var remote: Remote = remotes[id]
		if is_instance_valid(remote.tag):
			remote.tag.text = client.player_name(id)

func on_failed(text: String) -> void:
	if game != null and game.active:
		game.ui.notice(text)
	clear()

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
