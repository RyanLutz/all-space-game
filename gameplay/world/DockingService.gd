class_name DockingService
extends Node

## Server docking logic of one location instance (system-docking.md §5 to §10).
## A ship asks to dock, gets a landing berth, and flies in by autopilot. This node decides every
## end of the procedure (dock, clear, cancel). It never moves a ship: it pushes goals on the
## instance bus (`request_dock_goal`), stores a record when the ship holds, and rebuilds the ship
## at the berth exit through ShipTransfer.rebuild (spawn state, physics spec §2.1).
## It works only through its instance bus. The three direct server touches have precedent in
## LocationManager: Session.record_of_ship, Session.to_peer and PlayerRecord.docked_at.

const FREE := &"FREE"
const REQUESTED := &"REQUESTED"
const APPROACHING := &"APPROACHING"
const DOCKED := &"DOCKED"
const UNDOCKING := &"UNDOCKING"

## net_id -> entry (states REQUESTED, APPROACHING, UNDOCKING). Keys: id, peer, station_key, berth,
## leader_id, index, anchor, seq, state, since_ms, goal, ahead, wait_point.
var _entries: Dictionary = {}
## station key -> Array of stored records (state DOCKED), in dock order.
var _stored: Dictionary = {}
## "<station key>/<berth index>" -> holder net_id (absent = free).
var _lanes: Dictionary = {}
## Next request order number.
var _seq: int = 0
## Next dock order number (stored in the record as "n").
var _dock_n: int = 0
## Stored records that wait to undock (the same Dictionary objects as in _stored).
var _marked: Array[Dictionary] = []

var _stations: Dictionary = {}   # station key -> Station (cache)

var _cfg: StationConfig
var _bus: LocationEventBus
var _registry: EntityRegistry
var _factory: ShipFactory
var _perf: Node


func _ready() -> void:
	_cfg = ContentRegistry.get_station_config()
	_perf = PerformanceMonitor
	_bus = LocationEventBus.of(self)
	_registry = EntityRegistry.of(self)
	_factory = ShipFactory.new()
	_factory.name = "ShipFactory"
	add_child(_factory)
	_bus.dock_requested.connect(_on_dock_requested)
	_bus.undock_requested.connect(_on_undock_requested)
	_bus.request_tactical_stop.connect(_on_stop)
	_bus.request_tactical_move.connect(func(ids: Array, _dest: Vector3, _mode: String) -> void: _on_stop(ids))
	_bus.request_tactical_attack.connect(func(ids: Array, _target: int, _mode: String) -> void: _on_stop(ids))
	_bus.ship_destroyed.connect(_on_ship_destroyed)
	_bus.peer_ships_removed.connect(_on_peer_ships_removed)
	set_physics_process(false)


func _exit_tree() -> void:
	# The instance goes away with its stored ships: take them out of the count.
	var total := 0
	for key: String in _stored:
		total += (_stored[key] as Array).size()
	if total > 0:
		_perf.add_count("Docking.stored_count", -total)


# ─── Test getters and queries ────────────────────────────────────────────────

func state_of(ship_id: int) -> StringName:
	if _entries.has(ship_id):
		return _entries[ship_id]["state"]
	for key: String in _stored:
		for rec: Dictionary in _stored[key]:
			if int(rec["net_id"]) == ship_id:
				return DOCKED
	return FREE


## Stored records of a station, in dock order (a copy of the list).
func stored_at(station_key: String) -> Array:
	return (_stored.get(station_key, []) as Array).duplicate()


## Net id of the ship that holds the lane, 0 when it is free.
func lane_holder(station_key: String, berth: int) -> int:
	return int(_lanes.get(_lane_key(station_key, berth), 0))


## True while a stored ship belongs to a connected peer. LocationManager keeps such an
## instance alive (owner decision Q4, system-docking.md §3.5).
func stores_ships_of_connected_peer() -> bool:
	for key: String in _stored:
		for rec: Dictionary in _stored[key]:
			if Session.is_peer_connected(int(rec["owner_peer"])):
				return true
	return false


## Core destroyed (system-stations.md §8.2): every stored ship undocks, whatever the lane and the
## procession rules. The exit clearance still applies.
func release_all(station_key: String) -> void:
	for rec: Dictionary in _stored.get(station_key, []):
		_mark(rec)
		rec["release"] = true
	_wake()


