extends SceneTree
const Rules = preload("res://scripts/rules.gd")
const World = preload("res://scripts/world.gd")
## Camp level 1 «Убежище» (ADR-0030): every one of the 34 level-1 GLB models is really instanced in the active
## scene, in its zone, on the plate, with the centre free. Prints the §19 table, then asserts.

const EXPECTED := {
 "ammo_box": ["WeaponZone", 3], "campfire": ["CookingZone", 1], "cooking_tripod": ["CookingZone", 1],
 "field_bed": ["CommandZone", 1], "field_radio": ["CommandZone", 1], "firewood_stack": ["CookingZone", 1],
 "food_supply_rack": ["SupplyZone", 1], "fuel_canister": ["SupplyZone", 1], "kerosene_lantern": ["Lighting", 7],
 "lantern_post": ["Lighting", 4], "medical_bed": ["MedicalZone", 2], "medical_cabinet": ["MedicalZone", 1],
 "medical_supply_crate": ["MedicalZone", 2], "medical_table": ["MedicalZone", 1],
 "medical_tent_open": ["MedicalZone", 1], "metal_barrel": ["SupplyZone", 2], "military_tent": ["RestZone", 1],
 "notice_board": ["CommandZone", 1], "primitive_fence": ["Perimeter", 32], "primitive_gate": ["Perimeter", 1],
 "camp_watch_1": ["Perimeter", 7], "sandbag_wall": ["Perimeter", 2], "supply_crate": ["SupplyZone", 4],
 "supply_sack": ["SupplyZone", 2], "survival_backpack": ["CommandZone", 1], "survival_shelter": ["CommandZone", 1],
 "tree_stump": ["CookingZone", 1], "water_barrel": ["SupplyZone", 1], "weapon_display": ["WeaponZone", 1],
 "weapon_stall": ["WeaponZone", 1], "weapon_table": ["CommandZone", 1], "wooden_barricade": ["Perimeter", 2],
 "wooden_chair": ["CommandZone+CookingZone", 2], "wooden_pallet": ["SupplyZone", 2]}

## Node name -> zone (the scene's flat Camp groups hold every prop; zones are by placement, ADR-0030).
const ZONES := {
 "MainShelter": "CommandZone", "FieldBed": "CommandZone", "WeaponTable": "CommandZone",
 "TableChair": "CommandZone", "FieldRadio": "CommandZone", "SurvivalBackpack": "CommandZone",
 "NoticeBoard": "CommandZone", "CommandLantern": "CommandZone", "FoodRack": "SupplyZone",
 "Pallet1": "SupplyZone", "Pallet2": "SupplyZone", "SupplyCrate1": "SupplyZone", "SupplyCrate2": "SupplyZone",
 "SupplyCrate3": "SupplyZone", "SupplyCrate4": "SupplyZone", "Sack1": "SupplyZone", "Sack2": "SupplyZone",
 "Barrel1": "SupplyZone", "Barrel2": "SupplyZone", "WaterBarrel": "SupplyZone", "FuelCanister": "SupplyZone",
 "WeaponStall": "WeaponZone", "WeaponDisplay": "WeaponZone", "AmmoBox1": "WeaponZone", "AmmoBox2": "WeaponZone",
 "AmmoBox3": "WeaponZone", "StallLantern": "WeaponZone", "MedicalTent": "MedicalZone",
 "MedicalBed1": "MedicalZone", "MedicalBed2": "MedicalZone", "MedicalCabinet": "MedicalZone",
 "MedicalTable": "MedicalZone", "MedicalCrate1": "MedicalZone", "MedicalCrate2": "MedicalZone",
 "MedicalLantern": "MedicalZone", "RestTent": "RestZone", "Campfire": "CookingZone",
 "CookingTripod": "CookingZone", "FirewoodStack": "CookingZone", "TreeStump": "CookingZone",
 "FireChair": "CookingZone", "WatchPosts": "Perimeter", "Fence": "Perimeter",
 "MainGate": "Perimeter", "SandbagsWest": "Perimeter", "SandbagsEast": "Perimeter",
 "BarricadeWest": "Perimeter", "BarricadeEast": "Perimeter"}

func _initialize() -> void:
	verify.call_deferred()

