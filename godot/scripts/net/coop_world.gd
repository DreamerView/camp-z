## Co-op world authority over Universal Relay (protocol v2): the host runs the whole simulation — enemies,
## fighters, the camp, the phases, the night roll and the one shared wallet — and mirrors it to the guests.
## Guests play only their own hero: their bullets send damage to the host (TO_HOST), their camp purchases
## ask the host to charge the shared wallet and confirm, and everything they see is the host's snapshot:
## a small binary world frame (header + enemy and fighter records) ten times a second plus low-frequency
## events (seed, night/day, camp snapshot, a death, a landed hit). Solo and legacy rooms never bind this.
class_name CoopWorld
extends Node

const Difficulty = preload("res://scripts/run_difficulty.gd")

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Survivors = preload("res://scripts/survivor_config.gd")
const Squad = preload("res://scripts/squad.gd")
const ActorPose = preload("res://scripts/actor_pose.gd")
# (game.gd is reached through the bound instance, never preloaded: it names this class, and a preload
# cycle back into it breaks its compilation.)
const SNAP_INTERVAL := 0.1
const SNAP_DUE_EPSILON := 0.000001
const ENEMY_PREDICT_TIME := 0.15
const ENEMY_MAX_VISUAL_SPEED := 20.0
const CAMP_INTERVAL := 0.25
const MAX_COMPASS_PINGS := 5
const ENEMY_RETREAT := 32 # reserved bit beyond the existing strike animation fields
const ENEMY_KAMIKAZE_ARMED := 64  # shared by species: shell boss windup uses the same bit
const ENEMY_SHELL_OPEN := 128
const ShellBoss = preload("res://scripts/night/shell_boss.gd")
const WaveClock = preload("res://scripts/night/wave_director.gd")
const SUPPLY_TAIL := 0xDA
const SUPPLY_PREVIEW_TAIL := 0xDB
const SOS_TAIL := 0xDC
const FIELD_TASK_TAIL := 0xDD
var latest_sos_progress := {}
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
var compass_attacks := PackedVector2Array()
var next_fighter_id := 1
var next_request := 1
var last_mutants := 0            # guest: header of the newest snapshot (for a takeover reconstruction)
var last_rng_state := 0
var takeover_pending := false    # became host, waiting for the handover dump (or the grace deadline)
var takeover_deadline := 0
var handover_parts := {}         # guest: part index -> data dict of the leaving host's dump
var handover_total := 0
var enemy_history := {}          # host: net_id -> last positions (lag-compensated damage checks)
var dmg_windows := {}            # host: sender id -> [window_start_ms, count] (damage rate limit)
var req_windows := {}            # host: sender id -> [window_start_ms, count] (purchase rate limit)
var purchase_ledger := {}        # host: sender id -> {weapons, reserves, medkits} bought through the host
var kits_by_token := {}          # host: device token -> last kit a guest reported (reconnect restore)
var kit_restored_for := {}       # host: int ids already handed their kit back this connection
var last_kit_bytes := PackedByteArray()
var kit_in := 0.0
var snap_seq := 0
var last_seq := -1
var snapshot_host := -1
var missed_snapshots := 0
var lan_sync_pending := false
var lan_sync_request := 0
var lan_sync_next := 0
var lan_sync_deadline := 0
var lan_sync_camp_seen := false
var lan_sync_world_seen := false
const LAN_JOIN_RETRY_MS := 650
const LAN_JOIN_TIMEOUT_MS := 12000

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
	client.host_changed.connect(_on_host_changed)
	client.leaving.connect(_on_leaving)
	client.profile_received.connect(_on_profile_received)
	client.failed.connect(func(_text: String): clear_all())
	game.camp.changed.connect(func(_id: String): camp_dirty = true)

## A new run: drop every mirror (the field itself is cleared by Game.clear_run) and restart the host's ids.
var player_rescue_tokens: Dictionary = {}

func clear_all() -> void:
	player_rescue_tokens.clear()
	latest_sos_progress.clear()
	compass_attacks.clear()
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
	takeover_pending = false
	handover_parts.clear()
	handover_total = 0
	kit_restored_for.clear()
	last_seq = -1
	snapshot_host = -1
	missed_snapshots = 0
	lan_sync_pending = false
	lan_sync_request = 0
	lan_sync_camp_seen = false
	lan_sync_world_seen = false
	if client != null and client.lan_active:
		last_kit_bytes = PackedByteArray()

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
	elif is_guest():
		if client.supports_lan_join_sync(client.host):
			lan_sync_pending = true
			lan_sync_request = maxi(1, Time.get_ticks_usec())
			var now := Time.get_ticks_msec()
			lan_sync_deadline = now + LAN_JOIN_TIMEOUT_MS
			game.ui.notice("Синхронизация с текущей игрой…")
			_ask_lan_join(now)
		else:
			client.send_direct(client.host, CoopClient.EVENT, var_to_bytes({"e": "join_ready"}))

func _ask_lan_join(now: int) -> void:
	lan_sync_next = now + LAN_JOIN_RETRY_MS
	client.send_direct(client.host, CoopClient.EVENT, var_to_bytes({"e": "join_ready", "lan_sync": lan_sync_request}))

func send_seed(target := 0) -> void:
	var data := var_to_bytes({"e": "seed", "seed": game.nights.run_seed,
		"difficulty": game.run_difficulty})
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
		"difficulty": game.run_difficulty, "siege": game.tactical_siege,
		"remaining": game.remaining, "phase_time": game.phase_time})

func send_perimeter_alert(side: int, gate: bool) -> void:
	client.send_event({"e": "perimeter_alert", "night": game.night, "side": side, "gate": gate})

func send_guard_assist(side: int, at: Vector2) -> void:
	client.send_event({"e": "guard_assist", "night": game.night, "side": side, "at": at})

func send_spitter_cast(id: int, from: Vector3, to: Vector3) -> void:
	client.send_event({"e": "spitter_cast", "night": game.night, "id": id, "origin": from, "landing": to})

func send_day_begin(bonus: int, defense := 0) -> void:
	client.send_event({"e": "day_begin", "night": game.night, "bonus": bonus, "defense": defense, "phase_time": game.phase_time,
		"perk_delay": 0.0, "collapse": true})

func broadcast_enemy_dead(net_id: int, kind: String, burst := Vector3.INF) -> void:
	var event := {"e": "enemy_dead", "id": net_id, "kind": kind}
	if burst.is_finite():
		event["burst"] = burst
	client.send_event(event)

func send_hero_hit(player_id: int, amount: float, push: Vector2, source := Vector2.INF) -> void:
	var event := {"e": "hero_hit", "amount": amount, "push": [push.x, push.y]}
	if source.is_finite():
		event["source"] = source
	client.send_direct(player_id, CoopClient.EVENT, var_to_bytes(event))

func queue_compass_attack(at: Vector2) -> void:
	if compass_attacks.size() < MAX_COMPASS_PINGS:
		compass_attacks.append(at)

func _flush_compass_attacks() -> void:
	if compass_attacks.is_empty():
		return
	if game.phase == "night":
		client.send_event({"e": "compass_attack", "night": game.night, "points": compass_attacks})
	compass_attacks.clear()

# ---------------------------------------------------------------- guest -> host

## A guest's bullet found a mirrored enemy: the host's copy takes the damage (and pays any kill). The claimed
## hit position rides along so the host can lag-check it against the enemy's recent path.
func request_damage(net_id: int, amount: float, at: Vector2) -> void:
	client.send_to_host(var_to_bytes({"e": "damage", "id": net_id, "amount": amount, "at": [at.x, at.y]}))

## The host froze/unfroze the shared world (its ESC pause): guests stop their tick too.
func send_world_pause(on: bool) -> void:
	client.send_event({"e": "world_pause", "on": on})

## Report only the rounds moved out of the reserve, not every shot or the entire kit.
func report_ammo_spent(weapon_id: String, rounds: int) -> void:
	client.send_to_host(var_to_bytes({"e": "ammo_spent", "weapon": weapon_id, "rounds": rounds}))

func report_medkit_used() -> void:
	client.send_event({"e": "medkit_used"})

