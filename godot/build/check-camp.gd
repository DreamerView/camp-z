extends SceneTree
## One permanent shelter scene: layout, collision bounds, walkable space, independent structure levels.

const L1_TYPES := ["survival_shelter", "military_tent", "weapon_stall", "weapon_display", "primitive_fence", "primitive_gate",
	"sandbag_wall", "wooden_barricade", "campfire", "tree_stump", "field_bed", "field_radio", "weapon_table", "wooden_chair",
	"wooden_pallet", "supply_crate", "ammo_box", "supply_sack", "metal_barrel", "fuel_canister", "kerosene_lantern",
	"cooking_tripod", "firewood_stack", "food_supply_rack", "lantern_post", "medical_bed", "medical_supply_crate",
	"medical_table", "medical_tent_open", "notice_board", "camp_watch_1", "survival_backpack", "water_barrel", "medical_cabinet"]
const REMOVED_TYPES := ["wooden_fence", "wooden_gate", "lamp_post", "power_generator", "weapon_rack", "metal_fence", "metal_gate",
	"watchtower", "military_barracks", "engineering_workshop", "engineering_workbench", "military_floodlight"]
const GROUPS := ["Core", "Structures", "Furniture", "Supplies", "Defense", "Equipment", "Lighting", "NPCs", "InteractionPoints", "SpawnPoints"]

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
	assert(camp != null and game.camp_holder.get_child_count() == 1)
	assert(camp.scene_file_path == game.camp_config.scene and game.camp_config.max_camp_level() == 1)
	for group in GROUPS:
		assert(camp.has_node(group), "group " + group)
	var counts := {}
	for module in camp.modules():
		if not module.visible:
			continue
		var type := type_of(module)
		counts[type] = counts.get(type, 0) + 1
		assert(module.get_script() == null, "static prop: " + module.name)
		for mesh: MeshInstance3D in module.find_children("*", "MeshInstance3D", true, false):
			assert(mesh.layers & Camp.PROP_LAYER, "prop light layer: " + module.name)
		assert(not REMOVED_TYPES.has(type), "removed level prop remains: " + type)
	for type in L1_TYPES:
		assert(counts.has(type), "shelter includes " + type)
	assert(counts.size() == L1_TYPES.size(), "shelter has exactly 34 prop types")
	assert(camp.plate().size == Vector2(20, 20))
	var fence: Node3D = camp.get_node("Defense/Fence")
	var batches := fence.find_children("*", "MultiMeshInstance3D", true, false)
	assert(batches.size() == 1 and batches[0].multimesh.instance_count == 32)
	for part: Array in camp.solid_parts(fence):
		var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
		assert(box.end.y >= 1.2 and box.end.y <= 1.5)
	assert(camp.gates.size() == 1 and camp.blocked(camp.gates[0].centre, 0.3))
	for spot in camp.spawn_points():
		assert(not camp.blocked(spot, 0.45), "open spawn point")
	game.gold = 9999
	for slot in 7:
		assert(game.hire_staff("sentry", slot), "every watch post is manned by a hire")
	assert(game.hire_staff("gunsmith") and game.hire_staff("medic"), "the armory and medpost staff are hired")
	game.camp_guards.step_sentries(game, 10.0, true, false)
	var original_sentries: Array = game.camp_guards.sentries.duplicate()
	check_posts(game, camp, 1, original_sentries)
	for level in range(2, 5):
		game.place_hero(camp.towers[0].foot)
		game.interact_nearby()
		assert(not game.hero_tower.is_empty())
		assert(game.upgrade_structure("fence"))
		game.camp.step(100.0)
		assert(game.hero_tower.is_empty() and is_zero_approx(game.hero_altitude()))
		assert(not camp.blocked(game.hero_at, game.PLAYER_RADIUS))
		var expected: Array[String] = ["level_4_wall", "level_4_gate"]
		if level == 2:
			expected = ["wooden_fence", "wooden_gate"]
		elif level == 3:
			expected = ["metal_fence", "metal_gate"]
		assert(game.camp.of("fence").level == level)
		assert(game.camp.camp_level == 1 and camp.plate().size == Vector2.ONE * (19.0 + level))
		var visible_barriers: Array[String] = []
		for module in camp.modules_of("fence"):
			if module.visible and (module.has_meta(&"gate") or module.has_meta(&"batch")):
				visible_barriers.append(type_of(module))
		expected.append("camp_watch_%d" % level)
		assert(visible_barriers == expected)
		check_posts(game, camp, level, original_sentries)
		assert(camp.gates.size() == 1)
		var gate: Dictionary = camp.gates[0]
		assert(camp.blocked(gate.centre, 0.3))
		game.place_hero(Camp.gate_spot(gate, gate.centre + Vector2(0, 2), 1.0))
		assert(game.use_gate() and game.inside_gates(game.hero_at))
		assert(game.use_gate() and not game.inside_gates(game.hero_at))
		if level == 4:
			var wall_part: Array = camp.solid_parts(camp.get_node("Defense/Level4Wall"))[0]
			var gate_part: Array = camp.solid_parts(camp.get_node("Defense/Level4Gate"))[0]
			var wall_box: AABB = (wall_part[0] as Transform3D) * (wall_part[1] as AABB)
			var gate_box: AABB = (gate_part[0] as Transform3D) * (gate_part[1] as AABB)
			assert(absf(wall_box.end.y - gate_box.end.y) < 0.05, "gate and wall tops align")
	game.place_hero(camp.towers[0].foot)
	game.interact_nearby()
	assert(not game.hero_tower.is_empty())
	game.hurt_structure("fence", 99999.0)
	assert(camp.towers.is_empty() and game.hero_tower.is_empty())
	assert(not camp.blocked(game.hero_at, game.PLAYER_RADIUS) and is_zero_approx(game.hero_altitude()))
	game.repair_structure("fence")
	assert(camp.towers.size() == 7 and camp.plate().size == Vector2(23, 23))
	var rest_tent := camp.relative(camp.get_node("Structures/RestTent")).origin
	assert(rest_tent.x > camp.origin().x and rest_tent.z > camp.origin().y + 4.0)
	assert(camp.get_node("Structures/WeaponStall").position.x < 0.0)
	for level in range(2, 5):
		assert(game.upgrade_structure("armory"))
		game.camp.step(150.0)
		var buildings := camp.modules_of("armory").filter(func(module: Node3D):
			return module.visible and module.get_parent().name == &"Structures" and bool(module.get_meta(&"solid", true)))
		assert(buildings.size() == 1 and type_of(buildings[0]) == "gun_station_%d" % level)
		assert(buildings[0].position.x < 0.0 and is_equal_approx(buildings[0].position.z, -0.5))
		assert(camp.plate().encloses(camp.ground_rect(buildings[0])), "armory fits before HQ expansion")
		for path in ["Furniture/ArmoryCounter", "Structures/WeaponDisplay", "Supplies/AmmoBox1", "Supplies/AmmoBox2",
				"Supplies/AmmoBox3", "Lighting/StallLantern"]:
			assert(camp.get_node(path).visible, "armory %d keeps %s" % [level, path])
		for step in range(9):
			var spot := camp.origin() + Vector2(-3.55 - 0.2 * step, -0.5)
			assert(not camp.blocked(spot, 0.35), "armory %d entrance at step %d" % [level, step])
		game.place_hero(camp.origin() + Vector2(-4.05, -0.5))
		game.interact_nearby()
		assert(game.camp_menu_open and game.ui.camp_menu.tab == "shop")
		game.set_camp_menu(false)
		assert(game.camp_guards.staff["Gunsmith"].model.visible)
	for level in range(2, 5):
		assert(game.upgrade_structure("medpost"))
		game.camp.step(150.0)
		var model := "med_station_%d" % level
		var visible_medical: Array[String] = []
		for module in camp.modules_of("medpost"):
			if module.visible:
				visible_medical.append(type_of(module))
				for part: Array in camp.solid_parts(module):
					var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
					assert(camp.plate().encloses(Rect2(Vector2(box.position.x, box.position.z),
							Vector2(box.size.x, box.size.z))), "medical station stays inside the camp")
		assert(model in visible_medical and not "medical_tent_open" in visible_medical)
		assert(visible_medical.filter(func(kind: String): return kind.begins_with("med_station_")).size() == 1)
		for step in range(9):
			var spot := camp.origin() + Vector2(2.85 + 0.2 * step, 0.5)
			assert(not camp.blocked(spot, 0.35),
					"medpost %d approach at step %d" % [level, step])
		game.place_hero(camp.origin() + Vector2(4.45, 0.5))
		game.interact_nearby()
		assert(game.camp_menu_open and game.ui.camp_menu.tab == "medpost")
		game.set_camp_menu(false)
		assert(game.camp_guards.staff["Medic"].model.visible)
		assert(game.camp_guards.staff["Patient"].model.visible)
	var start_gate: Vector2 = camp.gates[0].centre - camp.origin()
	for level in range(2, 5):
		assert(game.upgrade_structure("hq"))
		game.camp.step(150.0)
		assert(game.camp.camp_level == 1 and camp.plate().size == Vector2(23, 23))
		var buildings := camp.modules_of("hq").filter(func(module: Node3D):
			return module.visible and module.get_parent().name == &"Structures")
		assert(buildings.size() == 1 and type_of(buildings[0]) == "command_%d" % level)
		for path in ["Furniture/FieldBed", "Furniture/WeaponTable", "Furniture/TableChair",
				"Equipment/FieldRadio", "Equipment/SurvivalBackpack", "Lighting/CommandLantern"]:
			assert(camp.get_node(path).visible, "command %d keeps %s" % [level, path])
		var hq_bounds := camp.ground_rect(buildings[0])
		assert(camp.plate().encloses(hq_bounds))
		assert(camp.blocked(Vector2(hq_bounds.get_center().x, hq_bounds.position.y + 0.1), 0.2))
		for step in range(12):
			var spot := camp.origin() + Vector2(0.0, -3.35 - 0.2 * step)
			assert(not camp.blocked(spot, 0.35), "command %d entrance and interior at step %d" % [level, step])
		assert(game.menu_spot(camp.origin() + Vector2(0, -4.92)) == "", "old desk no longer opens the menu")
		game.place_hero(camp.origin() + Vector2(0, -3.35))
		game.interact_nearby()
		assert(game.camp_menu_open, "command desk is reachable")
		game.set_camp_menu(false)
		assert(camp.gates.size() == 1)
		var gate: Dictionary = camp.gates[0]
		assert((gate.centre - camp.origin()).is_equal_approx(start_gate))
		game.place_hero(Camp.gate_spot(gate, gate.centre + Vector2(0, 2), 1.0))
		assert(game.use_gate() and game.inside_gates(game.hero_at))
		assert(game.use_gate() and not game.inside_gates(game.hero_at))
		for point in game.camp_config.patrol_route(1):
			assert(not camp.blocked(camp.origin() + point, 0.35), "patrol %s route stays open at command %d" % [point, level])
	var restored := CampState.new().setup(game.camp_config)
	restored.restore(game.camp.snapshot())
	assert(restored.camp_level == 1 and restored.territory().size == Vector2(23, 23))
	var legacy := CampState.new().setup(game.camp_config)
	legacy.restore({CampState.CAMP: {"level": 3, "left": 12.0, "total": 40.0, "waited": 5.0}})
	assert(legacy.camp_level == 1 and not legacy.camp_building())
	assert(not ResourceLoader.exists("res://assets/camp/Camp.tscn"))
	print("PASS check-camp: fence expansion, 28 watch-post entries and exits, upgrades, breach and repair, gates, approaches and legacy saves")
	quit()


