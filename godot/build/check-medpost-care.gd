extends SceneTree

const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
const Squad = preload("res://scripts/squad.gd")

func _initialize() -> void:
	create_timer(45.0).timeout.connect(func(): quit(8))
	verify.call_deferred()

func trial(id := 0) -> Node:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	if id > 0:
		var peer := CoopClient.new()
		peer.me = id
		peer.host = 1
		peer.room_started = true
		peer.players = {1: {"name":"Host", "hero":"engineer"}, 2: {"name":"Guest", "hero":"engineer"}}
		root.add_child(peer)
		game.join_coop(peer)
	game.start_game()
	game.tutorial = null
	game.sound_on = false
	game.gold = 99999
	game.set_process(false)
	game.set_physics_process(false)
	return game

func touchpoints(game) -> Array[Vector2]:
	var clinic: Vector2 = game.camp_model.structure_centers("medpost")[0]
	var rect: Rect2 = game.camp_plate().grow(-0.7)
	var far := Vector2.INF
	for point in [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]:
		if game.medpost_distance_squared(point) > 49.0:
			far = point
			break
	assert(far.is_finite())
	return [clinic, far]

func verify() -> void:
	var game = trial()
	var points := touchpoints(game)
	var clinic := points[0]
	var far := points[1]
	assert(game.hire_staff("guard", 0) and game.hire_staff("sentry", 0))
	game.camp_guards.step(game, game.camp, 0.05)
	var patrol: Squad.Fighter = game.camp_guards.units[0]
	var sentry: Squad.Fighter = game.camp_guards.sentries[0]
	assert(sentry != null and sentry.model.visible)
	patrol.at = far
	patrol.hp = 42.0
	sentry.hp = 45.0
	var outside: Vector2 = game.camp_plate().end + Vector2(12.0, 12.0)
	var follower := game.squad.make_fighter(game, patrol.spec.duplicate(), outside, 0.0, Vector2.UP) as Squad.Fighter
	game.squad.fighters.append(follower)
	follower.hp = 33.0
	game.place_hero(far)
	game.hero_hp = 48.0
	game.step_medpost(1.0)
	assert(patrol.hp > 42.0 and sentry.hp > 45.0, "level I heals at distance inside camp and on real towers")
	assert(follower.hp == 33.0 and game.hero_hp == 48.0, "no treatment outside camp or for hero away from clinic")
	follower.at = far
	game.step_medpost(1.0)
	assert(follower.hp > 33.0, "follower now belongs to camp treatment")
	sentry.hp = 0.0
	game.camp_guards.fall(game, sentry)
	game.step_medpost(1.0)
	assert(sentry.hp == 0.0 and sentry.down > 0.0, "clinic does not revive a downed guard")
	game.place_hero(clinic)
	game.hero_floor = 2.0
	game.step_medpost(1.0)
	assert(game.hero_hp == 48.0, "no treatment from an elevated deck above the clinic")
	game.hero_floor = 0.0
	game.step_medpost(1.0)
	assert(is_equal_approx(game.hero_hp, 50.5), "solo on foot gets level I treatment")
	var before := patrol.hp
	game.hurt_structure("medpost", 99999.0)
	assert(not game.camp.operational("medpost"))
	game.step_medpost(2.0)
	assert(game.hero_hp == 50.5 and patrol.hp == before, "ruined clinic immediately stops all treatment")
	assert(game.repair_structure("medpost") and game.camp.operational("medpost"))
	game.step_medpost(1.0)
	assert(game.hero_hp > 50.5 and patrol.hp > before, "repair restores service")
	if not OS.get_cmdline_user_args().is_empty():
		game.camp_menu_spot = "medpost"
		game.set_camp_menu(true)
		game.ui.camp_menu.show_tab("medpost")
		game.ui.camp_menu.refresh()
		game.ui.signal_panel.hide()
		game.ui.notice_panel.hide()
		var camera: Camera3D = game.world.camera
		camera.look_at_from_position(World.to_3d(clinic + Vector2(2.8, 4.2), 3.15), World.to_3d(clinic + Vector2(1.7, 0.0), 1.0))
		for i in 3:
			await process_frame
			await RenderingServer.frame_post_draw
		var path := String(OS.get_cmdline_user_args()[0]).path_join("camp-z-medpost-3208.png")
		assert(root.get_texture().get_image().save_png(path) == OK)
	game.place_hero(far)
	game.hero_hp = 48.0
	game.phase = "night"
	game.start_day()
	assert(game.phase == "day" and game.hero_hp == 48.0, "dawn no longer heals players who never visit")
	print("PASS solo: clinic I, camp patrol and sentry, returning follower, downed exclusion, altitude, repair and dawn")
	game.queue_free()
	await process_frame

	var host = trial(1)
	var guest = trial(2)
	var host_points := touchpoints(host)
	var guest_points := touchpoints(guest)
	host.place_hero(host_points[1])
	guest.place_hero(guest_points[1])
	host.hero_hp = 45.0
	guest.hero_hp = 45.0
	host.step_medpost(1.0)
	guest.step_medpost(1.0)
	assert(host.hero_hp == 45.0 and guest.hero_hp == 45.0)
	host.place_hero(host_points[0])
	host.step_medpost(1.0)
	guest.step_medpost(1.0)
	assert(host.hero_hp == 47.5 and guest.hero_hp == 45.0, "visiting host cannot heal guest remotely")
	guest.place_hero(guest_points[0])
	guest.step_medpost(1.0)
	assert(guest.hero_hp == 47.5)
	host.hurt_structure("medpost", 99999.0)
	guest.camp.restore(host.camp.snapshot())
	guest.step_medpost(1.0)
	host.step_medpost(1.0)
	assert(host.hero_hp == 47.5 and guest.hero_hp == 47.5, "guest honours replicated clinic destruction")
	guest.apply_remote_day({"night":2})
	assert(guest.hero_hp == 47.5, "no free dawn HP on guest")
	print("PASS co-op: host, guest, remote destruction, and dawn")
	host.queue_free()
	guest.queue_free()
	await process_frame
	quit()