## The guest's personal kit, reported to the host so a reconnect can restore it (weapons, rounds, vest,
## medkits, perks, health). Sent only when something changed.
func _send_kit_if_changed() -> void:
	if not game.active:
		return
	var kit := {
		"weapons": game.weapons.keys(), "reserves": game.reserves.duplicate(),
		"mags": game.magazines.duplicate(), "armor": game.armor, "medkits": game.medkits,
		"perks": game.perks.duplicate(), "ammo": game.ammo, "weapon": game.weapon, "hp": game.hero_hp}
	var bytes := var_to_bytes(kit)
	if bytes == last_kit_bytes:
		return
	last_kit_bytes = bytes
	client.send_event({"e": "kit", "tok": client.ensure_token(), "kit": kit})

func _record_history() -> void:
	for e in game.enemies:
		if e.proxy:
			continue
		var trail: Array = enemy_history.get(e.net_id, [])
		trail.append(e.at)
		while trail.size() > 12:
			trail.pop_front()
		enemy_history[e.net_id] = trail

func _rate_ok(windows: Dictionary, from: int, limit: int) -> bool:
	var now := Time.get_ticks_msec()
	var w: Array = windows.get(from, [now, 0])
	if now - int(w[0]) >= 1000:
		w = [now, 0]
	w[1] = int(w[1]) + 1
	windows[from] = w
	return int(w[1]) <= limit

## Lag-compensated, sanity-clamped acceptance of a guest's damage claim: the claimed hit point must be near
## where the enemy actually was recently, from a shooter who could reach it, under a sane rate and amount.
func _damage_allowed(from: int, e, msg: Dictionary) -> bool:
	if not _rate_ok(dmg_windows, from, 90):
		return false
	var claim: Array = msg.get("at", [])
	if claim.size() != 2:
		return true   # older guests without a claim: amount clamp + rate still apply
	var at := Vector2(float(claim[0]), float(claim[1]))
	var best: float = e.at.distance_to(at)
	for past in enemy_history.get(e.net_id, []):
		best = minf(best, (past as Vector2).distance_to(at))
	if best <= e.radius + 0.8:
		return true
	var remote = game.coop_remotes().get(from, null)
	if remote == null:
		return false
	var reach := float(Rules.WEAPONS.get(remote.weapon, {}).get("range", 12.0)) + 8.0
	return remote.at.distance_to(at) <= reach and best <= e.radius + 3.0

func _ledger_for(id: int) -> Dictionary:
	if not purchase_ledger.has(id):
		purchase_ledger[id] = {"weapons": {}, "reserves": {}, "medkits": 0}
	return purchase_ledger[id]

## A guest's camp/purchase action for the host to execute or charge (see _host_do_request).
func request_action(action: String, id := "", slot := -1, at := Vector2.INF) -> void:
	var data := {"e": "req", "req": next_request, "action": action, "id": id, "slot": slot}
	next_request += 1
	if at.is_finite():
		data["at"] = [at.x, at.y]
	client.send_to_host(var_to_bytes(data))

# ---------------------------------------------------------------- host side

static func _next_snapshot_delay(remaining: float) -> float:
	# Keep ordinary frame overshoot; after missing a whole slot, restart from
	# this snapshot instead of trying to send stale snapshots in a burst.
	return SNAP_INTERVAL + remaining if remaining > SNAP_DUE_EPSILON - SNAP_INTERVAL else SNAP_INTERVAL

func _process(delta: float) -> void:
	if game == null or client == null or client.legacy:
		return
	if takeover_pending and not _handover_complete() and Time.get_ticks_msec() >= takeover_deadline:
		reconstruct_takeover()   # the old host vanished without a dump: rebuild from the mirrors
	if is_host():
		if not game.active:
			return
		camp_in -= delta
		if camp_dirty and camp_in <= 0.0:
			camp_in = CAMP_INTERVAL
			send_camp()
		snap_in -= delta
		if snap_in <= SNAP_DUE_EPSILON:
			snap_in = _next_snapshot_delay(snap_in)
			client.send_world(build_snapshot())
			_record_history()
			_flush_compass_attacks()
	elif is_guest():
		if lan_sync_pending and game.active:
			var now := Time.get_ticks_msec()
			if now >= lan_sync_deadline:
				lan_sync_pending = false
				game.exit_to_menu()
				client.failed.emit("Не удалось синхронизировать матч. Попробуйте войти в комнату ещё раз.")
				return
			if now >= lan_sync_next:
				_ask_lan_join(now)
			return
		kit_in -= delta
		if kit_in <= 0.0:
			kit_in = 0.5
			_send_kit_if_changed()
		if not game.active or game.world_paused:
			return
		_step_guest(delta)

## Host -> guests, ten times a second: phase/wallet header, every living enemy, every fighter on the field.
func build_snapshot(advance_seq := true) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u8(1)
	out.put_u8(1 if game.phase == "night" else 0)
	out.put_u16(game.night)
	out.put_float(game.phase_time)
	out.put_u16(mini(game.remaining, 65535))
	out.put_u8(mini(game.bosses_left, 255))
	out.put_u8(mini(game.mutants_left, 255))
	out.put_u64(int(game.nights.context.rng.state) if game.nights.context != null else 0)
	out.put_u32(snap_seq if advance_seq else maxi(0, snap_seq - 1))
	if advance_seq:
		snap_seq += 1
	out.put_u32(game.economy.money)
	out.put_u32(game.kills)
	out.put_u32(game.score)
	var foes: Array = []
	for e in game.enemies + game.retreats:
		if not e.proxy:
			foes.append(e)
	out.put_u16(foes.size())
	var kind_keys: Array = Rules.ENEMIES.keys()
	for e in foes:
		var flags := 0
		if e.golden:
			flags |= 1
		if e.retreating:
			flags |= ENEMY_RETREAT
		elif e.kamikaze_arming:
			flags |= ENEMY_KAMIKAZE_ARMED
		elif e.kind == ShellBoss.KIND:
			if e.strike_kind == "shell" and e.strike_time >= 0.0 and e.strike_time < ShellBoss.WINDUP:
				flags |= ENEMY_KAMIKAZE_ARMED
			if e.shell_open > 0.0:
				flags |= ENEMY_SHELL_OPEN
		var striking: bool = not e.retreating and (e.strike_time >= 0.0 or e.pinning)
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
	var units: Array = []          # [fighter, is_waiting, kind, slot] (kind: 0 squad, 1 guard, 2 waiting, 3 patrol, 4 sentry)
	for unit in game.squad.fighters:
		units.append([unit, false, 0, 65535])
	for unit in game.squad.guards:
		units.append([unit, false, 1, 65535])
	for unit in game.squad.waiting:
		units.append([unit, true, 2, 65535])
	for slot in game.camp_guards.units.size():
		var unit = game.camp_guards.units[slot]
		if unit != null:
			units.append([unit, false, 3, slot])
	for slot in game.camp_guards.sentries.size():
		var unit = game.camp_guards.sentries[slot]
		if unit != null:
			units.append([unit, false, 4, slot])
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
		if unit.sos_left > 0.0:
			flags |= 16
		if unit.role == CampGuards.ROLE and unit.down > 0.0 and is_finite(unit.down) and is_instance_valid(unit.model) and unit.model.visible:
			flags |= 8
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
		out.put_u8(int(pair[2]))
		out.put_u16(int(pair[3]))
		var role_bytes := String(unit.role).to_utf8_buffer()
		out.put_u8(mini(role_bytes.size(), 255))
		out.put_data(role_bytes.slice(0, mini(role_bytes.size(), 255)))
	# Optional tail: old clients ignore it. Waiting and open crates send a coarse preview, never the ETA.
	var supply: Dictionary = game.supply_drop.state()
	if not supply.is_empty():
		out.put_u8(SUPPLY_TAIL)
		out.put_u32(int(supply.id))
		out.put_float(float(supply.x))
		out.put_float(float(supply.z))
		out.put_float(float(supply.heading))
		out.put_float(float(supply.age))
		out.put_u8(1 if supply.opened else 0)
		out.put_float(float(supply.open_left))
	if supply.is_empty() or supply.opened:
		out.put_u8(SUPPLY_PREVIEW_TAIL)
		out.put_u8(roundi(game.supply_drop.wait_progress() * 100.0))
	var survivor = game.squad.sos_unit()
	if game.squad.uses_sos(game):
		out.put_u8(SOS_TAIL)
		out.put_u32(survivor.net_id if survivor != null else 0)
		out.put_float(survivor.at.x if survivor != null else 0.0)
		out.put_float(survivor.at.y if survivor != null else 0.0)
		out.put_float(survivor.sos_left if survivor != null else 0.0)
		out.put_u8(game.squad.sos_sent)
		out.put_u8(game.squad.sos_mask)
		out.put_float(game.squad.sos_wait)
	if not game.field_tasks.is_empty() and client != null:
		out.put_u8(FIELD_TASK_TAIL)
		for kind in ["sos", "supply"]:
			var task: Dictionary = game.field_tasks.get(kind, {})
			var who := int(task.get("who", 0))
			out.put_u32(client.me if who == 0 else who)
			out.put_float(float(task.get("left", 0.0)))
	return out.data_array

