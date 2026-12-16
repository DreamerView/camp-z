extends SceneTree

const Profile = preload("res://scripts/player_profile.gd")
const Hud = preload("res://scripts/hud.gd")

class FocusLog extends Logger:
	var mutex := Mutex.new()
	var failures := 0

	func _log_error(function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, _error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if function != "grab_focus":
			return
		mutex.lock()
		failures += 1
		mutex.unlock()

	func count() -> int:
		mutex.lock()
		var result := failures
		mutex.unlock()
		return result

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	assert(OS.get_environment("CAMPZ_TEST_ISOLATED") == "1", "run with temporary AppData")
	var log := FocusLog.new()
	OS.add_logger(log)
	Hud.force_touch = false
	assert(Profile.save("Курсант"))
	var menu = load("res://boot.tscn").instantiate()
	root.add_child(menu)
	while not menu.ready_to_play():
		await process_frame
	menu.show_controls()
	menu.utility_body.find_child("StartTutorial", true, false).pressed.emit()
	var game = menu.game
	assert(game.active and game.tutorial != null)
	var hud = game.ui
	assert(not hud.has_touch)
	game.set_pause(true)
	var resume := hud.overlay.find_child("Resume", true, false) as Button
	assert(resume != null)
	await process_frame
	assert(resume.has_focus(), "active pause menu must retain keyboard focus")

	hud.show_menu("player_name")
	var stale_field: LineEdit = hud.profile_text_field
	game.set_pause(true) # replace the name menu before its deferred focus request
	var stale_resume := hud.overlay.find_child("Resume", true, false) as Button
	game.set_pause(true) # the old button is detached, but queued focus and hover may still fire
	var live_resume := hud.overlay.find_child("Resume", true, false) as Button
	assert(not stale_field.is_inside_tree() and not stale_resume.is_inside_tree())
	stale_resume.mouse_entered.emit()
	await process_frame
	assert(live_resume.has_focus(), "only the current menu may take focus")

	hud.show_menu("player_name")
	await process_frame
	assert(hud.profile_text_field.has_focus(), "the visible name field must still receive focus")
	game.exit_to_menu()
	await process_frame
	OS.remove_logger(log)
	if log.count() > 0:
		printerr("FAIL menu focus: %d invalid focus requests" % log.count())
		quit(1)
		return
	print("PASS menu focus: desktop tutorial, rapid pause/name transitions, detached hover, keyboard focus")
	quit()
