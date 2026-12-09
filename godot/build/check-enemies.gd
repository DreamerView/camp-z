extends SceneTree
# Common enemies: new zombie + zombie woman on the Scary Zombie Pack, brute (gromila) on the tank's Creature Pack.
const Rules = preload("res://scripts/rules.gd")
const Homes = preload("res://scripts/residence_layout.gd")
const World = preload("res://scripts/world.gd")
## Open ground east of the camp by the forest road (no tree within ~20 m, inside the arena): the scenes below were
## laid out round (35, 12) when the camp stood at the origin; ground() moves them there.
const GROUND := Vector2(58.0, 326.0)

static func ground(at: Vector2) -> Vector2:
	return GROUND + at - Vector2(35.0, 12.0)

const CRAWLER_CLIPS := {"zombie_crawler": &"zombie_crawl", "zombie_crawler_fast": &"running_crawl"}
func _initialize() -> void:
	verify.call_deferred()
func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.start_game()
	game.set_physics_process(false)
	game.sound_on = false
	seed(7)
	var counts := {}
	for i in 2000:
		var kind := Rules.enemy_type(1)
		counts[kind] = counts.get(kind, 0) + 1
	assert(counts.size() == Rules.NIGHT_ONE_ZOMBIES.size() and not counts.has("zombie_crawler_fast"), str(counts))
	assert(counts.get("zombie_crawler", 0) > 170, str(counts))
	for kind in Rules.COMMON_ZOMBIES:
		assert(counts[kind] > 180, str(counts))
	var early_crawlers := {}
	for i in 2000:
		var kind := Rules.enemy_type(2)
		if CRAWLER_CLIPS.has(kind):
			early_crawlers[kind] = early_crawlers.get(kind, 0) + 1
	for kind in CRAWLER_CLIPS:
		assert(early_crawlers.get(kind, 0) > 140, str(early_crawlers))
	counts = {}
	for i in 2000:
		var kind := Rules.enemy_type(9)
		counts[kind] = counts.get(kind, 0) + 1
	assert(counts.gromila > 250 and counts.gromila < 450, str(counts))
	for kind in Rules.COMMON_ZOMBIES + ["gromila"]:
		game.spawn_enemy(kind)
		var e = game.enemies[-1]
		var profile := "tank" if kind == "gromila" else "zombie"
		assert(e.kind == kind and e.anim != null and e.anim.profile == AnimationProfile.named(profile), kind)
		for role in ["idle", "walk", "strike", "dead"]:
			assert(e.anim.has_role(role), "%s %s" % [kind, role])
		var sk: Skeleton3D = e.node.find_children("*", "Skeleton3D", true, false)[0]
		assert(sk.find_bone("LeftUpperArm") >= 0)
		assert(e.hold == 0.0, "only the boss roars")
	var brute = game.enemies[-1]
	assert(brute.armor == 40 and brute.height > 2.0 and not brute.anim.has_role("") )
	# walks on the mutant clip
	game.hero_at = ground(Vector2(30, 20))
	for e in game.enemies:
		e.at = ground(Vector2(20, 2)) + Vector2(game.enemies.find(e) * 2.0, 0)
	for i in 40:
		game.step_enemies(1.0 / 30.0)
	assert(brute.anim.current in ["walk", "run"], brute.anim.current)
	# brute swipe hits the hero in front; it never leaps
	brute.node.rotation.y = 0.0
	game.hero_at = brute.at + Vector2(0, 1.0)
	game.hero_height = 0.0
	game.armor = 0
	brute.jump_cooldown = 0.0
	assert(not game.try_enemy_jump(brute, brute.at + Vector2(6, 0)))
	while true:
		brute.strike_time = -1.0
		brute.attack = 0.0
		game.start_enemy_strike(brute, "hero")
		if brute.strike_move == "swipe":
			break
	game.invincible = 0.0
	var hp: float = game.hero_hp
	game.advance_enemy_strike(brute, 1.0)
	assert(game.hero_hp == hp)
	game.advance_enemy_strike(brute, 0.1)
	assert(game.hero_hp < hp, "brute swipe lands at 1.06 s")
	var drops: int = game.coins_paid
	var purse: int = game.gold
	game.damage_enemy(brute, 99999.0)
	assert(game.coins_paid - drops == 3 and game.gold > purse, "loot goes straight to the hero")
	# zombie dog: from night 2, its own rig and the Labrador clips, low hit cylinder, shots aimed low, bite lands
	assert(Rules.dog_chance(1) == 0.0 and Rules.hunter_chance(2) == 0.0)
	var dogs := 0
	for kind in Rules.DOGS:
		assert(counts.get(kind, 0) > 25, "every breed comes out: " + str(counts))
		dogs += counts.get(kind, 0)
	assert(dogs > 150 and dogs < 450, str(counts))
	assert(counts.get("zombie_hunter", 0) > 40 and counts.zombie_hunter < 200, str(counts))
	game.spawn_enemy("zombie_dog")
	var dog = game.enemies[-1]
	assert(dog.anim != null and dog.anim.profile == AnimationProfile.named("dog"), "dog profile")
	for role in ["idle", "walk", "run", "strike", "dead"]:
		assert(dog.anim.has_role(role), "dog " + role)
	var rig: Skeleton3D = dog.node.find_children("*", "Skeleton3D", true, false)[0]
	assert(rig.find_bone("tail08") >= 0 and rig.find_bone("frontpaw.L") >= 0)
	assert(dog.height < 0.8 and game.aim_height(dog) < 0.5 and game.aim_height(brute) == 1.02)
	dog.at = ground(Vector2(21, 6))
	game.hero_at = ground(Vector2(47, 20))
	for i in 30:
		game.step_enemies(1.0 / 30.0)
	assert(dog.anim.current in ["walk", "run"] and dog.speed > 2.5, dog.anim.current)
	game.hero_at = dog.at + Vector2(0, 0.6)
	dog.strike_time = -1.0
	dog.attack = 0.0
	game.start_enemy_strike(dog, "hero")
	assert(dog.anim.is_playing("strike"))
	game.invincible = 0.0
	hp = game.hero_hp
	game.advance_enemy_strike(dog, 0.3)
	assert(game.hero_hp == hp)
	game.advance_enemy_strike(dog, 0.2)
	assert(game.hero_hp < hp, "the bite lands at 0.44 s")
	# the other three breeds: each on its own library (rig fitted to that model), low aim
	for kind in ["zombie_dog_1", "zombie_dog_2", "zombie_dog_3"]:
		game.spawn_enemy(kind)
		var breed = game.enemies[-1]
		var clips: Array = game.ENEMY_ANIMATIONS[Rules.ENEMIES[kind].animation]
		assert(clips[0].ends_with(kind + "_library.res") and breed.anim.library == game.library_at(clips[0]), kind)
		assert(breed.anim.profile == AnimationProfile.named("dog") and breed.anim.has_role("run") and breed.anim.has_role("dead"), kind)
		var breed_rig: Skeleton3D = breed.node.find_children("*", "Skeleton3D", true, false)[0]
		assert(breed_rig.find_bone("tail08") >= 0 and breed.height < 0.8 and game.aim_height(breed) < 0.5, kind)
	# hunter: crawls in, screams, pounces, pins the hero down; he breaks free, or the hunter dies
	for e in game.enemies:
		e.node.queue_free()
	game.enemies.clear()
	game.spawn_enemy("zombie_hunter")
	var hunter = game.enemies[-1]
	assert(hunter.anim != null and hunter.anim.profile == AnimationProfile.named("hunter"), "hunter profile")
	for role in ["idle", "walk", "run", "crawl", "scream", "jump_attack", "maul", "strike", "dead"]:
		assert(hunter.anim.has_role(role), "hunter " + role)
	game.hero_at = ground(Vector2(30, 10))
	hunter.at = ground(Vector2(41, 10))
	for i in 20:
		game.step_enemies(1.0 / 30.0)
	assert(hunter.anim.gait == "crawl" and hunter.anim.current == "crawl", "creeps in: " + hunter.anim.current)
	hunter.at = ground(Vector2(36, 10))
	game.step_enemies(1.0 / 30.0)
	assert(hunter.windup and hunter.hold > 1.0 and hunter.anim.is_playing("scream"), "screams before the pounce")
	for i in 47:
		game.step_enemies(1.0 / 30.0)
	assert(hunter.strike_kind == "jump" and hunter.strike_time >= 0.0, "pounces after the scream")
	game.invincible = 0.0
	hp = game.hero_hp
	for i in 40:
		game.step_enemies(1.0 / 30.0)
		if game.pinned_by != null:
			break
	assert(game.pinned_by == hunter and hunter.pinning and game.hero_hp < hp, "the pounce pins the hero")
	assert(game.hero_animator.state == "down" and hunter.anim.is_playing("maul"))
	assert(hunter.at.distance_to(game.hero_at) < 1.0)
	hp = game.hero_hp
	for i in 30:
		game.step_enemies(1.0 / 30.0)
	assert(game.hero_hp < hp, "gnaws while he lies")
	var presses := 0
	while game.pinned_by != null and presses < 20:
		game.jump()
		presses += 1
	assert(game.pinned_by == null and presses >= 3 and presses <= 8, "breaks free by mashing: %d" % presses)
	assert(not hunter.pinning and hunter.hold > 0.5 and hunter.jump_cooldown > 5.0 and hunter.at.distance_to(game.hero_at) > 1.2)
	assert(game.hero_animator.state != "down" and game.invincible > 0.5 and game.hero_height == 0.0)
	game.jump()
	assert(game.jump_speed > 0.0, "jumps again once free")
	game.jump_speed = 0.0
	# pinned again; killing the hunter frees him at once
	game.invincible = 0.0
	hunter.hold = 0.0
	hunter.jump_cooldown = 0.0
	hunter.at = ground(Vector2(35, 10))
	for i in 160:
		game.step_enemies(1.0 / 30.0)
		if game.pinned_by != null:
			break
	assert(game.pinned_by == hunter, "pins again")
	game.damage_enemy(hunter, 99999.0)
	assert(game.pinned_by == null and game.enemies.is_empty() and game.hero_animator.state != "down")
	# a pounce he steps out of hits nothing and pins nobody
	game.spawn_enemy("zombie_hunter")
	hunter = game.enemies[-1]
	hunter.at = ground(Vector2(36, 10))
	for i in 60:
		game.step_enemies(1.0 / 30.0)
		if hunter.strike_kind == "jump" and hunter.strike_time >= 0.0:
			break
	assert(hunter.strike_kind == "jump")
	game.hero_at = ground(Vector2(30, 17))
	game.invincible = 0.0
	hp = game.hero_hp
	for i in 60:
		game.step_enemies(1.0 / 30.0)
	assert(game.pinned_by == null and game.hero_hp == hp, "dodged")
	check_gaits(game)
	check_crawlers(game)
	if Rules.TOWN_ENABLED:
		check_house_pursuit(game)          # no houses on the map without the town (ADR-0019)
	check_crowd_wall(game)
	print("PASS enemies: crowd gaits, brute, dogs, hunter scream / pounce / pin, fast crawler pursuit and low bite")
	quit()