static func enemy_kind(index: int) -> String:
	var keys: Array = Rules.ENEMIES.keys()
	return str(keys[index]) if index >= 0 and index < keys.size() else "zombie"

static func weapon_id(index: int) -> String:
	var keys: Array = Rules.WEAPONS.keys()
	return str(keys[index]) if index >= 0 and index < keys.size() else "pistol"

## The snapshot frame as plain records (pure: the probe and tests read it without a game).
static func decode_snapshot(data: PackedByteArray) -> Dictionary:
	if data.size() < 34:
		return {}
	var r := StreamPeerBuffer.new()
	r.data_array = data
	if r.get_u8() != 1:
		return {}
	var snap := {
		"night_phase": r.get_u8() != 0, "night": r.get_u16(), "phase_time": r.get_float(),
		"remaining": r.get_u16(), "bosses": r.get_u8(), "mutants": r.get_u8(), "rng_state": int(r.get_u64()),
		"seq": int(r.get_u32()), "money": int(r.get_u32()),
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
			"weapon_idx": r.get_u8(), "model": "", "kind": 0, "slot": 65535, "role": ""}
		var length := r.get_u8()
		if length > 0 and r.get_available_bytes() >= length:
			var bytes: PackedByteArray = r.get_data(length)[1]
			unit.model = bytes.get_string_from_utf8()
		if r.get_available_bytes() >= 4:
			unit.kind = r.get_u8()
			unit.slot = r.get_u16()
			var role_length := r.get_u8()
			if role_length > 0 and r.get_available_bytes() >= role_length:
				var role_bytes: PackedByteArray = r.get_data(role_length)[1]
				unit.role = role_bytes.get_string_from_utf8()
		snap.fighters.append(unit)
	if r.get_available_bytes() >= 2:
		var tail := r.get_u8()
		if tail == SUPPLY_TAIL and r.get_available_bytes() >= 25:
			snap["supply"] = {"id": int(r.get_u32()), "x": r.get_float(), "z": r.get_float(),
				"heading": r.get_float(), "age": r.get_float(), "opened": r.get_u8() != 0,
				"open_left": r.get_float()}
			if r.get_available_bytes() >= 2:
				tail = r.get_u8()
			else:
				tail = 0
		if tail == SUPPLY_PREVIEW_TAIL:
			snap["supply_preview"] = minf(r.get_u8(), 94.0) / 100.0
			tail = r.get_u8() if r.get_available_bytes() > 0 else 0
		if tail == SOS_TAIL and r.get_available_bytes() >= 22:
			var id := int(r.get_u32())
			var at := Vector2(r.get_float(), r.get_float())
			var left := r.get_float()
			var sent := mini(r.get_u8(), Squad.SOS_SIGNAL_LIMIT)
			var mask := int(r.get_u8()) & ((1 << Rules.FIGHTERS.size()) - 1)
			var wait := r.get_float()
			snap["sos_progress"] = {"sent": sent, "mask": mask, "wait": clampf(wait, 0.0, 90.0) if is_finite(wait) else 28.0}
			if id > 0 and sent > 0 and at.is_finite() and Rules.WORLD.has_point(at) and left > 0.0 and left <= Squad.SOS_DURATION:
				snap["sos"] = {"id": id, "at": at, "left": left, "number": sent}
			tail = r.get_u8() if r.get_available_bytes() > 0 else 0
		if tail == FIELD_TASK_TAIL and r.get_available_bytes() >= 16:
			var jobs := {}
			for kind in ["sos", "supply"]:
				var who := int(r.get_u32())
				var seconds := r.get_float()
				if who > 0 and is_finite(seconds) and seconds > 0.0 and seconds <= float(game_task_seconds(kind)):
					jobs[kind] = {"who": who, "left": seconds}
			snap["field_tasks"] = jobs
	return snap

static func game_task_seconds(kind: String) -> float:
	return 7.0 if kind == "sos" else 3.0

func _on_world(from: int, data: PackedByteArray) -> void:
	if is_guest() and game.active and from == client.host:
		if lan_sync_pending and not lan_sync_camp_seen:
			return
		if apply_snapshot(data) and lan_sync_pending:
			lan_sync_world_seen = true

func _on_player_joined(id: int, guest_ready := false) -> void:
	if not is_host() or not game.active or (client.lan_active and not guest_ready):
		return
	# a late joiner catches up at once: the seed, the camp, and tonight if the night is already on
	send_seed(id)
	send_camp(id)
	if game.phase == "night" and game.nights.context != null:
		client.send_direct(id, CoopClient.EVENT, var_to_bytes({"e": "night_begin", "state": game.nights.state(),
			"wave": "Волна приближается · %d заражённых" % game.remaining,
			"difficulty": game.run_difficulty, "siege": game.tactical_siege,
			"remaining": game.remaining, "phase_time": game.phase_time}))
	# a reconnecting player (same device token) gets their kit back, and the purchase ledger reseeds from it
	_restore_guest_kit(id)

## LAN profiles arrive before WebRTC is established: restore only after join_ready.
func _on_profile_received(id: int) -> void:
	if not client.lan_active and is_host() and game.active:
		_restore_guest_kit(id)

func _restore_guest_kit(id: int) -> void:
	if kit_restored_for.has(id) and not client.lan_active:
		return
	var tok := client.token_of(id)
	if tok == "" or tok == client.ensure_token() or not kits_by_token.has(tok):
		return
	kit_restored_for[id] = true
	var kit: Dictionary = kits_by_token[tok]
	client.send_direct(id, CoopClient.EVENT, var_to_bytes({"e": "kit_restore", "kit": kit}))
	var ledger := _ledger_for(id)
	for wid in kit.get("weapons", []):
		(ledger.weapons as Dictionary)[str(wid)] = true
	ledger.reserves = (kit.get("reserves", {}) as Dictionary).duplicate()
	ledger.medkits = int(kit.get("medkits", 0))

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
					if _damage_allowed(from, e, msg):
						var source := Vector2.ZERO
						if e.kind == ShellBoss.KIND:
							var remote = game.coop_remotes().get(from, null)
							if remote == null or remote.dead:
								break
							source = remote.at - e.at
						game.damage_enemy(e, clampf(float(msg.get("amount", 0.0)), 0.0, 400.0), true, source)
					break
		"ammo_spent":
			if client.players.has(from) and from != client.me and game.active and _rate_ok(req_windows, from, 10):
				_host_apply_ammo_spent(from, msg)
		"req":
			_host_do_request(from, msg)

## Consumption can only decrease the requesting player's own purchased reserve.
func _host_apply_ammo_spent(from: int, msg: Dictionary) -> void:
	var id := str(msg.get("weapon", ""))
	var rounds = msg.get("rounds", 0)
	if id == "pistol" or not Rules.WEAPONS.has(id) or not (rounds is int) or rounds <= 0:
		return
	var limit := ceili(float(Rules.WEAPONS[id].size) * (1.0 + float(Rules.PERKS.mags.step) * int(Rules.PERKS.mags.max)))
	if rounds > limit:
		return
	var ledger := _ledger_for(from)
	if ledger.weapons.has(id):
		ledger.reserves[id] = maxi(0, int(ledger.reserves.get(id, 0)) - rounds)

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
			if not game.squad.uses_sos(game):
				_host_recruit(from, msg)
		"rescue_sos":
			if from != client.me and client.players.has(from) and _rate_ok(req_windows, from, 8) and id.is_valid_int():
				game.begin_field_task("sos", int(id), from)
		"revive_player":
			var token = msg.get("slot", 0)
			if from != client.me and client.players.has(from) and token is int and _rate_ok(req_windows, from, 8) and id.is_valid_int():
				approve_player_rescue(from, int(id), token)
		"revive_guard":
			if from != client.me and client.players.has(from) and _rate_ok(req_windows, from, 8) and id.is_valid_int() and int(id) > 0:
				game.revive_guard_for_guest(from, int(id))
		"supply_drop":
			if from != client.me and client.players.has(from) and _rate_ok(req_windows, from, 8) and id.is_valid_int():
				game.begin_field_task("supply", int(id), from)
		"weapon", "ammo", "armor", "medkit":
			_host_charge(from, msg)

