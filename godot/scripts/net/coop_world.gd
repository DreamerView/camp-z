## Co-op world authority over Universal Relay (protocol v2): the host runs the whole simulation — enemies,
## fighters, the camp, the phases, the night roll and the one shared wallet — and mirrors it to the guests.
## Guests play only their own hero: their bullets send damage to the host (TO_HOST), their camp purchases
## ask the host to charge the shared wallet and confirm, and everything they see is the host's snapshot:
## a small binary world frame (header + enemy and fighter records) ten times a second plus low-frequency
## events (seed, night/day, camp snapshot, a death, a landed hit). Solo and legacy rooms never bind this.
class_name CoopWorld
extends Node

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Survivors = preload("res://scripts/survivor_config.gd")
const ActorPose = preload("res://scripts/actor_pose.gd")
# (game.gd is reached through the bound instance, never preloaded: it names this class, and a preload
# cycle back into it breaks its compilation.)
const SNAP_INTERVAL := 0.1
const CAMP_INTERVAL := 0.25
const ANIM_ROLES := ["", "strike", "swipe", "jump_attack", "maul"]
const ANIM_INDEX := {"strike": 1, "swipe": 2, "jump_attack": 3, "maul": 4}

var game: Node
var client: CoopClient
var enemy_proxies := {}          # guest: host enemy net_id -> Enemy (visual only, inside game.enemies)
var fighter_proxies := {}        # guest: host fighter net_id -> Squad.Fighter (visual only, never stepped)
var fighter_meta := {}           # guest: net_id -> {target, vel, age, yaw, down, firing, waiting, discovered}
var snap_in := 0.0
var camp_in := 0.0
var camp_dirty := false
var next_fighter_id := 1
var next_request := 1

func bind(owner_game: Node, peer: CoopClient) -> void:
	game = owner_game
	client = peer
	if client.legacy:
		set_process(false)
		return
	client.world_received.connect(_on_world)
	client.host_request.connect(_on_host_request)
	client.event_received.connect(_on_event)
	client.player_joined.connect(_on_player_joined)
	client.failed.connect(func(_text: String): clear_all())
	game.camp.changed.connect(func(_id: String): camp_dirty = true)

## A new run: drop every mirror (the field itself is cleared by Game.clear_run) and restart the host's ids.
func clear_all() -> void:
	for id in enemy_proxies:
		var e = enemy_proxies[id]
		if is_instance_valid(e):
			game.enemies.erase(e)
			game.detection.remove(e.detection_id)
			if e.bar != null and is_instance_valid(e.bar):
				e.bar.queue_free()
	enemy_proxies.clear()
	for id in fighter_proxies:
		var unit = fighter_proxies[id]
		if is_instance_valid(unit) and is_instance_valid(unit.model):
			unit.model.queue_free()
	fighter_proxies.clear()
	fighter_meta.clear()
	next_fighter_id = 1
	camp_dirty = false
	snap_in = 0.0

func is_host() -> bool:
	return game != null and game.coop_is_host()

func is_guest() -> bool:
	return game != null and game.coop_is_guest()

# ---------------------------------------------------------------- run start / phases (host -> all)

## Called at the end of Game.start_game: the host publishes its seed and its fresh camp.
func on_run_started() -> void:
	if is_host() and client.in_room():
		send_seed()
		send_camp()
		snap_in = 0.0

func send_seed(target := 0) -> void:
	var data := var_to_bytes({"e": "seed", "seed": game.nights.run_seed})
	if target != 0:
		client.send_direct(target, CoopClient.EVENT, data)
	else:
		client.send_event_bytes(data)

func send_camp(target := 0) -> void:
	var data := var_to_bytes({"e": "camp", "snap": game.camp.snapshot()})
	if target != 0:
		client.send_direct(target, CoopClient.EVENT, data)
	else:
		client.send_event_bytes(data)
	camp_dirty = false

func send_night_begin(context, wave: String) -> void:
	client.send_event({"e": "night_begin", "state": game.nights.state(), "wave": wave,
		"remaining": game.remaining, "phase_time": game.phase_time})