static func type_of(module: Node3D) -> String:
	return String(module.get_meta(&"model")) if module.has_meta(&"batch") else module.scene_file_path.get_file().get_basename()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.hero_id = "ranger"
	game.start_game()
	game.set_physics_process(false)
	var camp: Camp = game.camp_level()
	assert(camp.scene_file_path == CampConfig.get_shared().scene, "the shelter scene is the only camp scene")
	var counts := {}
	var placed := {}
	for module in camp.modules():
		if not module.visible:
			continue
		var type := type_of(module)
		var n := 1
		if module.has_meta(&"pieces"):
			n = (module.get_meta(&"pieces") as Array).size()
		counts[type] = counts.get(type, 0) + n
		placed[module.name] = type
	var used := 0
	for type in EXPECTED.keys():
		var got: int = counts.get(type, 0)
		if got > 0:
			used += 1
		print("%-24s res://assets/models/%s.glb  x%-3d zone %-18s %s" % [type + ".glb", type, got,
				String((EXPECTED[type] as Array)[0]), "OK" if got == int((EXPECTED[type] as Array)[1]) else "MISMATCH"])
	print("Использовано уникальных GLB: %d/34" % used)
	for missing: String in EXPECTED:
		assert(counts.get(missing, 0) == int((EXPECTED[missing] as Array)[1]), "%s x%d" % [missing, counts.get(missing, 0)])
	assert(counts.size() == EXPECTED.size(), "no extra prop types (%d)" % counts.size())
	for node_name in ZONES:
		assert(placed.has(node_name), node_name + " placed")
	# every solid module stands on the 20x20 plate; nothing stands in the free centre
	var plate := camp.plate()
	assert(plate.size == Vector2(20, 20), "level 1 territory is 20x20")
	for module in camp.modules():
		if not module.visible or not bool(module.get_meta(&"solid", true)):
			continue
		for part: Array in camp.solid_parts(module):
			var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
			var rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			assert(plate.grow(1.6 if module == camp.watch_batch else 0.02).encloses(rect), "%s on the plate" % module.name)
	var centre := Rect2(Vector2(-2.5, -3.4) + camp.origin(), Vector2(5.0, 9.4))
	for ix in 20:
		for iz in 38:
			var at := centre.position + Vector2(centre.size.x * ix / 19.0, centre.size.y * iz / 37.0)
			assert(not camp.blocked(at, 0.3), "centre free at %s" % (at - camp.origin()))
	assert(camp.electric_lights(true).is_empty(), "no electric light at level 1")
	assert(camp.gates.size() == 1 and camp.blocked(camp.gates[0].centre, 0.3), "the primitive gate is shut")
	# the armory's seller, the medic (both hired: nobody of the camp's people appears on their own) and the
	# wounded man on the ward bed (scenery, always there)
	game.gold = 5000
	assert(game.hire_staff("gunsmith") and game.hire_staff("medic"), "the seller and the medic are hired")
	assert(game.camp_guards.staff.has("Gunsmith") and game.camp_guards.staff.has("Medic") and game.camp_guards.staff.has("Patient"), "level 1 staff placed")
	for who in ["Gunsmith", "Medic", "Patient"]:
		assert(game.camp_guards.staff[who].model.visible, who + " stands at camp level 1")
	var patient = game.camp_guards.staff["Patient"]
	assert(bool(patient.spec.get("patient", false)) and patient.floor_height > 0.5, "the patient lies on the bed")
	assert(patient.anim != null and patient.anim.player != null and absf(float(patient.anim.player.speed_scale)) < 0.001, "the patient's pose is held")
	# weapons and rounds are bought at the armory counter, not at the tent (ADR-0031)
	game.gold = 5000
	game.place_hero(Rules.CAMP_AT + Vector2(0, 2))
	assert(game.weapon_block("shotgun") != "", "no weapon buying at the tent")
	game.ui.open_shop()
	assert(not game.camp_menu_open, "the shop does not open at the tent")
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	assert(game.weapon_block("shotgun") == "", "the counter sells")
	assert(game.menu_spot() == "shop", "the counter opens the gear tab, not the tent's")
	assert(String(game.ui.context_action().get("text", "")) == "Оружейная", "the counter prompt opens the armory")
	game.ui.open_shop()
	assert(game.camp_menu_open and game.ui.camp_menu.tab == "shop", "the shop opens at the counter")
	game.set_camp_menu(false)
	# shooting over the primitive fence (ADR-0031): the shot reaches a zombie at the fence, walking still stops
	# (the z=2 lane: due east from the hero the medical pavilion's back wall stands (x 7.1), not the fence)
	game.place_hero(Rules.CAMP_AT + Vector2(6.6, 2))
	game.spawn_enemy("zombie")
	var foe = game.enemies[-1]
	foe.at = Rules.CAMP_AT + Vector2(10.6, 2)
	assert(camp.blocked(Rules.CAMP_AT + Vector2(9.89, 2), 0.3), "the fence still stops walking")
	assert(game.obstacle_hit(World.to_3d(game.hero_at, game.muzzle_height()), World.to_3d(foe.at, game.aim_height(foe)), null, 0.045) > 1.0, "the hero sees over the fence")
	assert(game.obstacle_hit(World.to_3d(game.hero_at, 1.18), World.to_3d(foe.at, 1.05), null, 0.065) > 1.0, "a fighter's eyes clear the fence")
	game.direction = Vector2.RIGHT
	game.fire_delay = 0.0
	game.reload_time = 0.0
	game.ammo = maxi(game.ammo, 6)
	var foe_hp: float = foe.hp
	game.shoot(0.0, Vector3(foe.at.x, game.aim_height(foe), foe.at.y))
	game.step_projectiles(0.5)
	assert(foe.hp < foe_hp, "the hero's shot crosses the fence")
	game.kill_enemy(game.enemies.find(foe), foe)
	# a living camp (ADR-0032): five residents (the cook and the radio operator standing, three walking
	# their errands), the tent's first guard on the level's own patrol route, shooting over the fence
	game.place_hero(Rules.CAMP_AT + Vector2(0, 2))
	if game.squad.navigation_dirty:
		game.squad.update_navigation(game)
	assert(game.camp_guards.wanted(game.camp) == 1, "the first tent level holds one guard post")
	assert(game.hire_staff("guard", 0), "the guard is hired into it")
	assert(game.camp_guards.residents.size() == 5, "five residents at level 1: cook, radio op, three walkers")
	for point in CampConfig.get_shared().patrol_route(1):
		assert(not camp.blocked(Rules.CAMP_AT + point, 0.4), "level 1 patrol point %s is free" % point)
	var travelled := {}
	var last_at := {}
	for person in game.camp_guards.residents:
		assert(person.model.visible and person.anim != null, "%s is placed and animated" % person.spec.name)
		assert(not game.squad.fighters.has(person) and not game.squad.guards.has(person) and not game.camp_guards.alive().has(person), "residents are nobody's fighters or targets")
		for point in person.route:
			assert(not camp.blocked(point, 0.32), "resident route point %s is free" % point)
		travelled[person] = 0.0
		last_at[person] = person.at
	game.camp_guards.step(game, game.camp, 0.1)
	var sim_guard = game.camp_guards.alive()[0]
	assert(sim_guard != null and sim_guard.role == CampGuards.ROLE, "the level 1 guard reports")
	var guard_moved := 0.0
	for i in 300:
		var before_guard: Vector2 = sim_guard.at
		game.camp_guards.step(game, game.camp, 0.1)
		guard_moved += sim_guard.at.distance_to(before_guard)
		for person in game.camp_guards.residents:
			var lp: Vector2 = last_at[person]
			travelled[person] = float(travelled[person]) + person.at.distance_to(lp)
			last_at[person] = person.at
	assert(guard_moved > 3.0, "the guard patrols (moved %.1f m in 30 s)" % guard_moved)
	for person in game.camp_guards.residents:
		if person.stationed:
			assert(person.at.distance_squared_to(person.post) < 0.04, "%s stays at its place" % person.spec.name)
		else:
			assert(float(travelled[person]) > 4.0, "%s walks its route (%.1f m)" % [person.spec.name, float(travelled[person])])
	# the guard spots a zombie outside the east fence, closes in and shoots over the low fence
	game.spawn_enemy("zombie")
	var fence_foe = game.enemies[-1]
	fence_foe.at = Rules.CAMP_AT + Vector2(10.8, 2)
	fence_foe.hp = 9999.0
	var fence_hp: float = fence_foe.hp
	for i in 600:
		game.camp_guards.step(game, game.camp, 0.1)
		game.step_projectiles(0.1)
		if fence_foe.hp < fence_hp:
			break
	assert(fence_foe.hp < fence_hp, "the camp guard shoots the zombie at the fence")
	game.kill_enemy(game.enemies.find(fence_foe), fence_foe)
	print("PASS camp1: 34/34 GLB в активной сцене уровня 1, зоны и центр проверены, жители ходят, охрана патрулирует и стреляет через забор")
	quit()