func approve_player_rescue(rescuer: int, target: int, token: int) -> bool:
	if not is_host() or not game.active or game.world_paused or rescuer == target or token <= 0 or token > 65535:
		return false
	if not client.players.has(target) or not client.players.has(rescuer):
		return false
	var at: Vector2 = game.hero_at
	var y: float = game.hero_altitude()
	if rescuer == client.me:
		if game.hero_hp <= 0.0 or game.paused or not game.wall_ladder.is_empty():
			return false
	else:
		var remote = game.coop_remotes().get(rescuer)
		if remote == null or remote.dead or remote.state_at < 0 or remote.age > 1.0 or not remote.grounded:
			return false
		at = remote.target
		y = remote.height
	if target == client.me:
		return game.can_reach_rescue_point(at, y, game.hero_at, game.hero_altitude()) and game.apply_player_rescue(token)
	var casualty = game.coop_remotes().get(target)
	if casualty == null or not casualty.dead or casualty.age > 1.0 or casualty.wound_token != token:
		return false
	if int(player_rescue_tokens.get(target, 0)) == token or not game.can_reach_rescue_point(at, y, casualty.target, casualty.height):
		return false
	player_rescue_tokens[target] = token
	client.send_direct(target, CoopClient.EVENT, var_to_bytes({"e": "player_rescued", "token": token}))
	return true

func send_supply_bonus(to: int, id: int, coins: int, ammo_weapon: String) -> void:
	var ledger := _ledger_for(to)
	if ammo_weapon != "pistol" and Rules.WEAPONS.has(ammo_weapon) and ledger.weapons.has(ammo_weapon):
		ledger.reserves[ammo_weapon] = mini(game.reserve_cap(ammo_weapon), int(ledger.reserves.get(ammo_weapon, 0))
			+ int(Rules.WEAPONS[ammo_weapon].size) * 2)
	client.send_direct(to, CoopClient.EVENT, var_to_bytes({"e": "supply_bonus", "id": id,
		"coins": coins, "ammo_weapon": ammo_weapon}))

func _host_fail(from: int, req: int, text: String) -> void:
	client.send_direct(from, CoopClient.EVENT, var_to_bytes({"e": "req_fail", "req": req, "text": text}))

## The guest's own gear: revalidate on the host's (identical) camp and the buyer's ledger, charge the
## shared wallet, confirm. The ledger (what this guest already bought through the host) stops repeats and
## over-cap stockpiling; the vest is capped against the armor the host sees in the guest's states.
func _host_charge(from: int, msg: Dictionary) -> void:
	var action := str(msg.get("action", ""))
	var id := str(msg.get("id", ""))
	var req := int(msg.get("req", 0))
	if not _rate_ok(req_windows, from, 10):
		_host_fail(from, req, "Слишком часто")
		return
	var ledger := _ledger_for(from)
	var fail := ""
	var price := 0
	match action:
		"weapon":
			if (ledger.weapons as Dictionary).has(id):
				fail = "Уже куплено"
			elif game.camp.of("armory").destroyed():
				fail = "Оружейный пост разрушен"
			elif not (game.camp_effect("armory", "weapons", []) as Array).has(id):
				fail = "%s: нужен оружейный пост выше" % Rules.WEAPONS[id].title
			else:
				price = game.weapon_price(id)
		"ammo":
			if not (ledger.weapons as Dictionary).has(id):
				fail = "Нет такого оружия"
			elif not bool(game.camp_effect("supply", "ammo", false)):
				fail = "Пункт снабжения разрушен"
			elif int((ledger.reserves as Dictionary).get(id, 0)) >= game.reserve_cap(id):
				fail = "Запас полный"
			else:
				price = game.ammo_price(id)
		"armor":
			var remote = game.coop_remotes().get(from, null)
			var worn: float = remote.armor if remote != null else 0.0
			if not bool(game.camp_effect("supply", "armor", false)):
				fail = "Пункт снабжения разрушен"
			elif worn >= float(game.economy.config.armor_cap):
				fail = "Броня уже полная"
			else:
				price = game.economy.vest_price(float(game.camp_effect("supply", "discount", 0.0)))
		"medkit":
			if not bool(game.camp_effect("medpost", "medkits", false)):
				fail = "Медпункт разрушен"
			elif int(ledger.medkits) >= int(game.economy.config.medkit_max):
				fail = "Больше не унести"
			else:
				price = game.economy.config.medkit_price
	if fail == "" and not game.economy.can_afford(price):
		fail = "Нужно $%d" % price
	if fail != "":
		_host_fail(from, req, fail)
		return
	game.economy.spend(price)
	match action:
		"weapon":
			(ledger.weapons as Dictionary)[id] = true
			(ledger.reserves as Dictionary)[id] = int(Rules.WEAPONS[id].size) * game.economy.config.reserve_start
		"ammo":
			var cap: int = game.reserve_cap(id)
			(ledger.reserves as Dictionary)[id] = mini(cap, int((ledger.reserves as Dictionary).get(id, 0))
				+ int(Rules.WEAPONS[id].size) * game.economy.config.pack_magazines)
		"medkit":
			ledger.medkits = int(ledger.medkits) + 1
	client.send_direct(from, CoopClient.EVENT, var_to_bytes({"e": "req_ok", "req": req, "action": action, "id": id}))

## A guest walked up to a waiting survivor: the host finds it at the spot where the guest's hero actually
## stands in the host's STATE stream (the claimed position in the request is not trusted).
func _host_recruit(from: int, msg: Dictionary) -> void:
	var req := int(msg.get("req", 0))
	var at := Vector2.INF
	var remote = game.coop_remotes().get(from, null)
	if remote != null:
		at = remote.at
	else:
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