func send_day_begin(bonus: int) -> void:
	client.send_event({"e": "day_begin", "night": game.night, "bonus": bonus, "phase_time": game.phase_time})

func broadcast_enemy_dead(net_id: int, kind: String) -> void:
	client.send_event({"e": "enemy_dead", "id": net_id, "kind": kind})

func send_hero_hit(player_id: int, amount: float, push: Vector2) -> void:
	client.send_direct(player_id, CoopClient.EVENT,
		var_to_bytes({"e": "hero_hit", "amount": amount, "push": [push.x, push.y]}))

# ---------------------------------------------------------------- guest -> host

## A guest's bullet found a mirrored enemy: the host's copy takes the damage (and pays any kill).
func request_damage(net_id: int, amount: float) -> void:
	client.send_to_host(var_to_bytes({"e": "damage", "id": net_id, "amount": amount}))

## A guest's camp/purchase action for the host to execute or charge (see _host_do_request).
func request_action(action: String, id := "", slot := -1, at := Vector2.INF) -> void:
	var data := {"e": "req", "req": next_request, "action": action, "id": id, "slot": slot}
	next_request += 1
	if at.is_finite():
		data["at"] = [at.x, at.y]
	client.send_to_host(var_to_bytes(data))

# ---------------------------------------------------------------- host side

func _process(delta: float) -> void:
	if game == null or client == null or client.legacy:
		return
	if is_host():
		if not game.active:
			return
		camp_in -= delta
		if camp_dirty and camp_in <= 0.0:
			camp_in = CAMP_INTERVAL
			send_camp()
		snap_in -= delta
		if snap_in <= 0.0:
			snap_in = SNAP_INTERVAL
			client.send_world(build_snapshot())
	elif is_guest():
		if not game.active or game.paused:
			return
		_step_guest(delta)

## Host -> guests, ten times a second: phase/wallet header, every living enemy, every fighter on the field.
func build_snapshot() -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u8(1)
	out.put_u8(1 if game.phase == "night" else 0)
	out.put_u16(game.night)
	out.put_float(game.phase_time)
	out.put_u16(mini(game.remaining, 65535))
	out.put_u8(mini(game.bosses_left, 255))
	out.put_u32(game.economy.money)
	out.put_u32(game.kills)
	out.put_u32(game.score)
	var foes: Array = []
	for e in game.enemies:
		if not e.proxy:
			foes.append(e)
	out.put_u16(foes.size())
	var kind_keys: Array = Rules.ENEMIES.keys()
	for e in foes:
		var flags := 0
		if e.golden:
			flags |= 1
		var striking: bool = e.strike_time >= 0.0 or e.pinning
		if striking:
			flags |= 2
			flags |= int(ANIM_INDEX.get("maul" if e.pinning else e.strike_move, 1)) << 2
		out.put_u32(e.net_id)
		out.put_u16(maxi(0, kind_keys.find(e.kind)))
		out.put_float(e.at.x)
		out.put_float(e.at.y)
		out.put_float(e.node.rotation.y if is_instance_valid(e.node) else 0.0)
		out.put_float(e.floor_height)
		out.put_float(e.max_hp)
		out.put_float(e.step)
		out.put_u8(int(clampf(e.hp / maxf(e.max_hp, 1.0), 0.0, 1.0) * 255.0))
		out.put_u8(int(clampf(e.armor / maxf(e.max_armor, 1.0), 0.0, 1.0) * 255.0) if e.max_armor > 0.0 else 0)
		out.put_u8(flags)
	var units: Array = []          # [fighter, is_waiting]
	for unit in game.squad.fighters + game.squad.guards:
		units.append([unit, false])
	for unit in game.squad.waiting:
		units.append([unit, true])
	for unit in game.camp_guards.units:
		if unit != null:
			units.append([unit, false])
	for unit in game.camp_guards.sentries:
		if unit != null:
			units.append([unit, false])
	out.put_u16(units.size())
	var weapon_keys: Array = Rules.WEAPONS.keys()
	for pair in units:
		var unit = pair[0]
		if unit.net_id == 0:
			unit.net_id = next_fighter_id
			next_fighter_id += 1
		var flags := 0
		if unit.down > 0.0:
			flags |= 1
		if unit.recoil > 0.05 or unit.strike >= 0.0:
			flags |= 2
		if pair[1]:
			flags |= 4
		var model := String(unit.spec.get("model", ""))
		out.put_u32(unit.net_id)
		out.put_float(unit.at.x)
		out.put_float(unit.at.y)
		out.put_float(unit.floor_height)
		out.put_float(unit.model.rotation.y if is_instance_valid(unit.model) else 0.0)
		out.put_u8(int(clampf(unit.hp / maxf(unit.max_hp, 1.0), 0.0, 1.0) * 255.0))
		out.put_u8(int(clampf(unit.armor / maxf(unit.max_armor, 1.0), 0.0, 1.0) * 255.0) if unit.max_armor > 0.0 else 0)
		out.put_u16(int(unit.max_hp))
		out.put_u16(int(unit.max_armor))
		out.put_u8(flags)
		out.put_u8(maxi(0, weapon_keys.find(String(unit.spec.get("weapon", "pistol")))))
		var bytes := model.to_utf8_buffer()
		out.put_u8(mini(bytes.size(), 255))
		out.put_data(bytes.slice(0, mini(bytes.size(), 255)))
	return out.data_array