## Berth index for a ship of size rank `rank`, or -1 (system-docking.md §4.1). `berths` entries
## are Station.landing_berths() entries; an optional "working" key false skips an entry.
## Smallest rank that fits wins, then the nearest mouth to `from`, then the lower index.
static func choose_berth(berths: Array, rank: int, from: Vector3) -> int:
	var best := -1
	var best_rank := 0
	var best_dist := 0.0
	for i in berths.size():
		var b: Dictionary = berths[i]
		if not b["reachable"] or not b.get("working", true) or int(b["rank"]) < rank:
			continue
		var d := from.distance_to(b["mouth"])
		if best < 0 or int(b["rank"]) < best_rank or (int(b["rank"]) == best_rank and d < best_dist):
			best = i
			best_rank = int(b["rank"])
			best_dist = d
	return best


# ─── Requests ────────────────────────────────────────────────────────────────

func _on_dock_requested(peer_id: int, ship_ids: Array, station_key: String) -> void:
	_perf.begin("Docking.request")
	_handle_dock_request(peer_id, ship_ids, station_key)
	_perf.end("Docking.request")


func _handle_dock_request(peer_id: int, ship_ids: Array, station_key: String) -> void:
	var ships: Array[Ship] = []
	for id in ship_ids:
		var s := _ship(int(id))
		if s != null:
			ships.append(s)
	if ships.is_empty():
		return   # no leader in this instance
	var st := _station(station_key)
	if st == null:
		for s in ships:
			_refuse(peer_id, s.net_id, "unknown_station")
		return
	if _pos(ships[0]).distance_to(st.nav_center()) - st.nav_radius > _cfg.dock_request_range_m:
		for s in ships:
			_refuse(peer_id, s.net_id, "too_far")
		return
	var berths := st.landing_berths()
	var view: Array = []
	var any_usable := false
	for b in berths:
		var c: Dictionary = b.duplicate()
		c["working"] = st.module_working(int(b["module"]))
		view.append(c)
		if b["reachable"] and c["working"]:
			any_usable = true
	_seq += 1
	var anchor := -1
	var leader_id := 0
	var index := 0
	for s in ships:
		var old: Dictionary = _entries.get(s.net_id, {})
		if not old.is_empty():
			if old["station_key"] == station_key:
				continue   # already docking here: nothing changes
			_end(s.net_id, "cancelled")
		var def := ContentRegistry.get_ship(s.class_id)
		var rank := _cfg.ship_size_order.find(def.size_class) if def != null and def.size_class != &"" else -1
		if rank < 0:
			_refuse(peer_id, s.net_id, "unknown_size_class")
			continue
		if not any_usable:
			_refuse(peer_id, s.net_id, "no_landing_dock")
			continue
		# The first accepted ship is the anchor: later ships measure from its berth mouth.
		var from: Vector3 = _pos(s) if anchor < 0 else berths[anchor]["mouth"]
		var berth := choose_berth(view, rank, from)
		if berth < 0:
			_refuse(peer_id, s.net_id, "no_berth")
			continue
		if anchor < 0:
			anchor = berth
			leader_id = s.net_id
		_entries[s.net_id] = {"id": s.net_id, "peer": peer_id, "station_key": station_key,
			"berth": berth, "leader_id": leader_id, "index": index, "anchor": anchor, "seq": _seq,
			"state": REQUESTED, "since_ms": Time.get_ticks_msec(), "goal": {}, "ahead": -1,
			"wait_point": Vector3.ZERO}
		index += 1
	_refresh_goals()
	_wake()


func _refuse(peer_id: int, ship_id: int, reason: String) -> void:
	_msg(peer_id, ship_id, &"free", {"controlled": _is_controlled(peer_id, ship_id), "reason": reason})