func _on_event(from: int, event: Dictionary) -> void:
	if client.legacy:
		return
	var kind := str(event.get("e", ""))
	if client.lan_active and kind in ["seed", "camp", "night_begin", "world_pause", "kit_restore", "lan_join_synced"] and from != client.host:
		return
	match kind:
		"join_ready":
			if is_host() and game.active and client.players.has(from) and from != client.me and _rate_ok(req_windows, from, 4):
				_on_player_joined(from, true)
				if game.coop_players != null:
					game.coop_players.send_now()
				if client.lan_active:
					client.send_direct(from, CoopClient.EVENT, var_to_bytes({"e": "world_pause", "on": game.world_paused}))
				client.send_direct(from, CoopClient.WORLD, build_snapshot(not client.lan_active))
				var request = event.get("lan_sync", 0)
				if client.supports_lan_join_sync(from) and request is int and request > 0:
					client.send_direct(from, CoopClient.EVENT, var_to_bytes({"e": "lan_join_synced", "lan_sync": request}))
		"lan_join_synced":
			if is_guest() and lan_sync_pending and from == client.host and event.get("lan_sync", 0) == lan_sync_request \
					and lan_sync_camp_seen and lan_sync_world_seen:
				lan_sync_pending = false
				game.ui.notice("Подключились к текущему матчу")
		"kit":
			if is_host() and event.get("kit") is Dictionary:
				var tok := str(event.get("tok", client.token_of(from)))
				if tok != "":
					kits_by_token[tok] = event.kit
		"medkit_used":
			if is_host():
				var ledger := _ledger_for(from)
				ledger.medkits = maxi(0, int(ledger.medkits) - 1)
		"world_pause":
			# Older clients still emit this when the actual host opens its menu.
			if is_guest() and from == client.host:
				game.world_paused = bool(event.get("on", false))
		"kit_restore":
			if is_guest() and event.get("kit") is Dictionary:
				game.apply_kit_restore(event.kit)
		"seed":
			if is_guest() and from == client.host:
				game.nights.new_run(int(event.get("seed", 0)))
				game.run_difficulty = Difficulty.valid_id(event.get("difficulty", Difficulty.DEFAULT))
		"night_begin":
			if is_guest() and from == client.host:
				game.apply_remote_night(event)
		"guard_assist":
			if is_guest() and from == client.host and int(event.get("night", 0)) == game.night:
				var point = event.get("at")
				if point is Vector2:
					game.show_guard_assist(int(event.get("side", -1)), point)
		"perimeter_alert":
			if is_guest() and from == client.host and int(event.get("night", 0)) == game.night:
				game.show_perimeter_alert(int(event.get("side", -1)), bool(event.get("gate", false)))
		"sos_rescued":
			if is_guest() and from == client.host and game.active:
				game.ui.notice("Выживший спасён и вступил в отряд")
		"day_begin":
			if is_guest() and from == client.host:
				var incoming := int(event.get("night", game.night))
				if bool(event.get("collapse", false)) and incoming > game.remote_dawn_seen and incoming >= game.night:
					for net_id in enemy_proxies.keys():
						_guest_enemy_dead(int(net_id), false)
				game.apply_remote_day(event)
		"camp":
			if is_guest() and event.get("snap") is Dictionary:
				game.camp.restore(event.snap)
				game.show_camp()
				if lan_sync_pending:
					lan_sync_camp_seen = true
					lan_sync_world_seen = false
				game.ui.refresh()
		"spitter_cast":
			if is_guest() and from == client.host and game.active and game.phase == "night" and int(event.get("night", 0)) == game.night:
				var origin: Variant = event.get("origin")
				var landing: Variant = event.get("landing")
				if origin is Vector3 and landing is Vector3:
					game.show_spitter_cast(int(event.get("id", 0)), origin, landing)
		"enemy_dead":
			if is_guest() and from == client.host:
				var raw_burst: Variant = event.get("burst")
				var burst := Vector3.INF
				if raw_burst is Vector3 and event.get("kind") == "zombie_kamikaze":
					burst = raw_burst
				var at := Vector2(burst.x, burst.z)
				var detonated := burst.is_finite() and Rules.WORLD.has_point(at) and absf(burst.y) < 20.0
				if detonated and game.active:
					game.show_kamikaze_burst(at, burst.y)
				if event.get("kind") == "zombie_spitter":
					game.cancel_spitter_windup(int(event.get("id", 0)))
				_guest_enemy_dead(int(event.get("id", 0)), not detonated, detonated)
		"compass_attack":
			if is_guest() and from == client.host and game.active and game.phase == "night" and int(event.get("night", 0)) == game.night:
				var points = event.get("points")
				if points is PackedVector2Array and points.size() <= MAX_COMPASS_PINGS:
					for at in points:
						game.ui.note_compass_attack(at)
		"player_rescued":
			var token = event.get("token", 0)
			if is_guest() and from == client.host and token is int:
				game.apply_player_rescue(token)
		"hero_hit":
			if is_guest() and from == client.host:
				var push := Vector2.ZERO
				var raw: Array = event.get("push", [])
				if raw.size() == 2:
					push = Vector2(float(raw[0]), float(raw[1]))
				var source = event.get("source")
				game.apply_remote_hit(float(event.get("amount", 0.0)), push, source if source is Vector2 else Vector2.INF)
		"supply_bonus":
			if is_guest() and from == client.host:
				game.apply_supply_bonus(int(event.get("id", 0)), int(event.get("coins", 0)),
					str(event.get("ammo_weapon", "")))
		"req_ok":
			if is_guest():
				game.apply_coop_purchase(str(event.get("action", "")), str(event.get("id", "")))
		"req_fail":
			if is_guest():
				game.ui.notice(str(event.get("text", "Хозяин отказал")))
		"handover":
			if is_guest() and from == client.host:
				handover_parts[int(event.get("part", 0))] = event.get("data", {})
				handover_total = int(event.get("parts", 0))
				if takeover_pending and _handover_complete():
					apply_dump(_handover_assembled())

func _guest_enemy_dead(net_id: int, hit_effect := true, vanished := false) -> void:
	var e = enemy_proxies.get(net_id, null)
	if e == null:
		return
	enemy_proxies.erase(net_id)
	game.enemies.erase(e)
	game.detection.remove(e.detection_id)
	if e.bar != null and is_instance_valid(e.bar):
		e.bar.queue_free()
		e.bar = null
	if hit_effect and not e.retreating:
		game.zombie_cue(e, "death")
		game.spark(e.at, 0.9, 0.27)
	if not vanished and e.anim != null and e.anim.has_role("dead"):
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

func apply_snapshot(data: PackedByteArray) -> bool:
	var snap := decode_snapshot(data)
	if snap.is_empty() or not game.active:
		return false
	# WORLD packets are authenticated against client.host in _on_world. Sequence
	# numbers are only comparable within that host's stream; a successor can begin at 0.
	# Rebase on the first valid packet, keeping the old mirrors available for takeover.
	if snapshot_host != client.host:
		snapshot_host = client.host
		last_seq = -1
	game.phase = "night" if snap.night_phase else "day"
	game.night = int(snap.night)
	game.phase_time = float(snap.phase_time)
	game.remaining = int(snap.remaining)
	game.bosses_left = int(snap.bosses)
	game.mutants_left = int(snap.get("mutants", 0))
	last_mutants = int(snap.get("mutants", 0))
	var seq: int = int(snap.get("seq", 0))
	var sample_interval := SNAP_INTERVAL * maxi(1, seq - last_seq) if last_seq >= 0 else SNAP_INTERVAL
	if seq >= last_seq:
		game.supply_drop.apply_state(game, snap.get("supply", {}))
		game.supply_drop.remote_wait = float(snap.get("supply_preview", -1.0))
		game.remote_sos = snap.get("sos", {})
		game.remote_field_tasks = snap.get("field_tasks", {})
		latest_sos_progress = snap.get("sos_progress", {})
	if last_seq >= 0 and seq > last_seq + 1:
		missed_snapshots += seq - last_seq - 1
	if seq > last_seq:
		last_seq = seq
	last_rng_state = int(snap.get("rng_state", 0))
	if last_rng_state != 0 and game.nights.context != null:
		game.nights.context.rng.state = last_rng_state   # kept in step, so a takeover rolls the same packs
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
			_update_enemy_proxy(e, rec, sample_interval)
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

	return true

func _spawn_enemy_proxy(rec: Dictionary, proxy := true) -> void:
	var kind := enemy_kind(int(rec.kind_idx))
	var p: Dictionary = Rules.ENEMIES[kind]
	var e = game.get_script().Enemy.new()
	e.net_id = int(rec.id)
	e.proxy = proxy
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
	e.node = game.take_enemy_body(kind, e.at, e.floor_height, e.net_yaw, e.speed, e.step)
	e.anim = e.node.get_node_or_null(^"CrowdAnimator") as CrowdAnimator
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
	if proxy:
		_mark_retreat_proxy(e, int(rec.flags))
		if kind == ShellBoss.KIND:
			var flags := int(rec.flags)
			e.shell_open = 1.0 if not e.retreating and flags & ENEMY_SHELL_OPEN != 0 else 0.0
			game.show_shell_state(e, not e.retreating and flags & ENEMY_KAMIKAZE_ARMED != 0, e.shell_open > 0.0)
		elif not e.retreating and int(rec.flags) & ENEMY_KAMIKAZE_ARMED != 0:
			game.set_kamikaze_arming(e, true)
	elif kind == ShellBoss.KIND:
		game.show_shell_state(e, false, false)
	if p.get("boss", false) and not e.retreating:
		game.ui.notice("%s вышел на лагерь" % p.get("title", "Босс"))

## Keep the network sample separate from the rendered/predicted position; predicted targets would
## feed back into the next velocity estimate and alternate between overshooting and braked steps.
static func _enemy_sample(e, target: Vector2, interval: float) -> void:
	var previous_sample: Vector2 = e.net_target
	e.net_vel = ((target - previous_sample) / maxf(SNAP_INTERVAL, interval)).limit_length(ENEMY_MAX_VISUAL_SPEED)
	e.net_target = target
	e.net_age = 0.0

