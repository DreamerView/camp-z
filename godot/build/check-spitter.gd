extends SceneTree

const Cast = preload("res://scripts/night/spitter_cast.gd")
const Director = preload("res://scripts/night/wave_director.gd")
const Rules = preload("res://scripts/rules.gd")
const CampState = preload("res://scripts/camp/camp_state.gd")

class Peer:
	extends CoopClient
	var other: Peer
	func send_binary(kind: int, data: PackedByteArray, _target := "") -> void:
		if kind == EVENT and is_instance_valid(other):
			var event: Variant = bytes_to_var(data)
			if event is Dictionary:
				other.event_received.emit(me, event)
	func send_direct(id: int, kind: int, data: PackedByteArray) -> void:
		if is_instance_valid(other) and id == other.me:
			send_binary(kind, data)

var failed := false

func _initialize() -> void:
	verify.call_deferred()

func expect(ok: bool, reason: String) -> void:
	if not ok:
		printerr("FAIL spitter: " + reason)
		failed = true

func make_peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name":"Host", "hero":"engineer"},2: {"name":"Guest", "hero":"engineer"}}
	root.add_child(p)
	return p

func make_game(peer: Peer = null):
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	if peer != null:
		game.join_coop(peer)
	game.start_game()
	game.tutorial = null
	game.set_physics_process(false)
	game.sound_on = false
	return game

func night_at(game, n: int) -> void:
	game.reset_nights()
	game.night = n
	game.phase = "day"
	game.nights.force(PackedStringArray(["normal"]))
	game.start_night()

func verify() -> void:
	seed(66001)
	var game = make_game()
	night_at(game, 5)
	game.phase_time = 1.0
	for i in 60:
		expect(game.wave_kind() != Cast.KIND, "no spitter in early nights")
	night_at(game, 6)
	game.phase_time = Director.duration(6) - 22.0
	expect(game.wave_kind() == Cast.KIND, "one ordinary spawn slot becomes the spitter")
	for i in 60:
		expect(game.wave_kind() != Cast.KIND, "one spitter total in this wave")
	var aim := Vector2(Rules.CAMP_AT.x, game.camp_plate().end.y + 8.0)
	var e = game.spawn_enemy(Cast.KIND, aim + Vector2(6.0, 0.0))
	game.place_hero(aim)
	e.attack = 0.0
	game.hero_hp = game.hero_max_hp
	game.invincible = 0.0
	var hp: float = game.hero_hp
	game.step_enemies(0.05)
	expect(game.spitter_casts.has(e.net_id), "normal enemy simulation begins the ranged windup")
	var cast: Cast = game.spitter_casts[e.net_id]
	expect(cast.landing == Vector3(aim.x, 0.0, aim.y), "fixed original ground target")
	game.step_spitter_casts(Cast.WINDUP - 0.02)
	expect(game.hero_hp == hp and cast.ring.visible and not cast.glob.visible, "warning does not damage")
	game.step_spitter_casts(0.03)
	expect(cast.glob.visible and game.hero_hp == hp, "projectile travels before the hit")
	game.place_hero(aim + Vector2(2.0, 0.0))
	game.step_spitter_casts(Cast.FLIGHT + 0.05)
	expect(cast.pool.visible and game.hero_hp == hp, "dodging the fixed target avoids all damage")
	game.place_hero(aim)
	game.hero_floor = 2.5
	game.step_spitter_casts(0.05)
	expect(game.hero_hp == hp, "acid does not reach another floor")
	game.hero_floor = 0.0
	game.step_spitter_casts(0.05)
	expect(game.hero_hp < hp and is_equal_approx(game.hero_hp, hp - e.damage), "puddle damages only on its floor")
	var after: float = game.hero_hp
	game.invincible = 0.0
	game.step_spitter_casts(0.7)
	expect(game.hero_hp == after, "one hit per patch, not repeated frame damage")
	game.step_spitter_casts(Cast.PUDDLE)
	expect(game.spitter_casts.is_empty(), "old acid has fully expired")
	expect(game.start_spitter_cast(e, aim, 2.5), "actual elevated target can be marked")
	cast = game.spitter_casts[e.net_id]
	expect(is_equal_approx(cast.ring.position.y, 2.56), "deck warning has actual selected height")
	game.damage_enemy(e, e.hp + e.armor + 1.0, true)
	expect(game.spitter_casts.is_empty(), "killing the spitter interrupts windup")
	var next = game.spawn_enemy(Cast.KIND, aim + Vector2(6.0, 0.0))
	expect(game.start_spitter_cast(next, aim, 0.0), "independent ability works after cancel")
	game.reset_nights()
	expect(game.spitter_casts.is_empty() and not game.spitter_spawned, "dawn/run reset clears stain and wave budget")
	game.gold = 10000
	expect(game.upgrade_structure(CampState.FENCE), "upgrade real perimeter for deck validation")
	game.camp.step(150.0)
	game.show_camp()
	expect(not game.camp_model.catwalks.is_empty(), "physical camp generated raised catwalk routes")
	if not game.camp_model.catwalks.is_empty():
		var route: Dictionary = game.camp_model.catwalks[0]
		var at: Vector2 = (route.deck as Rect2).get_center()
		var deck_y: float = game.camp_model.walkway_floor(route, at)
		expect(deck_y > 0.65 and is_equal_approx(game.spitter_target_floor(at, deck_y + 0.14), deck_y), "remote interpolated deck sample maps to real Camp surface")
		expect(game.spitter_target_floor(at, 0.0) < deck_y - 0.40, "ground player below deck maps to ground")
	game.queue_free()
	await process_frame
	var host_peer := make_peer(1)
	var guest_peer := make_peer(2)
	host_peer.other = guest_peer
	guest_peer.other = host_peer
	var guest = make_game(guest_peer)
	var host = make_game(host_peer)
	night_at(host, 6)
	var remote_enemy = host.spawn_enemy(Cast.KIND, aim + Vector2(6.0, 0.0))
	guest.place_hero(aim)
	guest.hero_hp = guest.hero_max_hp
	hp = float(guest.hero_hp)
	expect(host.start_spitter_cast(remote_enemy, aim, 0.0), "host can cast")
	expect(guest.spitter_casts.has(remote_enemy.net_id), "guest sees host broadcast")
	guest.coop_world._on_event(3, {"e":"spitter_cast","night":6,"id":393,"origin":Vector3(aim.x, 1, aim.y),"landing":Vector3(aim.x, 0, aim.y)})
	expect(not guest.spitter_casts.has(393), "non-host cast event is rejected")
	guest.step_spitter_casts(Cast.WINDUP + Cast.FLIGHT + 0.1)
	expect(guest.hero_hp == hp, "guest visual cannot apply autonomous damage")
	guest.invincible = 0.0
	guest.coop_world._on_event(3, {"e": "hero_hit", "amount": 5.0, "push": [0.0, 0.0]})
	expect(guest.hero_hp == hp, "only host can deliver damage to guest")
	host.coop_world.send_hero_hit(2, 5.0, Vector2.ZERO)
	expect(is_equal_approx(guest.hero_hp, hp - 5.0), "authoritative packet applies to guest")
	host.spitter_spawned = true
	expect(bool(host.coop_world.build_handover_parts()[0].data.phase.spitter_spawned), "graceful handover preserves the spawn quota")
	if failed:
		quit(1)
		return
	print("PASS spitter: night scheduling, true AI windup, readable travel, dodge, exact floor, one hit, expiry, interrupt, co-op mirror and quota")
	quit()
