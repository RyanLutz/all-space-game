extends Node
class_name EscortQueue

## Per-player escort queue (server, child of PlayerRecord; N-14, system-fleet_command.md).
## Ordered list of escort ship ids. Ships in the queue fly in formation with the
## player in Pilot mode. Queue-shared stance overrides per-ship stance.
##
## Slot index is always _queue.find(ship_id). Removing a ship compacts indices.
## A ship "away on orders" retains its slot position (reserved but empty).
## Requests arrive from RequestRouter (ownership checked); changes go out as the
## local signals below (PlayerRecord sends them to the owner peer).

signal queue_changed(ship_ids: Array)
signal stance_changed(stance: int)

enum Stance { HOLD_FIRE, DEFENSIVE, AGGRESSIVE }

## Move, attack and dock orders mark a ship away. Mine orders do not: nothing acts on them yet, so
## nothing would clear the flag (B-5). DockingService clears a dock flag with navigation_order_completed.
const _AWAY_ORDERS: Array[StringName] = [&"request_tactical_move", &"request_tactical_attack",
		&"request_tactical_dock"]

var _queue: Array[int] = []
var _away_on_orders: Dictionary = {}    # { ship net_id: bool }
var _stance: Stance = Stance.DEFENSIVE
var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor


# ─── Public Getters ────────────────────────────────────────────────────────

func get_queue() -> Array[int]:
	return _queue.duplicate()


func is_in_queue(ship_id: int) -> bool:
	return ship_id in _queue


func slot_index_of(ship_id: int) -> int:
	return _queue.find(ship_id)


func is_away(ship_id: int) -> bool:
	return _away_on_orders.get(ship_id, false)


func get_stance() -> Stance:
	return _stance


# ─── Requests (from RequestRouter) ────────────────────────────────────────

func add(ship_id: int) -> void:
	if ship_id in _queue:
		return
	_perf.begin("FleetCommand.escort_queue_op")
	# Cancel any active orders — escort takes priority.
	Session.router.emit_server(&"request_tactical_stop", [ship_id], [])
	_queue.append(ship_id)
	_away_on_orders[ship_id] = false
	_changed()
	_perf.end("FleetCommand.escort_queue_op")


func remove(ship_id: int) -> void:
	if ship_id not in _queue:
		return
	_perf.begin("FleetCommand.escort_queue_op")
	_queue.erase(ship_id)
	_away_on_orders.erase(ship_id)
	_changed()
	# B-4: the ship drops its formation goal (and any order) and acts as a fleet ship.
	Session.router.emit_server(&"request_tactical_stop", [ship_id], [])
	_perf.end("FleetCommand.escort_queue_op")


func set_stance(stance: int) -> void:
	_perf.begin("FleetCommand.escort_queue_op")
	_stance = stance as Stance
	stance_changed.emit(_stance)
	_perf.end("FleetCommand.escort_queue_op")


# ─── Away-on-Orders Tracking ──────────────────────────────────────────────

func note_order(sig: StringName, ship_ids: Array) -> void:
	var away := sig in _AWAY_ORDERS
	if not away and sig != &"request_tactical_stop":
		return
	for id in ship_ids:
		if int(id) in _queue:
			_away_on_orders[int(id)] = away


func on_order_completed(ship_id: int) -> void:
	if ship_id in _queue:
		_away_on_orders[ship_id] = false


func on_ship_destroyed(ship_id: int) -> void:
	if ship_id in _queue:
		_queue.erase(ship_id)
		_away_on_orders.erase(ship_id)
		_changed()


func _changed() -> void:
	queue_changed.emit(_queue.duplicate())
	if Session.is_local(get_parent().peer_id):
		_perf.set_count("FleetCommand.escort_queue_size", _queue.size())
