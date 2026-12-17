extends SceneTree
const Shell = preload("res://scripts/night/shell_boss.gd")
const Director = preload("res://scripts/night/wave_director.gd")
const Rules = preload("res://scripts/rules.gd")
var failures := 0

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

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL shell: " + why)

func make_game(peer: Peer = null):
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	if peer != null:
		game.join_coop(peer)
	game.start_game()
	game.set_physics_process(false)
	game.tutorial = null
	game.sound_on = false
	return game

func night_at(game, n: int, rolled := "normal") -> void:
	game.clear_field()
	game.reset_nights()
	game.night = n
	game.phase = "day"
	game.nights.force(PackedStringArray([rolled]))
	game.start_night()

func count(game, kind: String) -> int:
	var n := 0
	for e in game.enemies:
		if e.kind == kind:
			n += 1
	return n

func at_progress(game, progress: float) -> void:
	game.phase_time = Director.duration(game.night) * (1.0 - progress)
	game.step_phase(0.05)

func make_peer(id: int) -> Peer:
	var p := Peer.new()
	p.me = id
	p.host = 1
	p.room_started = true
	p.players = {1: {"name":"Host", "hero":"engineer"},2: {"name":"Guest", "hero":"engineer"}}
	root.add_child(p)
	return p

func shoot_test(game, e, direction: Vector2) -> float:
	var before: float = e.hp
	var p = game.get_script().Projectile.new()
	p.at = Vector3(e.at.x + direction.x * 2.0, e.floor_height + 0.9, e.at.y + direction.y * 2.0)
	p.velocity = Vector3(-direction.x, 0.0, -direction.y) * 26.0
	p.damage = 20.0
	p.by_player = true
	p.life = 0.5
	game.projectiles.append(p)
	game.step_projectiles(0.11)
	return before - e.hp