func _update_enemy_proxy(e, rec: Dictionary, interval: float) -> void:
	_enemy_sample(e, Vector2(float(rec.x), float(rec.z)), interval)
	e.net_yaw = float(rec.yaw)
	e.floor_height = float(rec.floor)
	e.max_hp = float(rec.max_hp)
	e.hp = e.max_hp * float(rec.hp_share) / 255.0
	e.armor = e.max_armor * float(rec.armor_share) / 255.0
	game.show_enemy_bar(e)
	var flags := int(rec.flags)
	_mark_retreat_proxy(e, flags)
	if e.kind == ShellBoss.KIND:
		var opened: bool = not e.retreating and flags & ENEMY_SHELL_OPEN != 0
		var winding: bool = not e.retreating and flags & ENEMY_KAMIKAZE_ARMED != 0
		e.shell_open = 1.0 if opened else 0.0
		game.show_shell_state(e, winding, opened)
	var arming: bool = e.kind != ShellBoss.KIND and not e.retreating and flags & ENEMY_KAMIKAZE_ARMED != 0
	if arming != e.kamikaze_arming:
		game.set_kamikaze_arming(e, arming)
	if not arming and flags & 2 != 0 and e.anim != null:
		var role: String = ANIM_ROLES[(flags >> 2) & 7]
		if role != "" and e.strike_move != role and e.anim.has_role(role):
			e.anim.play(role)
		e.strike_move = role

func _mark_retreat_proxy(e, flags: int) -> void:
	if flags & ENEMY_RETREAT == 0 or e.retreating:
		return
	e.retreating = true
	e.strike_move = ""
	game.detection.remove(e.detection_id)
	e.detection_id = 0
	if is_instance_valid(e.bar):
		e.bar.queue_free()
	e.bar = null

func _remove_enemy_proxy(net_id: int) -> void:
	var e = enemy_proxies.get(net_id, null)
	if e == null:
		return
	enemy_proxies.erase(net_id)
	game.enemies.erase(e)
	game.retreats.erase(e)
	game.detection.remove(e.detection_id)
	if e.bar != null and is_instance_valid(e.bar):
		e.bar.queue_free()
	game.release_enemy(e.kind, e.node)

# ---------------------------------------------------------------- host migration (handover dump + takeover)

## The leaving host broadcasts its whole authoritative state (in parts, under the relay size limit) before
## its leave frame; the successor applies it the moment the relay names it host. An abrupt disconnect sends
## nothing: the successor then reconstructs from its mirrors after a short grace period.
func _on_leaving() -> void:
	if is_host() and game.active and client.players.size() > 1:
		for event in build_handover_parts():
			client.send_event(event)

func build_handover_parts() -> Array:
	var foes: Array = []
	for e in game.enemies + game.retreats:
		if e.proxy:
			continue
		foes.append([e.net_id, e.kind, e.at.x, e.at.y,
			e.node.rotation.y if is_instance_valid(e.node) else 0.0, e.floor_height,
			e.hp, e.max_hp, e.armor, e.max_armor, e.step, e.speed, e.damage,
			1 if e.golden else 0, e.ai_target.x, e.ai_target.y, e.flank,
			e.strike_time, e.strike_kind, e.strike_move, e.hold, e.attack,
			e.retreating, e.exit_goal.x, e.exit_goal.y, e.exit_time, e.assault_segment, e.shell_open])
	var units: Array = []
	for unit in game.squad.fighters:
		units.append(_handover_fighter(unit, 0, 65535))
	for unit in game.squad.guards:
		units.append(_handover_fighter(unit, 1, 65535))
	for unit in game.squad.waiting:
		units.append(_handover_fighter(unit, 2, 65535))
	for slot in game.camp_guards.units.size():
		if game.camp_guards.units[slot] != null:
			units.append(_handover_fighter(game.camp_guards.units[slot], 3, slot))
	for slot in game.camp_guards.sentries.size():
		if game.camp_guards.sentries[slot] != null:
			units.append(_handover_fighter(game.camp_guards.sentries[slot], 4, slot))
	var night_state: Dictionary = game.nights.state()
	night_state["rng"] = int(game.nights.context.rng.state) if game.nights.context != null else 0
	var meta := {
		"phase": {"remaining": game.remaining, "bosses": game.bosses_left, "mutants": game.mutants_left,
			"boss_at": game.boss_at, "mutant_at": game.mutant_at, "pack_left": game.pack_left,
			"spawn_delay": game.spawn_delay, "spawn_interval": game.spawn_interval,
			"group_left": game.group_left, "group_edge": game.group_edge, "group_along": game.group_along,
			"spawn_sides": Array(game.spawn_sides), "pack_from": [game.pack_from.x, game.pack_from.y],
			"dawn_perk_delay": 0.0, "group_assault": game.group_assault,
			"defense_kills": Array(game.defense_kills), "defense_intact": game.defense_intact,
			"group_number": game.group_number, "group_alerted": game.group_alerted, "siege": game.tactical_siege.duplicate(), "spitter_spawned": game.spitter_spawned, "shell_spawned": game.shell_spawned},
		"night": night_state, "difficulty": game.run_difficulty, "camp": game.camp.snapshot(), "money": game.economy.money,
		"totals": game.economy.totals.duplicate(), "kills": game.kills, "score": game.score,
		"next_enemy": game.next_enemy_id,
		"supply": game.supply_drop.state(), "supply_rng": game.supply_drop.rng.state,
		"supply_remaining": game.supply_drop.remaining, "supply_serial": game.supply_drop.serial,
		"supply_wait_total": game.supply_drop.wait_total, "sos_wait": game.squad.sos_wait,
		"sos_sent": game.squad.sos_sent, "sos_mask": game.squad.sos_mask}
	var parts: Array = []
	var foe_parts: int = maxi(1, ceili(float(foes.size()) / 20.0))
	var unit_parts: int = maxi(1, ceili(float(units.size()) / 6.0))
	var total: int = maxi(foe_parts, unit_parts)
	for i in total:
		var data: Dictionary = meta.duplicate() if i == 0 else {}
		data["enemies"] = foes.slice(i * 20, (i + 1) * 20)
		data["fighters"] = units.slice(i * 6, (i + 1) * 6)
		parts.append({"e": "handover", "part": i, "parts": total, "data": data})
	return parts

func _handover_fighter(unit, kind: int, slot: int) -> Dictionary:
	return {"id": unit.net_id, "kind": kind, "slot": slot, "role": unit.role,
		"spec": unit.spec.duplicate(), "at": [unit.at.x, unit.at.y], "floor": unit.floor_height,
		"heading": [unit.heading.x, unit.heading.y], "hp": unit.hp, "armor": unit.armor,
		"down": unit.down, "discovered": unit.discovered, "has_bar": unit.bar != null,
		"sos_left": unit.sos_left, "escort_player": unit.escort_player,
		"post": [unit.post.x, unit.post.y] if unit.post.is_finite() else []}

func _handover_complete() -> bool:
	return handover_total > 0 and handover_parts.size() >= handover_total

func _handover_assembled() -> Dictionary:
	var data: Dictionary = (handover_parts.get(0, {}) as Dictionary).duplicate()
	var foes: Array = []
	var units: Array = []
	for i in handover_total:
		var part: Dictionary = handover_parts.get(i, {})
		foes.append_array(part.get("enemies", []))
		units.append_array(part.get("fighters", []))
	data["enemies"] = foes
	data["fighters"] = units
	return data

func _on_host_changed(id: int) -> void:
	if id != client.me or game == null or not game.active:
		return
	takeover_pending = true
	takeover_deadline = Time.get_ticks_msec() + 1200
	if _handover_complete():
		apply_dump(_handover_assembled())

