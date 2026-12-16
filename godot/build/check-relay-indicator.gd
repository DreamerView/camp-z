extends SceneTree
const Indicator = preload("res://scripts/ui/relay_indicator.gd")

class Peer extends RefCounted:
	var path := "RELAY"
	var state := "waiting"
	var game_ms := -1
	var rtt_ms := 777 # cached Worker ping must never be shown as game-path ping
	func active_transport() -> String:
		return path
	func game_latency_status() -> String:
		return state
	func game_latency_ms() -> int:
		return game_ms

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var peer := Peer.new()
	var chip := Indicator.new()
	root.add_child(chip)
	chip.refresh(peer, true)
	assert(chip.visible and chip.label.text == "RELAY · измеряем…")
	peer.state = "good"
	peer.game_ms = 42
	chip.refresh(peer, true)
	assert(chip.label.text == "RELAY · 42 мс")
	peer.path = "P2P"
	chip.refresh(peer, true)
	assert(chip.label.text == "P2P · 42 мс", "transport-only change invalidates cached label")
	peer.path = "MIXED"
	chip.refresh(peer, true)
	assert(chip.label.text == "P2P / RELAY · 42 мс")
	peer.path = "P2P"
	peer.state = "stale"
	chip.refresh(peer, true)
	assert(chip.label.text == "P2P · нет ответа" and not chip.label.text.contains("42"))
	peer.state = "retrying"
	chip.refresh(peer, true)
	assert(chip.label.text == "Переподключение…")
	peer.state = "hidden"
	chip.refresh(peer, true)
	assert(not chip.visible)
	chip.refresh(null, true)
	assert(not chip.visible)
	print("PASS network indicator: transport, real path RTT, stale/reconnect/reset")
	quit()