func run() -> void:
	seed(5928)
	var game = make_game()
	for n in [3, 6]:
		night_at(game, n)
		at_progress(game, 0.53)
		check(count(game, "tank") == 1 and count(game, Shell.KIND) == 0, "tank schedule intact on wave " + str(n))
	night_at(game, 5)
	at_progress(game, 0.32)
	check(count(game, Shell.KIND) == 0, "first gameplay minutes unchanged")
	at_progress(game, 0.35)
	check(count(game, Shell.KIND) == 1 and count(game, "tank") == 0, "one ordinary wave-five signature boss")
	for i in 30:
		game.step_phase(0.13)
	check(count(game, Shell.KIND) == 1, "normal repeated ticks cannot spawn another")
	night_at(game, 5)
	# Inject only the vanilla mutant quota, retaining native scheduling/modifiers.
	game.mutants_left = 1
	at_progress(game, 0.35)
	at_progress(game, 0.41)
	check(count(game, Shell.KIND) == 1 and count(game, "mutant") == 0, "wave-five mutant is staggered, not a simultaneous second boss")
	at_progress(game, 0.62)
	check(count(game, "mutant") == 1, "rare mutant is still allowed during wave five")
	night_at(game, 10)
	for i in 250:
		game.step_phase(0.05)
	check(count(game, Shell.KIND) == 0 and game.tactical_siege[3] == 5, "wave-ten special siege preserved")
	night_at(game, 5)
	var at := Vector2(Rules.CAMP_AT.x + 3.0, game.camp_plate().end.y + 9.0)
	var e = game.spawn_enemy(Shell.KIND, at)
	game.place_hero(at + Vector2(0.0, 2.10))
	game.invincible = 0.0
	e.hold = 0.0
	e.attack = 0.0
	var original_hp: float = game.hero_hp
	check(game.try_shell_windup(e), "standard nearby target starts attack")
	var armor := e.node.get_node("ShellBossKit") as Shell
	check(armor.telegraph.visible and not armor.core.visible, "locked warning is visible before impact")
	var yaw: float = e.node.rotation.y
	game.advance_enemy_strike(e, Shell.WINDUP - 0.03)
	check(game.hero_hp == original_hp and e.node.rotation.y == yaw, "clear warning window before damage")
	game.place_hero(at + Vector2(2.2, 2.1))
	game.advance_enemy_strike(e, 0.05)
	check(game.hero_hp == original_hp and e.node.rotation.y == yaw and e.shell_open == Shell.OPEN, "side dodge clears locked lane and opens flank")
	check(armor.core.visible and not armor.telegraph.visible, "orange flank visible after miss")
	var facing: Vector2 = Shell.planar_facing(yaw)
	check(is_equal_approx(shoot_test(game, e, facing), 5.4), "real incoming front projectile kept at 27 percent while open")
	check(is_equal_approx(shoot_test(game, e, facing.orthogonal()), 35.0), "real side projectile gets 175 percent in open window")
	check(is_equal_approx(shoot_test(game, e, -facing), 20.0), "rear already works normally")
	game.advance_enemy_strike(e, 0.40)
	game.step_enemies(Shell.OPEN - 0.02)
	check(e.shell_open > 0.0 and armor.core.visible, "flank remains visibly open for the full recovery")
	game.step_enemies(0.03)
	check(e.shell_open == 0.0 and not armor.core.visible, "opening expires")
	check(is_equal_approx(Shell.damage_scale(facing, facing.orthogonal(), false), 1.0), "closed side is useful without bonus")
	e.attack = 0.0
	game.place_hero(e.at + Vector2(0.0, 2.10))
	check(game.try_shell_windup(e), "boss attacks again after recovering")
	game.advance_enemy_strike(e, Shell.WINDUP + 0.01)
	check(game.hero_hp < original_hp and e.shell_open == 0.0, "staying in lane takes one hit without opening armor")
	game.queue_free()
	await process_frame
	var h := make_peer(1)
	var g := make_peer(2)
	h.other = g
	g.other = h
	var guest = make_game(g)
	var host = make_game(h)
	night_at(host, 5)
	host.place_hero(at + Vector2(15, 0))
	e = host.spawn_enemy(Shell.KIND, at)
	var remote := RemotePlayers.Remote.new()
	remote.id = 2
	remote.at = at + Vector2(0, 2.1)
	host.coop_players.remotes[2] = remote
	guest.place_hero(remote.at)
	guest.invincible = 0.0
	original_hp = float(guest.hero_hp)
	e.attack = 0.0
	check(host.try_shell_windup(e), "host can target a nearby teammate")
	guest.coop_world.apply_snapshot(host.coop_world.build_snapshot())
	var copy = guest.coop_world.enemy_proxies.get(e.net_id)
	if copy == null:
		check(false, "guest receives boss proxy")
	else:
		var view := copy.node.get_node("ShellBossKit") as Shell
		check(copy.proxy and view.telegraph.visible, "guest mirrors read-only warning")
		check(not guest.try_shell_windup(copy), "guest cannot simulate authoritative attack")
		host.advance_enemy_strike(e, Shell.WINDUP + 0.05)
		check(guest.hero_hp < original_hp and e.shell_open == 0.0, "host hit applies exactly to the standing teammate")
		host.advance_enemy_strike(e, 0.5)
		e.attack = 0.0
		check(host.try_shell_windup(e), "second host attack starts normally")
		remote.at = at + Vector2(2.20, 2.10)
		host.advance_enemy_strike(e, Shell.WINDUP + 0.05)
		guest.coop_world.apply_snapshot(host.coop_world.build_snapshot())
		check(view.core.visible and not view.telegraph.visible, "guest sees opened flank on next same-protocol snapshot")
		host.shell_spawned = true
		check(bool(host.coop_world.build_handover_parts()[0].data.phase.shell_spawned), "migration preserves single wave-five boss quota")
	if failures == 0:
		print("PASS shell: waves 3/5/6/10, staggered mutant, true projectile direction, dodge/hit, flank expiry and co-op state")
	quit(1 if failures else 0)
