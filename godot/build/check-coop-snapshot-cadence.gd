extends SceneTree
const WorldSync = preload("res://scripts/net/coop_world.gd")
var ok := true

func _initialize() -> void:
	for fps in [29, 30, 60, 144]:
		_check_cadence([1.0 / float(fps)])
	_check_cadence([0.010, 0.026, 0.017, 0.031, 0.011])
	_check(is_equal_approx(WorldSync._next_snapshot_delay(-0.017), 0.083),
		"ordinary frame overrun must be carried")
	_check(is_equal_approx(WorldSync._next_snapshot_delay(-0.35), 0.1),
		"after a stall, send only the current state and resume at normal cadence")
	if ok:
		print("PASS coop snapshot cadence: 10 Hz at fixed/variable FPS and no stall catch-up")
	quit(0 if ok else 1)

func _check(condition: bool, label: String) -> void:
	if not condition:
		ok = false
		printerr("FAIL: ", label)

func _check_cadence(steps: Array) -> void:
	var countdown := 0.0
	var time := 0.0
	var sent := 0
	var max_step: float = steps.max()
	for i in range(2000):
		var delta: float = steps[i % steps.size()]
		time += delta
		countdown -= delta
		if countdown <= WorldSync.SNAP_DUE_EPSILON:
			_check(absf(time - sent * WorldSync.SNAP_INTERVAL) <= max_step + 0.00001,
				"snapshot deadlines must not drift; time=%s sent=%s steps=%s" % [time, sent, steps])
			sent += 1
			countdown = WorldSync._next_snapshot_delay(countdown)
			if not ok:
				return
	_check(absi(sent - int(time / WorldSync.SNAP_INTERVAL)) <= 1, "long-term frequency is 10 Hz")