## The successor rebuilds the authoritative simulation: from the dump when it arrived, else from its mirrors.
func apply_dump(data: Dictionary) -> void:
	for id in enemy_proxies.keys():
		_remove_enemy_proxy(int(id))
	for id in fighter_proxies.keys():
		var unit = fighter_proxies[id]
		if is_instance_valid(unit) and is_instance_valid(unit.model):
			unit.model.queue_free()
	fighter_proxies.clear()
	fighter_meta.clear()
	var max_enemy := 0
	for arr in data.get("enemies", []):
		var rec := {"id": int(arr[0]), "kind_idx": Rules.ENEMIES.keys().find(str(arr[1])),
			"x": float(arr[2]), "z": float(arr[3]), "yaw": float(arr[4]), "floor": float(arr[5]),
			"max_hp": float(arr[7]), "step": float(arr[10]),
			"hp_share": int(clampf(float(arr[6]) / maxf(float(arr[7]), 1.0), 0.0, 1.0) * 255.0),
			"armor_share": int(clampf(float(arr[8]) / maxf(float(arr[9]), 1.0), 0.0, 1.0) * 255.0) if float(arr[9]) > 0.0 else 0,
			"flags": int(arr[13]) & 1}
		_spawn_enemy_proxy(rec, false)
		var e = enemy_proxies.get(int(arr[0]), game.enemies.back())
		e.hp = float(arr[6])
		e.armor = float(arr[8])
		e.speed = float(arr[11])
		e.damage = float(arr[12])
		e.ai_target = Vector2(float(arr[14]), float(arr[15]))
		e.ai_decisions = 1
		e.flank = float(arr[16])
		e.strike_time = float(arr[17])
		e.strike_kind = str(arr[18])
		e.strike_move = str(arr[19])
		if e.strike_kind == "kamikaze" and e.strike_time >= 0.0:
			game.set_kamikaze_arming(e, true)
		if e.kind == ShellBoss.KIND:
			e.shell_open = clampf(float(arr[27]), 0.0, ShellBoss.OPEN) if arr.size() >= 28 else 0.0
			var winding: bool = e.strike_kind == "shell" and e.strike_time >= 0.0 and e.strike_time < ShellBoss.WINDUP
			game.show_shell_state(e, winding, e.shell_open > 0.0)
		e.hold = float(arr[20])
		e.attack = float(arr[21])
		if arr.size() >= 27:
			e.assault_segment = str(arr[26])
		if arr.size() >= 26 and bool(arr[22]):
			game.begin_enemy_retreat(e)
			e.exit_goal = Vector2(float(arr[23]), float(arr[24]))
			e.exit_time = clampf(float(arr[25]), 0.0, 24.0)
		max_enemy = maxi(max_enemy, int(arr[0]))
	var max_fighter := 0
	for fd in data.get("fighters", []):
		var heading := Vector2(float(fd.heading[0]), float(fd.heading[1]))
		if heading.is_zero_approx():
			heading = Vector2.UP
		var unit = game.squad.make_fighter(game, (fd.spec as Dictionary).duplicate(),
			Vector2(float(fd.at[0]), float(fd.at[1])), float(fd.floor), heading)
		unit.net_id = int(fd.id)
		unit.role = str(fd.role)
		unit.hp = float(fd.hp)
		unit.armor = float(fd.armor)
		unit.down = float(fd.down)
		unit.sos_left = float(fd.get("sos_left", 0.0))
		unit.escort_player = int(fd.get("escort_player", 0))
		if unit.sos_left > 0.0:
			game.squad.show_wound(unit, true)
		unit.discovered = bool(fd.discovered)
		if (fd.post as Array).size() == 2:
			unit.post = Vector2(float(fd.post[0]), float(fd.post[1]))
		if bool(fd.has_bar):
			unit.bar = StatusBar.attach(unit.model, 2.08)
			game.squad.show_bar(unit)
		_place_fighter(unit, int(fd.kind), int(fd.slot))
		if unit.role == CampGuards.ROLE and unit.down > 0.0 and is_finite(unit.down):
			game.squad.show_wound(unit, true)
		max_fighter = maxi(max_fighter, int(fd.id))
	game.squad.sos_wait = float(data.get("sos_wait", 28.0))
	game.squad.sos_sent = int(data.get("sos_sent", 0))
	game.squad.sos_mask = int(data.get("sos_mask", 0))
	var phase: Dictionary = data.get("phase", {})
	game.remaining = int(phase.get("remaining", game.remaining))
	game.bosses_left = int(phase.get("bosses", game.bosses_left))
	game.mutants_left = int(phase.get("mutants", game.mutants_left))
	game.boss_at = int(phase.get("boss_at", 0))
	game.mutant_at = int(phase.get("mutant_at", 0))
	game.pack_left = int(phase.get("pack_left", 0))
	# Legacy handovers may include a delay; it no longer gates perk selection.
	game.spawn_delay = float(phase.get("spawn_delay", 0.65))
	game.spawn_interval = float(phase.get("spawn_interval", 1.0))
	game.group_left = int(phase.get("group_left", 0))
	game.group_edge = int(phase.get("group_edge", 0))
	game.group_along = float(phase.get("group_along", 0.0))
	game.group_assault = str(phase.get("group_assault", ""))
	game.group_number = int(phase.get("group_number", -1))
	game.group_alerted = bool(phase.get("group_alerted", false))
	game.set_tactical_siege(phase.get("siege", []))
	game.defense_intact = int(phase.get("defense_intact", 0)) & 15
	game.defense_kills.fill(0)
	var defense_data: Variant = phase.get("defense_kills", [])
	if defense_data is Array and defense_data.size() == 4:
		for side in 4:
			game.defense_kills[side] = clampi(int(defense_data[side]), 0, game.DEFENSE_MIN_KILLS)
	game.spitter_spawned = bool(phase.get("spitter_spawned", false))
	game.shell_spawned = bool(phase.get("shell_spawned", false))
	if phase.has("spawn_sides"):
		var sides: Array[int] = []
		for s in phase.spawn_sides:
			sides.append(int(s))
		if not sides.is_empty():
			game.spawn_sides = sides
	if (phase.get("pack_from", []) as Array).size() == 2:
		game.pack_from = Vector2(float(phase.pack_from[0]), float(phase.pack_from[1]))
	var night_state: Dictionary = (data.get("night", {}) as Dictionary).duplicate()
	game.run_difficulty = Difficulty.valid_id(data.get("difficulty", game.run_difficulty))
	game.nights.apply_state(night_state)
	if game.nights.context != null and int(night_state.get("rng", 0)) != 0:
		game.nights.context.rng.state = int(night_state.rng)
	if game.nights.context != null:
		game.night_mods = Difficulty.apply(game.nights.context.values, game.run_difficulty)
	game.economy.money = int(data.get("money", game.economy.money))
	game.economy.totals = (data.get("totals", {}) as Dictionary).duplicate()
	game.kills = int(data.get("kills", game.kills))
	game.score = int(data.get("score", game.score))
	if data.get("camp") is Dictionary:
		game.camp.restore(data.camp)
		game.show_camp()
	if data.get("supply") is Dictionary:
		game.supply_drop.apply_state(game, data.supply, false)
		game.supply_drop.rng.state = int(data.get("supply_rng", game.supply_drop.rng.state))
		game.supply_drop.remaining = clampf(float(data.get("supply_remaining", 70.0)), 0.0, 145.0)
		game.supply_drop.wait_total = clampf(float(data.get("supply_wait_total", game.supply_drop.remaining)), 1.0, 145.0)
		game.supply_drop.serial = maxi(game.supply_drop.serial, int(data.get("supply_serial", 0)))
	game.next_enemy_id = maxi(int(data.get("next_enemy", 1)), max_enemy + 1)
	next_fighter_id = max_fighter + 1
	game.world_paused = false
	send_world_pause(false)
	takeover_pending = false
	handover_parts.clear()
	handover_total = 0

