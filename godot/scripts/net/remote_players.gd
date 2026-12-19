## The other players of a co-op room in this player's world (first version: everyone sees everyone's hero; each
## game still runs its own zombies). This player's hero goes out STATE_RATE times a second as a small binary
## state; the others come in the same way and are drawn as their heroes with their weapon's clip pack, moving
## smoothly between updates (a little behind, extrapolated over short gaps). Shots and deaths come as events.
class_name RemotePlayers
extends Node

const STATE_RATE := 15.0
## Optional final byte. Explicit series, never dictionary iteration order; old peers ignore it.
const HERO_WIRE := ["ranger", "doctor", "engineer", "heavy", "woman_ranger", "woman_doctor", "woman_engineer", "woman_heavy"]
## A remote hero is drawn towards its newest state at this rate (1/s) and keeps going this long without one.
const FOLLOW := 12.0
const EXTRAPOLATE := 0.25
const SNAP := 6.0              # metres: further than this from the state, the hero is put there at once

class Remote:
	var id := 0
	var hero := ""
	var hero_from_state := false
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
	var wound_token := 0
	var armor := 0.0               # vest points, from the state tail byte (the host validates purchases against it)
	var age := 0.0
	var state_at := -1
	var hp_percent := -1
	var armor_known := false
	var host_network := Vector2i(CoopClient.Hybrid.Route.UNKNOWN, -1)

var game: Node
var client: CoopClient
var remotes := {}              # player id -> Remote
var send_in := 0.0
var pending := {}                  # newest state only for each known member during loading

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
func clear(keep_pending := false) -> void:
	if not keep_pending:
		pending.clear()
	for remote in remotes.values():
		if is_instance_valid(remote.model):
			remote.model.queue_free()
	remotes.clear()

func on_run_started() -> void:
	send_now()
	var early := pending
	pending = {}
	for id in early:
		on_state(int(id), early[id])

func send_now() -> void:
	if game != null and game.active and client.in_room():
		send_in = 1.0 / STATE_RATE
		client.send_state(own_state())

func _process(delta: float) -> void:
	if game == null or not game.active:
		return
	send_in -= delta
	if send_in <= 0.0:
		send_now()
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
	var wounded: bool = game.player_wound_left > 0.0 and game.hero_hp <= 0.0
	out.put_u8(flags | 8 if wounded else flags)
	out.put_u8(maxi(0, Rules.WEAPONS.keys().find(game.weapon)))
	# While down, HP and armor are already zero. Reuse those bytes for the episode token,
	# retaining the same STATE packet size for older clients and the existing relay.
	if wounded:
		out.put_u16(game.player_wound_id)
	else:
		out.put_u8(int(clampf(game.hero_hp / maxf(game.hero_max_hp, 1.0), 0.0, 1.0) * 255.0))
		out.put_u8(int(clampf(game.armor, 0.0, 255.0)))
	out.put_u8(maxi(0, HERO_WIRE.find(game.hero_id)))
	# A guest's current leg to the host, for teammates who cannot measure it
	# directly in the star. The host uses its own probes instead. No new frames.
	if client.in_room() and not client.legacy and not client.is_host():
		var path := client.peer_network(client.host)
		out.put_u8(path.x)
		out.put_u16(clampi(path.y, 0, 65534) if path.y >= 0 else 65535)
	return out.data_array

func fired() -> void:
	client.send_event({"e": "fire"})

func reloaded(duration: float) -> void:
	client.send_event({"e": "reload", "d": duration})

# ---------------------------------------------------------------- the others

func on_state(from: int, data: PackedByteArray) -> void:
	if game == null or data.size() < 27 or data.size() > 32 or from == client.me or not client.players.has(from):
		return
	if not game.active:
		pending[from] = data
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
	var hp_share := reader.get_u8()
	var armor_value := -1.0
	if data.size() > 27:
		armor_value = float(reader.get_u8())
	var sent_hero := ""
	if data.size() > 28:
		var selected := reader.get_u8()
		if selected < HERO_WIRE.size():
			sent_hero = HERO_WIRE[selected]
	var network := Vector2i(CoopClient.Hybrid.Route.UNKNOWN, -1)
	if data.size() == 32 and from != client.host:
		var route := reader.get_u8()
		var ping := reader.get_u16()
		if (client.lan_active and route == CoopClient.Hybrid.Route.LAN) or (not client.lan_active and route in [CoopClient.Hybrid.Route.WEBRTC, CoopClient.Hybrid.Route.RELAY]):
			network = Vector2i(route, ping if ping < CoopClient.Hybrid.PROBE_STALE_MS else -1)
	var values := [x, z, height, yaw, vx, vz]
	for v in values:
		if not is_finite(v):
			return
	var remote: Remote = remotes.get(from)
	var at := Rules.clamp_world(Vector2(x, z))
	if remote == null:
		remote = spawn(from, at, yaw, sent_hero)
		if remote == null:
			return
	elif not sent_hero.is_empty() and sent_hero != remote.hero:
		replace_hero(remote, sent_hero)
	if not sent_hero.is_empty():
		remote.hero_from_state = true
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
	var token := (hp_share | (int(armor_value) << 8)) if dead and flags & 8 != 0 and armor_value >= 0.0 else 0
	if remote.dead != dead or remote.wound_token != token:
		remote.dead = dead
		remote.wound_token = token
		pose_life_state(remote)
		update_tag(remote)
	remote.age = 0.0
	remote.state_at = Time.get_ticks_msec()
	remote.hp_percent = 0 if dead else maxi(1, roundi(hp_share * (100.0 / 255.0)))
	remote.armor_known = armor_value >= 0.0 and remote.wound_token == 0
	if remote.armor_known:
		remote.armor = armor_value
	remote.host_network = network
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