func check_gaits(game) -> void:
	seed(48)
	game.night = 3
	for kind in Rules.ENEMIES:
		if CRAWLER_CLIPS.has(kind):
			continue
		var clips := {}
		for i in 24:
			game.clear_field()
			game.spawn_enemy(kind)
			var e = game.enemies[-1]
			var anim: CrowdAnimator = e.anim
			assert(anim != null and anim.preferred_ground > 0, kind)
			var speed: float = e.speed * game.ENEMY_MOVE_SCALE
			anim.move(0.0, e.hold + 0.1)
			anim.move(speed, 0.0)
			var role := anim.current
			var clip: StringName = anim.roles[role]
			assert(role != "idle" and anim.library.get_animation(clip).loop_mode == Animation.LOOP_LINEAR, kind)
			assert(anim.play("strike", 0.12), kind)
			anim.move(speed, 0.14)
			assert(anim.current == role, "resumes its gait after a strike: " + kind)
			clips[clip] = true
			if clips.size() >= 2:
				break
		assert(clips.size() >= 2, "every type gets different approaches at travel speed: %s %s" % [kind, clips.keys()])
	game.clear_field()

func check_crawlers(game) -> void:
	game.night = 2
	game.camp.destroy_all()
	var distances := {}
	for kind in CRAWLER_CLIPS:
		game.spawn_enemy(kind)
		var e = game.enemies[-1]
		var anim: CrowdAnimator = e.anim
		assert(anim.library == game.library_at(game.ZOMBIE_LIBRARY), "shares the stock animation library")
		var start := ground(Vector2(25, 8.6))
		e.at = start
		e.flank = 0.0
		game.hero_at = start + Vector2(12, 0)
		for i in 30:
			game.step_enemies(1.0 / 30.0)
		distances[kind] = e.at.distance_to(start)
		assert(anim.roles[anim.current] == &"running_crawl", "uses the stock running crawl: " + kind)
		var center: Vector2 = e.at
		assert(game.aim_height(e) < 0.45 and e.bar.position.y < 1.0)
		var low := Vector3(center.x, 0.35, center.y)
		assert(game.cylinder_hit(low - Vector3.RIGHT, low + Vector3.RIGHT, center, e.radius, e.height) <= 1.0)
		var high := low + Vector3.UP * 0.7
		assert(game.cylinder_hit(high - Vector3.RIGHT, high + Vector3.RIGHT, center, e.radius, e.height) == game.NO_HIT)
		game.hero_at = center - Vector2(2.0, 0.0)
		game.direction = Vector2.RIGHT
		game.fire_delay = 0.0
		var enemy_hp: float = e.hp
		game.shoot(0.0, Vector3(center.x, game.aim_height(e), center.y))
		game.step_projectiles(0.15)
		assert(e.hp < enemy_hp, "the pistol hits a crawler when aimed low")
		anim.move(0.0, 0.0)
		assert(anim.current == "idle" and anim.player.speed_scale == 0.0, "stays low at rest")
		assert(anim.roles.idle == CRAWLER_CLIPS[kind], "keeps its own resting crawl: " + kind)
		var rig := e.node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var head := rig.find_bone("Head")
		anim.player.advance(0.0)
		rig.force_update_all_bone_transforms()
		assert(rig.get_bone_global_pose(head).origin.y < 0.8)
		game.hero_at = center + Vector2(0.6, 0.0)
		game.hero_height = 0.0
		game.armor = 0.0
		game.invincible = 0.0
		game.hero_hp = game.hero_max_hp
		e.attack = 0.0
		game.start_enemy_strike(e, "hero")
		assert(anim.is_playing("strike") and anim.roles.strike == &"zombie_biting_2")
		game.advance_enemy_strike(e, e.strike_impact - 0.02)
		assert(game.hero_hp == game.hero_max_hp)
		game.advance_enemy_strike(e, 0.04)
		rig.force_update_all_bone_transforms()
		assert(game.hero_hp < game.hero_max_hp and rig.get_bone_global_pose(head).origin.y < 0.8, "bites without standing")
		game.damage_enemy(e, 9999.0)
		rig.force_update_all_bone_transforms()
		assert(game.enemies.is_empty() and anim.dead and rig.get_bone_global_pose(head).origin.y < 0.8)
	assert(distances.zombie_crawler > 3.9 and distances.zombie_crawler_fast > 5.1, str(distances))
	assert(distances.zombie_crawler_fast > distances.zombie_crawler * 1.2, str(distances))

