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
		assert(module.visible == (Camp.level_of(module) <= 1), "a new run shows the first level again")
	print("PASS camp: modular scene with 15 prop types, clean layout at every structure level, free paths at level 4, damage and repair keep the scene, fence shelter and breach, retained squad, new run at level 1")
	quit()

const PROP_TYPES := ["military_tent", "campfire", "field_bed", "weapon_table", "wooden_chair", "supply_crate", "ammo_box",
	"sandbag_wall", "wooden_barricade", "metal_barrel", "fuel_canister", "kerosene_lantern", "supply_sack", "field_radio", "medic_post"]
const GROUPS := ["Core", "Structures", "Furniture", "Supplies", "Defense", "Equipment", "Lighting", "NPCs",
	"InteractionPoints", "SpawnPoints"]

## Every prop type is there as its own instance of one shared model, nothing overlaps, floats or leaves the
## plate, the start spots and the paths between the zones are free, fuel is far from the fire.
func verify_layout(camp: Camp) -> void:
	for group in GROUPS:
		assert(camp.has_node(group), "group " + group)
	var by_type := {}
	var meshes := {}
	for module in camp.modules():
		var type := module.scene_file_path.get_file().get_basename()
		by_type[type] = by_type.get(type, 0) + 1
		for mesh: MeshInstance3D in module.find_children("*", "MeshInstance3D", true, false):
			assert(meshes.get(type, mesh.mesh) == mesh.mesh, "%s copies share one mesh" % type)
			meshes[type] = mesh.mesh
			assert(mesh.layers & Camp.PROP_LAYER, "camp props are on the lantern's layer")
		assert(module.get_script() == null, "props run no script")
	for type in PROP_TYPES:
		assert(by_type.has(type), "camp has a " + type)
	assert(by_type.size() == PROP_TYPES.size())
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
			assert(camp.plate().encloses(camp.box_rect(i)), "%s stays on the plate" % module.name)
			rects[module].append(camp.box_rect(i))
	for module in camp.modules():
		module.visible = shown[module]
	camp.rebuild_boxes()
	var solids := rects.keys()
	for i in solids.size():
		for j in range(i + 1, solids.size()):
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
			assert(absf(camp.relative(module).origin.y) < 0.001, "%s stands on the ground" % module.name)
	# room for players and allies
	var spots := camp.spawn_points()
	assert(spots.size() >= 8)
	for spot in spots:
		assert(not camp.blocked(spot, 0.45), "spawn %s is free" % spot)
	var fire := camp.interact_point()
	for module in camp.modules():
		if module.scene_file_path.get_file().get_basename() in ["fuel_canister", "metal_barrel"]:
			assert(Vector2(camp.relative(module).origin.x, camp.relative(module).origin.z).distance_to(fire) > 3.0, "fuel is far from the fire")
	verify_walkways(camp)
	assert(camp.lantern_light() != null and camp.lantern_light().light_cull_mask == Camp.PROP_LAYER and not camp.lantern_light().shadow_enabled)
	assert(camp.fire_light() != null and not camp.fire_light().shadow_enabled)

## Every structure at its top level: still nothing crosses, the spawn spots and walkways stay free; back to
## level 1 the upper levels' modules hide again. Each module belongs to a structure and a level in 1..4.
func verify_levels(camp: Camp) -> void:
	var ids := CampConfig.get_shared().ids()
	for module in camp.modules():
		var id := Camp.structure_of(module)
		assert(id == "" or ids.has(id), "%s belongs to a known structure" % module.name)
		assert(Camp.level_of(module) >= 1 and Camp.level_of(module) <= 4)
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
	var ruins := {}
	for id in ids:
		ruins[id] = [4, true]
	assert(camp.show_levels(ruins), "a fallen fence opens the boxes")
	for module in camp.modules_of("fence"):
		assert(not module.visible)
	var first := {}
	for id in ids:
		first[id] = [1, false]
	camp.show_levels(first)
	for module in camp.modules():
		assert(module.visible == (Camp.level_of(module) <= 1))
	assert(not camp.show_levels(first), "showing the same levels again changes nothing")

func verify_walkways(camp: Camp) -> void:
	# the open entrance (south) and the walk from it past the fire to the tent, the table and the stores
	for path in [[Vector2(0.3, 5.4), Vector2(0.2, 2.6)], [Vector2(0.2, 2.6), Vector2(1.6, 0.4)], [Vector2(1.6, 0.4), Vector2(1.5, -0.68)], [Vector2(1.5, -0.68), Vector2(-0.6, -0.68)],
			[Vector2(1.6, 0.4), Vector2(2.2, -0.4)], [Vector2(-1.4, 2.4), Vector2(-2.6, 0.6)]]:
		for step in 21:
			var at: Vector2 = camp.origin() + path[0].lerp(path[1], step / 20.0)
			assert(not camp.blocked(at, 0.4), "walkway %s free at %s" % [path, at])
