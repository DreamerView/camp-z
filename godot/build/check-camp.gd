extends SceneTree

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound_on = false
	game.hero_id = "ranger"
	game.start_game()
	game.set_physics_process(false)
	var camp: Camp = game.camp_level()
	assert(game.camp_config.ids().size() == 5 and camp != null and game.camp_holder.get_child_count() == 1)
	verify_layout(camp)
	verify_levels(camp)
	# the survivors'/outpost scene (camp levels 2-3) is checked on its own instance too (ADR-0030)
	var full := (load(game.camp_config.scene) as PackedScene).instantiate() as Camp
	root.add_child(full)
	verify_layout(full)
	verify_levels(full)
	full.queue_free()
	assert(game.camp_hp == game.camp_max_hp and game.camp_max_hp == game.camp.total_max_hp() and game.squad.fighters.is_empty())
	assert(game.camp_status.visible)
	game.place_hero(camp.interact_point())
	game.gold = 100
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F
	key.pressed = true
	game._unhandled_input(key)
	assert(game.gold == 100 and game.camp_level() == camp and game.squad.fighters.is_empty())
	# damage and repair keep the scene and the level
	game.hurt_structure("hq", 100.0)
	assert(game.camp_hp == game.camp_max_hp - 100.0)
	game.repair_structure("hq")
	assert(game.camp_hp == game.camp_max_hp and game.gold < 100 and game.camp_level() == camp)
	preload("res://build/check-squad.gd").add_fighters(game)
	var ally = game.squad.fighters[0]
	var inside := camp.plate().get_center()
	game.place_hero(inside)
	game.squad.place(game, ally, inside + Vector2(0.6, 0))
	game.spawn_enemy("zombie")
	var enemy = game.enemies[-1]
	enemy.at = inside + Vector2(0, 0.7)
	enemy.floor_height = game.hero_floor
	game.invincible = 0.0
	var hero_hp: float = game.hero_hp
	var ally_hp: float = ally.hp + ally.armor
	assert(game.camp_shelters(inside) and not game.camp_shelters(camp.plate().end + Vector2.ONE))
	assert(not game.can_pin(enemy, 1.0))
	game.hit_around(enemy, 1.4, 12.0, 0.6, false)
	assert(game.hero_at == inside and game.hero_hp == hero_hp and ally.hp + ally.armor == ally_hp)
	# the fence down: no more shelter; the tent standing keeps the squad
	game.hurt_structure("fence", 99999.0)
	assert(not game.camp_shelters(inside) and game.can_pin(enemy, 1.0))
	game.hit_around(enemy, 1.4, 12.0, 0.0, false)
	assert(game.hero_hp < hero_hp and ally.hp + ally.armor < ally_hp and game.squad.fighters == [ally])
	game.exit_to_menu()
	assert(game.camp_level() == camp and game.camp_holder.get_child_count() == 1 and game.squad.waiting.is_empty())
	game.start_game()
	assert(game.camp_level() == camp and game.camp_hp == game.camp_max_hp and game.camp_closed() and game.squad.fighters.is_empty())
	for module in camp.modules_of("fence"):
		assert(module.visible == (Camp.level_of(module) <= 1 and Camp.camp_level_of(module) <= 1), "a new run shows the first level again")
	assert(camp.plate() == Rect2(camp.origin() + Vector2(-8, -8), Vector2(16, 16)), "a new run's plate is the first level's")
	print("PASS camp: level 1's own scene with 34 prop types and the modular survivors'/outpost scene, clean layout at every structure and camp level, free paths at level 4 and camp levels 2 and 3, fence and gates 1.2-2 m above the hero and shut all round, the outpost's metal fence replaces the palisade, damage and repair keep the scene, fence shelter and breach, retained squad, new run at level 1")
	quit()

const PROP_TYPES := ["military_tent", "campfire", "field_bed", "weapon_table", "wooden_chair", "supply_crate", "ammo_box",
	"sandbag_wall", "wooden_barricade", "metal_barrel", "fuel_canister", "kerosene_lantern", "supply_sack", "field_radio", "medic_post"]