## Stop, move and attack orders cancel a dock (N-20 comes through request_tactical_stop).
## A leader takes its procession with it; its ships already docked undock.
func _on_stop(ship_ids: Array) -> void:
	for raw in ship_ids:
		var id := int(raw)
		var e: Dictionary = _entries.get(id, {})
		if e.is_empty() or e["state"] == UNDOCKING:
			continue   # an undocking ship is ended by its clear test (system-docking.md §10)
		_end(id, "cancelled")
		if int(e["leader_id"]) != id:
			continue
		for other: Dictionary in _entries.values():
			if int(other["leader_id"]) == id and other["state"] != UNDOCKING:
				_end(int(other["id"]), "cancelled")
		for rec: Dictionary in _stored.get(e["station_key"], []):
			if int(rec["leader_id"]) == id:
				_mark(rec)
		_wake()


func _on_ship_destroyed(ship: Node, _pos_: Vector3, _faction: String) -> void:
	var id := EntityRegistry.id_of(ship)
	var e: Dictionary = _entries.get(id, {})
	if not e.is_empty():
		_end(id, "destroyed")


## End of a peer's disconnect grace: its stored ships and dock entries are deleted.
func _on_peer_ships_removed(peer_id: int) -> void:
	for key: String in _stored:
		var keep: Array = []
		for rec: Dictionary in _stored[key]:
			if int(rec["owner_peer"]) == peer_id:
				_marked.erase(rec)
				_perf.add_count("Docking.stored_count", -1)
			else:
				keep.append(rec)
		_stored[key] = keep
	for e: Dictionary in _entries.values():
		if int(e["peer"]) == peer_id:
			_end(int(e["id"]), "lost", false)


func _on_undock_requested(_peer_id: int, ship_ids: Array) -> void:
	_perf.begin("Docking.request")
	for raw in ship_ids:
		for key: String in _stored:
			for rec: Dictionary in _stored[key]:
				if int(rec["net_id"]) != int(raw):
					continue
				_mark(rec)
				if int(rec["leader_id"]) == int(rec["net_id"]):
					for other: Dictionary in _stored[key]:   # the escorts leave with their leader
						if int(other["leader_id"]) == int(rec["net_id"]):
							_mark(other)
	_wake()
	_perf.end("Docking.request")


func _mark(rec: Dictionary) -> void:
	if not rec.get("undock", false):
		rec["undock"] = true
		rec["waiting"] = false
		_marked.append(rec)


# ─── Tick ────────────────────────────────────────────────────────────────────

func _wake() -> void:
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	_perf.begin("Docking.update")
	_drop_and_timeout()
	_hold_tests()
	_grants()
	_undock_spawns()
	_clear_tests()
	_refresh_goals()
	_perf.end("Docking.update")
	if _entries.is_empty() and _marked.is_empty():
		set_physics_process(false)


## Step 1: entries whose ship left the registry end (`lost`); lane holders time out.
func _drop_and_timeout() -> void:
	var now := Time.get_ticks_msec()
	for e: Dictionary in _entries.values():
		var id := int(e["id"])
		var state: StringName = e["state"]
		if _ship(id) == null:
			_end(id, "lost", state != UNDOCKING)   # no message for an undocking ship (§10)
		elif state == APPROACHING and now - int(e["since_ms"]) > int(_cfg.lane_hold_timeout_sec * 1000.0):
			_end(id, "timeout")
		elif state == UNDOCKING and now - int(e["since_ms"]) > int(_cfg.undock_timeout_sec * 1000.0):
			_end(id, "undocked")


## Step 2: a lane holder docks when it is close to the hold point and slow.
func _hold_tests() -> void:
	for e: Dictionary in _entries.values():
		if e["state"] != APPROACHING:
			continue
		var ship := _ship(int(e["id"]))
		var st := _station(e["station_key"])
		if ship != null and st != null and _at_hold(ship, st.landing_berths()[int(e["berth"])]):
			_dock_ship(e, ship, st)


func _at_hold(ship: Ship, b: Dictionary) -> bool:
	return ship.is_inside_tree() and ship.global_position.distance_to(b["hold"]) <= _cfg.dock_tolerance_m \
			and ship.linear_velocity.length() <= _cfg.dock_tolerance_speed


