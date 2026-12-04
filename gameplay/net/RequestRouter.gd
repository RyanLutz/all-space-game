extends Node
class_name RequestRouter

## Requests that name ships (system-netcode.md §4, N-16). Child of Session.
## Client half: forwards the G→I requests of GameEventBus to the server.
## Server half: checks that the sender owns every named ship, then routes orders
## to the instance buses that hold the ships, fleet requests to the sender's
## PlayerRecord, and warp requests to LocationManager (warp_requested).

const ORDERS: Array[StringName] = [&"request_tactical_move", &"request_tactical_attack",
	&"request_tactical_mine", &"request_tactical_dock", &"request_tactical_stop"]
const FLEET: Array[StringName] = [&"request_tactical_set_stance", &"request_tactical_set_escort_stance",
	&"request_tactical_add_to_escort", &"request_tactical_remove_from_escort"]


func _ready() -> void:
	var sigs: Array = []
	sigs.append_array(ORDERS)
	sigs.append_array(FLEET)
	sigs.append(&"request_dock")
	sigs.append(&"request_undock")
	sigs.append(&"request_warp")
	sigs.append(&"request_warp_retarget")
	for sig: StringName in sigs:
		GameEventBus.connect(sig, func(...args: Array) -> void: _forward(sig, args))


# ─── Client half ──────────────────────────────────────────────────────────────

func _forward(sig: StringName, args: Array) -> void:
	Session.to_server(server_route, [sig, args], true, 16 + 8 * args.size())


# ─── Server half ──────────────────────────────────────────────────────────────

func server_route(peer_id: int, sig: StringName, args: Array) -> void:
	var rec: PlayerRecord = Session.records.get(peer_id)
	if rec == null:
		return
	if sig == &"request_warp_retarget":
		# The ship is in no instance during a transit: LocationManager checks that the
		# sender owns an active transit (system-warp_transition.md §4.1).
		GameEventBus.warp_retarget_requested.emit(peer_id, args[0])
		return
	if sig == &"request_dock":
		_request_dock(rec, String(args[0]))
		return
	if sig == &"request_undock":
		var undock_ids: Array = args[0] if not (args[0] as Array).is_empty() else [rec.controlled_id]
		for id in undock_ids:
			if not rec.owns(int(id)):
				_reject(peer_id, sig, "not owner of ship %d" % int(id))
				return
		# Each instance service handles only the ids it stores.
		for bus: LocationEventBus in Session.buses:
			bus.undock_requested.emit(peer_id, undock_ids)
		return
	if sig == &"request_warp":
		if rec.docked_at != "":   # a docked ship cannot warp (system-docking.md §8.1)
			Session.to_peer(peer_id, Session.client_emit, [&"warp_request_rejected", ["docked"]], true, 16)
			return
		var ship := rec.controlled_ship()
		if ship == null:
			_reject(peer_id, sig, "no controlled ship")
			Session.to_peer(peer_id, Session.client_emit, [&"warp_request_rejected", ["not_owner"]], true, 16)
			return
		GameEventBus.warp_requested.emit(peer_id, ship, args[0])
		return
	if sig == &"request_tactical_set_escort_stance":
		rec.escort.set_stance(int(args[0]))
		return
	var ids: Array = args[0] if sig in ORDERS else [args[0]]
	for id in ids:
		if not rec.owns(int(id)):
			_reject(peer_id, sig, "not owner of ship %d" % int(id))
			return
	match sig:
		&"request_tactical_set_stance":
			rec.stance.set_ship_stance(int(args[0]), int(args[1]))
		&"request_tactical_add_to_escort":
			rec.escort.add(int(args[0]))
		&"request_tactical_remove_from_escort":
			rec.escort.remove(int(args[0]))
		&"request_tactical_dock":
			_dock(rec, ids, String(args[1]))
		_:
			emit_server(sig, ids, args.slice(1))
			if sig == &"request_tactical_move":
				_group(rec, ids)


## Dock key (system-docking.md §8.1): the controlled ship, then the escort-queue members of the same
## instance that are not away on other orders, in queue order.
func _request_dock(rec: PlayerRecord, key: String) -> void:
	var ship := rec.controlled_ship()
	if ship == null:
		var reason := "docked" if rec.docked_at != "" else "no_ship"
		Session.to_peer(rec.peer_id, Session.client_emit, [&"dock_state_changed",
			[rec.controlled_id, &"free", {"controlled": true, "reason": reason}]], true, 64)
		return
	var reg := EntityRegistry.of(ship)
	var ids: Array = [ship.net_id]
	for id in rec.escort.get_queue():
		if reg.get_entity(id) != null and not rec.escort.is_away(id):
			ids.append(id)
	_dock(rec, ids, key)


## Dock order: ids ordered as GroupMove.order does (controlled ship, escort-queue order, the rest),
## noted on the record, then one `dock_requested` per bus with only the ids that bus holds.
func _dock(rec: PlayerRecord, ids: Array, key: String) -> void:
	var ordered: Array = []
	if rec.controlled_id in ids:
		ordered.append(rec.controlled_id)
	for q in rec.escort.get_queue():
		if q in ids and q not in ordered:
			ordered.append(q)
	for id in ids:
		if int(id) not in ordered:
			ordered.append(int(id))
	rec.note_order(&"request_tactical_dock", ordered)
	for bus: LocationEventBus in Session.buses:
		var mine: Array = []
		for id in ordered:
			if bus.registry.get_entity(int(id)) != null:
				mine.append(int(id))
		if not mine.is_empty():
			bus.dock_requested.emit(rec.peer_id, mine, key)


## F4: a move order moves its ships as a unit, one group per instance (GroupMove).
func _group(rec: PlayerRecord, ids: Array) -> void:
	for bus: LocationEventBus in Session.buses:
		var mine: Array = []
		for id in ids:
			if bus.registry.get_entity(int(id)) != null:
				mine.append(int(id))
		if not mine.is_empty():
			GroupMove.order(rec, bus, mine)


func _reject(peer_id: int, sig: StringName, why: String) -> void:
	print("[RequestRouter] Rejected %s from peer %d: %s" % [sig, peer_id, why])


## Server-side order emit (no ownership check): notes the order on every record,
## then emits it on each instance bus with only the ids that bus holds.
func emit_server(sig: StringName, ids: Array, rest: Array) -> void:
	for rec: PlayerRecord in Session.records.values():
		rec.note_order(sig, ids)
	for bus: LocationEventBus in Session.buses:
		var mine: Array = []
		for id in ids:
			if bus.registry.get_entity(int(id)) != null:
				mine.append(id)
		if not mine.is_empty():
			bus.emit_signal.callv([sig, mine] + rest)


## Emit a single-ship signal on the bus of the instance that holds the ship.
func emit_to_ship(sig: StringName, ship_id: int, args: Array) -> void:
	for bus: LocationEventBus in Session.buses:
		if bus.registry.get_entity(ship_id) != null:
			bus.emit_signal.callv([sig] + args)
			return