func check_house_pursuit(game) -> void:
	game.start_game()
	game.camp.destroy_all()
	game.invincible = INF
	game.squad.update_navigation(game)
	for index in [0, 2]:
		var site: Array = Homes.HOUSES[index]
		var room := Homes.site_point(site, Homes.RECRUIT_SPOTS[site[0]][0])
		var back := Homes.site_point(site, Vector2(0.0, -6.0))
		game.place_hero(room)
		var height := World.walk_height(room, 1.4, game.world.terrain_near(room, room, 2.5))
		game.hero_floor = height
		game.spawn_enemy("zombie_crawler")
		var enemy = game.enemies[-1]
		enemy.at = back
		enemy.flank = 0.0
		var start := World.to_3d(back, 0.45)
		assert(game.obstacle_hit(start, World.to_3d(room, 0.45), null, 0.0) <= 1.0, "wall blocks the straight approach")
		var entered := false
		for tick in 720:
			game.step_enemies(1.0 / 60.0)
			if enemy.at.distance_squared_to(room) < 1.15 and absf(enemy.floor_height - height) < 0.26:
				entered = true
				break
		assert(entered, "%s crawler stuck at %s towards %s" % [site[0], enemy.at, room])
		game.damage_enemy(enemy, 10000.0)
	print("PASS residences: pursuers route from behind two houses through their entrances")

func check_crowd_wall(game) -> void:
	var center := ground(Vector2(25, 8.6))
	var wall := World.TerrainBox.new(center, Vector2(0.16, 3.0), Vector2.RIGHT, Vector2.DOWN, 2.0)
	var key: Vector2i = game.world.cell(center)
	var items: Array = game.world.terrain_cells.get_or_add(key, [])
	items.append(wall)
	game.spawn_enemy("zombie")
	game.spawn_enemy("zombie")
	game.enemies[0].at = center - Vector2(0.53, 0.0)
	game.enemies[1].at = center - Vector2(0.78, 0.0)
	game.separate_enemies()
	for enemy in game.enemies:
		assert(enemy.at.x <= center.x - 0.08 - enemy.radius + 0.01, "crowd overlap pushed an enemy into the wall")
	items.erase(wall)
	print("PASS crowd: separation respects a thin wall")
