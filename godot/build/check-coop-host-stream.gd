extends SceneTree
const Squad = preload("res://scripts/squad.gd")
const SupplyDrop = preload("res://scripts/supply_drop.gd")
func _initialize() -> void:
	create_timer(40.0).timeout.connect(func(): quit(8))
	verify.call_deferred()
func make(id: int) -> Node:
	var peer := CoopClient.new()
	peer.me = id
	peer.host = 1
	peer.room_started = true
	peer.players = {1: {"name":"A","hero":"engineer"}, 2: {"name":"B","hero":"engineer"}, 3: {"name":"C","hero":"engineer"}}
	root.add_child(peer)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.join_coop(peer)
	game.hero_id = "engineer"
	game.run_seed = 4521
	game.start_game()
	game.tutorial = null
	game.set_process(false)
	game.sound_on = false
	return game
func verify() -> void:
	var old = make(1)
	var next = make(2)
	var guest = make(3)
	old.squad.sos_wait = 0.01
	old.squad.step_sos(old, 0.02)
	old.supply_drop.apply_state(old, {"id": 7, "x": 20.0, "z": 340.0, "heading": 0.0, "age": SupplyDrop.LAND, "opened": false, "open_left": 0.0})
	old.field_tasks = {"sos": {"who": 3, "left": 4.0}, "supply": {"who": 2, "left": 1.0}}
	old.coop_world.snap_seq = 2700
	var state: PackedByteArray = old.coop_world.build_snapshot()
	assert(next.coop_world.apply_snapshot(state))
	guest.coop_world._on_world(1, state)
	assert(guest.coop_world.last_seq == 2700 and not guest.remote_sos.is_empty())
	assert(guest.supply_drop.running and guest.remote_field_tasks.size() == 2)
	next.coop_peer.host = 2
	next.coop_world.reconstruct_takeover()
	assert(next.squad.sos_unit() != null)
	next.squad.step_sos(next, Squad.SOS_DURATION)
	assert(next.squad.sos_unit() == null)
	next.supply_drop.apply_state(next, {})
	next.field_tasks = {}
	guest.coop_peer.host = 2
	guest.coop_world._on_host_changed(2)
	var new_state: PackedByteArray = next.coop_world.build_snapshot()
	assert(not CoopWorld.decode_snapshot(new_state).has("sos"))
	guest.coop_world._on_world(1, old.coop_world.build_snapshot())
	assert(guest.coop_world.last_seq == 2700, "Old host must be ignored after handover")
	guest.coop_world._on_world(2, PackedByteArray())
	assert(guest.coop_world.last_seq == 2700, "Invalid packet must not change the sequence baseline")
	guest.coop_world._on_world(2, new_state)
	assert(guest.coop_world.last_seq == 0, "The new host's first sequence must apply to an existing guest")
	assert(guest.remote_sos.is_empty() and guest.remote_field_tasks.is_empty() and not guest.supply_drop.running)
	assert(guest.coop_world.latest_sos_progress.sent == 1 and guest.coop_world.latest_sos_progress.mask == old.squad.sos_mask)
	guest.coop_world._on_world(1, state)
	assert(guest.coop_world.last_seq == 0 and guest.remote_sos.is_empty() and not guest.supply_drop.running)
	next.squad.sos_wait = 0.01
	next.squad.step_sos(next, 0.02)
	guest.coop_world._on_world(2, next.coop_world.build_snapshot())
	assert(guest.coop_world.last_seq == 1 and not guest.remote_sos.is_empty())
	guest.coop_world._on_world(2, new_state)
	assert(guest.coop_world.last_seq == 1 and not guest.remote_sos.is_empty(), "Reordered packet from the same host must not rewind field tasks")
	assert(next.squad.sos_sent == 2 and guest.coop_world.latest_sos_progress.sent == 2)
	next.squad.step_sos(next, Squad.SOS_DURATION)
	next.squad.sos_wait = 0.01
	next.squad.step_sos(next, 0.02)
	assert(next.squad.sos_sent == 3 and next.squad.sos_unit() != null)
	next.squad.step_sos(next, Squad.SOS_DURATION)
	next.squad.sos_wait = 0.01
	next.squad.step_sos(next, 0.02)
	assert(next.squad.sos_sent == 3 and next.squad.sos_unit() == null, "Room must never get a fourth SOS after host migration")
	print("PASS three peers: successor resets stream; SOS, crate, and tasks update; obsolete sender dropped; room limit and in-host ordering preserved.")
	for game in [old, next, guest]:
		game.queue_free()
	await process_frame
	quit()
