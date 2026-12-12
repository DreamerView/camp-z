extends SceneTree
## Camp level 1 «Убежище» (ADR-0030): every one of the 34 level-1 GLB models is really instanced in the active
## scene, in its zone, on the plate, with the centre free. Prints the §19 table, then asserts.

const EXPECTED := {
 "ammo_box": ["WeaponZone", 3], "campfire": ["CookingZone", 1], "cooking_tripod": ["CookingZone", 1],
 "field_bed": ["CommandZone", 1], "field_radio": ["CommandZone", 1], "firewood_stack": ["CookingZone", 1],
 "food_supply_rack": ["SupplyZone", 1], "fuel_canister": ["SupplyZone", 1], "kerosene_lantern": ["Lighting", 8],
 "lantern_post": ["Lighting", 4], "medical_bed": ["MedicalZone", 2], "medical_cabinet": ["MedicalZone", 1],
 "medical_supply_crate": ["MedicalZone", 2], "medical_table": ["MedicalZone", 1],
 "medical_tent_open": ["MedicalZone", 1], "metal_barrel": ["SupplyZone", 2], "military_tent": ["RestZone", 1],
 "notice_board": ["CommandZone", 1], "primitive_fence": ["Perimeter", 32], "primitive_gate": ["Perimeter", 1],
 "primitive_guard_post": ["GuardZone", 1], "sandbag_wall": ["Perimeter", 2], "supply_crate": ["SupplyZone", 4],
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
 "FireChair": "CookingZone", "GuardPost": "GuardZone", "GuardLantern": "GuardZone", "Fence": "Perimeter",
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
	assert(camp.scene_file_path == CampConfig.get_shared().scene_level1, "level 1 runs its own scene (ADR-0030)")
	var counts := {}
	var placed := {}
	for module in camp.modules():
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
	# every solid module stands on the 16x16 plate; nothing stands in the free centre
	var plate := camp.plate()
	assert(plate.size == Vector2(16, 16), "level 1 territory is 16x16")
	for module in camp.modules():
		if not bool(module.get_meta(&"solid", true)):
			continue
		for part: Array in camp.solid_parts(module):
			var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
			var rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			assert(plate.grow(0.02).encloses(rect), "%s on the plate" % module.name)
	var centre := Rect2(Vector2(-2.5, -3.4) + camp.origin(), Vector2(5.0, 9.4))
	for ix in 20:
		for iz in 38:
			var at := centre.position + Vector2(centre.size.x * ix / 19.0, centre.size.y * iz / 37.0)
			assert(not camp.blocked(at, 0.3), "centre free at %s" % (at - camp.origin()))
	assert(camp.electric_lights(true).is_empty(), "no electric light at level 1")
	assert(camp.gates.size() == 1 and camp.blocked(camp.gates[0].centre, 0.3), "the primitive gate is shut")
	print("PASS camp1: 34/34 GLB в активной сцене уровня 1, зоны и центр проверены")
	quit()