## Step 3: lane grants (system-docking.md §7.2). Entries are visited in (seq, index) order, so the
## lowest one that meets the rules gets a free lane.
func _grants() -> void:
	var waiting: Array = []
	for e: Dictionary in _entries.values():
		if e["state"] == REQUESTED:
			waiting.append(e)
	if waiting.is_empty():
		return
	waiting.sort_custom(_before)
	for e: Dictionary in waiting:
		if e["state"] != REQUESTED or _lanes.has(_lane_key(e["station_key"], int(e["berth"]))) \
				or not _predecessor_in_lane(e):
			continue
		var ship := _ship(int(e["id"]))
		var st := _station(e["station_key"])
		if ship == null or st == null or not ship.is_inside_tree():
			continue
		var b: Dictionary = st.landing_berths()[int(e["berth"])]
		if ship.global_position.distance_to(b["mouth"]) > _cfg.lane_call_distance_m:
			continue
		_lanes[_lane_key(e["station_key"], int(e["berth"]))] = int(e["id"])
		e["state"] = APPROACHING
		e["since_ms"] = Time.get_ticks_msec()
		e["ahead"] = 0
		var out: Vector3 = b["out"]
		_push_goal(e, {"mode": "lane", "mouth": b["mouth"], "hold": b["hold"], "facing": -out,
				"bands": b["def"].speed_bands})
		_msg(int(e["peer"]), int(e["id"]), &"approaching", _route_info(e, st, b))
		if _at_hold(ship, b):   # a ship that is already at the hold point docks at once
			_dock_ship(e, ship, st)


## Rule 2 of §7.2: the previous ship of the same procession is in its lane, docked or gone.
func _predecessor_in_lane(e: Dictionary) -> bool:
	var pred: Dictionary = {}
	for o: Dictionary in _entries.values():
		if int(o["seq"]) == int(e["seq"]) and int(o["index"]) < int(e["index"]) \
				and (pred.is_empty() or int(o["index"]) > int(pred["index"])):
			pred = o
	return pred.is_empty() or pred["state"] != REQUESTED


static func _before(a: Dictionary, b: Dictionary) -> bool:
	return int(a["seq"]) < int(b["seq"]) or (int(a["seq"]) == int(b["seq"]) and int(a["index"]) < int(b["index"]))


## Step 4: marked records leave in (seq, dock order) when their lane is free and the exit is clear.
func _undock_spawns() -> void:
	if _marked.is_empty():
		return
	var order: Array = _marked.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["seq"]) < int(b["seq"]) or (int(a["seq"]) == int(b["seq"]) and int(a["n"]) < int(b["n"])))
	var blocked: Dictionary = {}   # seq -> true once a record of that procession stays
	for rec: Dictionary in order:
		var seq := int(rec["seq"])
		var released: bool = rec.get("release", false)
		var st := _station(rec["station_key"])
		var ok := st != null and (released or not blocked.has(seq))
		if ok:
			var key := _lane_key(rec["station_key"], int(rec["berth"]))
			var b: Dictionary = st.landing_berths()[int(rec["berth"])]
			ok = (released or not _lanes.has(key)) and not _ship_near(b["exit"], _cfg.undock_exit_clearance_m)
		if not ok:
			blocked[seq] = true
			if not rec.get("waiting", false):   # tell the owner once that the ship waits
				rec["waiting"] = true
				_msg(int(rec["owner_peer"]), int(rec["net_id"]), &"docked", _docked_info(rec, st))
			continue
		_spawn_undocked(rec, st)


## Step 5: an undocked ship releases its lane when it is far enough from the exit.
func _clear_tests() -> void:
	for e: Dictionary in _entries.values():
		if e["state"] != UNDOCKING:
			continue
		var ship := _ship(int(e["id"]))
		if ship != null and ship.is_inside_tree() and ship.global_position.distance_to(e["exit"]) >= _cfg.undock_clear_m:
			_end(int(e["id"]), "undocked")