static func enemy_kind(index: int) -> String:
	var keys: Array = Rules.ENEMIES.keys()
	return str(keys[index]) if index >= 0 and index < keys.size() else "zombie"

static func weapon_id(index: int) -> String:
	var keys: Array = Rules.WEAPONS.keys()
	return str(keys[index]) if index >= 0 and index < keys.size() else "pistol"

## The snapshot frame as plain records (pure: the probe and tests read it without a game).
static func decode_snapshot(data: PackedByteArray) -> Dictionary:
	if data.size() < 24:
		return {}
	var r := StreamPeerBuffer.new()
	r.data_array = data
	if r.get_u8() != 1:
		return {}
	var snap := {
		"night_phase": r.get_u8() != 0, "night": r.get_u16(), "phase_time": r.get_float(),
		"remaining": r.get_u16(), "bosses": r.get_u8(), "money": int(r.get_u32()),
		"kills": int(r.get_u32()), "score": int(r.get_u32()), "enemies": [], "fighters": []}
	var foe_count := r.get_u16()
	for i in foe_count:
		if r.get_available_bytes() < 33:
			break
		snap.enemies.append({"id": int(r.get_u32()), "kind_idx": r.get_u16(),
			"x": r.get_float(), "z": r.get_float(), "yaw": r.get_float(), "floor": r.get_float(),
			"max_hp": r.get_float(), "step": r.get_float(), "hp_share": r.get_u8(),
			"armor_share": r.get_u8(), "flags": r.get_u8()})
	if r.get_available_bytes() < 2:
		return snap
	var unit_count := r.get_u16()
	for i in unit_count:
		if r.get_available_bytes() < 26:
			break
		var unit := {"id": int(r.get_u32()), "x": r.get_float(), "z": r.get_float(), "floor": r.get_float(),
			"yaw": r.get_float(), "hp_share": r.get_u8(), "armor_share": r.get_u8(),
			"max_hp": float(r.get_u16()), "max_armor": float(r.get_u16()), "flags": r.get_u8(),
			"weapon_idx": r.get_u8(), "model": ""}
		var length := r.get_u8()
		if length > 0 and r.get_available_bytes() >= length:
			var bytes: PackedByteArray = r.get_data(length)[1]
			unit.model = bytes.get_string_from_utf8()
		snap.fighters.append(unit)
	return snap

func _on_world(_from: int, data: PackedByteArray) -> void:
	if is_guest() and game.active:
		apply_snapshot(data)

func _on_player_joined(id: int) -> void:
	if not is_host() or not game.active:
		return
	# a late joiner catches up at once: the seed, the camp, and tonight if the night is already on
	send_seed(id)
	send_camp(id)
	if game.phase == "night" and game.nights.context != null:
		client.send_direct(id, CoopClient.EVENT, var_to_bytes({"e": "night_begin", "state": game.nights.state(),
			"wave": "Волна приближается · %d заражённых" % game.remaining,
			"remaining": game.remaining, "phase_time": game.phase_time}))

