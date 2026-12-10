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
	["staff_", 9000],                     # camp guards, medic, armourer, settlement guards (50k originals)
	["woman_", 16000],                    # heroes (50k originals): the menu shows them close
	["engineer.", 16000], ["ranger.", 16000], ["doctor.", 16000], ["heavy.", 16000],
	["follower_", 8000],
	["tank.", 10000], ["gromila.", 7000], ["zombie_hunter.", 6000],
	["zombie_dog", 4000],
	["zombie", 3500],                     # up to 170 on the field at once
	["military_tent.", 5200], ["turret.", 5200], ["campfire.", 4000], ["sandbag_wall.", 3000],
	["m14.", 3000], ["m4.", 3000], ["ak47.", 3000], ["shotgun.", 2500], ["pistol.", 2000],
	["supply_crate.", 2500], ["wooden_barricade.", 2500], ["weapon_table.", 2500], ["power_generator.", 2500],
	["field_bed.", 2000], ["weapon_rack.", 3500], ["medical_cabinet.", 3000],
	["kerosene_lantern.", 1500], ["metal_barrel.", 1500], ["wooden_chair.", 1500], ["field_radio.", 1500],
	["supply_sack.", 1500], ["lamp_post.", 1500], ["ammo_box.", 1200], ["fuel_canister.", 1200],
	# the survivors' camp's palisade and gate (2.9.0: the owner's log models, tools/import_prop.py at these budgets,
	# one file for both sets): the palisade's 19 panels are one MultiMesh
	["wooden_fence.", 2000], ["wooden_gate.", 3000],
	# the military outpost (camp level 3, tools/import_prop.py at these budgets, so both sets hold the same file):
	# the steel fence's 27 panels are one MultiMesh; fence and gate are the owner's 2.9.0 models (riveted steel
	# plates), the watchtower the 2.7.0 one (back in 2.9.1; ADR-0025)
	["metal_fence.", 2500], ["metal_gate.", 4000], ["watchtower.", 4500], ["military_barracks.", 5000],
	["engineering_workshop.", 5000], ["engineering_workbench.", 2000], ["military_floodlight.", 1500],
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
