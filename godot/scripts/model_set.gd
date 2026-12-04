## Which copy of the GLB models the game loads. The optimized set (tools/optimize_models.gd) keeps every model
## within 5000 triangles: same skeletons, clips and textures, fewer polygons. false = the original assets (the default: the lighter set barely sped up loading,
## textures did, and the camp and heroes looked worse).
class_name ModelSet

const OPTIMIZED := false

static func models() -> String:
	return "res://assets/models-optimized/" if OPTIMIZED else "res://assets/models/"

static func camp_config() -> String:
	return "res://assets/camp-optimized/camp_levels.tres" if OPTIMIZED else "res://assets/camp/camp_levels.tres"