func _on_host_request(from: int, data: PackedByteArray) -> void:
	if not is_host():
		return
	var msg = bytes_to_var(data)
	if not (msg is Dictionary):
		return
	match str(msg.get("e", "")):
		"damage":
			for e in game.enemies:
				if not e.proxy and e.net_id == int(msg.get("id", 0)):
					game.damage_enemy(e, float(msg.get("amount", 0.0)), true)
					break
		"req":
			_host_do_request(from, msg)

func _host_do_request(from: int, msg: Dictionary) -> void:
	var action := str(msg.get("action", ""))
	var id := str(msg.get("id", ""))
	match action:
		"upgrade":
			game.upgrade_structure(id)
		"repair":
			game.repair_structure(id)
		"repair_fence":
			game.repair_fence_segment(id)
		"hire":
			game.hire_staff(id, int(msg.get("slot", -1)))
		"recruit":
			_host_recruit(from, msg)
		"weapon", "ammo", "armor", "medkit":
			_host_charge(from, msg)

func _host_fail(from: int, req: int, text: String) -> void:
	client.send_direct(from, CoopClient.EVENT, var_to_bytes({"e": "req_fail", "req": req, "text": text}))

## The guest's own gear: revalidate on the host's (identical) camp, charge the shared wallet, confirm.
func _host_charge(from: int, msg: Dictionary) -> void:
	var action := str(msg.get("action", ""))
	var id := str(msg.get("id", ""))
	var req := int(msg.get("req", 0))
	var fail := ""
	var price := 0
	match action:
		"weapon":
			if game.camp.of("armory").destroyed():
				fail = "Оружейный пост разрушен"
			elif not (game.camp_effect("armory", "weapons", []) as Array).has(id):
				fail = "%s: нужен оружейный пост выше" % Rules.WEAPONS[id].title
			else:
				price = game.weapon_price(id)
		"ammo":
			if not bool(game.camp_effect("supply", "ammo", false)):
				fail = "Пункт снабжения разрушен"
			else:
				price = game.ammo_price(id)
		"armor":
			if not bool(game.camp_effect("supply", "armor", false)):
				fail = "Пункт снабжения разрушен"
			else:
				price = game.economy.vest_price(float(game.camp_effect("supply", "discount", 0.0)))
		"medkit":
			if not bool(game.camp_effect("medpost", "medkits", false)):
				fail = "Медпункт разрушен"
			else:
				price = game.economy.config.medkit_price
	if fail == "" and not game.economy.can_afford(price):
		fail = "Нужно $%d" % price
	if fail != "":
		_host_fail(from, req, fail)
		return
	game.economy.spend(price)
	client.send_direct(from, CoopClient.EVENT, var_to_bytes({"e": "req_ok", "req": req, "action": action, "id": id}))

## A guest walked up to a waiting survivor: the host finds it at the reported spot and signs it over.
func _host_recruit(from: int, msg: Dictionary) -> void:
	var req := int(msg.get("req", 0))
	var at := Vector2.INF
	var raw: Array = msg.get("at", [])
	if raw.size() == 2:
		at = Vector2(float(raw[0]), float(raw[1]))
	var best = null
	var best_d := 2.8 * 2.8
	for unit in game.squad.waiting:
		var d: float = unit.at.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = unit
	if best == null:
		_host_fail(from, req, "Подойди к выжившему")
		return
	var blocked: String = game.squad.recruit_block(game, best)
	if not blocked.is_empty():
		_host_fail(from, req, blocked)
		return
	var price: int = int(Survivors.ROLES[best.role].cost)
	if not game.economy.can_afford(price):
		_host_fail(from, req, "Для найма нужно $%d" % price)
		return
	game.economy.spend(price)
	if not game.squad.sign_recruit(game, best):
		game.economy.money += price

# ---------------------------------------------------------------- guest side: events

