## The debug mode with everything open (ADR-0024). Off for every player: it comes on only by asking for it —
## `?dev=1` in the page's address (web), `-- --dev` on the command line (editor, desktop) or Ctrl+Shift+D on the
## start menu (which also turns it off). While it is on a "DEV" mark stays on screen.
##
## It never touches the save: Game keeps its settings in memory and does not write user://camp_z.cfg (nor does the
## start menu); turning the mode off reads the file again, so options, records, ability XP and watched stories are
## as they were. A dev run starts as any other (camp level 1, the pistol, the saved ability level) with four
## allowances: endless money (Game.top_up_dev_money), an unbreakable camp (Game.hurt_structure), endless health
## (Game.hurt_hero) and instant building: upgrades and camp levels are done as soon as they are bought
## (Game.complete_dev_builds). Balance numbers are not changed. Co-op runs get nothing: the room's state stays the same for
## everyone.
class_name DevMode
extends RefCounted

## Money a dev run has: whatever is spent comes back at once.
const MONEY := 999999

static var enabled := false
static var _asked := false

## Turned on by the launch (URL or command line) once per session; later the menu's combination decides.
static func from_launch() -> bool:
	if not _asked:
		_asked = true
		enabled = enabled or asked_by_launch()
	return enabled

static func asked_by_launch() -> bool:
	if OS.get_cmdline_user_args().has("--dev"):
		return true
	if not OS.has_feature("web"):
		return false
	var query = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('dev') || ''", true)
	return query != null and str(query) == "1"

## The menu's combination: Ctrl+Shift+D (physical key, any layout).
static func is_toggle(event: InputEvent) -> bool:
	return (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_D
			and event.ctrl_pressed and event.shift_pressed and not event.alt_pressed)

## The on-screen mark: a small red "DEV" plate, top left, above everything, ignoring the mouse.
static func make_mark() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.name = "DevMark"
	layer.layer = 120
	var plate := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#b3202ae6")
	box.set_corner_radius_all(6)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 2
	box.content_margin_bottom = 2
	plate.add_theme_stylebox_override("panel", box)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.position = Vector2(8, 8)
	var text := Label.new()
	text.name = "Text"
	text.text = "DEV"
	text.add_theme_font_size_override("font_size", 16)
	text.add_theme_color_override("font_color", Color.WHITE)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(text)
	layer.add_child(plate)
	layer.visible = enabled
	return layer