## Step 6: wait points of the columns (system-docking.md §4.4). A ship gets a new goal and a new
## `requested` message only when its wait point or its place in the queue changed.
func _refresh_goals() -> void:
	var columns: Dictionary = {}   # "<station key>/<anchor>" -> Array of entries
	for e: Dictionary in _entries.values():
		if e["state"] == REQUESTED:
			var ckey := _lane_key(e["station_key"], int(e["anchor"]))
			if not columns.has(ckey):
				columns[ckey] = []
			columns[ckey].append(e)
	for ckey: String in columns:
		var col: Array = columns[ckey]
		col.sort_custom(_before)
		for k in col.size():
			var e: Dictionary = col[k]
			var st := _station(e["station_key"])
			if st == null:
				continue
			var anchor: Dictionary = st.landing_berths()[int(e["anchor"])]
			var out: Vector3 = anchor["out"]
			var wait_point: Vector3 = anchor["mouth"] + out * _cfg.procession_spacing_m * (k + 1)
			var ahead := k + (1 if _lanes.has(_lane_key(e["station_key"], int(e["berth"]))) else 0)
			var moved: bool = wait_point != e["wait_point"]
			if not moved and ahead == int(e["ahead"]):
				continue
			e["wait_point"] = wait_point
			e["ahead"] = ahead
			if moved:
				_push_goal(e, {"mode": "wait", "point": wait_point, "facing": -out})
			var info := _route_info(e, st, st.landing_berths()[int(e["berth"])])
			_msg(int(e["peer"]), int(e["id"]), &"requested", info)


# ─── Transfers ───────────────────────────────────────────────────────────────

## The hold test passed: the ship is stored and removed from the world. No write, no snap.
func _dock_ship(e: Dictionary, ship: Ship, st: Station) -> void:
	_perf.begin("Docking.transfer")
	var id := int(e["id"])
	var rec := ShipTransfer.capture(ship, ship)
	rec.erase("node")
	rec.erase("offset")
	rec["station_key"] = e["station_key"]
	rec["berth"] = e["berth"]
	rec["leader_id"] = e["leader_id"]
	rec["seq"] = e["seq"]
	rec["docked_ms"] = Time.get_ticks_msec()
	_dock_n += 1
	rec["n"] = _dock_n
	if not _stored.has(e["station_key"]):
		_stored[e["station_key"]] = []
	_stored[e["station_key"]].append(rec)
	_perf.add_count("Docking.stored_count", 1)
	_entries.erase(id)
	_release_lane(e)
	var prec: PlayerRecord = Session.records.get(int(e["peer"]))
	if prec != null and prec.controlled_id == id:
		prec.docked_at = e["station_key"]
	_msg(int(e["peer"]), id, &"docked", _docked_info(rec, st))
	ship.queue_free()   # Session sends client_set_controlled(0); peers get client_despawn
	_perf.end("Docking.transfer")


## Rebuilds a stored ship at its berth exit, nose out along the lane (spawn state only, §9.2).
func _spawn_undocked(rec: Dictionary, st: Station) -> void:
	_perf.begin("Docking.transfer")
	var key: String = rec["station_key"]
	var b: Dictionary = st.landing_berths()[int(rec["berth"])]
	var out: Vector3 = b["out"]
	var yaw := atan2(-out.x, -out.z)
	var speed := minf(_cfg.undock_exit_speed, _factory.top_speed(rec["class_id"], rec["variant_id"]))
	var ship := ShipTransfer.rebuild(_factory, rec, get_parent(), b["exit"], yaw, out * speed)
	(_stored[key] as Array).erase(rec)
	_marked.erase(rec)
	_perf.add_count("Docking.stored_count", -1)
	if ship == null:
		push_error("DockingService: could not rebuild ship %d (%s); record dropped" % [int(rec["net_id"]), rec["class_id"]])
		_perf.end("Docking.transfer")
		return
	var id := ship.net_id
	var peer := int(rec["owner_peer"])
	var e := {"id": id, "peer": peer, "station_key": key, "berth": rec["berth"],
		"leader_id": rec["leader_id"], "index": 0, "anchor": rec["berth"], "seq": rec["seq"],
		"state": UNDOCKING, "since_ms": Time.get_ticks_msec(), "goal": {}, "ahead": 0,
		"wait_point": Vector3.ZERO, "exit": b["exit"]}
	_entries[id] = e
	_lanes[_lane_key(key, int(rec["berth"]))] = id
	var prec: PlayerRecord = Session.records.get(peer)
	if prec != null and prec.docked_at == key and rec["is_player"]:
		prec.docked_at = ""
	# The ship enters the tree deferred and its AIPilot connects in its own _ready: push the goal
	# when the ship is ready.
	# The point is a little past the clear distance: the ship brakes to it, so it passes the clear test.
	var goal := {"mode": "leave", "point": b["exit"] + out * (_cfg.undock_clear_m + _cfg.dock_tolerance_m), "facing": out}
	e["goal"] = goal
	ship.ready.connect(func() -> void: _bus.request_dock_goal.emit(id, goal), CONNECT_ONE_SHOT)
	_msg(peer, id, &"undocking", {"controlled": _is_controlled(peer, id), "station_key": key, "exit": b["exit"]})
	_perf.end("Docking.transfer")