## Level 1's own scene (CampLevel1.tscn, ADR-0030) uses exactly these 34 models («Убежище»).
const L1_TYPES := ["survival_shelter", "military_tent", "weapon_stall", "weapon_display", "primitive_fence", "primitive_gate",
	"sandbag_wall", "wooden_barricade", "campfire", "tree_stump", "field_bed", "field_radio", "weapon_table", "wooden_chair",
	"wooden_pallet", "supply_crate", "ammo_box", "supply_sack", "metal_barrel", "fuel_canister", "kerosene_lantern",
	"cooking_tripod", "firewood_stack", "food_supply_rack", "lantern_post", "medical_bed", "medical_supply_crate",
	"medical_table", "medical_tent_open", "notice_board", "primitive_guard_post", "survival_backpack", "water_barrel",
	"medical_cabinet"]
## The survivors' camp (camp level 2) adds these to the first level's models.
const LEVEL_2_TYPES := ["wooden_fence", "wooden_gate", "lamp_post", "medical_cabinet", "power_generator", "weapon_rack"]
## The military outpost (camp level 3) adds these.
const LEVEL_3_TYPES := ["metal_fence", "metal_gate", "watchtower", "military_barracks", "engineering_workshop",
	"engineering_workbench", "military_floodlight"]
const GROUPS := ["Core", "Structures", "Furniture", "Supplies", "Defense", "Equipment", "Lighting", "NPCs",
	"InteractionPoints", "SpawnPoints"]

static func type_of(module: Node3D) -> String:
	return String(module.get_meta(&"model")) if module.has_meta(&"batch") else module.scene_file_path.get_file().get_basename()

## The plate a module must stay on: its camp level's territory.
static func plate_of(camp: Camp, module: Node3D) -> Rect2:
	var ground := CampConfig.get_shared().territory(Camp.camp_level_of(module))
	return Rect2(ground.position + camp.origin(), ground.size)

