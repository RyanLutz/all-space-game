extends Node

## Per-player stance table (server, child of PlayerRecord; N-14, system-fleet_command.md).
## Per-ship stance for non-escort fleet ships; escort members use the queue stance.
## The effective stance of a ship is pushed to its AI as ship_stance_changed on the
## ship's instance bus (no global lookup). Also handles Defensive fan-out: when a
## queue member or the player ship is damaged and the queue stance is DEFENSIVE, all
## members attack. With no per-ship value a ship uses its class default_stance (B-12).

enum Stance { HOLD_FIRE, DEFENSIVE, AGGRESSIVE }

const DEFAULT_STANCE := Stance.DEFENSIVE

var _stances: Dictionary = {}    # { ship net_id: Stance } (non-escort ships)
var _defaults: Dictionary = {}   # { ship net_id: ShipDefinition.default_stance }
var _escort_ship_ids: Array[int] = []
var _escort_stance: Stance = Stance.DEFENSIVE
var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor


func get_effective_stance(ship_id: int) -> int:
	# The player ship uses the queue stance for attack orders (system-fleet_command.md §5.9).
	if ship_id in _escort_ship_ids or ship_id == get_parent().controlled_id:
		return _escort_stance
	return _stances.get(ship_id, _defaults.get(ship_id, DEFAULT_STANCE))


## An owned ship spawned (also after a warp rebuild): note its class default, push its stance.
func on_ship_spawned(ship: Node) -> void:
	var id := EntityRegistry.id_of(ship)
	var def: ShipDefinition = ContentRegistry.get_ship(String(ship.get(&"class_id"))) if ship.get(&"class_id") != null else null
	if def != null:
		_defaults[id] = def.default_stance
	push(id)


## Request from the owner (RequestRouter). -1 clears the per-ship value.
func set_ship_stance(ship_id: int, stance: int) -> void:
	if stance == -1:
		_stances.erase(ship_id)
	else:
		_stances[ship_id] = stance as Stance
	push(ship_id)


func on_queue_changed(ship_ids: Array) -> void:
	var old := _escort_ship_ids.duplicate()
	_escort_ship_ids.clear()
	for id in ship_ids:
		_escort_ship_ids.append(int(id))
	for id in _escort_ship_ids:
		if id not in old:
			_stances.erase(id)               # joins: adopts the queue stance
			push(id)
	for id in old:
		if id not in _escort_ship_ids:
			_stances.erase(id)               # leaves: back to the class default
			push(id)


func on_escort_stance_changed(stance: int) -> void:
	_escort_stance = stance as Stance
	for id in _escort_ship_ids:
		push(id)
	if get_parent().controlled_id != 0:
		push(get_parent().controlled_id)


## Send the effective stance to the ship's AI (its instance bus).
func push(ship_id: int) -> void:
	Session.router.emit_to_ship(&"ship_stance_changed", ship_id, [ship_id, get_effective_stance(ship_id)])


# ─── Defensive Fan-Out ────────────────────────────────────────────────────

func on_ship_damaged(victim: Node, attacker: Node) -> void:
	if attacker == null or _escort_stance != Stance.DEFENSIVE or _escort_ship_ids.is_empty():
		return
	var victim_id := EntityRegistry.id_of(victim)
	# Escorts defend each other and the player ship (B-1).
	if victim_id not in _escort_ship_ids and victim_id != get_parent().controlled_id:
		return
	_perf.begin("FleetCommand.stance_response")
	Session.router.emit_server(&"request_tactical_attack", _escort_ship_ids.duplicate(),
		[EntityRegistry.id_of(attacker), "replace"])
	_perf.end("FleetCommand.stance_response")


func on_ship_destroyed(ship_id: int) -> void:
	_stances.erase(ship_id)
	_defaults.erase(ship_id)