## No dump (the old host vanished): turn the mirrors themselves into the simulation, specs rebuilt by role.
func reconstruct_takeover() -> void:
	# A mirror never resumes autonomous damage from a visual-only attack.
	game.clear_spitter_casts()
	for e in enemy_proxies.values():
		e.proxy = false
		if e.kind == "zombie_spitter":
			game.spitter_spawned = true
		elif e.kind == ShellBoss.KIND:
			game.shell_spawned = true
			game.show_shell_state(e, false, e.shell_open > 0.0)
		var p: Dictionary = Rules.ENEMIES[e.kind]
		var index: int = game.night - 1
		e.speed = (float(p.speed) + index * float(p.speed_step)) * (1.0 + minf(0.28, index * 0.018)) \
			/ 40.0 * float(game.night_mods.enemy_speed)
		e.damage = float(p.damage) * (1.0 + maxi(0, game.night - 3) * 0.045)
		e.strike_duration = float(p.get("strike", game.get_script().STRIKE_DURATION))
		e.strike_impact = float(p.get("impact", game.get_script().STRIKE_IMPACT))
		# A visible fuse can still finish after an abrupt host loss; without a timer sample restart the fuse fairly.
		e.strike_time = 0.0 if e.kamikaze_arming else -1.0
		e.strike_kind = "kamikaze" if e.kamikaze_arming else ""
		e.strike_structure = ""
		e.strike_segment = ""
		e.strike_player = 0
		e.strike_fighter = null
		game.restore_siege_charge(e)
		e.pinning = false
		e.hold = 0.0
		e.windup = false
		e.jump_cooldown = 0.0
		e.attack = 0.0
		e.ai_timer = 0.0
		e.ai_decisions = 0
		e.ai_target = e.at
		e.detour_path.clear()
		e.detour = Vector2.ZERO
		e.detour_time = 0.0
		e.stuck = 0.0
		if e.retreating:
			game.begin_enemy_retreat(e)
		game.next_enemy_id = maxi(game.next_enemy_id, e.net_id + 1)
	game.squad.sos_wait = float(latest_sos_progress.get("wait", 28.0))
	game.squad.sos_sent = int(latest_sos_progress.get("sent", 0))
	game.squad.sos_mask = int(latest_sos_progress.get("mask", 0))
	var converted := fighter_proxies.duplicate()
	fighter_proxies.clear()
	for id in converted:
		var unit = converted[id]
		var meta: Dictionary = fighter_meta.get(id, {})
		unit.spec = _fighter_full_spec(unit, meta)
		unit.cooldown = 0.0
		unit.search_delay = 0.0
		unit.obscured = 0.0
		unit.recoil = 0.0
		unit.strike = -1.0
		unit.pace = 0.0
		unit.last_home = Vector2.INF
		unit.path.clear()
		unit.path_goal = Vector2.INF
		unit.enemy = null
		unit.returning = false
		unit.exit_route.clear()
		if bool(meta.get("down", false)) and int(meta.get("kind", 0)) == 0:
			unit.down = Rules.FIGHTER_RESPAWN
		if bool(meta.get("wounded", false)):
			unit.down = CampGuards.RESCUE_WINDOW * 0.5 # fallback takeover; full handover carries the exact timer
		if int(meta.get("kind", 0)) == 2:
			unit.discovered = bool(meta.get("discovered", false))
			if bool(meta.get("sos", false)):
				unit.sos_left = float(game.remote_sos.get("left", 0.0))
		if int(meta.get("kind", 0)) == 3:
			unit.route_index = int(meta.get("slot", 0))
			game.camp_guards.route = game.camp_config.patrol_route(game.camp.camp_level)
			unit.post = game.camp_guards.patrol_point(unit.route_index)
			unit.stationed = false
		if int(meta.get("kind", 0)) == 4:
			unit.stationed = true
		if is_instance_valid(unit.model):
			unit.model.visible = not bool(meta.get("down", false)) or bool(meta.get("wounded", false)) \
				or (int(meta.get("kind", 0)) == 2 and bool(meta.get("discovered", false)))
		_place_fighter(unit, int(meta.get("kind", 0)), int(meta.get("slot", 65535)))
		next_fighter_id = maxi(next_fighter_id, int(id) + 1)
	fighter_meta.clear()
	game.mutants_left = last_mutants
	game.spawn_delay = 0.65
	game.group_left = 0
	game.group_number = -1
	game.group_assault = ""
	game.pack_left = 0
	var permitted: Array[int] = [0, 1, 2, 3]
	var side_count := clampi(int(game.night_mods.get("spawn_sides", 4)), 1, 4)
	if side_count < 4:
		# In an abrupt migration the old group coordinates are unavailable. Rebuild a stable allowed pair.
		var rng := RandomNumberGenerator.new()
		rng.seed = game.nights.context.seed_value if game.nights.context != null else game.night
		while permitted.size() > side_count:
			permitted.remove_at(rng.randi_range(0, permitted.size() - 1))
	game.spawn_sides = permitted
	game.group_edge = permitted[0]
	game.group_along = 0.0
	game.reconcile_siege_takeover()
	# No dump can lose a cleared boss; never replay its scheduled slot after the arrival beat.
	if game.phase == "night" and game.night == ShellBoss.NIGHT and WaveClock.progress(game.night, game.phase_time) >= ShellBoss.ARRIVAL:
		game.shell_spawned = true
	if game.phase == "night":
		game.start_group()
	game.world_paused = false
	send_world_pause(false)
	takeover_pending = false
	handover_parts.clear()
	handover_total = 0

func _place_fighter(unit, kind: int, slot: int) -> void:
	match kind:
		2:
			game.squad.waiting.append(unit)
		1:
			game.squad.guards.append(unit)
		3:
			while game.camp_guards.units.size() <= slot:
				game.camp_guards.units.append(null)
			game.camp_guards.units[slot] = unit
		4:
			while game.camp_guards.sentries.size() <= slot:
				game.camp_guards.sentries.append(null)
			game.camp_guards.sentries[slot] = unit
		_:
			game.squad.fighters.append(unit)

## The full spec a mirrored fighter had on the host, rebuilt from its role and model (reconstruction path).
func _fighter_full_spec(unit, meta: Dictionary) -> Dictionary:
	var kind: int = int(meta.get("kind", 0))
	var slot: int = int(meta.get("slot", 65535))
	var role: String = str(meta.get("role", unit.role))
	if kind == 3:
		var spec: Dictionary = game.camp_config.guard_stats.duplicate()
		spec.model = unit.spec.model
		if game.camp_config.guard_names.size() > 0:
			spec.name = game.camp_config.guard_names[posmod(slot, game.camp_config.guard_names.size())]
		return spec
	if kind == 4:
		var spec: Dictionary = game.camp_config.guard_stats.duplicate()
		spec.model = unit.spec.model
		spec.name = "Часовой на вышке"
		spec.range = game.camp_config.sentry_range
		return spec
	if role == "follower":
		for option in Rules.FIGHTERS:
			if str(option.model) == str(unit.spec.model):
				return option.duplicate()
		return (Rules.FIGHTERS[0] as Dictionary).duplicate()
	var spec: Dictionary = Survivors.GUARD_STATS.duplicate()
	spec.model = unit.spec.model
	spec.name = Survivors.ROLES.get(role, {}).get("title", role)
	return spec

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
		"waiting": false, "discovered": false, "kind": int(rec.get("kind", 0)),
		"slot": int(rec.get("slot", 65535)), "role": str(rec.get("role", ""))}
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
	meta.kind = int(rec.get("kind", 0))
	meta.slot = int(rec.get("slot", 65535))
	meta.role = str(rec.get("role", ""))
	meta.wounded = meta.down and (int(rec.flags) & 8 != 0) and meta.kind in [3, 4]
	meta.sos = int(rec.flags) & 16 != 0 and meta.kind == 2
	unit.role = meta.role
	unit.down = 1.0 if meta.wounded else 0.0 # guest uses the host flag, never a local bleed-out clock
	game.squad.show_wound(unit, meta.wounded or meta.sos)
	unit.floor_height = float(rec.floor)
	unit.hp = unit.max_hp * float(rec.hp_share) / 255.0
	unit.armor = unit.max_armor * float(rec.armor_share) / 255.0
	game.squad.show_bar(unit)
	fighter_meta[unit.net_id] = meta

## Bound both prediction during a stalled socket and corrections after a missed snapshot.
static func _step_enemy_visual(e, delta: float) -> void:
	e.net_age = minf(float(e.net_age) + delta, ENEMY_PREDICT_TIME)
	var target: Vector2 = e.net_target + e.net_vel * e.net_age
	var at: Vector2 = e.at
	var blended := at.lerp(target, 1.0 - exp(-delta * 12.0))
	e.at = at.move_toward(blended, delta * ENEMY_MAX_VISUAL_SPEED)

## Per-frame glide towards the newest snapshot (the RemotePlayers pattern, for the host's whole cast).
func _step_guest(delta: float) -> void:
	for e in enemy_proxies.values():
		var previous: Vector2 = e.at
		_step_enemy_visual(e, delta)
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
		var visible: bool = not meta.down or bool(meta.get("wounded", false))
		if meta.waiting:
			meta.discovered = meta.discovered or (game.phase == "day"
				and unit.at.distance_squared_to(game.hero_at) < 64.0
				and absf(game.hero_altitude() - unit.floor_height) <= 0.65)
			visible = visible and (meta.discovered or bool(meta.get("sos", false)))
		unit.model.visible = visible
		fighter_meta[id] = meta