## Every prop type is there as its own instance of one shared model (the palisade's panels: one MultiMesh), nothing
## overlaps, floats or leaves its camp level's plate, the start spots and the paths between the zones are free,
## fuel is far from the fire.
func verify_layout(camp: Camp) -> void:
	for group in GROUPS:
		assert(camp.has_node(group), "group " + group)
	var by_type := {}
	var meshes := {}
	for module in camp.modules():
		var type := type_of(module)
		by_type[type] = by_type.get(type, 0) + 1
		for mesh: MeshInstance3D in module.find_children("*", "MeshInstance3D", true, false):
			assert(meshes.get(type, mesh.mesh) == mesh.mesh, "%s copies share one mesh" % type)
			meshes[type] = mesh.mesh
			assert(mesh.layers & Camp.PROP_LAYER, "camp props are on the lantern's layer")
		assert(module.get_script() == null, "props run no script")
		if Camp.camp_level_of(module) == 1:
			# «Убежище» (ADR-0030) legitimately uses the medical cabinet the survivors' camp brought first
			assert(not LEVEL_2_TYPES.has(type) or (type == "medical_cabinet" and camp.scene_file_path == CampConfig.get_shared().scene_level1), "the first level has none of the second's models")
		if Camp.camp_level_of(module) <= 2:
			assert(not LEVEL_3_TYPES.has(type), "the first levels have none of the outpost's models")
	var level1_scene := camp.scene_file_path == CampConfig.get_shared().scene_level1
	if level1_scene:
		for type in L1_TYPES:
			assert(by_type.has(type), "level 1 has a " + type)
		assert(by_type.size() == L1_TYPES.size(), "level 1 uses exactly its 34 models (%d)" % by_type.size())
		# the primitive fence: one batch module, one MultiMesh, ~1.2-1.5 m tall, and its gate marked
		var fence: Node3D = camp.get_node("Defense/Fence")
		var fence_batches := fence.find_children("*", "MultiMeshInstance3D", true, false)
		assert(fence_batches.size() == 1 and fence.get_meta(&"pieces").size() == fence_batches[0].multimesh.instance_count)
		assert(fence_batches[0].multimesh.instance_count >= 26, "the primitive fence runs all round")
		for part: Array in camp.solid_parts(fence):
			var fbox: AABB = (part[0] as Transform3D) * (part[1] as AABB)
			assert(fbox.end.y >= 1.2 and fbox.end.y <= 1.5, "the primitive fence stands %.2f m high" % fbox.end.y)
		assert(camp.get_node("Defense/MainGate").has_meta(&"gate"), "the primitive gate is a gate")
	else:
		for type in PROP_TYPES + LEVEL_2_TYPES + LEVEL_3_TYPES:
			assert(by_type.has(type), "camp has a " + type)
		assert(by_type.size() == PROP_TYPES.size() + LEVEL_2_TYPES.size() + LEVEL_3_TYPES.size())
		verify_outpost_fences(camp)
	# solid modules one at a time: their boxes stay on the plate and never cross another module's
	var rects := {}
	var shown := {}
	for module in camp.modules():
		shown[module] = module.visible
	for module in camp.modules():
		if not bool(module.get_meta(&"solid", true)):
			continue
		for other in camp.modules():
			other.visible = other == module
		camp.rebuild_boxes()
		rects[module] = []
		for i in camp.box_count():
			assert(plate_of(camp, module).encloses(camp.box_rect(i)), "%s stays on its plate" % module.name)
			rects[module].append(camp.box_rect(i))
	for module in camp.modules():
		module.visible = shown[module]
	camp.rebuild_boxes()
	var solids := rects.keys()
	for i in solids.size():
		for j in range(i + 1, solids.size()):
			if not together(solids[i], solids[j]):
				continue                  # never shown at the same camp level (the palisade and a watchtower)
			for a: Rect2 in rects[solids[i]]:
				for b: Rect2 in rects[solids[j]]:
					assert(not a.intersects(b), "%s and %s overlap" % [solids[i].name, solids[j].name])
	# everything stands on the ground or on the top of what it rests on
	for module in camp.modules():
		if module.has_meta(&"rests_on"):
			var support: Node3D = module.get_node(module.get_meta(&"rests_on"))
			var top := -INF
			var area := Rect2()
			for mesh: MeshInstance3D in support.find_children("*", "MeshInstance3D", true, false):
				var box: AABB = camp.relative(mesh) * mesh.get_aabb()
				top = maxf(top, box.end.y)
				area = Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			assert(absf(camp.relative(module).origin.y - top) < 0.01, "%s rests on %s" % [module.name, support.name])
			var foot := camp.relative(module).origin
			assert(area.has_point(Vector2(foot.x, foot.z)), "%s stands within %s's top" % [module.name, support.name])
		else:
			# `sunk`: the workshop's floor slab is let into the ground so its floor is the ground
			assert(absf(camp.relative(module).origin.y + float(module.get_meta(&"sunk", 0.0))) < 0.001, "%s stands on the ground" % module.name)
	# room for players and allies
	var spots := camp.spawn_points()
	assert(spots.size() >= 8)
	for spot in spots:
		assert(not camp.blocked(spot, 0.45), "spawn %s is free" % spot)
	var fire := camp.interact_point()
	for module in camp.modules():
		if type_of(module) in ["fuel_canister", "metal_barrel", "power_generator"]:
			assert(Vector2(camp.relative(module).origin.x, camp.relative(module).origin.z).distance_to(fire) > 3.0, "fuel is far from the fire")
	if level1_scene:
		verify_walkways_1(camp)
	else:
		verify_walkways(camp)
	assert(camp.lantern_light() != null and camp.lantern_light().light_cull_mask == Camp.PROP_LAYER and not camp.lantern_light().shadow_enabled)
	assert(camp.fire_light() != null and not camp.fire_light().shadow_enabled)
	if level1_scene:
		assert(camp.electric_lights(true).is_empty(), "no electric lamps at camp level 1 (ADR-0030)")
		return
	# electric lamps: at most three a camp level, no shadows, camp props only, off until their level and the night
	var lamps := camp.electric_lights(true)
	for level in [2, 3]:
		var of_level := lamps.filter(func(lamp: Node): return Camp.at_camp_level(lamp, level))
		assert(of_level.size() >= 1 and of_level.size() <= 3, "camp level %d has 1-3 electric lights" % level)
	for lamp in lamps:
		assert(lamp.light_cull_mask == Camp.PROP_LAYER and not lamp.shadow_enabled and not lamp.visible and Camp.camp_level_of(lamp) >= 2)
	assert(camp.electric_lights().is_empty(), "no lamp at the first camp level")

