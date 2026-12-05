extends SceneTree
# Asset protection (docs/PERFORMANCE_POLICY.md, "Asset Protection Policy"): every GLB in the project must match the
# SHA-256 recorded in build/glb-manifest.txt. A changed, missing or new GLB fails the check. Optimisation never
# edits models; when the owner approves a new or replaced model, record it with:
#   godot --headless --path . -s build/check-assets.gd -- --update
const MANIFEST := "res://build/glb-manifest.txt"
const SKIP := ["res://.godot", "res://build", "res://tools"]     # tools/: raw sources, kept locally (not in git)

func _initialize() -> void:
	var found := {}
	collect("res://", found)
	if OS.get_cmdline_user_args().has("--update"):
		var keys := found.keys()
		keys.sort()
		var file := FileAccess.open(MANIFEST, FileAccess.WRITE)
		for path in keys:
			file.store_line("%s  %s" % [found[path], path])
		file.close()
		print("PASS assets: manifest written, %d GLB files" % keys.size())
		quit()
		return
	var recorded := {}
	var text := FileAccess.get_file_as_string(MANIFEST)
	for line in text.split("\n", false):
		var parts := line.split("  ", false, 1)
		if parts.size() == 2:
			recorded[parts[1].strip_edges()] = parts[0].strip_edges()
	var problems: Array[String] = []
	if recorded.is_empty():
		problems.append("no manifest at %s (run with -- --update once the models are approved)" % MANIFEST)
	for path in recorded:
		if not found.has(path):
			problems.append("missing: " + path)
		elif found[path] != recorded[path]:
			problems.append("changed: " + path)
	for path in found:
		if not recorded.has(path):
			problems.append("new, not in the manifest: " + path)
	for problem in problems:
		print("  " + problem)
	print(("PASS assets: %d GLB files unchanged" % found.size()) if problems.is_empty() else ("FAIL assets: %d problems" % problems.size()))
	quit(0 if problems.is_empty() else 1)

func collect(folder: String, found: Dictionary) -> void:
	for skip in SKIP:
		if folder.trim_suffix("/") == skip:
			return
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for name in dir.get_directories():
		collect(folder.path_join(name), found)
	for name in dir.get_files():
		if name.get_extension().to_lower() == "glb":
			var path := folder.path_join(name)
			found[path] = FileAccess.get_sha256(path)
