extends RefCounted
## Local nickname shared by the menu and both game modes. Kept apart from the run and relay token.
const PATH := "user://camp_z_player.cfg"
const MAX_NAME := 10
const DEFAULT_NAME := "Игрок"
static var dev_name := ""
static var dev_tutorial_answered := false

static func clean(value: String) -> String:
	var out := ""
	for i in value.length():
		var code := value.unicode_at(i)
		if code == 9 or code == 10 or code == 13:
			out += " "
		elif code >= 32 and code != 127 and not (code >= 0x202a and code <= 0x202e) and not (code >= 0x2066 and code <= 0x2069):
			out += value[i]
	return out.strip_edges().left(MAX_NAME).strip_edges()

static func saved_name() -> String:
	if DevMode.enabled and not dev_name.is_empty():
		return dev_name
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return ""
	return clean(str(cfg.get_value("player", "name", "")))

static func display_name() -> String:
	var name := saved_name()
	return DEFAULT_NAME if name.is_empty() else name

static func save(value: String) -> bool:
	var name := clean(value)
	if name.is_empty():
		return false
	if DevMode.enabled:
		dev_name = name
		return true
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("player", "name", name)
	return write_profile(cfg)

static func tutorial_answered() -> bool:
	if DevMode.enabled and dev_tutorial_answered:
		return true
	var cfg := ConfigFile.new()
	return cfg.load(PATH) == OK and bool(cfg.get_value("tutorial", "answered", false))

static func mark_tutorial_answered() -> void:
	if DevMode.enabled:
		dev_tutorial_answered = true
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("tutorial", "answered", true)
	write_profile(cfg)

## The last real solo lobby that successfully entered a match, not the currently browsed options.
static func last_solo() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return {}
	return {
		"hero": str(cfg.get_value("last_solo", "hero", "")),
		"difficulty": str(cfg.get_value("last_solo", "difficulty", "")),
		"season": str(cfg.get_value("last_solo", "season", "")),
	}

static func remember_solo(hero: String, difficulty: String, season: String) -> void:
	if DevMode.enabled:
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("last_solo", "hero", hero)
	cfg.set_value("last_solo", "difficulty", difficulty)
	cfg.set_value("last_solo", "season", season)
	write_profile(cfg)

static func write_profile(cfg: ConfigFile) -> bool:
	if cfg.save(PATH) != OK:
		return false
	if OS.has_feature("web"):
		JavaScriptBridge.force_fs_sync()
	return true

static func field(parent: Control, touch: bool) -> LineEdit:
	var entry := LineEdit.new()
	entry.name = "PlayerNameField"
	entry.max_length = MAX_NAME
	entry.placeholder_text = "Имя или никнейм · до %d символов" % MAX_NAME
	entry.custom_minimum_size.y = 54 if touch else 48
	entry.add_theme_font_size_override("font_size", 18)
	parent.add_child(entry)
	return entry

static func focus_at(field: LineEdit, at: Vector2) -> void:
	if is_instance_valid(field) and field.editable and field.is_visible_in_tree() and field.get_global_rect().has_point(at):
		field.grab_focus()