func check_posts(game, camp: Camp, level: int, sentries: Array) -> void:
	var batch := camp.watch_batch
	assert(Camp.level_of(batch) == level and type_of(batch) == "camp_watch_%d" % level)
	assert(batch.get_meta(&"pieces").size() == 7 and camp.watch_markers.size() == 7)
	assert(camp.towers.size() == 7, "accessible posts at level %d: %s" % [level, camp.towers.map(func(t): return t.watch_slot)])
	assert(game.camp_guards.sentries_alive() == sentries and sentries.size() == 7)
	var gate: Dictionary = camp.gates[0]
	var line: float = gate.centre.distance_to(camp.origin())
	for i in range(-76, 77):
		var offset := i * line / 77.0
		for side in [-1, 1]:
			assert(camp.blocked(camp.origin() + Vector2(offset, side * line), 0.1))
			assert(camp.blocked(camp.origin() + Vector2(side * line, offset), 0.1))
	for i in 7:
		var marker := camp.watch_markers[i]
		var place := camp.relative(marker).origin
		var sentry = sentries[i]
		assert(marker.name == "GuardSpawnPoint" and sentry.model.position.is_equal_approx(place))
		assert(is_zero_approx(place.y) if level == 1 else place.y > 2.5 and place.y < 3.2)
		assert(Vector2(place.x, place.z).distance_to(gate.centre) > 7.0)
		var tower: Dictionary = camp.towers[i]
		assert(tower.watch_slot == i and camp.plate().has_point(tower.foot))
		assert(not camp.blocked(tower.foot, game.PLAYER_RADIUS))
		game.place_hero(tower.foot)
		game.interact_nearby()
		assert(game.hero_tower.get("watch_slot", -1) == i, "E enters watch post %d at level %d" % [i, level])
		assert(is_equal_approx(game.hero_altitude(), place.y))
		assert(tower.deck.has_point(game.hero_at))
		assert(game.hero_at.distance_to(sentry.at) >= game.PLAYER_RADIUS + game.squad.RADIUS - 0.001)
		game.interact_nearby()
		assert(game.hero_tower.is_empty() and game.hero_at.is_equal_approx(tower.foot))
	assert(not camp.show_structures(game.camp) and camp.watch_batch == batch)
	var restored := CampState.new().setup(CampConfig.get_shared())
	restored.restore(game.camp.snapshot())
	assert(restored.of(CampState.FENCE).level == level)
	var reloaded := load(CampConfig.get_shared().scene).instantiate() as Camp
	root.add_child(reloaded)
	reloaded.show_structures(restored)
	assert(Camp.level_of(reloaded.watch_batch) == level and reloaded.watch_markers.size() == 7)
	reloaded.free()
