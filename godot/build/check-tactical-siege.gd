extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const Siege = preload("res://scripts/night/siege_balance.gd")
var output := ""
var compact := false
var east_west := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	east_west = args.has("east-west")
	if not args.is_empty() and not east_west:
		output = args[0]
		compact = args.has("touch")
	verify.call_deferred()

func expect(value: bool, message: String) -> void:
	if not value:
		printerr("FAIL tactical siege: " + message)
		quit(1)
		assert(value, message)

func capture(name: String) -> void:
	for i in range(4):
		await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(output.path_join(name + ".png")) == OK, "snapshot saved")

func verify() -> void:
	seed(20261217)
	if compact:
		var hud_script = load("res://scripts/hud.gd")
		hud_script.force_touch = true
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	game.tutorial = null
	game.night = 9
	game.nights.force(PackedStringArray(["normal"]))
	game.start_night()
	expect(game.tactical_siege.is_empty(), "wave nine must not stage the tactical opening")
	game.step_phase(0.66)
	expect(not game.enemies.is_empty(), "earlier pacing remains unchanged")
	game.clear_field()
	game.nights.end()
	game.night = 10
	game.phase = "day"
	if east_west:
		for candidate in range(1, 128):
			var candidate_plan: Array = game.plan_tactical_siege(NightManager.night_seed(candidate, 10))
			if not candidate_plan.is_empty() and int(candidate_plan[0]) < 2:
				game.nights.run_seed = candidate
				break
	game.nights.force(PackedStringArray(["normal"]))
	game.start_night()
	var plan: Array = game.tactical_siege.duplicate()
	expect(plan.size() == 4 and plan[3] == 0, "host plans the first tactic on wave ten")
	expect(plan == game.plan_tactical_siege(game.nights.context.seed_value), "seeded plan is stable")
	var side: int = plan[0]
	expect(not east_west or side < 2, "fixture selected east/west axis")
	var blast_id: String = plan[1]
	var horde_id: String = plan[2]
	var blast: Vector2 = game.camp.fence_segments[blast_id].center
	var horde: Vector2 = game.camp.fence_segments[horde_id].center
	expect(game.perimeter_side(blast) == side and game.perimeter_side(horde) == (side ^ 1), "camp objectives are opposite")
	var initial: int = game.remaining
	game.start_night()
	expect(game.tactical_siege == plan, "start cannot reroll or replay the opening")
	if not output.is_empty():
		game.ui.toast_time = 0.0
		game.ui.notice_panel.hide()
		await capture("siege-briefing")
	for i in 159:
		game.tick(0.05)
	expect(game.enemies.is_empty(), "a full eight seconds to read the briefing")
	for i in 89:
		game.tick(0.05)
	expect(game.tactical_siege[3] == 5 and game.remaining == initial - 5, "planned arrivals use the existing wave budget")
	expect(game.enemies.size() == 5, "one kamikaze and a four-zombie pressure group")
	for i in game.enemies.size():
		var e = game.enemies[i]
		var is_charge: bool = int(i) == 0
		var target: Vector2 = blast if is_charge else horde
		expect((e.kind == Siege.KAMIKAZE) == is_charge, "one real kamikaze")
		expect(e.assault_segment == (blast_id if is_charge else horde_id), "enemy owns its physical segment")
		expect(game.perimeter_side(e.at) == (side if is_charge else side ^ 1), "arrival edge matches warning")
		var from: Vector2 = game.hero_at
		game.hero_at = horde if is_charge else blast
		expect(game.hunt_target(e).distance_to(target) < 0.7, "physical order beats hero distraction")
		game.hero_at = from
	if not output.is_empty():
		game.ui.night_view.banner_time = 0.0
		game.ui.night_view.banner.hide()
		game.ui.refresh()
		game.world.environment.ambient_light_energy = 1.15
		game.world.environment.fog_enabled = false
		var midpoint := blast.lerp(horde, 0.5)
		var cross := blast.direction_to(horde).orthogonal()
		var aim := Vector3(midpoint.x, 1.5, midpoint.y)
		game.world.camera.fov = 74.0
		game.world.camera.look_at_from_position(aim + Vector3(cross.x * 28.0, 37.0, cross.y * 28.0), aim)
		await capture("siege-approach")
	var charge = game.enemies[0]
	charge.assault_segment = ""
	game.restore_siege_charge(charge)
	expect(charge.assault_segment == blast_id, "abrupt takeover recovers the single known charge target")
	var host := CoopWorld.new()
	host.game = game
	var phases: Array = host.build_handover_parts()
	expect(phases[0].data.phase.siege == game.tactical_siege, "handover keeps issued orders")
	host.free()
	var before: Dictionary = game.camp.fence_segment_hp()
	var both := false
	var arm_at := -1.0
	var wave_hit_at := -1.0
	var charge_hit_at := -1.0
	for i in 460:
		game.tick(0.05)
		var elapsed: float = 84.0 - game.phase_time
		for enemy in game.enemies:
			if enemy.kind == Siege.KAMIKAZE and enemy.kamikaze_arming and arm_at < 0:
				arm_at = elapsed
				if not output.is_empty() and not compact:
					var outward := Rules.CAMP_AT.direction_to(blast)
					var flank := outward.orthogonal()
					var focus := Vector3(enemy.at.x, 1.04, enemy.at.y)
					game.world.camera.fov = 59.0
					game.world.camera.look_at_from_position(focus + Vector3(outward.x * 4.2 + flank.x * 1.7, 1.65, outward.y * 4.2 + flank.y * 1.7), focus)
					await capture("siege-fuse")
		if wave_hit_at < 0.0 and float(game.camp.fence_segments[horde_id].hp) < before[horde_id]:
			wave_hit_at = elapsed
		if charge_hit_at < 0.0 and float(game.camp.fence_segments[blast_id].hp) < before[blast_id]:
			charge_hit_at = elapsed
		if float(game.camp.fence_segments[blast_id].hp) < before[blast_id] and float(game.camp.fence_segments[horde_id].hp) < before[horde_id]:
			both = true
			break
	expect(both and arm_at > 8.0 and wave_hit_at > 10.0, "both warned panels receive actual damage after readable lead")
	print("SIEGE TIMINGS briefing=0.00s fuse=%.2fs explosion-side damage=%.2fs opposite first hit=%.2fs" % [arm_at, charge_hit_at, wave_hit_at])
	if not output.is_empty():
		game.ui.night_view.banner.hide()
		game.world.environment.ambient_light_energy = 1.15
		game.world.environment.fog_enabled = false
		var middle := blast.lerp(horde, 0.5)
		var across := blast.direction_to(horde)
		var look := Vector3(middle.x, 2.5, middle.y)
		game.world.camera.look_at_from_position(look + Vector3(across.orthogonal().x * 23.0, 21.0, across.orthogonal().y * 23.0), look)
		await capture("siege-two-fronts")
	for sid in game.camp.fence_def_order:
		if game.camp.fence_segment_standing(sid):
			game.camp.damage_fence_segment(sid, 99999.0)
	var through_breaches: Array = game.plan_tactical_siege(42)
	expect(through_breaches.size() == 4, "standing buildings can still be raided through opposing breaches")
	expect(not game.camp.fence_segment_standing(through_breaches[1]) and not game.camp.fence_segment_standing(through_breaches[2]), "fallback targets physical breaches, not imaginary standing panels")
	game.clear_field()
	game.tactical_siege = through_breaches
	game.phase_time = 84.0 - 8.1
	expect(game.step_tactical_siege() and game.enemies.size() == 1, "charge still deploys through the promised opening")
	var breach_center: Vector2 = game.camp.fence_segments[through_breaches[1]].center
	var raid_charge = game.enemies[0]
	expect(raid_charge.assault_segment == through_breaches[1] and game.hunt_target(raid_charge).distance_to(breach_center) < 0.7, "breached-front AI heads for the exact physical opening")
	game.phase_time = 84.0 - 10.1
	expect(game.step_tactical_siege() and game.enemies.size() == 2 and game.enemies[1].assault_segment == through_breaches[2], "the horde still deploys from the opposite side")
	for id in game.camp.order:
		if id != game.camp.FENCE and game.camp.operational(id):
			game.camp.damage(id, 99999.0)
	expect(game.plan_tactical_siege(42).is_empty(), "no false two-front warning for an entirely ruined camp")
	game.phase_time = 0.025
	game.step_phase(0.05)
	expect(game.phase == "day" and game.night == 11, "dawn retains no scheduled raid")
	print("PASS tactical siege: earlier wave, 8s briefing, opposite actual damage, one charge, quota, handover, no replay and no false ruined defenses")
	quit()
