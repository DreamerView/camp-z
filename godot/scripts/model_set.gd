## Which copy of the GLB models the game loads. The optimized set (tools/optimize_models.gd) keeps every model
## within 5000 triangles: same skeletons, clips and textures, fewer polygons. false = the original assets.
class_name ModelSet

const OPTIMIZED := true

static func models() -> String:
	return "res://assets/models-optimized/" if OPTIMIZED else "res://assets/models/"

static func camp_config() -> String:
	return "res://assets/camp-optimized/camp_levels.tres" if OPTIMIZED else "res://assets/camp/camp_levels.tres"