func _on_event(_from: int, event: Dictionary) -> void:
	if client.legacy:
		return
	match str(event.get("e", "")):
		"seed":
			if is_guest():
				game.nights.new_run(int(event.get("seed", 0)))
		"night_begin":
			if is_guest():
				game.apply_remote_night(event)
		"day_begin":
			if is_guest():
				game.apply_remote_day(event)
		"camp":
			if is_guest() and event.get("snap") is Dictionary:
				game.camp.restore(event.snap)
				game.show_camp()
				game.ui.refresh()
		"enemy_dead":
			if is_guest():
				_guest_enemy_dead(int(event.get("id", 0)))
		"hero_hit":
			if is_guest():
				var push := Vector2.ZERO
				var raw: Array = event.get("push", [])
				if raw.size() == 2:
					push = Vector2(float(raw[0]), float(raw[1]))
				game.apply_remote_hit(float(event.get("amount", 0.0)), push)
		"req_ok":
			if is_guest():
				game.apply_coop_purchase(str(event.get("action", "")), str(event.get("id", "")))
		"req_fail":
			if is_guest():
				game.ui.notice(str(event.get("text", "Хозяин отказал")))

func _guest_enemy_dead(net_id: int) -> void:
	var e = enemy_proxies.get(net_id, null)
	if e == null:
		return
	enemy_proxies.erase(net_id)
	game.enemies.erase(e)
	game.detection.remove(e.detection_id)
	if e.bar != null and is_instance_valid(e.bar):
		e.bar.queue_free()
		e.bar = null
	game.spark(e.at, 0.9, 0.27)
	if e.anim != null and e.anim.has_role("dead"):
		var body = game.get_script().Corpse.new()
		body.node = e.node
		body.anim = e.anim
		body.kind = e.kind
		body.life = maxf(2.6, e.anim.library.get_animation(e.anim.roles["dead"]).length
			- e.anim.profile.death_start + 0.5)
		e.anim.die(["dead", "dying"].pick_random() if e.anim.has_role("dying") else "dead")
		game.corpses.append(body)
	else:
		game.release_enemy(e.kind, e.node)

# ---------------------------------------------------------------- guest side: snapshots

func apply_snapshot(data: PackedByteArray) -> void:
	var snap := decode_snapshot(data)
	if snap.is_empty() or not game.active:
		return
	game.phase = "night" if snap.night_phase else "day"
	game.night = int(snap.night)
	game.phase_time = float(snap.phase_time)
	game.remaining = int(snap.remaining)
	game.bosses_left = int(snap.bosses)
	game.economy.money = int(snap.money)
	game.kills = int(snap.kills)
	game.score = int(snap.score)
	var seen := {}
	for rec in snap.enemies:
		seen[int(rec.id)] = true
		var e = enemy_proxies.get(int(rec.id), null)
		if e == null:
			_spawn_enemy_proxy(rec)
		else:
			_update_enemy_proxy(e, rec)
	for id in enemy_proxies.keys():
		if not seen.has(id):
			_remove_enemy_proxy(int(id))
	var fighter_seen := {}
	for rec in snap.fighters:
		fighter_seen[int(rec.id)] = true
		var unit = fighter_proxies.get(int(rec.id), null)
		if unit == null:
			_spawn_fighter_proxy(rec)
		else:
			_update_fighter_proxy(unit, rec)
	for id in fighter_proxies.keys():
		if not fighter_seen.has(id):
			var unit = fighter_proxies[id]
			fighter_proxies.erase(id)
			fighter_meta.erase(id)
			if is_instance_valid(unit) and is_instance_valid(unit.model):
				unit.model.queue_free()

