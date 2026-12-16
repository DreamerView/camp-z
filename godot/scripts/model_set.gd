## Which copy of the GLB models the game loads. The optimized set (tools/optimize_models.gd) keeps every model
## within its triangle budget (budget() below): same skeletons, node names, clips and materials, fewer polygons;
## its textures are limited by tools/texture_budget.py. Since 2.4.0 (ADR-0019, approved by the owner) the game
## loads the optimized set; false = the original assets in assets/models, assets/camp and assets/staff.
class_name ModelSet

const OPTIMIZED := true

## Triangles allowed per model of the optimized set, by file name (first match wins): characters seen close keep
## more, the crowd and the props seen from the camera's height less. Anything else: DEFAULT_BUDGET.
const DEFAULT_BUDGET := 5000
const KEEP := 1 << 30                     # copied as is, never simplified
const BUDGETS := [
	# 2.10.0 (ADR-0027): budgets raised back towards the originals. Every GLB is imported with mesh LODs
	# (meshes/generate_lods), so the crowd and the props far from the camera draw lighter copies by themselves.
	["staff_", 20000],                    # camp guards, medic, armourer, settlement guards (50k originals), up to 8 on screen
	["woman_", 30000],                    # heroes (50k originals): the menu and the camera show them close
	["engineer.", 30000], ["ranger.", 30000], ["doctor.", 30000], ["heavy.", 30000],
	["follower_", 15000],                 # = the originals
	["tank.", 25000], ["gromila.", 12000], ["zombie_hunter.", 9000],
	["zombie_dog", 8000],
	["zombie", 6000],                     # = the originals; up to 170 on the field, far ones on LODs
	["m14.", 5000], ["m4.", 5000], ["ak47.", 5000], ["shotgun.", 4000], ["pistol.", 3000],
	# camp props (tools/import_prop.py from the owner's 1.5M-triangle sources, one file for both sets)
	["military_tent.", 20000], ["military_barracks.", 24000], ["engineering_workshop.", 24000], ["watchtower.", 16000],
	["campfire.", 10000], ["wooden_gate.", 10000], ["metal_gate.", 10000],
	["sandbag_wall.", 8000], ["supply_crate.", 8000], ["wooden_barricade.", 8000], ["weapon_table.", 8000],
	["power_generator.", 8000], ["weapon_rack.", 8000], ["medical_cabinet.", 8000], ["engineering_workbench.", 8000],
	["survival_shelter.", 16000], ["weapon_stall.", 12000], ["primitive_gate.", 8000], ["primitive_fence.", 5000],
	["weapon_display.", 6000], ["tree_stump.", 3000], ["wooden_pallet.", 3000],
	["cooking_tripod.", 4000], ["firewood_stack.", 4000], ["food_supply_rack.", 6000], ["lantern_post.", 3000],
	["medical_bed.", 6000], ["medical_supply_crate.", 4000], ["medical_table.", 6000], ["medical_tent_open.", 16000],
	["notice_board.", 4000], ["primitive_guard_post.", 8000], ["survival_backpack.", 4000], ["water_barrel.", 4000],
	["field_bed.", 6000], ["military_floodlight.", 5000],
	# palisade (16 panels) and steel fence (27 panels) are one MultiMesh each: per panel less
	["wooden_fence.", 5000], ["metal_fence.", 4000],
	["level_4_wall.", 10000], ["level_4_gate.", 11000],
	["med_station_", 18000],
	["kerosene_lantern.", 4000], ["metal_barrel.", 4000], ["wooden_chair.", 4000], ["field_radio.", 4000],
	["supply_sack.", 4000], ["lamp_post.", 4000], ["ammo_box.", 3000], ["fuel_canister.", 3000],
	# One airdrop at a time; explicit caps keep the parachute lines and open crate silhouette intact.
	["airdrop_plane.", 14000], ["airdrop_parachute.", 11000],
	["airdrop_crate.", 9500], ["airdrop_crate_open.", 13500],
	["turret.", 5200],
	["electro_station.", 8000], ["police_station.", 8000],   # buildings (town only): interiors keep their atlas
	# the forest (tools/build_foliage.py): leaf and grass cards cut out by their PNG atlas' alpha. Simplifying
	# breaks the cards and the re-export writes the atlas as JPEG without alpha (2.4.0: trees became dark
	# boxes), so they are copied byte for byte
	["pine.", KEEP], ["maple.", KEEP], ["rocks.", KEEP], ["brush.", KEEP], ["grass.", KEEP], ["flowers_", KEEP],
]

static func budget(file: String) -> int:
	var name := file.get_file()
	for entry: Array in BUDGETS:
		if name.begins_with(entry[0]):
			return entry[1]
	return DEFAULT_BUDGET

static func models() -> String:
	return "res://assets/models-optimized/" if OPTIMIZED else "res://assets/models/"

static func staff() -> String:
	return "res://assets/staff-optimized/" if OPTIMIZED else "res://assets/staff/"

static func camp_config() -> String:
	return "res://assets/camp-optimized/camp.tres" if OPTIMIZED else "res://assets/camp/camp.tres"