func spawn(id: int, at: Vector2, yaw: float, chosen := "") -> Remote:
	if not client.players.has(id):
		return null
	var remote := Remote.new()
	remote.id = id
	remote.hero = chosen if not chosen.is_empty() else str(client.players[id].hero)
	if not Rules.heroes().has(remote.hero):
		remote.hero = "engineer"
	remote.at = at
	remote.target = at
	remote.yaw = yaw
	remote.target_yaw = yaw
	build_visual(remote)
	arm(remote, "pistol")
	remotes[id] = remote
	return remote

func replace_hero(remote: Remote, chosen: String) -> void:
	if not Rules.heroes().has(chosen) or remote.hero == chosen:
		return
	if is_instance_valid(remote.animator):
		remote.animator.detach()
		remote.animator = null
	if is_instance_valid(remote.model):
		remote.model.hide()
		remote.model.queue_free()
	remote.hero = chosen
	build_visual(remote)
	arm(remote, remote.weapon if not remote.weapon.is_empty() else "pistol")

func build_visual(remote: Remote) -> void:
	remote.model = game.place_model(remote.hero, remote.at)
	remote.model.position = World.to_3d(remote.at, remote.height)
	remote.model.rotation.y = remote.yaw
	remote.model.set_meta("coop_player", remote.id)
	game.world.add_shadow(remote.model, Vector2(0.93, 0.78))
	remote.tag = Label3D.new()
	update_tag(remote)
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
	pose_life_state(remote)

func wound_fallback(remote: Remote) -> bool:
	return remote.wound_token > 0 and (remote.animator == null \
		or not (remote.animator.has_role("dead") or remote.animator.has_role("kneel")))

func pose_life_state(remote: Remote) -> void:
	if is_instance_valid(remote.model):
		remote.model.rotation.x = -PI * 0.46 if wound_fallback(remote) else 0.0
	if remote.animator == null:
		return
	if remote.wound_token > 0:
		if not wound_fallback(remote):
			remote.animator.knock_down()
	elif remote.dead:
		remote.animator.die()
	elif remote.animator.state in ["dead", "down"]:
		remote.animator.revive()

func step(remote: Remote, delta: float) -> void:
	if not is_instance_valid(remote.model):
		return
	remote.age += delta
	if remote.age < EXTRAPOLATE and not remote.dead:
		remote.target += remote.velocity * delta
	var previous := remote.at
	remote.at = remote.at.lerp(remote.target, 1.0 - exp(-delta * FOLLOW))
	remote.yaw = lerp_angle(remote.yaw, remote.target_yaw, 1.0 - exp(-delta * FOLLOW * 1.4))
	remote.model.position = World.to_3d(remote.at, remote.height + (0.14 if wound_fallback(remote) else 0.0))
	remote.model.rotation.y = remote.yaw
	if remote.animator == null or remote.dead:
		return
	remote.animator.aim(remote.aim)
	var velocity := (remote.at - previous) / maxf(delta, 0.0001)
	var local := Vector2(velocity.dot(Vector2(-cos(remote.yaw), sin(remote.yaw))), velocity.dot(Vector2(sin(remote.yaw), cos(remote.yaw))))
	remote.animator.move_local(local, remote.grounded, delta)

func update_tag(remote: Remote) -> void:
	if is_instance_valid(remote.tag):
		remote.tag.text = client.player_name(remote.id) + (" · нужна помощь" if remote.wound_token > 0 else "")
		remote.tag.position = Vector3(0.0, 0.0, 1.28) if wound_fallback(remote) else Vector3.UP * (1.28 if remote.wound_token > 0 else 2.15)

func on_joined(id: int) -> void:
	if game != null and game.active:
		game.ui.notice("%s в лагере" % client.player_name(id))

func on_left(id: int) -> void:
	pending.erase(id)
	var remote: Remote = remotes.get(id)
	if remote != null:
		if is_instance_valid(remote.model):
			remote.model.queue_free()
		remotes.erase(id)
	if game != null and game.active:
		game.ui.notice("%s вышел из комнаты" % client.player_name(id))

func on_room_changed() -> void:
	for id in pending.keys():
		if not client.players.has(id):
			pending.erase(id)
	for id in remotes.keys():
		var remote: Remote = remotes[id]
		if not client.players.has(id):
			if is_instance_valid(remote.model):
				remote.model.queue_free()
			remotes.erase(id)
			continue
		var hero := str(client.players[id].get("hero", ""))
		if not remote.hero_from_state and Rules.heroes().has(hero) and hero != remote.hero:
			replace_hero(remote, hero)
		if is_instance_valid(remote.tag):
			update_tag(remote)

func on_failed(text: String) -> void:
	if game != null and game.active:
		game.ui.notice(text)
	clear()

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