func _spawn_enemy_proxy(rec: Dictionary) -> void:
	var kind := enemy_kind(int(rec.kind_idx))
	var p: Dictionary = Rules.ENEMIES[kind]
	var e = game.get_script().Enemy.new()
	e.net_id = int(rec.id)
	e.proxy = true
	e.kind = kind
	e.golden = int(rec.flags) & 1 != 0
	e.max_hp = float(rec.max_hp)
	e.hp = e.max_hp * float(rec.hp_share) / 255.0
	e.max_armor = float(p.get("armor", 0))
	e.armor = e.max_armor * float(rec.armor_share) / 255.0
	e.radius = float(p.radius) / 40.0
	e.height = float(p.get("height", 1.73))
	e.speed = float(p.speed) / 40.0 * float(game.night_mods.get("enemy_speed", 1.0))
	e.step = float(rec.step)
	e.at = Vector2(float(rec.x), float(rec.z))
	e.net_target = e.at
	e.net_yaw = float(rec.yaw)
	e.floor_height = float(rec.floor)
	var size := float(p.get("scale", 1.0))
	var body = game.pooled_enemy(kind)
	if body != null:
		e.node = body
		e.node.position = World.to_3d(e.at, e.floor_height)
		e.node.rotation = Vector3(0.0, e.net_yaw, 0.0)
		e.anim = e.node.get_node_or_null(^"CrowdAnimator") as CrowdAnimator
		if e.anim != null:
			e.anim.reuse(e.speed * 1.12, e.step / TAU)
	else:
		e.node = game.place_model(p.get("model", kind), e.at)
		e.node.rotation.y = e.net_yaw
		e.node.scale = Vector3.ONE * size
		var clips: Array = game.get_script().ENEMY_ANIMATIONS[p.get("animation", "zombie")]
		e.anim = CrowdAnimator.attach(e.node, game.library_at(clips[0]), AnimationProfile.named(clips[1]),
			e.speed * 1.12, e.step / TAU)
		for mesh in e.node.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		game.world.add_shadow(e.node, Vector2(e.radius * 2.65 / size, e.radius * 2.65 / size * 0.76))
	if e.anim == null:
		e.pose = ActorPose.new(e.node)
	if e.golden or p.has("glow"):
		game.glow(e.node, Color(1.0, 0.76, 0.22) if e.golden else p.glow)
	elif e.node.has_meta(&"glow"):
		game.glow(e.node, Color.TRANSPARENT)
	e.bar = StatusBar.attach(e.node, float(p.get("bar", 2.0)) / size, float(p.get("bar_width", 0.62)) / size)
	if p.has("bar_bone"):
		e.bar.follow(e.node, p.bar_bone, float(p.get("bar_lift", 0.4)))
	game.show_enemy_bar(e)
	e.detection_id = game.detection.register(e)
	game.enemies.append(e)
	enemy_proxies[e.net_id] = e
	if p.get("boss", false):
		game.ui.notice("%s вышел на лагерь" % p.get("title", "Босс"))

func _update_enemy_proxy(e, rec: Dictionary) -> void:
	var target := Vector2(float(rec.x), float(rec.z))
	e.net_vel = (target - e.net_target) / SNAP_INTERVAL
	if e.net_vel.length_squared() > 400.0:
		e.net_vel = e.net_vel.normalized() * 20.0
	e.net_target = target
	e.net_age = 0.0
	e.net_yaw = float(rec.yaw)
	e.floor_height = float(rec.floor)
	e.max_hp = float(rec.max_hp)
	e.hp = e.max_hp * float(rec.hp_share) / 255.0
	e.armor = e.max_armor * float(rec.armor_share) / 255.0
	game.show_enemy_bar(e)
	var flags := int(rec.flags)
	if flags & 2 != 0 and e.anim != null:
		var role: String = ANIM_ROLES[(flags >> 2) & 7]
		if role != "" and e.strike_move != role and e.anim.has_role(role):
			e.anim.play(role)
		e.strike_move = role

func _remove_enemy_proxy(net_id: int) -> void:
	var e = enemy_proxies.get(net_id, null)
	if e == null:
		return
	enemy_proxies.erase(net_id)
	game.enemies.erase(e)
	game.detection.remove(e.detection_id)
	if e.bar != null and is_instance_valid(e.bar):
		e.bar.queue_free()
	game.release_enemy(e.kind, e.node)

