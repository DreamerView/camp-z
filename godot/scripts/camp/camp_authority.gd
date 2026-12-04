## Authoritative camp state of one game room: the camp level, the upgrade check, the gold it costs, the
## transition between levels and where every player lands. Clients only ask and play the result.
##
## It never touches nodes: requests come in as plain values and everything it decides goes out as signals
## carrying plain Dictionaries (ints, floats, Arrays), so the same object can run on a server and its events
## can be sent to clients unchanged. Camp Z has no network layer yet: today the game runs it in-process as
## the host, with itself as the only client (game.gd). A networked room would call the same methods from
## its RPC handlers and forward the signals to every peer.
##
##   upgrade_started  {seq, from, to, cost, spawns: {player_id: [x, z]}}   every client fades out and swaps
##   upgrade_finished {seq, level}                                          every client has the new camp
##   upgrade_failed   {seq, level, refund, reason}                          clients restore the old camp
##
## A request is refused while a transition runs, so gold is never taken twice and two upgrades never overlap.
class_name CampAuthority
extends RefCounted

signal upgrade_started(event: Dictionary)
signal upgrade_finished(event: Dictionary)
signal upgrade_failed(event: Dictionary)

## Seconds to wait for slow clients before the upgrade is completed without them (they catch up from
## snapshot()); a client that fails to load the new camp rolls the upgrade back for everyone.
const CLIENT_TIMEOUT := 12.0

var config: CampConfig
var level := 1
var seq := 0
## The running transition (the upgrade_started event) or empty.
var transition: Dictionary = {}
var waiting: Dictionary = {}          # client id -> true while that client is still loading
var elapsed := 0.0
## Shared room resources. The room's bank: an object with gold_amount() -> int, spend(int), refund(int).
var bank: Object

func _init(camp_config: CampConfig, room_bank: Object) -> void:
	config = camp_config
	bank = room_bank

func reset() -> void:
	level = 1
	transition = {}
	waiting.clear()
	elapsed = 0.0

func busy() -> bool:
	return not transition.is_empty()

## Fights are suspended for the whole room while the screen is dark (no damage, no hits, no spawns).
func combat_paused() -> bool:
	return busy()

func next_cost() -> int:
	return 0 if config.is_max(level) else config.spec(level + 1).cost

## Why an upgrade would be refused now ("" = it would go through).
##   players: [{id, at: Vector2, alive: bool}], requester: player id
func check(requester: int, players: Array, interact: Vector2, reach: float) -> String:
	if busy():
		return "busy"
	if config.is_max(level):
		return "max"
	var asker: Dictionary = {}
	for player in players:
		if player.id == requester:
			asker = player
	if asker.is_empty() or not asker.alive:
		return "dead"
	if (asker.at as Vector2).distance_to(interact) > reach:
		return "far"
	if bank.gold_amount() < next_cost():
		return "gold"
	return ""

## The upgrade request of one player. On success the gold is taken at once and upgrade_started goes out.
##   spawns: open spots inside the next camp (its CampLevel markers), first one for the requester
##   clients: ids of every connected client that has to swap its camp (default: the players' ids)
## Returns the refusal reason or "".
func request_upgrade(requester: int, players: Array, interact: Vector2, reach: float, spawns: Array, clients: Array = []) -> String:
	var refusal := check(requester, players, interact, reach)
	if refusal != "":
		return refusal
	var cost := next_cost()
	bank.spend(cost)
	seq += 1
	elapsed = 0.0
	transition = {"seq": seq, "from": level, "to": level + 1, "cost": cost, "spawns": assign_spawns(requester, players, spawns)}
	waiting.clear()
	for id in (clients if not clients.is_empty() else players.map(func(p): return p.id)):
		waiting[id] = true
	upgrade_started.emit(transition.duplicate(true))
	return ""

## Every living player gets a spawn point of their own, the requester first; the dead stay where they are
## (an upgrade never brings anyone back). If players outnumber the markers, the extra ones stand on a ring
## around the last marker, 0.9 m apart. Without markers (the next camp could not be read) players stay put.
static func assign_spawns(requester: int, players: Array, spawns: Array) -> Dictionary:
	var living := players.filter(func(p): return p.alive)
	living.sort_custom(func(a, b): return a.id == requester or (b.id != requester and a.id < b.id))
	var result := {}
	for index in living.size():
		var spot: Vector2
		if spawns.is_empty():
			spot = living[index].at                  # nothing known about the next camp: stay put
		elif index < spawns.size():
			spot = spawns[index]
		else:
			var extra := index - spawns.size()
			spot = (spawns[-1] as Vector2) + Vector2(0.9, 0.0).rotated(float(extra) * TAU / 6.0) * (1 + extra / 6)
		result[living[index].id] = [spot.x, spot.y]
	return result

## A client has the new camp on screen (still dark) and its players placed.
func client_ready(client: int, event_seq: int) -> void:
	if not busy() or event_seq != transition.seq:
		return
	waiting.erase(client)
	if waiting.is_empty():
		finish()

## A client could not load the new camp: the whole room goes back to the old one and the gold is returned.
func client_failed(_client: int, event_seq: int, reason: String) -> void:
	if not busy() or event_seq != transition.seq:
		return
	var event := {"seq": transition.seq, "level": level, "refund": transition.cost, "reason": reason}
	bank.refund(transition.cost)
	transition = {}
	waiting.clear()
	upgrade_failed.emit(event)

## A client left the room mid-transition: nobody waits for it.
func client_left(client: int) -> void:
	if busy() and waiting.erase(client) and waiting.is_empty():
		finish()

func step(delta: float) -> void:
	if not busy():
		return
	elapsed += delta
	if elapsed >= CLIENT_TIMEOUT:
		finish()

func finish() -> void:
	level = transition.to
	var event := {"seq": transition.seq, "level": level}
	transition = {}
	waiting.clear()
	upgrade_finished.emit(event)

## What a client joining the room needs: the current level (it loads that camp directly, no fade).
func snapshot() -> Dictionary:
	return {"level": level, "seq": seq, "busy": busy()}