## The survivors'/outpost scene's fences (camp levels 2-3 of the one modular scene, ADR-0030 keeps it as is).
func verify_outpost_fences(camp: Camp) -> void:
	# the metal fence one MultiMesh of its card (2 triangles a panel), replacing the palisade
	var metal: Node3D = camp.get_node("Defense/MetalFence")
	var metal_batches := metal.find_children("*", "MultiMeshInstance3D", true, false)
	assert(metal_batches.size() == 1 and metal.get_meta(&"pieces").size() == metal_batches[0].multimesh.instance_count)
	assert(metal_batches[0].multimesh.instance_count >= 25 and Camp.camp_level_of(metal) == 3)
	assert(metal_batches[0].multimesh.mesh == (load(ModelSet.models() + "metal_fence.glb").instantiate().find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh)
	for name in ["Defense/Palisade", "Defense/MainGate", "Defense/GateBrace", "Defense/GateBrace2"]:
		assert(Camp.camp_level_until(camp.get_node(name)) == 2, "%s gives way to the outpost" % name)
	var towers := 0
	var floods := 0
	for module in camp.modules():
		var kind := type_of(module)
		if kind == "watchtower":
			towers += 1
		if kind == "military_floodlight":
			floods += 1
	assert(towers == 4 and floods >= 4)
	# the palisade: one module, one MultiMesh of the fence model for all its panels, sharing the fence's mesh
	var palisade: Node3D = camp.get_node("Defense/Palisade")
	var batches := palisade.find_children("*", "MultiMeshInstance3D", true, false)
	assert(batches.size() == 1 and palisade.get_meta(&"pieces").size() == batches[0].multimesh.instance_count)
	assert(batches[0].multimesh.instance_count >= 16 and palisade.find_children("*", "MeshInstance3D", true, false).is_empty())
	verify_heights(camp)
	assert(batches[0].multimesh.mesh == (load(ModelSet.models() + "wooden_fence.glb").instantiate().find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh)

## Hero's height (Squad.BODY_HEIGHT) and how much taller the fence and the gates stand (ADR-0025: 1-2 m).
const HERO_HEIGHT := 1.8
const ABOVE_HERO := 1.2

## The palisade, the metal fence and both gates stand well above the hero, and their boxes as tall (ADR-0025); each
## gate is marked `gate`.
func verify_heights(camp: Camp) -> void:
	for name in ["Defense/Palisade", "Defense/MetalFence", "Defense/MainGate", "Defense/MetalGate"]:
		var module: Node3D = camp.get_node(name)
		var parts: Array = camp.solid_parts(module)
		assert(not parts.is_empty())
		for part: Array in parts:
			var box: AABB = (part[0] as Transform3D) * (part[1] as AABB)
			assert(box.end.y >= HERO_HEIGHT + ABOVE_HERO and box.end.y <= HERO_HEIGHT + 2.0, "%s stands %.2f m high" % [name, box.end.y])
	assert(camp.get_node("Defense/MainGate").has_meta(&"gate") and camp.get_node("Defense/MetalGate").has_meta(&"gate"))

## A camp level with a gate: exactly one, shut (a box across it), with free ground in front of it on both sides.
func verify_gate(camp: Camp) -> void:
	assert(camp.gates.size() == 1, "one gate")
	var gate: Dictionary = camp.gates[0]
	assert(camp.blocked(gate.centre, 0.3), "the gate is shut")
	for side in [false, true]:
		var spot := Camp.gate_spot(gate, camp.origin(), 1.1, side)
		assert(not camp.blocked(spot, 0.43), "free ground in front of the gate at %s" % (spot - camp.origin()))
		assert(camp.gate_near(spot, 1.9) == gate, "the gate is at hand from %s" % (spot - camp.origin()))

## Two modules can stand at the same camp level.
static func together(a: Node, b: Node) -> bool:
	return maxi(Camp.camp_level_of(a), Camp.camp_level_of(b)) <= mini(Camp.camp_level_until(a), Camp.camp_level_until(b))

## Every structure at its top level: still nothing crosses, the spawn spots and walkways stay free; back to
## level 1 the upper levels' modules hide again. Each module belongs to a structure and a level in 1..4.
func verify_levels(camp: Camp) -> void:
	var ids := CampConfig.get_shared().ids()
	for module in camp.modules():
		var id := Camp.structure_of(module)
		assert(id == "" or ids.has(id), "%s belongs to a known structure" % module.name)
		assert(Camp.level_of(module) >= 1 and Camp.level_of(module) <= 4)
		assert(Camp.camp_level_of(module) >= 1 and Camp.camp_level_of(module) <= CampConfig.get_shared().max_camp_level())
	if camp.scene_file_path == CampConfig.get_shared().scene_level1:
		verify_levels_1(camp)
		return
	for id in ["hq", "medpost", "armory", "supply", "fence"]:
		for level in range(1, 5):
			if level > 1:
				assert(camp.modules_of(id, level).size() >= camp.modules_of(id, level - 1).size())
		assert(camp.modules_of(id, 1).size() > 0, id + " has a first level")
		assert(camp.modules_of(id, 4).size() > camp.modules_of(id, 1).size(), id + " grows with its level")
	var top := {}
	for id in ids:
		top[id] = [4, false]
	camp.show_levels(top)
	for spot in camp.spawn_points():
		assert(not camp.blocked(spot, 0.45), "spawn %s is free at level 4" % spot)
	verify_walkways(camp)
	# the survivors' camp on top: every structure at its top level and camp level 2 together
	for module in camp.modules():
		if Camp.camp_level_of(module) >= 2:
			assert(not module.visible, "%s waits for its camp level" % module.name)
	assert(camp.show_levels(top, 2), "camp level 2 brings its boxes in")
	for module in camp.modules():
		assert(module.visible == (Camp.camp_level_of(module) <= 2), "%s shows at the top levels of camp level 2" % module.name)
	for spot in camp.spawn_points():
		assert(not camp.blocked(spot, 0.45), "spawn %s is free at camp level 2" % spot)
	verify_walkways(camp)
	verify_walkways_2(camp)
	var first_level := {}
	for id in ids:
		first_level[id] = [1, false]
	camp.show_levels(first_level, 2)
	verify_walkways(camp)
	verify_walkways_2(camp)
	# the military outpost on top: the palisade, its gate and braces give way to the metal fence and gate; the rest
	# of the survivors' camp stays
	assert(camp.show_levels(top, 3), "camp level 3 brings its boxes in")
	for module in camp.modules():
		assert(module.visible == Camp.at_camp_level(module, 3), "%s at camp level 3" % module.name)
	assert(not camp.get_node("Defense/Palisade").visible and camp.get_node("Defense/MetalFence").visible)
	assert(camp.get_node("Defense/GateSandbags").visible and camp.get_node("Defense/EntranceSandbags").visible, "the entrance's sandbags stay")
	for spot in camp.spawn_points():
		assert(not camp.blocked(spot, 0.45), "spawn %s is free at camp level 3" % spot)
	verify_walkways(camp)
	verify_walkways_3(camp)
	camp.show_levels(first_level, 3)
	verify_walkways(camp)
	verify_walkways_3(camp)
	var ruins := {}
	for id in ids:
		ruins[id] = [4, true]
	assert(camp.show_levels(ruins, 3), "a fallen fence opens the boxes")
	for module in camp.modules_of("fence"):
		assert(not module.visible)
	assert(camp.gates.is_empty(), "the breach takes the gate with the fence")
	assert(camp.show_levels(ruins, 2), "the survivors' camp in ruins")
	for module in camp.modules_of("fence"):
		assert(not module.visible)
	var first := {}
	for id in ids:
		first[id] = [1, false]
	camp.show_levels(first)
	for module in camp.modules():
		assert(module.visible == (Camp.level_of(module) <= 1 and Camp.camp_level_of(module) <= 1))
	assert(not camp.show_levels(first), "showing the same levels again changes nothing")

## Level 1's own scene (ADR-0030): each structure has its first level; structure levels change no visuals here
## (the shelter, stall and fence stand as built), the breach takes the fence and gate with it.
func verify_levels_1(camp: Camp) -> void:
	for id in ["hq", "medpost", "armory", "supply", "fence"]:
		assert(camp.modules_of(id, 1).size() > 0, id + " has a first level")
	var top := {}
	for id in CampConfig.get_shared().ids():
		top[id] = [4, false]
	camp.show_levels(top)
	for spot in camp.spawn_points():
		assert(not camp.blocked(spot, 0.45), "spawn %s is free at top levels" % spot)
	verify_walkways_1(camp)
	var ruins := {}
	for id in CampConfig.get_shared().ids():
		ruins[id] = [4, true]
	assert(camp.show_levels(ruins, 1), "a fallen fence opens the boxes")
	for module in camp.modules_of("fence"):
		assert(not module.visible)
	assert(camp.gates.is_empty(), "the breach takes the gate with the fence")
	var first := {}
	for id in CampConfig.get_shared().ids():
		first[id] = [1, false]
	camp.show_levels(first)
	assert(not camp.show_levels(first), "showing the same levels again changes nothing")

## Camp level 1's own scene: up to the shut primitive gate from outside, from its inner side through the free
## centre to the shelter (inside it, between bed and table), into the medical pavilion, to the stall counter,
## the supply corner, the rest tent, the cooking fire and the guard post; the primitive fence and its gate shut
## all round (16 x 16 m plate).
func verify_walkways_1(camp: Camp) -> void:
	verify_gate(camp)
	var paths := [[Vector2(0, 10.5), Vector2(0, 8.6)], [Vector2(0, 6.8), Vector2(0, 2.0)],
		[Vector2(0, 2.0), Vector2(0, -3.4)], [Vector2(0, -3.4), Vector2(-0.1, -4.9)],
		[Vector2(0, 2.0), Vector2(2.6, -0.5)], [Vector2(2.6, -0.5), Vector2(4.45, -0.5)],
		[Vector2(4.45, -0.5), Vector2(4.45, 0.5)],
		[Vector2(0, 2.0), Vector2(2.8, -4.6)], [Vector2(2.8, -4.6), Vector2(4.15, -5.5)],
		[Vector2(0, 2.0), Vector2(-2.6, -4.6)], [Vector2(-2.6, -4.6), Vector2(-3.35, -5.25)],
		[Vector2(0, 2.0), Vector2(-3.3, 0.5)], [Vector2(-3.3, 0.5), Vector2(-3.6, 3.2)],
		[Vector2(-3.6, 3.2), Vector2(-4.05, 3.35)],
		[Vector2(0, 2.0), Vector2(3.4, 3.4)], [Vector2(3.4, 3.4), Vector2(3.95, 4.4)]]
	for path in paths:
		for step in 31:
			var at: Vector2 = camp.origin() + path[0].lerp(path[1], step / 30.0)
			assert(not camp.blocked(at, 0.4), "camp level 1 walkway %s free at %s" % [path, at - camp.origin()])
	for angle_step in 72:
		var angle := TAU * angle_step / 72.0
		var direction := Vector2(cos(angle), sin(angle))
		var start := camp.origin() + direction * 3.0
		var end := camp.origin() + direction * 9.5
		var hit := false
		for step in 66:
			if camp.blocked(start.lerp(end, step / 65.0), 0.3):
				hit = true
				break
		assert(hit, "the primitive fence closes the way out at %d degrees" % roundi(rad_to_deg(angle)))

## Camp level 2: up to the shut gate from outside, from its inner side to each zone (the guard post, the armory's
## counter, the medical ward, the generator) and round inside the palisade; and the palisade closed all round.
func verify_walkways_2(camp: Camp) -> void:
	verify_gate(camp)
	var paths := [[Vector2(-0.4, 12.5), Vector2(-0.4, 10.5)], [Vector2(-0.4, 8.0), Vector2(-0.4, 5.6)], [Vector2(-0.4, 5.6), Vector2(0.3, 5.4)],
		[Vector2(-0.4, 6.1), Vector2(3.4, 6.3)], [Vector2(3.4, 6.3), Vector2(3.4, 6.9)], [Vector2(3.4, 6.9), Vector2(5.35, 6.0)],
		[Vector2(5.35, 6.0), Vector2(5.4, 2.6)], [Vector2(5.4, 2.6), Vector2(5.4, 0.0)], [Vector2(5.4, 0.0), Vector2(7.2, -1.0)],
		[Vector2(5.4, 0.0), Vector2(5.4, -7.8)], [Vector2(5.4, -7.8), Vector2(-1.8, -7.0)], [Vector2(-1.8, -7.0), Vector2(-5.4, -6.6)],
		[Vector2(-5.4, -6.6), Vector2(-5.4, -1.6)], [Vector2(-5.4, -1.6), Vector2(-6.4, 2.4)], [Vector2(-6.4, 2.4), Vector2(-4.4, 6.4)],
		[Vector2(-4.4, 6.4), Vector2(-0.4, 6.1)]]
	for path in paths:
		for step in 31:
			var at: Vector2 = camp.origin() + path[0].lerp(path[1], step / 30.0)
			assert(not camp.blocked(at, 0.4), "camp level 2 walkway %s free at %s" % [path, at - camp.origin()])
	# the palisade and its gate are shut all round: walking straight out anywhere hits a box
	for angle_step in 72:
		var angle := TAU * angle_step / 72.0
		var direction := Vector2(cos(angle), sin(angle))
		var start := camp.origin() + direction * 6.0
		var end := camp.origin() + direction * 13.5
		var hit := false
		for step in 76:
			if camp.blocked(start.lerp(end, step / 75.0), 0.3):
				hit = true
				break
		assert(hit, "the palisade closes the way out at %d degrees" % roundi(rad_to_deg(angle)))

## Camp level 3: up to the shut metal gate from outside, from its inner side past the old sandbags to the fire, to
## the barracks' door, into the open workshop to its bench, to the armory's counter and the medical ward; the
## barracks and the workshop walls are solid; the metal fence and its gate shut all round (to 17.5 m out).
func verify_walkways_3(camp: Camp) -> void:
	verify_gate(camp)
	var paths := [[Vector2(-3.66, 15.0), Vector2(-3.66, 13.4)], [Vector2(-3.66, 11.2), Vector2(-1.2, 10.4)], [Vector2(-1.2, 10.4), Vector2(-0.4, 9.2)], [Vector2(-0.4, 9.2), Vector2(-0.4, 5.6)],
		[Vector2(-0.4, 5.6), Vector2(0.3, 5.4)], [Vector2(5.4, 0.0), Vector2(5.4, -5.0)], [Vector2(5.4, -5.0), Vector2(4.6, -6.3)],
		[Vector2(4.6, -6.3), Vector2(2.62, -6.6)],
		[Vector2(-0.4, 6.1), Vector2(-4.4, 6.4)], [Vector2(-4.4, 6.4), Vector2(-6.4, 2.4)], [Vector2(-6.4, 2.4), Vector2(-9.6, 1.6)],
		[Vector2(5.4, 0.0), Vector2(7.2, -1.0)], [Vector2(-5.4, -1.6), Vector2(-5.4, -6.6)], [Vector2(-1.2, 10.6), Vector2(6.0, 10.6)]]
	for path in paths:
		for step in 31:
			var at: Vector2 = camp.origin() + path[0].lerp(path[1], step / 30.0)
			assert(not camp.blocked(at, 0.4), "camp level 3 walkway %s free at %s" % [path, at - camp.origin()])
	for inside in [Vector2(5.0, -9.66), Vector2(1.8, -9.66), Vector2(8.2, -9.66), Vector2(-12.05, 1.8), Vector2(-9.9, 4.2), Vector2(-9.9, -0.6)]:
		assert(camp.blocked(camp.origin() + inside, 0.1), "solid at %s" % inside)
	for angle_step in 96:
		var angle := TAU * angle_step / 96.0
		var direction := Vector2(cos(angle), sin(angle))
		var start := camp.origin() + direction * 8.0
		var end := camp.origin() + direction * 17.5
		var hit := false
		for step in 96:
			if camp.blocked(start.lerp(end, step / 95.0), 0.3):
				hit = true
				break
		assert(hit, "the metal fence closes the way out at %d degrees" % roundi(rad_to_deg(angle)))

func verify_walkways(camp: Camp) -> void:
	# the open entrance (south) and the walk from it past the fire to the tent, the table and the stores
	for path in [[Vector2(0.3, 5.4), Vector2(0.2, 2.6)], [Vector2(0.2, 2.6), Vector2(1.6, 0.4)], [Vector2(1.6, 0.4), Vector2(1.5, -0.68)], [Vector2(1.5, -0.68), Vector2(-0.6, -0.68)],
			[Vector2(1.6, 0.4), Vector2(2.2, -0.4)], [Vector2(-1.4, 2.4), Vector2(-2.6, 0.6)]]:
		for step in 21:
			var at: Vector2 = camp.origin() + path[0].lerp(path[1], step / 20.0)
			assert(not camp.blocked(at, 0.4), "walkway %s free at %s" % [path, at])