## An entry ends: lane freed, goal cleared, the order is completed, and the owner is told.
func _end(id: int, reason: String, notify: bool = true) -> void:
	var e: Dictionary = _entries.get(id, {})
	if e.is_empty():
		return
	_entries.erase(id)
	_release_lane(e)
	var in_world := _ship(id) != null
	if in_world and not (e["goal"] as Dictionary).is_empty():
		_bus.request_dock_goal.emit(id, {})
	if in_world:
		_bus.navigation_order_completed.emit(id)
	if notify:
		_msg(int(e["peer"]), id, &"free", {"controlled": _is_controlled(int(e["peer"]), id), "reason": reason})


func _release_lane(e: Dictionary) -> void:
	var key := _lane_key(e["station_key"], int(e["berth"]))
	if int(_lanes.get(key, 0)) == int(e["id"]):
		_lanes.erase(key)


func _push_goal(e: Dictionary, goal: Dictionary) -> void:
	e["goal"] = goal
	_bus.request_dock_goal.emit(int(e["id"]), goal)


# ─── Owner messages ──────────────────────────────────────────────────────────

func _msg(peer_id: int, ship_id: int, state: StringName, info: Dictionary) -> void:
	Session.to_peer(peer_id, Session.client_emit, [&"dock_state_changed", [ship_id, state, info]], true, 200)


func _is_controlled(peer_id: int, ship_id: int) -> bool:
	var prec: PlayerRecord = Session.records.get(peer_id)
	return prec != null and prec.controlled_id == ship_id


func _route_info(e: Dictionary, st: Station, b: Dictionary) -> Dictionary:
	return {"controlled": _is_controlled(int(e["peer"]), int(e["id"])), "station_key": e["station_key"],
		"station_name": _station_name(st), "berth": e["berth"], "class_max": b["def"].ship_class_max,
		"mouth": b["mouth"], "entry": b["entry"], "hold": b["hold"], "exit": b["exit"],
		"bands": b["def"].speed_bands, "wait_point": e["wait_point"], "ahead": e["ahead"]}


func _docked_info(rec: Dictionary, st: Station) -> Dictionary:
	var peer := int(rec["owner_peer"])
	var fleet := 0
	for o: Dictionary in _stored.get(rec["station_key"], []):
		if int(o["owner_peer"]) == peer:
			fleet += 1
	return {"controlled": _is_controlled(peer, int(rec["net_id"])), "station_key": rec["station_key"],
		"station_name": _station_name(st), "role": String(st.role) if st != null and st.role != &"" else "",
		"services": st.services(_cfg.service_functions) if st != null else [],
		"fleet_docked": fleet, "waiting": rec.get("waiting", false)}


static func _station_name(st: Station) -> String:
	if st == null:
		return ""
	if st.definition != null and st.definition.display_name != "":
		return st.definition.display_name
	return String(st.role).to_upper()


# ─── Helpers ─────────────────────────────────────────────────────────────────

static func _lane_key(station_key: String, berth: int) -> String:
	return "%s/%d" % [station_key, berth]


## The station with this key in this instance (cached), or null.
func _station(key: String) -> Station:
	var st: Station = _stations.get(key)
	if st == null or not is_instance_valid(st):
		st = Station.find_by_key(get_parent(), key)
		if st != null:
			_stations[key] = st
	return st


## The live ship with this id in this instance, or null.
func _ship(id: int) -> Ship:
	var s := _registry.get_entity(id) as Ship
	return s if s != null and not s.is_queued_for_deletion() else null


## World position (a ship that is not in the tree yet has its spawn position).
static func _pos(ship: Ship) -> Vector3:
	return ship.global_position if ship.is_inside_tree() else ship.position


func _ship_near(point: Vector3, radius: float) -> bool:
	for s: Ship in _registry.query(&"ship"):
		if not s.is_queued_for_deletion() and _pos(s).distance_to(point) <= radius:
			return true
	return false
