extends SceneTree
## Bakes the interface art taken from the game's own models: hero portraits (assets/ui/hero_portraits.webp, 4x2
## cells, classes across, men above women) and white weapon silhouettes (assets/ui/weapon_icons.png, one column).
## Run (a window is needed): godot --path . -s build/capture-ui-art.gd
const Rules = preload("res://scripts/rules.gd")
const CLASSES := ["ranger", "doctor", "engineer", "heavy"]
const CELL := Vector2i(192, 240)
const GUN := Vector2i(256, 96)

func _initialize() -> void:
	run.call_deferred()

func stage(size: Vector2i) -> SubViewport:
	var view := SubViewport.new()
	view.size = size
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	return view

func lamp(view: SubViewport, angles: Vector3, color: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = color
	light.light_energy = energy
	view.add_child(light)

func run() -> void:
	await weapons()
	await heroes()
	print("PASS ui art")
	quit()

func weapons() -> void:
	var view := stage(GUN * 3)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.add_child(camera)
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var sheet := Image.create_empty(GUN.x, GUN.y * Rules.WEAPONS.size(), false, Image.FORMAT_RGBA8)
	var row := 0
	for id in Rules.WEAPONS:
		var path := "res://assets/models-optimized/%s.glb" % id
		if not ResourceLoader.exists(path):
			path = "res://assets/models/%s.glb" % id
		var gun: Node3D = load(path).instantiate()
		view.add_child(gun)
		var box := AABB()
		for mesh: MeshInstance3D in gun.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = white
			var part := mesh.global_transform * mesh.get_aabb()
			box = part if box.size == Vector3.ZERO else box.merge(part)
		print(id, " ", box.size)
		# the muzzle looks along the longest side; show it pointing left
		var along_x := box.size.x > box.size.z
		var middle := box.get_center()
		var eye := Vector3(0, 0, 3) if along_x else Vector3(3, 0, 0)
		camera.look_at_from_position(middle + eye, middle)
		camera.size = maxf(box.size.y, maxf(box.size.x, box.size.z) * float(GUN.y) / GUN.x) * 1.04
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var shot := view.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		for y in shot.get_height():
			for x in shot.get_width():
				shot.set_pixel(x, y, Color(1, 1, 1, shot.get_pixel(x, y).a))
		shot.resize(GUN.x, GUN.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(shot, Rect2i(Vector2i.ZERO, GUN), Vector2i(0, row * GUN.y))
		row += 1
		gun.free()
	sheet.save_png("res://assets/ui/weapon_icons.png")
	view.queue_free()

func heroes() -> void:
	var view := stage(CELL * 3)
	var camera := Camera3D.new()
	camera.fov = 22.0
	view.add_child(camera)
	lamp(view, Vector3(-28, 42, 0), Color("#ffe2bd"), 1.55)
	lamp(view, Vector3(-15, -150, 0), Color("#9fc0d8"), 1.3)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color("#8d99a0")
	air.environment.ambient_light_energy = 0.55
	view.add_child(air)
	var game = load("res://main.tscn").instantiate()
	game.behind_menu = true
	game.profile_path = "user://ui-art.cfg"
	root.add_child(game)
	for i in 30:
		await process_frame
	var sheet := Image.create_empty(CELL.x * CLASSES.size(), CELL.y * 2, false, Image.FORMAT_RGBA8)
	for woman in 2:
		for column in CLASSES.size():
			game.choose_hero(("woman_" if woman == 1 else "") + CLASSES[column], false)
			for i in 40:
				await process_frame
			var hero: Node3D = game.menu_hero
			var home: Node = hero.get_parent()
			var before := hero.transform
			hero.reparent(view, false)
			hero.transform = Transform3D.IDENTITY
			for i in 12:
				await process_frame
			var rig: Skeleton3D = hero.find_children("*", "Skeleton3D", true, false)[0]
			var head := rig.find_bone("Head")
			for index in rig.get_bone_count():
				if head < 0 and rig.get_bone_name(index).ends_with("Head"):
					head = index
			var at := (rig.global_transform * rig.get_bone_global_pose(head)).origin
			camera.look_at_from_position(at + Vector3(0.62, 0.06, 1.62), at + Vector3(0.0, -0.06, 0.0))
			for i in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			var shot := view.get_texture().get_image()
			shot.convert(Image.FORMAT_RGBA8)
			shot.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(shot, Rect2i(Vector2i.ZERO, CELL), Vector2i(column * CELL.x, woman * CELL.y))
			hero.reparent(home, false)
			hero.transform = before
	sheet.save_webp("res://assets/ui/hero_portraits.webp", true, 0.9)
	sheet.save_png("res://build/qa/hero-portraits.png")
