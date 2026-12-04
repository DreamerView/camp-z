## Builds the camp level scenes from the imported models and their layout data.
##
## godot --headless --path . --script res://tools/build_camp_levels.gd -- [level ...]
##
## For every assets/camp/level_<n>.json (written by tools/import_camp_level.py) this writes
## assets/camp/level_<n>.tscn: a CampLevel with the GLB, Spawn markers, the Interact marker at the fire,
## the fire's light and embers. Without arguments it builds every level it finds.
extends SceneTree

const CampLevelScript = preload("res://scripts/camp/camp_level.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var numbers: Array[int] = []
	for arg in args:
		numbers.append(int(arg))
	if numbers.is_empty():
		var index := 1
		while FileAccess.file_exists("res://assets/camp/level_%d.json" % index):
			numbers.append(index)
			index += 1
	for number in numbers:
		build(number)
	quit()

func build(number: int) -> void:
	var text := FileAccess.get_file_as_string("res://assets/camp/level_%d.json" % number)
	var data: Dictionary = JSON.parse_string(text)
	var root := Node3D.new()
	root.name = "CampLevel%d" % number
	root.set_script(CampLevelScript)
	var foot: Array = data.footprint
	root.footprint = Rect2(foot[0], foot[1], foot[2], foot[3])
	var flat := PackedFloat32Array()
	for box in data.boxes:
		for value in box:
			flat.append(float(value))
	root.boxes = flat
	root.gate = PackedFloat32Array(data.gate if data.gate != null else [])

	var model := (load(data.model) as PackedScene).instantiate() as Node3D
	model.name = "Model"
	root.add_child(model)
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.owner = null                     # keep the GLB as one instanced child
	model.owner = root

	var spawns := Node3D.new()
	spawns.name = "Spawns"
	root.add_child(spawns)
	spawns.owner = root
	for index in data.spawns.size():
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % (index + 1)
		marker.position = Vector3(data.spawns[index][0], 0.0, data.spawns[index][1])
		spawns.add_child(marker)
		marker.owner = root

	var fire := Vector3(data.fire[0], 0.0, data.fire[1])
	var interact := Marker3D.new()
	interact.name = "Interact"
	interact.position = fire
	root.add_child(interact)
	interact.owner = root

	# Same light as the world's camp fire had; world.gd drives its night glow.
	var light := OmniLight3D.new()
	light.name = "FireLight"
	light.position = fire + Vector3(0.0, 1.21, 0.0)
	light.light_color = Color("#ff9b53")
	light.light_energy = 0.75
	light.omni_range = 11.5
	root.add_child(light)
	light.owner = root

	var pack := PackedScene.new()
	var err := pack.pack(root)
	var path := "res://assets/camp/level_%d.tscn" % number
	if err == OK:
		err = ResourceSaver.save(pack, path)
	print("CAMP_SCENE %s err=%d spawns=%d boxes=%d fire=%s" % [path, err, data.spawns.size(), data.boxes.size(), fire])
	root.free()