func _spawn_fighter_proxy(rec: Dictionary) -> void:
	var spec := {"model": str(rec.model), "weapon": weapon_id(int(rec.weapon_idx)),
		"hp": float(rec.max_hp), "armor": float(rec.max_armor)}
	var at := Vector2(float(rec.x), float(rec.z))
	var unit = game.squad.make_fighter(game, spec, at, float(rec.floor),
		Vector2(sin(float(rec.yaw)), cos(float(rec.yaw))))
	unit.net_id = int(rec.id)
	unit.hp = unit.max_hp * float(rec.hp_share) / 255.0
	unit.armor = unit.max_armor * float(rec.armor_share) / 255.0
	unit.bar = StatusBar.attach(unit.model, 2.08)
	game.squad.show_bar(unit)
	fighter_proxies[unit.net_id] = unit
	fighter_meta[unit.net_id] = {"target": at, "vel": Vector2.ZERO, "age": 0.0,
		"yaw": float(rec.yaw), "down": false, "firing": false, "was_firing": false,
		"waiting": false, "discovered": false}
	_update_fighter_proxy(unit, rec)

func _update_fighter_proxy(unit, rec: Dictionary) -> void:
	var meta: Dictionary = fighter_meta.get(unit.net_id, {})
	if meta.is_empty():
		return
	var target := Vector2(float(rec.x), float(rec.z))
	meta.vel = (target - meta.target) / SNAP_INTERVAL
	if meta.vel.length_squared() > 400.0:
		meta.vel = meta.vel.normalized() * 20.0
	meta.target = target
	meta.yaw = float(rec.yaw)
	meta.age = 0.0
	meta.down = int(rec.flags) & 1 != 0
	meta.firing = int(rec.flags) & 2 != 0
	meta.waiting = int(rec.flags) & 4 != 0
	unit.floor_height = float(rec.floor)
	unit.hp = unit.max_hp * float(rec.hp_share) / 255.0
	unit.armor = unit.max_armor * float(rec.armor_share) / 255.0
	game.squad.show_bar(unit)
	fighter_meta[unit.net_id] = meta

## Per-frame glide towards the newest snapshot (the RemotePlayers pattern, for the host's whole cast).
func _step_guest(delta: float) -> void:
	for e in enemy_proxies.values():
		e.net_age += delta
		if e.net_age < 0.25:
			e.net_target += e.net_vel * delta
		var previous: Vector2 = e.at
		e.at = e.at.lerp(e.net_target, 1.0 - exp(-delta * 12.0))
		if e.at.distance_to(e.net_target) > 6.0:
			e.at = e.net_target
		var stride: float = previous.distance_to(e.at)
		if is_instance_valid(e.node):
			e.node.position = World.to_3d(e.at, e.floor_height)
			e.node.rotation.y = lerp_angle(e.node.rotation.y, e.net_yaw, minf(1.0, delta * 10.0))
		if e.anim != null:
			e.anim.move(stride / maxf(delta, 0.0001), delta)
		elif e.pose != null:
			e.step += stride * 4.05
			e.pose.step(e.step, minf(0.56, stride / maxf(delta * 3.8, 0.001)), -0.14)
	for id in fighter_proxies:
		var unit = fighter_proxies[id]
		var meta: Dictionary = fighter_meta[id]
		if not is_instance_valid(unit) or not is_instance_valid(unit.model):
			continue
		meta.age += delta
		if meta.age < 0.25:
			meta.target += meta.vel * delta
		var previous: Vector2 = unit.at
		unit.at = unit.at.lerp(meta.target, 1.0 - exp(-delta * 12.0))
		if unit.at.distance_to(meta.target) > 6.0:
			unit.at = meta.target
		var stride: float = previous.distance_to(unit.at)
		unit.model.position = World.to_3d(unit.at, unit.floor_height)
		unit.model.rotation.y = lerp_angle(unit.model.rotation.y, float(meta.yaw), minf(1.0, delta * 10.0))
		if unit.anim != null:
			unit.anim.move(stride / maxf(delta, 0.0001), delta)
		if meta.firing and not meta.was_firing and unit.anim != null and unit.anim.has_role("fire"):
			unit.anim.play("fire")
		meta.was_firing = meta.firing
		var visible: bool = not meta.down
		if meta.waiting:
			meta.discovered = meta.discovered or (game.phase == "day"
				and unit.at.distance_squared_to(game.hero_at) < 64.0
				and absf(game.hero_altitude() - unit.floor_height) <= 0.65)
			visible = visible and meta.discovered
		unit.model.visible = visible
		fighter_meta[id] = meta
